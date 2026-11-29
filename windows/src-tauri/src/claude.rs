use serde::{Deserialize, Serialize};
use std::{
    fs,
    io::{Read, Write},
    net::{IpAddr, TcpListener, TcpStream},
    path::{Path, PathBuf},
    sync::{
        atomic::{AtomicBool, Ordering},
        Arc, Mutex,
    },
    thread::{self, JoinHandle},
    time::Duration,
};
use tauri::Emitter;

const MAX_PAYLOAD_BYTES: usize = 64 * 1024;
const ENDPOINT_FILE: &str = "endpoint.json";
const HOOK_FILE: &str = "claude-stop-hook.ps1";
const HOOK_SCRIPT: &str = include_str!("../resources/claude-stop-hook.ps1");

#[derive(Clone, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct ClaudeStatus {
    pub state: String,
    pub last_error: Option<String>,
    pub port: Option<u16>,
    pub hook_available: bool,
    pub hook_config: Option<String>,
}

impl ClaudeStatus {
    fn disabled(data: &Path) -> Self {
        Self { state: "disabled".into(), last_error: None, port: None, hook_available: hook_path(data).is_file(), hook_config: None }
    }
}

struct Runtime {
    status: ClaudeStatus,
    stop: Option<Arc<AtomicBool>>,
    thread: Option<JoinHandle<()>>,
}

pub struct ClaudeService {
    data: PathBuf,
    app: tauri::AppHandle,
    runtime: Mutex<Runtime>,
}

#[derive(Deserialize)]
#[serde(rename_all = "camelCase")]
struct HookPayload {
    version: u8,
    source: String,
    id: String,
    title: String,
    result: String,
    #[allow(dead_code)]
    created_at: String,
    token: String,
}

fn hook_path(data: &Path) -> PathBuf { data.join("claude").join(HOOK_FILE) }
fn endpoint_path(data: &Path) -> PathBuf { data.join("claude").join(ENDPOINT_FILE) }

fn hook_config(data: &Path) -> Option<String> {
    let script = hook_path(data);
    if !script.is_file() { return None; }
    let command = format!(
        "powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -File \"{}\" -Endpoint \"{}\"",
        script.display(), endpoint_path(data).display()
    );
    let config = serde_json::json!({
        "hooks": { "Stop": [ { "hooks": [ { "type": "command", "command": command, "timeout": 3 } ] } ] }
    });
    serde_json::to_string_pretty(&config).ok()
}

impl ClaudeService {
    pub fn new(data: PathBuf, app: tauri::AppHandle) -> Self {
        Self { runtime: Mutex::new(Runtime { status: ClaudeStatus::disabled(&data), stop: None, thread: None }), data, app }
    }

    pub fn status(&self) -> ClaudeStatus {
        self.runtime.lock().map(|runtime| runtime.status.clone())
            .unwrap_or_else(|_| ClaudeStatus { state: "failed".into(), last_error: Some("Claude Code 状态不可用".into()), port: None, hook_available: false, hook_config: None })
    }

    /// 开关切换与设置保存共用；监听失败只写入状态，不阻断其他偏好生效。
    pub fn apply(&self, enabled: bool) {
        let Ok(mut runtime) = self.runtime.lock() else { return };
        if !enabled {
            stop_runtime(&mut runtime, &self.data);
            runtime.status = ClaudeStatus::disabled(&self.data);
            return;
        }
        if runtime.status.state == "listening" { return; }
        stop_runtime(&mut runtime, &self.data);
        runtime.status = ClaudeStatus { state: "starting".into(), last_error: None, port: None,
            hook_available: hook_path(&self.data).is_file(), hook_config: None };
        match self.start_listener() {
            Ok((port, stop, thread)) => {
                runtime.status = ClaudeStatus {
                    state: "listening".into(), last_error: None, port: Some(port),
                    hook_available: true, hook_config: hook_config(&self.data),
                };
                runtime.stop = Some(stop);
                runtime.thread = Some(thread);
            }
            Err(error) => {
                runtime.status = ClaudeStatus {
                    state: "failed".into(), last_error: Some(error), port: None,
                    hook_available: hook_path(&self.data).is_file(), hook_config: None,
                };
            }
        }
    }

    fn start_listener(&self) -> Result<(u16, Arc<AtomicBool>, JoinHandle<()>), String> {
        let directory = self.data.join("claude");
        fs::create_dir_all(&directory).map_err(|error| format!("无法创建 Claude 接收目录：{error}"))?;
        fs::write(hook_path(&self.data), HOOK_SCRIPT).map_err(|error| format!("无法写入 Claude hook 脚本：{error}"))?;
        let listener = TcpListener::bind((IpAddr::from([127, 0, 0, 1]), 0))
            .map_err(|error| format!("无法启动本机 Claude 接收端口：{error}"))?;
        listener.set_nonblocking(true).map_err(|error| format!("无法配置 Claude 接收端口：{error}"))?;
        let port = listener.local_addr().map_err(|error| error.to_string())?.port();
        let token = uuid::Uuid::new_v4().simple().to_string();
        let endpoint = serde_json::json!({"port": port, "token": token});
        let temporary = directory.join("endpoint.tmp");
        fs::write(&temporary, endpoint.to_string()).map_err(|error| format!("无法写入 Claude endpoint：{error}"))?;
        fs::rename(&temporary, endpoint_path(&self.data)).map_err(|error| format!("无法启用 Claude endpoint：{error}"))?;

        let stop = Arc::new(AtomicBool::new(false));
        let thread_stop = stop.clone();
        let app = self.app.clone();
        let data = self.data.clone();
        let thread = thread::Builder::new().name("xnook-claude-receiver".into()).spawn(move || {
            while !thread_stop.load(Ordering::Relaxed) {
                match listener.accept() {
                    Ok((stream, address)) => {
                        if address.ip().is_loopback() {
                            if let Err(error) = handle_client(stream, &token, &app, &data) {
                                let _ = app.emit_to("main", "claude-receiver-error", error);
                            }
                        }
                    }
                    Err(error) if error.kind() == std::io::ErrorKind::WouldBlock => {
                        thread::sleep(Duration::from_millis(40));
                    }
                    Err(_) => break,
                }
            }
        }).map_err(|error| format!("无法启动 Claude 接收线程：{error}"))?;
        Ok((port, stop, thread))
    }

    pub fn shutdown(&self) {
        if let Ok(mut runtime) = self.runtime.lock() { stop_runtime(&mut runtime, &self.data); }
    }
}

fn stop_runtime(runtime: &mut Runtime, data: &Path) {
    if let Some(stop) = runtime.stop.take() { stop.store(true, Ordering::Relaxed); }
    if let Some(thread) = runtime.thread.take() { let _ = thread.join(); }
    let _ = fs::remove_file(endpoint_path(data));
}

fn handle_client(mut stream: TcpStream, token: &str, app: &tauri::AppHandle, data: &Path) -> Result<(), String> {
    let _ = stream.set_read_timeout(Some(Duration::from_secs(1)));
    let _ = stream.set_write_timeout(Some(Duration::from_secs(1)));
    let mut bytes = Vec::with_capacity(1024);
    Read::by_ref(&mut stream).take((MAX_PAYLOAD_BYTES + 1) as u64).read_to_end(&mut bytes)
        .map_err(|error| format!("读取 Claude 事件失败：{error}"))?;
    if bytes.len() > MAX_PAYLOAD_BYTES { return Err("Claude 事件超过 64 KiB 上限".into()); }
    let mut payload: HookPayload = serde_json::from_slice(&bytes).map_err(|_| "Claude 事件格式无效".to_string())?;
    if payload.version != 1 || payload.source != "claude-code" || !constant_time_eq(payload.token.as_bytes(), token.as_bytes()) {
        return Err("Claude 事件来源或令牌无效".into());
    }
    payload.id = payload.id.trim().to_string();
    payload.title = payload.title.trim().to_string();
    if payload.id.is_empty() || payload.id.chars().count() > 128 || payload.title.is_empty() || payload.title.chars().count() > 160 {
        return Err("Claude 事件标识无效".into());
    }
    let kind = match payload.result.as_str() { "success" => "completion", "failure" => "failure", _ => return Err("Claude 事件结果无效".into()) };
    let now = time::OffsetDateTime::now_utc();
    let expires = now + time::Duration::seconds(60);
    let event = serde_json::json!({
        "source": "claude-code",
        "id": payload.id,
        "title": payload.title,
        "kind": kind,
        "createdAt": now.format(&time::format_description::well_known::Rfc3339).unwrap_or_default(),
        "expiresAt": expires.format(&time::format_description::well_known::Rfc3339).unwrap_or_default(),
        "hookPath": hook_path(data).display().to_string(),
    });
    app.emit_to("main", "claude-activity", event).map_err(|error| format!("无法发送 Claude 事件：{error}"))?;
    let _ = stream.write_all(b"ok");
    Ok(())
}

fn constant_time_eq(left: &[u8], right: &[u8]) -> bool {
    if left.len() != right.len() { return false; }
    left.iter().zip(right).fold(0u8, |accumulator, (a, b)| accumulator | (a ^ b)) == 0
}

#[cfg(test)]
mod tests {
    use super::*;
    #[test]
    fn token_comparison_is_exact() {
        assert!(constant_time_eq(b"abc", b"abc"));
        assert!(!constant_time_eq(b"abc", b"abd"));
        assert!(!constant_time_eq(b"abc", b"ab"));
    }
    #[test]
    fn hook_config_uses_loopback_script_and_three_second_timeout() {
        let temp = std::env::temp_dir().join(format!("xnook-claude-test-{}", uuid::Uuid::new_v4()));
        fs::create_dir_all(temp.join("claude")).unwrap();
        fs::write(hook_path(&temp), HOOK_SCRIPT).unwrap();
        let config = hook_config(&temp).unwrap();
        assert!(config.contains("powershell.exe"));
        assert!(config.contains("claude-stop-hook.ps1"));
        assert!(config.contains("\"timeout\": 3"));
        assert!(!config.contains("transcript"));
        fs::remove_dir_all(temp).unwrap();
    }
}
