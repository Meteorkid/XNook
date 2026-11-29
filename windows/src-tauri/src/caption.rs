use serde::{Deserialize, Serialize};
use std::{
    io::{BufRead, BufReader, Write},
    path::PathBuf,
    process::{Child, Command, Stdio},
    sync::{Arc, Mutex},
    time::{Duration, SystemTime, UNIX_EPOCH},
};
use tauri::{AppHandle, Emitter, Manager};

const CAPTION_EVENT: &str = "caption-state";

#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaptionStatus {
    pub state: String,
    pub locale: String,
    pub message: Option<String>,
    pub last_error: Option<String>,
    pub started_at: Option<u64>,
    pub line: Option<String>,
    pub line_at: Option<u64>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaptionDevice {
    pub name: String,
    pub is_default: bool,
}

impl CaptionStatus {
    fn idle() -> Self {
        Self {
            state: "idle".into(),
            locale: "zh-CN".into(),
            ..Self::default()
        }
    }
}

#[derive(Default)]
struct Inner {
    child: Option<Child>,
    generation: u64,
    status: CaptionStatus,
    stopping: bool,
}

#[derive(Clone, Default)]
pub struct CaptionService {
    inner: Arc<Mutex<Inner>>,
}

impl CaptionService {
    pub fn new() -> Self {
        Self {
            inner: Arc::new(Mutex::new(Inner {
                status: CaptionStatus::idle(),
                ..Inner::default()
            })),
        }
    }

    pub fn status(&self) -> CaptionStatus {
        self.inner
            .lock()
            .map(|inner| inner.status.clone())
            .unwrap_or_default()
    }

    pub fn devices(&self, app: &AppHandle) -> Result<Vec<CaptionDevice>, String> {
        let path = worker_path(app)?;
        let mut command = Command::new(&path);
        command
            .arg("--devices")
            .stdin(Stdio::null())
            .stdout(Stdio::piped())
            .stderr(Stdio::null());
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x08000000);
        }
        let output = command
            .output()
            .map_err(|error| format!("无法读取音频输出设备：{error}"))?;
        if !output.status.success() {
            return Err("字幕进程无法枚举音频输出设备".into());
        }
        let text = String::from_utf8_lossy(&output.stdout);
        let devices = parse_devices(&text);
        if devices.is_empty() {
            return Err("没有可用的音频输出设备".into());
        }
        Ok(devices)
    }

    pub fn start(
        &self,
        app: &AppHandle,
        locale: &str,
        device: Option<&str>,
    ) -> Result<CaptionStatus, String> {
        let locale = validate_locale(locale)?;
        let device = validate_device(device)?;
        let path = worker_path(app)?;
        let previous = {
            let mut inner = self.inner.lock().map_err(|_| "字幕状态不可用")?;
            inner.generation = inner.generation.wrapping_add(1);
            let previous = inner.child.take();
            inner.stopping = true;
            previous
        };
        terminate(previous);

        let mut command = Command::new(&path);
        command
            .arg("--locale")
            .arg(locale)
            .stdin(Stdio::piped())
            .stdout(Stdio::piped())
            .stderr(Stdio::null());
        if let Some(device) = device {
            command.arg("--device").arg(device);
        }
        #[cfg(windows)]
        {
            use std::os::windows::process::CommandExt;
            command.creation_flags(0x08000000);
        }
        let mut child = command
            .spawn()
            .map_err(|error| format!("无法启动字幕进程：{error}"))?;
        let stdout = child.stdout.take().ok_or("字幕进程没有输出管道")?;
        let generation = {
            let mut inner = self.inner.lock().map_err(|_| "字幕状态不可用")?;
            inner.child = Some(child);
            inner.stopping = false;
            inner.status = CaptionStatus {
                state: "starting".into(),
                locale: locale.to_string(),
                message: Some("正在启动字幕…".into()),
                ..CaptionStatus::default()
            };
            inner.generation
        };
        self.emit(app);
        spawn_reader(self.clone(), app.clone(), stdout, generation);
        Ok(self.status())
    }

    pub fn stop(&self, app: Option<&AppHandle>) -> Result<CaptionStatus, String> {
        let child = {
            let mut inner = self.inner.lock().map_err(|_| "字幕状态不可用")?;
            inner.generation = inner.generation.wrapping_add(1);
            inner.stopping = true;
            let child = inner.child.take();
            inner.status = CaptionStatus {
                locale: inner.status.locale.clone(),
                ..CaptionStatus::idle()
            };
            child
        };
        terminate(child);
        if let Some(app) = app {
            self.emit(app);
        }
        Ok(self.status())
    }

    pub fn shutdown(&self) {
        let _ = self.stop(None);
    }

    fn emit(&self, app: &AppHandle) {
        let status = self.status();
        if let Err(error) = app.emit_to("main", CAPTION_EVENT, status) {
            let _ = app.emit_to("main", "native-error", format!("无法发送字幕状态：{error}"));
        }
    }
}

fn validate_locale(locale: &str) -> Result<&'static str, String> {
    match locale {
        "zh-CN" => Ok("zh-CN"),
        "en-US" => Ok("en-US"),
        _ => Err("字幕语言只支持 zh-CN 或 en-US".into()),
    }
}

fn validate_device(device: Option<&str>) -> Result<Option<&str>, String> {
    let Some(device) = device else {
        return Ok(None);
    };
    if device
        .chars()
        .any(|character| matches!(character, '\r' | '\n' | '\0'))
    {
        return Err("音频输出设备名称无效".into());
    }
    let device = device.trim();
    if device.is_empty() {
        return Ok(None);
    }
    if device.chars().count() > 200 {
        return Err("音频输出设备名称无效".into());
    }
    Ok(Some(device))
}

fn parse_devices(output: &str) -> Vec<CaptionDevice> {
    let default = output
        .lines()
        .find_map(|line| line.strip_prefix("default="))
        .map(str::trim);
    let mut devices: Vec<CaptionDevice> = Vec::new();
    for line in output.lines() {
        let Some(rest) = line.strip_prefix("device=") else {
            continue;
        };
        let name = rest
            .rsplit_once(" state=")
            .map_or(rest, |(name, _)| name)
            .trim();
        if name.is_empty() || devices.iter().any(|device| device.name == name) {
            continue;
        }
        devices.push(CaptionDevice {
            name: name.to_string(),
            is_default: default == Some(name),
        });
    }
    devices.sort_by(|left, right| {
        right
            .is_default
            .cmp(&left.is_default)
            .then_with(|| left.name.cmp(&right.name))
    });
    devices
}

fn spawn_reader(
    service: CaptionService,
    app: AppHandle,
    stdout: std::process::ChildStdout,
    generation: u64,
) {
    std::thread::spawn(move || {
        let reader = BufReader::new(stdout);
        for line in reader.lines().map_while(Result::ok) {
            let Ok(message) = serde_json::from_str::<serde_json::Value>(&line) else {
                continue;
            };
            let status = {
                let Ok(mut inner) = service.inner.lock() else {
                    return;
                };
                if inner.generation != generation {
                    return;
                }
                if !apply_message(&mut inner.status, &message) {
                    continue;
                }
                inner.status.clone()
            };
            let _ = app.emit_to("main", CAPTION_EVENT, status);
        }
        let status = {
            let Ok(mut inner) = service.inner.lock() else {
                return;
            };
            if inner.generation != generation || inner.stopping {
                return;
            }
            inner.status.state = "failed".into();
            inner.status.last_error = Some("字幕进程已退出，请重启字幕".into());
            inner.status.message = inner.status.last_error.clone();
            inner.status.clone()
        };
        let _ = app.emit_to("main", CAPTION_EVENT, status);
    });
}

fn apply_message(status: &mut CaptionStatus, message: &serde_json::Value) -> bool {
    let kind = message
        .get("type")
        .and_then(|value| value.as_str())
        .unwrap_or_default();
    match kind {
        "ready" => {
            status.state = "running".into();
            status.started_at = Some(now_ms());
            status.last_error = None;
            status.message = Some("正在监听系统声音。".into());
            if let Some(locale) = message.get("locale").and_then(|value| value.as_str()) {
                status.locale = locale.to_string();
            }
            true
        }
        "status" => {
            if status.state != "failed" {
                status.state = "running".into();
            }
            if let Some(text) = message.get("message").and_then(|value| value.as_str()) {
                status.message = Some(text.to_string());
            }
            true
        }
        "line" => {
            status.state = "running".into();
            let Some(text) = message
                .get("text")
                .and_then(|value| value.as_str())
                .map(str::trim)
                .filter(|text| !text.is_empty())
            else {
                return false;
            };
            status.line = Some(text.to_string());
            status.line_at = Some(now_ms());
            status.message = Some("正在识别系统声音。".into());
            true
        }
        "error" => {
            let text = message
                .get("message")
                .and_then(|value| value.as_str())
                .unwrap_or("字幕进程发生错误");
            status.state = "failed".into();
            status.last_error = Some(text.to_string());
            status.message = Some(text.to_string());
            true
        }
        _ => false,
    }
}

fn now_ms() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or_default()
        .as_millis() as u64
}

fn terminate(child: Option<Child>) {
    let Some(mut child) = child else {
        return;
    };
    if let Some(stdin) = child.stdin.as_mut() {
        let _ = stdin.write_all(b"stop\n");
        let _ = stdin.flush();
    }
    let started = std::time::Instant::now();
    while started.elapsed() < Duration::from_millis(1200) {
        if child.try_wait().ok().flatten().is_some() {
            return;
        }
        std::thread::sleep(Duration::from_millis(100));
    }
    let _ = child.kill();
    let _ = child.wait();
}

fn worker_path(app: &AppHandle) -> Result<PathBuf, String> {
    let triple = "x86_64-pc-windows-msvc";
    let mut candidates = Vec::new();
    if let Ok(current) = std::env::current_exe() {
        if let Some(directory) = current.parent() {
            candidates.push(directory.join("caption-worker.exe"));
            candidates.push(directory.join(format!("caption-worker-{triple}.exe")));
        }
    }
    if let Ok(resource) = app.path().resource_dir() {
        candidates.push(resource.join("caption-worker.exe"));
        candidates.push(
            resource
                .join("binaries")
                .join(format!("caption-worker-{triple}.exe")),
        );
    }
    if let Ok(current) = std::env::current_dir() {
        candidates.push(
            current
                .join("src-tauri")
                .join("binaries")
                .join(format!("caption-worker-{triple}.exe")),
        );
        candidates.push(
            current
                .join("binaries")
                .join(format!("caption-worker-{triple}.exe")),
        );
    }
    candidates
        .into_iter()
        .find(|path| path.is_file())
        .ok_or_else(|| "找不到 caption-worker.exe，请重新构建 Windows 客户端".into())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn protocol_maps_ready_line_and_error() {
        let mut status = CaptionStatus::idle();
        assert!(apply_message(
            &mut status,
            &serde_json::json!({"type":"ready","locale":"zh-CN"})
        ));
        assert_eq!(status.state, "running");
        assert!(status.started_at.is_some());
        assert!(apply_message(
            &mut status,
            &serde_json::json!({"type":"line","text":"你好"})
        ));
        assert_eq!(status.line.as_deref(), Some("你好"));
        assert!(apply_message(
            &mut status,
            &serde_json::json!({"type":"error","message":"设备不可用"})
        ));
        assert_eq!(status.state, "failed");
        assert_eq!(status.last_error.as_deref(), Some("设备不可用"));
    }

    #[test]
    fn unknown_or_empty_lines_are_ignored() {
        let mut status = CaptionStatus::idle();
        assert!(!apply_message(
            &mut status,
            &serde_json::json!({"type":"unknown"})
        ));
        assert!(!apply_message(
            &mut status,
            &serde_json::json!({"type":"line","text":"  "})
        ));
        assert!(apply_message(
            &mut status,
            &serde_json::json!({"type":"error"})
        ));
        assert_eq!(status.state, "failed");
        assert_eq!(status.last_error.as_deref(), Some("字幕进程发生错误"));
    }

    #[test]
    fn locales_are_limited_to_the_two_supported_recognizers() {
        assert_eq!(validate_locale("zh-CN").unwrap(), "zh-CN");
        assert_eq!(validate_locale("en-US").unwrap(), "en-US");
        assert!(validate_locale("ja-JP").is_err());
    }

    #[test]
    fn devices_are_parsed_and_default_is_first() {
        let devices = parse_devices(
            "default=扬声器 (Realtek(R) Audio)\ndevice=扬声器 (Steam Streaming Speakers) state=Active\ndevice=扬声器 (Realtek(R) Audio) state=Active\n",
        );
        assert_eq!(devices.len(), 2);
        assert_eq!(devices[0].name, "扬声器 (Realtek(R) Audio)");
        assert!(devices[0].is_default);
        assert_eq!(devices[1].name, "扬声器 (Steam Streaming Speakers)");
        assert!(!devices[1].is_default);
    }

    #[test]
    fn device_names_reject_control_characters_and_overlong_values() {
        assert_eq!(validate_device(None).unwrap(), None);
        assert_eq!(validate_device(Some("  ")).unwrap(), None);
        assert_eq!(validate_device(Some(" 扬声器 ")).unwrap(), Some("扬声器"));
        assert!(validate_device(Some("扬声器\n")).is_err());
        assert!(validate_device(Some(&"x".repeat(201))).is_err());
    }
}
