//! 全局快捷键：独立线程持有 Win32 消息队列，避免占用 Tauri 主线程的消息循环。
use std::sync::{mpsc, Mutex, OnceLock};
use std::time::Duration;
use tauri::{AppHandle, Emitter};
use windows_sys::Win32::Foundation::GetLastError;
use windows_sys::Win32::System::Threading::GetCurrentThreadId;
use windows_sys::Win32::UI::Input::KeyboardAndMouse::{
    RegisterHotKey, UnregisterHotKey, MOD_ALT, MOD_CONTROL, MOD_NOREPEAT, MOD_SHIFT, MOD_WIN,
};
use windows_sys::Win32::UI::WindowsAndMessaging::{
    GetMessageW, PeekMessageW, PostThreadMessageW, MSG, PM_NOREMOVE, WM_HOTKEY, WM_QUIT,
};

pub const EVENT_NAME: &str = "global-hotkey";

#[derive(Default)]
struct Registration {
    accelerator: Option<String>,
    thread: Option<std::thread::JoinHandle<()>>,
    thread_id: u32,
}

static MANAGER: OnceLock<Mutex<Registration>> = OnceLock::new();
fn manager() -> &'static Mutex<Registration> {
    MANAGER.get_or_init(|| Mutex::new(Registration::default()))
}

/// 解析 `Ctrl+Alt+K` 形式的组合键，要求至少包含 Ctrl/Alt/Win 之一。
pub fn parse_accelerator(value: &str) -> Result<(u32, u32), String> {
    let parts: Vec<&str> = value.split('+').map(str::trim).collect();
    if parts.len() < 2 || parts.len() > 5 { return Err("快捷键格式无效".into()); }
    let (modifiers, key) = parts.split_at(parts.len() - 1);
    let mut flags = 0u32;
    for modifier in modifiers {
        flags |= match modifier.to_ascii_lowercase().as_str() {
            "ctrl" | "control" => MOD_CONTROL,
            "alt" => MOD_ALT,
            "shift" => MOD_SHIFT,
            "win" | "meta" | "super" => MOD_WIN,
            _ => return Err("快捷键修饰键无效".into()),
        };
    }
    if flags & (MOD_CONTROL | MOD_ALT | MOD_WIN) == 0 { return Err("快捷键必须包含 Ctrl、Alt 或 Win".into()); }
    let key = key[0].to_ascii_uppercase();
    let bytes = key.as_bytes();
    let virtual_key = if bytes.len() == 1 && bytes[0].is_ascii_uppercase() {
        0x41 + (bytes[0] - b'A') as u32
    } else if bytes.len() == 1 && bytes[0].is_ascii_digit() {
        0x30 + (bytes[0] - b'0') as u32
    } else if key == "SPACE" {
        0x20
    } else if let Some(number) = key.strip_prefix('F').and_then(|n| n.parse::<u32>().ok()) {
        if !(1..=24).contains(&number) { return Err("功能键超出 F1–F24".into()); }
        0x70 + number - 1
    } else {
        return Err("快捷键主键无效".into());
    };
    Ok((flags, virtual_key))
}

fn start(accelerator: String, modifiers: u32, virtual_key: u32, app: AppHandle) -> Result<Registration, String> {
    let (sender, receiver) = mpsc::channel::<Result<u32, String>>();
    let worker_accelerator = accelerator.clone();
    let worker = std::thread::Builder::new().name("xnook-global-hotkey".into()).spawn(move || unsafe {
        let mut message: MSG = std::mem::zeroed();
        // 先创建线程消息队列，PostThreadMessageW 才能可靠投递退出消息。
        PeekMessageW(&mut message, std::ptr::null_mut(), 0, 0, PM_NOREMOVE);
        let id = 1;
        if RegisterHotKey(std::ptr::null_mut(), id, modifiers | MOD_NOREPEAT, virtual_key) == 0 {
            let _ = sender.send(Err(format!("快捷键被其他程序占用（错误 {}）", GetLastError())));
            return;
        }
        let _ = sender.send(Ok(GetCurrentThreadId()));
        loop {
            let result = GetMessageW(&mut message, std::ptr::null_mut(), 0, 0);
            if result <= 0 { break; }
            if message.message == WM_HOTKEY { let _ = app.emit(EVENT_NAME, worker_accelerator.clone()); }
        }
        UnregisterHotKey(std::ptr::null_mut(), id);
    }).map_err(|error| format!("快捷键线程创建失败：{error}"))?;
    match receiver.recv_timeout(Duration::from_secs(2)) {
        Ok(Ok(thread_id)) => Ok(Registration { accelerator: Some(accelerator), thread: Some(worker), thread_id }),
        Ok(Err(error)) => { let _ = worker.join(); Err(error) }
        Err(_) => { let _ = worker.join(); Err("快捷键线程启动超时".into()) }
    }
}

fn stop(registration: &mut Registration) {
    if let Some(worker) = registration.thread.take() {
        unsafe { PostThreadMessageW(registration.thread_id, WM_QUIT, 0, 0); }
        let _ = worker.join();
    }
    registration.thread_id = 0;
    registration.accelerator = None;
}

/// 应用设置中的全局快捷键；注册失败时保留旧组合键并由调用方回滚设置。
pub fn apply(app: &AppHandle, accelerator: Option<&str>) -> Result<(), String> {
    let requested = accelerator.map(str::trim).filter(|value| !value.is_empty());
    let mut guard = manager().lock().map_err(|_| "快捷键状态不可用")?;
    if guard.accelerator.as_deref() == requested { return Ok(()); }
    let Some(value) = requested else { stop(&mut guard); return Ok(()); };
    let (modifiers, virtual_key) = parse_accelerator(value)?;
    let next = start(value.to_string(), modifiers, virtual_key, app.clone())?;
    stop(&mut guard);
    *guard = next;
    Ok(())
}

pub fn shutdown() {
    if let Ok(mut guard) = manager().lock() { stop(&mut guard); }
}

#[derive(serde::Serialize)]
pub struct HotkeyStatus { accelerator: Option<String>, thread_id: u32, running: bool }

pub fn status() -> HotkeyStatus {
    let guard = manager().lock().unwrap_or_else(|error| error.into_inner());
    HotkeyStatus { accelerator: guard.accelerator.clone(), thread_id: guard.thread_id, running: guard.thread.is_some() }
}

#[cfg(test)]
mod tests {
    use super::parse_accelerator;
    use windows_sys::Win32::UI::Input::KeyboardAndMouse::{MOD_ALT, MOD_CONTROL, MOD_SHIFT};

    #[test]
    fn accepts_common_combinations() {
        assert_eq!(parse_accelerator("Ctrl+Alt+K").unwrap(), (MOD_CONTROL | MOD_ALT, 0x4B));
        assert_eq!(parse_accelerator("Ctrl+Shift+F12").unwrap(), (MOD_CONTROL | MOD_SHIFT, 0x7B));
        assert_eq!(parse_accelerator("Alt+Space").unwrap(), (MOD_ALT, 0x20));
    }

    #[test]
    fn rejects_invalid_or_unmodified_keys() {
        assert!(parse_accelerator("K").is_err());
        assert!(parse_accelerator("Shift+K").is_err());
        assert!(parse_accelerator("Ctrl+").is_err());
        assert!(parse_accelerator("Ctrl+F25").is_err());
        assert!(parse_accelerator("Ctrl+Hyper+K").is_err());
    }
}
