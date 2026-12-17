//! Windows 授权：对齐 macOS `MeteorLicenseCore` 的服务端租约协议。
//!
//! 放行判断在本机完成：内置 Ed25519 公钥验签，租约最长 7 天，试用/月/年
//! 使用权有独立期限。服务器负责原子分配设备名额；客户端不自行放宽。
//! 旧 `XNK1` 邀请码不再放行，只提示联系管理员迁移。

use base64::{engine::general_purpose::STANDARD, Engine};
use ed25519_dalek::{Signature, Verifier, VerifyingKey};
use reqwest::Url;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::{
    path::{Path, PathBuf},
    time::{Duration, Instant, SystemTime, UNIX_EPOCH},
};
use time::{format_description::well_known::Rfc3339, OffsetDateTime};

const PRODUCT_ID: &str = "xnook";
const MAX_LEASE_BYTES: usize = 16 * 1024;
const MAX_RESPONSE_BYTES: usize = 64 * 1024;
const MAX_OFFLINE_SECONDS: f64 = 7.0 * 86_400.0;
const TRIAL_SECONDS: f64 = 7.0 * 86_400.0;
const CLOCK_TOLERANCE_SECONDS: f64 = 300.0;

#[derive(Clone, Debug, Serialize, Deserialize, PartialEq)]
#[serde(rename_all = "camelCase")]
struct LicensePayload {
    version: u8,
    product_id: String,
    device_id: String,
    license_id: String,
    kind: String,
    issued_at: f64,
    expires_at: f64,
    entitlement_expires_at: Option<f64>,
}

impl LicensePayload {
    fn deadline(&self) -> f64 { self.expires_at.min(self.entitlement_expires_at.unwrap_or(self.expires_at)) }
    fn is_trial(&self) -> bool { self.kind == "trial" }
}

#[derive(Clone, Debug, PartialEq)]
enum State {
    Unconfigured,
    NeedsConnection,
    Active(LicensePayload),
    Expired,
    Blocked(String),
}

#[cfg(test)]
impl State {
    fn allows_access(&self) -> bool { matches!(self, Self::Active(_)) }
}

#[derive(Clone, Debug, Serialize, Deserialize, Default)]
#[serde(rename_all = "camelCase")]
struct Record {
    lease: Option<String>,
    device_token: Option<String>,
    last_seen: f64,
    server_blocked: bool,
    #[serde(default)]
    server_blocked_reason: Option<String>,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct LeaseResponse { lease: String, device_token: String }

#[derive(Clone, Debug, Serialize)]
#[serde(rename_all = "camelCase")]
pub struct LicenseStatus {
    pub state: String,
    pub kind: String,
    pub serial: Option<u32>,
    pub flags: u8,
    pub days_left: i64,
    pub trial_ends_at: String,
    pub activated_at: Option<String>,
    pub device_id: String,
    pub enforcement: bool,
    pub message: String,
    pub deadline: Option<String>,
    pub entitlement_ends_at: Option<String>,
    pub can_deactivate: bool,
}

struct Store { directory: PathBuf }

impl Store {
    fn new(directory: PathBuf) -> Self { Self { directory: directory.join("License") } }
    fn session(&self) -> PathBuf { self.directory.join("session.json") }
    fn device(&self) -> PathBuf { self.directory.join("device.json") }

    fn load(&self) -> Result<Option<Record>, String> {
        let path = self.session();
        if !path.exists() { return Ok(None); }
        let bytes = std::fs::read(&path).map_err(|error| format!("授权状态读取失败：{error}"))?;
        if bytes.len() > MAX_RESPONSE_BYTES { return Err("授权状态文件过大".into()); }
        let record = serde_json::from_slice(&bytes).map_err(|error| format!("授权状态格式无效：{error}"))?;
        Ok(Some(record))
    }

    fn save(&self, record: &Record) -> Result<(), String> {
        std::fs::create_dir_all(&self.directory).map_err(|error| format!("授权目录创建失败：{error}"))?;
        let bytes = serde_json::to_vec(record).map_err(|error| error.to_string())?;
        crate::storage::atomic_write(&self.session(), &bytes).map_err(|error| format!("授权状态保存失败：{error}"))
    }

    fn device_id(&self) -> Result<String, String> {
        if let Some(value) = machine_guid().filter(|value| !value.trim().is_empty()) {
            return Ok(hash_device(value.to_lowercase().as_bytes()));
        }
        if let Ok(bytes) = std::fs::read(self.device()) {
            if let Ok(text) = String::from_utf8(bytes) {
                if !text.trim().is_empty() { return Ok(hash_device(text.as_bytes())); }
            }
        }
        std::fs::create_dir_all(&self.directory).map_err(|error| format!("授权目录创建失败：{error}"))?;
        let random = uuid::Uuid::new_v4().to_string();
        crate::storage::atomic_write(&self.device(), random.as_bytes()).map_err(|error| format!("设备标识保存失败：{error}"))?;
        Ok(hash_device(random.as_bytes()))
    }
}

fn hash_device(raw: &[u8]) -> String {
    let mut hasher = Sha256::new(); hasher.update(raw);
    hasher.finalize().iter().map(|byte| format!("{byte:02x}")).collect()
}

#[cfg(windows)]
fn machine_guid() -> Option<String> {
    use winreg::{enums::HKEY_LOCAL_MACHINE, RegKey};
    RegKey::predef(HKEY_LOCAL_MACHINE).open_subkey("SOFTWARE\\Microsoft\\Cryptography").ok()?
        .get_value::<String, _>("MachineGuid").ok()
}
#[cfg(not(windows))]
fn machine_guid() -> Option<String> { None }

struct Api { base: Url, client: reqwest::Client }

#[derive(Debug)]
enum ApiError { Status(u16, String), Network(String), Invalid(String) }

impl Api {
    fn new() -> Self {
        let base = std::env::var("SOFTWARE_LICENSE_API_BASE_URL").ok()
            .or_else(|| std::env::var("XNOOK_LICENSE_API_BASE_URL").ok())
            .unwrap_or_else(|| "https://www.imagentx.top".into());
        let base = Url::parse(&base).unwrap_or_else(|_| Url::parse("https://www.imagentx.top").expect("fixed URL"));
        let client = reqwest::Client::builder()
            .timeout(Duration::from_secs(15))
            .redirect(reqwest::redirect::Policy::none())
            .build().expect("HTTP client");
        Self { base, client }
    }

    async fn common(&self, action: &str, body: serde_json::Value) -> Result<(u16, Vec<u8>), ApiError> {
        if self.base.scheme() != "https" || !self.base.username().is_empty() || self.base.password().is_some() {
            return Err(ApiError::Invalid("授权服务必须使用无凭据的 HTTPS 地址".into()));
        }
        let url = self.base.join(&format!("api/software-licenses/{action}"))
            .map_err(|error| ApiError::Invalid(format!("授权服务地址无效：{error}")))?;
        let response = self.client.post(url)
            .header(reqwest::header::ACCEPT, "application/json")
            .json(&body).send().await
            .map_err(|error| ApiError::Network(error.to_string()))?;
        let status = response.status().as_u16();
        if response.content_length().is_some_and(|length| length as usize > MAX_RESPONSE_BYTES) {
            return Err(ApiError::Invalid("授权服务响应过大".into()));
        }
        let bytes = response.bytes().await.map_err(|error| ApiError::Network(error.to_string()))?;
        if bytes.len() > MAX_RESPONSE_BYTES { return Err(ApiError::Invalid("授权服务响应过大".into())); }
        if (300..400).contains(&status) { return Err(ApiError::Invalid("授权服务返回重定向，已拒绝".into())); }
        if !(200..300).contains(&status) {
            let value: serde_json::Value = serde_json::from_slice(&bytes).unwrap_or_default();
            let code = value.get("code").and_then(|value| value.as_str()).unwrap_or("request_failed");
            let server_message = value.get("message").or_else(|| value.get("error")).and_then(|value| value.as_str());
            return Err(ApiError::Status(status, chinese_message(code, server_message)));
        }
        Ok((status, bytes.to_vec()))
    }

    async fn post(&self, action: &str, body: serde_json::Value) -> Result<LeaseResponse, ApiError> {
        let (_, bytes) = self.common(action, body).await?;
        let response: LeaseResponse = serde_json::from_slice(&bytes).map_err(|_| ApiError::Invalid("授权凭证格式无效".into()))?;
        if response.lease.len() > MAX_LEASE_BYTES || response.device_token.is_empty() || response.device_token.len() > 4096 {
            return Err(ApiError::Invalid("授权凭证格式无效".into()));
        }
        Ok(response)
    }

    async fn deactivate(&self, body: serde_json::Value) -> Result<(), ApiError> {
        let _ = self.common("deactivate", body).await?;
        Ok(())
    }
}

struct Session {
    store: Store,
    api: Api,
    device_id: String,
    device_name: String,
    key: Option<VerifyingKey>,
    record: Record,
    anchor_time: f64,
    anchor_instant: Instant,
    state: State,
    last_error: Option<String>,
    storage_failed: bool,
    needs_reload: bool,
}

impl Session {
    fn new(directory: PathBuf) -> Self {
        let store = Store::new(directory);
        let now = now_seconds();
        let (device_id, initial_error) = match store.device_id() {
            Ok(device_id) => (device_id, None),
            Err(error) => (String::new(), Some(error)),
        };
        let device_name = std::env::var("COMPUTERNAME").unwrap_or_else(|_| "Windows".into());
        let key = embedded_key();
        let (record, storage_failed, needs_reload, load_error) = match store.load() {
            Ok(Some(record)) => (record, false, false, None),
            Ok(None) => (Record { last_seen: now, ..Default::default() }, false, false, None),
            Err(error) => (Record { last_seen: now, ..Default::default() }, true, true, Some(error)),
        };
        let initial_error = initial_error.or(load_error);
        let anchor_time = now.max(record.last_seen);
        let mut session = Self {
            store, api: Api::new(), device_id, device_name: device_name.chars().take(100).collect(), key,
            record, anchor_time, anchor_instant: Instant::now(), state: State::Unconfigured,
            last_error: initial_error, storage_failed, needs_reload,
        };
        session.check_access();
        session
    }

    /// 初次读取失败时重新读盘；写入失败时只重试保存内存中的记录，
    /// 绝不能读取旧租约把已撤销/已解绑的状态覆盖回可用。
    fn recover_storage(&mut self) {
        if !self.storage_failed { return; }
        if self.needs_reload {
            match self.store.load() {
                Ok(Some(record)) => {
                    self.record = record;
                    self.storage_failed = false;
                    self.needs_reload = false;
                    self.last_error = None;
                    self.anchor_time = now_seconds().max(self.record.last_seen);
                    self.anchor_instant = Instant::now();
                }
                Ok(None) => {
                    self.record = Record { last_seen: now_seconds(), ..Default::default() };
                    self.storage_failed = false;
                    self.needs_reload = false;
                    self.last_error = None;
                }
                Err(error) => { self.last_error = Some(error); }
            }
            return;
        }
        match self.store.save(&self.record) {
            Ok(()) => { self.storage_failed = false; self.last_error = None; }
            Err(error) => { self.last_error = Some(error); }
        }
    }

    fn effective_now(&self) -> f64 {
        let elapsed = self.anchor_instant.elapsed().as_secs_f64().max(0.0);
        now_seconds().max(self.record.last_seen).max(self.anchor_time + elapsed)
    }

    fn check_access(&mut self) {
        if self.key.is_none() { self.state = State::Unconfigured; return; }
        if self.device_id.is_empty() {
            self.state = State::Blocked(self.last_error.clone().unwrap_or_else(|| "无法建立本机设备标识".into()));
            return;
        }
        if self.storage_failed { self.state = State::Blocked(self.last_error.clone().unwrap_or_else(|| "无法读取授权状态".into())); return; }
        if self.record.server_blocked {
            self.state = State::Blocked(self.last_error.clone().or_else(|| self.record.server_blocked_reason.clone())
                .unwrap_or_else(|| "授权已失效，请重新激活或联系管理员。".into()));
            return;
        }
        let effective = self.effective_now();
        self.record.last_seen = self.record.last_seen.max(effective);
        if let Err(error) = self.store.save(&self.record) {
            self.storage_failed = true; self.last_error = Some(error.clone()); self.state = State::Blocked(error); return;
        }
        let Some(lease) = self.record.lease.as_deref() else { self.state = State::NeedsConnection; return; };
        let Some(key) = self.key.as_ref() else { self.state = State::Unconfigured; return; };
        match verify_lease(lease, key, &self.device_id) {
            Ok(payload) if effective < payload.deadline() => self.state = State::Active(payload),
            Ok(_) => self.state = State::Expired,
            Err(error) => { self.last_error = Some(error.clone()); self.state = State::Blocked(error); }
        }
    }

    async fn start(&mut self) -> Result<(), String> {
        self.recover_storage();
        self.check_access();
        if self.key.is_none() || self.device_id.is_empty() || self.storage_failed || self.record.server_blocked { return Ok(()); }
        let result = if self.record.device_token.is_some() { self.refresh_inner().await } else { self.trial_inner().await };
        if let Err(error) = result { self.last_error = Some(error); self.check_access(); }
        Ok(())
    }

    async fn trial_inner(&mut self) -> Result<(), String> {
        let response = self.api.post("trial", serde_json::json!({
            "productId": PRODUCT_ID, "deviceId": self.device_id, "deviceName": self.device_name
        })).await.map_err(api_error)?;
        self.accept(response)
    }

    async fn refresh_inner(&mut self) -> Result<(), String> {
        self.recover_storage();
        if self.key.is_none() { return Err("此版本尚未配置授权公钥，请联系开发者获取正式版本。".into()); }
        if self.storage_failed { return Err(self.last_error.clone().unwrap_or_else(|| "授权状态不可读，已阻止覆盖".into())); }
        if self.record.server_blocked { self.check_access(); return Err(self.last_error.clone().unwrap_or_else(|| "授权已失效，请重新激活或联系管理员。".into())); }
        let token = self.record.device_token.clone().ok_or("没有可刷新的设备令牌")?;
        match self.api.post("refresh", serde_json::json!({
            "productId": PRODUCT_ID, "deviceId": self.device_id, "deviceName": self.device_name, "deviceToken": token
        })).await {
            Ok(response) => self.accept(response),
            Err(ApiError::Status(status, message)) => {
                self.last_error = Some(message.clone());
                if [401, 403, 404, 410].contains(&status) {
                    self.record.server_blocked = true;
                    self.record.server_blocked_reason = Some(message.clone());
                    if let Err(error) = self.store.save(&self.record) { self.storage_failed = true; self.last_error = Some(error); }
                }
                self.check_access();
                Err(message)
            }
            Err(ApiError::Network(message)) => { self.check_access(); Err(format!("暂时无法连接授权服务；已有授权可在离线期限内继续使用。{message}")) }
            Err(ApiError::Invalid(message)) => { self.check_access(); Err(message) }
        }
    }

    fn accept(&mut self, response: LeaseResponse) -> Result<(), String> {
        let key = self.key.as_ref().ok_or("当前构建未配置授权公钥")?;
        let payload = verify_lease(&response.lease, key, &self.device_id)?;
        let local_now = now_seconds();
        if (local_now - payload.issued_at).abs() > CLOCK_TOLERANCE_SECONDS {
            return Err("本机时间与授权服务器不一致，请校准系统时间后重试。".into());
        }
        let now = local_now.max(payload.issued_at);
        if now >= payload.deadline() { return Err("授权或离线使用期限已到，请联网验证或续费。".into()); }
        let record = Record {
            lease: Some(response.lease), device_token: Some(response.device_token),
            last_seen: now, server_blocked: false, server_blocked_reason: None,
        };
        if let Err(error) = self.store.save(&record) {
            self.storage_failed = true;
            self.last_error = Some(error.clone());
            self.state = State::Blocked(error.clone());
            return Err(error);
        }
        self.record = record;
        self.anchor_time = now; self.anchor_instant = Instant::now();
        self.last_error = None; self.state = State::Active(payload);
        Ok(())
    }

    fn status(&mut self) -> LicenseStatus {
        self.recover_storage();
        self.check_access();
        let enforcement = self.key.is_some();
        let (state, kind, days_left, trial_ends_at, activated_at, deadline, entitlement, can_deactivate, message) = match &self.state {
            State::Unconfigured => ("unconfigured".into(), "trial".into(), 0, String::new(), None, None, None, false,
                "此版本尚未配置授权公钥，请联系开发者获取正式版本。".into()),
            State::NeedsConnection => ("needsConnection".into(), "trial".into(), 0, String::new(), None, None, None, false,
                self.last_error.clone().unwrap_or_else(|| "请联网开始 7 天试用，或输入激活码。".into())),
            State::Expired => ("expired".into(), "trial".into(), 0, String::new(), None, None, None, false,
                "授权或离线使用期限已到，请联网验证或续费。".into()),
            State::Blocked(reason) => ("invalid".into(), "trial".into(), 0, String::new(), None, None, None, false, reason.clone()),
            State::Active(payload) => {
                let kind = payload.kind.clone();
                let remaining = (payload.deadline() - self.effective_now()).max(0.0);
                let trial_remaining = payload.entitlement_expires_at
                    .map(|end| (end - self.effective_now()).max(0.0)).unwrap_or(remaining);
                let days = if payload.is_trial() { (trial_remaining / 86_400.0).ceil() as i64 } else { 0 };
                let trial_end = if payload.is_trial() { payload.entitlement_expires_at.map(iso).unwrap_or_default() } else { String::new() };
                let activated = if payload.is_trial() { None } else { Some(iso(payload.issued_at)) };
                let entitlement = payload.entitlement_expires_at.map(iso);
                let message = if payload.is_trial() {
                    format!("试用中 · 剩余 {days} 天")
                } else {
                    match kind.as_str() {
                        "lifetime" => "已激活 · 永久".into(),
                        "annual" => "已激活 · 一年".into(),
                        "monthly" => "已激活 · 一个月".into(),
                        _ => "已激活".into(),
                    }
                };
                let state = if payload.is_trial() { "trial" } else { "licensed" };
                (state.into(), kind, days, trial_end, activated, Some(iso(payload.deadline())), entitlement, self.record.device_token.is_some(), message)
            }
        };
        LicenseStatus {
            state, kind, serial: None, flags: 0, days_left, trial_ends_at, activated_at,
            device_id: self.device_id.chars().take(12).collect(), enforcement, message, deadline,
            entitlement_ends_at: entitlement, can_deactivate,
        }
    }

    async fn activate(&mut self, raw: &str) -> Result<(), String> {
        self.recover_storage();
        if self.storage_failed { return Err(self.last_error.clone().unwrap_or_else(|| "授权状态不可读，已阻止覆盖".into())); }
        let code = raw.trim();
        if code.to_ascii_uppercase().starts_with("XNK1") {
            return Err("这是旧版离线激活码，请联系管理员迁移为新版激活码。".into());
        }
        if code.is_empty() || code.len() > 512 { return Err("激活码长度无效".into()); }
        if self.key.is_none() { return Err("此版本尚未配置授权公钥，请联系开发者获取正式版本。".into()); }
        let response = self.api.post("activate", serde_json::json!({
            "productId": PRODUCT_ID, "deviceId": self.device_id, "deviceName": self.device_name, "code": code
        })).await.map_err(api_error)?;
        self.accept(response)
    }

    async fn deactivate(&mut self) -> Result<(), String> {
        self.recover_storage();
        if self.storage_failed { return Err(self.last_error.clone().unwrap_or_else(|| "授权状态不可读，已阻止覆盖".into())); }
        let token = self.record.device_token.clone().ok_or("当前设备没有可解绑的授权")?;
        match self.api.deactivate(serde_json::json!({
            "productId": PRODUCT_ID, "deviceId": self.device_id, "deviceName": self.device_name, "deviceToken": token
        })).await {
            Ok(_) => {
                self.record.lease = None; self.record.device_token = None; self.record.server_blocked = true;
                self.record.server_blocked_reason = Some("本机授权已解绑，输入激活码重新绑定。".into());
                self.state = State::NeedsConnection;
                if let Err(error) = self.store.save(&self.record) { self.storage_failed = true; self.last_error = Some(error.clone()); self.state = State::Blocked(error); return Err(self.last_error.clone().unwrap_or_default()); }
                self.last_error = Some("本机授权已解绑，输入激活码重新绑定。".into()); Ok(())
            }
            Err(ApiError::Status(status, message)) => {
                self.last_error = Some(message.clone());
                if [401, 403, 404, 410].contains(&status) {
                    self.record.server_blocked = true;
                    self.record.server_blocked_reason = Some(message.clone());
                    if let Err(error) = self.store.save(&self.record) { self.storage_failed = true; self.last_error = Some(error); }
                }
                self.check_access(); Err(message)
            }
            Err(ApiError::Network(message)) => { self.check_access(); Err(format!("解绑需要联网确认，当前无法连接授权服务。{message}")) }
            Err(ApiError::Invalid(message)) => { self.check_access(); Err(message) }
        }
    }
}

pub struct LicenseManager { session: tokio::sync::Mutex<Session> }

impl LicenseManager {
    pub fn new(directory: PathBuf) -> Self { Self { session: tokio::sync::Mutex::new(Session::new(directory)) } }
    pub async fn status(&self) -> Result<LicenseStatus, String> {
        let mut session = self.session.lock().await;
        Ok(session.status())
    }
    pub async fn start(&self) -> Result<LicenseStatus, String> {
        let mut session = self.session.lock().await;
        session.start().await?;
        Ok(session.status())
    }
    pub async fn activate(&self, code: String) -> Result<LicenseStatus, String> {
        let mut session = self.session.lock().await;
        session.activate(&code).await?;
        Ok(session.status())
    }
    pub async fn refresh(&self) -> Result<LicenseStatus, String> {
        let mut session = self.session.lock().await;
        session.refresh_inner().await?;
        Ok(session.status())
    }
    pub async fn deactivate(&self) -> Result<LicenseStatus, String> {
        let mut session = self.session.lock().await;
        session.deactivate().await?;
        Ok(session.status())
    }
}

/// 服务端 message 可能是英文；已知业务码统一映射为中文提示，
/// 服务端已给出中文时保留原文，未知英文不直接抛给用户。
fn chinese_message(code: &str, server_message: Option<&str>) -> String {
    match code {
        "invalid_code" | "code_not_found" | "license_not_found" => "激活码无效，请核对后重试。".into(),
        "device_limit_exceeded" | "too_many_devices" | "device_limit" => {
            "该激活码已绑定 3 台设备，请先在其他设备解绑后再试。".into()
        }
        "trial_used" | "invalid_trial" | "trial_expired" => {
            "本机试用已结束，请输入激活码继续使用。".into()
        }
        "expired" | "license_expired" => "授权已到期，请输入新的激活码或续费。".into(),
        "device_revoked" | "revoked" | "license_revoked" => {
            "授权已撤销，请重新激活或联系管理员。".into()
        }
        "product_mismatch" => "该激活码不适用于 XNook，请核对产品后重试。".into(),
        _ => match server_message {
            Some(message) if message.chars().any(|c| ('\u{4e00}'..='\u{9fff}').contains(&c)) => {
                message.chars().take(300).collect()
            }
            _ => "授权服务暂时不可用，请稍后重试。".into(),
        },
    }
}

fn api_error(error: ApiError) -> String {
    match error {
        ApiError::Status(_, message) => message,
        ApiError::Network(message) => format!("暂时无法连接授权服务；已有授权可在离线期限内继续使用。{message}"),
        ApiError::Invalid(message) => message,
    }
}

fn embedded_key() -> Option<VerifyingKey> {
    let value = if cfg!(debug_assertions) {
        std::env::var("SOFTWARE_LICENSE_PUBLIC_KEY").ok()
            .or_else(|| std::env::var("XNOOK_LICENSE_PUBLIC_KEY").ok())
            .or_else(|| option_env!("XNOOK_LICENSE_PUBLIC_KEY_EMBEDDED").filter(|value| !value.trim().is_empty()).map(str::to_string))
    } else {
        option_env!("XNOOK_LICENSE_PUBLIC_KEY_EMBEDDED").filter(|value| !value.trim().is_empty()).map(str::to_string)
    }?;
    let bytes = STANDARD.decode(value.trim()).ok()?;
    let bytes: [u8; 32] = bytes.as_slice().try_into().ok()?;
    if bytes.iter().all(|byte| *byte == 0) { return None; }
    VerifyingKey::from_bytes(&bytes).ok()
}

fn verify_lease(lease: &str, key: &VerifyingKey, device_id: &str) -> Result<LicensePayload, String> {
    if lease.len() > MAX_LEASE_BYTES { return Err("授权凭证过长".into()); }
    let mut parts = lease.split('.');
    if parts.next() != Some("MSL1") { return Err("授权凭证版本无效".into()); }
    let segment = parts.next().ok_or("授权凭证缺少载荷")?;
    let signature_text = parts.next().ok_or("授权凭证缺少签名")?;
    if parts.next().is_some() { return Err("授权凭证格式无效".into()); }
    let body = decode_url_base64(segment).ok_or("授权凭证载荷编码无效")?;
    let signature = decode_url_base64(signature_text).ok_or("授权凭证签名编码无效")?;
    let signature = Signature::from_slice(&signature).map_err(|_| "授权凭证签名格式无效")?;
    let message = format!("MSL1.{segment}");
    key.verify(message.as_bytes(), &signature).map_err(|_| "授权凭证签名校验失败".to_string())?;
    let payload: LicensePayload = serde_json::from_slice(&body).map_err(|_| "授权凭证载荷格式无效".to_string())?;
    if payload.version != 1 || payload.product_id != PRODUCT_ID || payload.device_id != device_id
        || payload.license_id.is_empty() || payload.license_id.len() > 200
        || !payload.issued_at.is_finite() || !payload.expires_at.is_finite()
        || payload.issued_at <= 0.0 || payload.expires_at <= payload.issued_at
        || payload.expires_at - payload.issued_at > MAX_OFFLINE_SECONDS {
        return Err("授权凭证字段无效".into());
    }
    if payload.kind == "lifetime" {
        if payload.entitlement_expires_at.is_some() { return Err("永久授权不应有使用权截止时间".into()); }
    } else {
        let end = payload.entitlement_expires_at.filter(|value| value.is_finite() && *value > payload.issued_at)
            .ok_or("授权凭证缺少使用权截止时间")?;
        if payload.expires_at > end { return Err("授权凭证超过使用权期限".into()); }
        if payload.kind == "trial" && end - payload.issued_at > TRIAL_SECONDS { return Err("试用凭证超过 7 天".into()); }
        if !["trial", "monthly", "annual"].contains(&payload.kind.as_str()) { return Err("授权类型无效".into()); }
    }
    Ok(payload)
}

fn decode_url_base64(value: &str) -> Option<Vec<u8>> {
    if value.is_empty() || !value.bytes().all(|byte| byte.is_ascii_alphanumeric() || byte == b'-' || byte == b'_') { return None; }
    let standard = value.replace('-', "+").replace('_', "/");
    let padded = format!("{standard}{}", "=".repeat((4 - standard.len() % 4) % 4));
    STANDARD.decode(padded).ok()
}

fn now_seconds() -> f64 {
    SystemTime::now().duration_since(UNIX_EPOCH).map(|duration| duration.as_secs_f64()).unwrap_or(0.0)
}

fn iso(seconds: f64) -> String {
    if !seconds.is_finite() { return String::new(); }
    OffsetDateTime::from_unix_timestamp(seconds as i64).ok()
        .and_then(|time| time.format(&Rfc3339).ok()).unwrap_or_default()
}

#[allow(dead_code)]
pub(crate) fn store_path(root: &Path) -> PathBuf { root.join("License").join("session.json") }

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};
    use serde_json::json;

    fn keypair() -> (SigningKey, VerifyingKey) {
        let signing = SigningKey::from_bytes(&[7u8; 32]);
        let key = signing.verifying_key();
        (signing, key)
    }
    fn encode(data: &[u8]) -> String { STANDARD.encode(data).replace('+', "-").replace('/', "_").trim_end_matches('=').to_string() }
    fn lease(signing: &SigningKey, product: &str, device: &str, kind: &str, issued: f64, expires: f64, entitlement: Option<f64>) -> String {
        let payload = json!({"version":1,"productId":product,"deviceId":device,"licenseId":"test-license","kind":kind,
            "issuedAt":issued,"expiresAt":expires,"entitlementExpiresAt":entitlement});
        let segment = encode(serde_json::to_vec(&payload).unwrap().as_slice());
        let signature = signing.sign(format!("MSL1.{segment}").as_bytes());
        format!("MSL1.{segment}.{}", encode(&signature.to_bytes()))
    }

    #[test]
    fn accepts_valid_lease_and_rejects_binding_mismatch() {
        let (signing, key) = keypair();
        let device = "a".repeat(64);
        let now = now_seconds();
        let token = lease(&signing, "xnook", &device, "lifetime", now, now + 86_400.0, None);
        assert_eq!(verify_lease(&token, &key, &device).unwrap().kind, "lifetime");
        assert!(verify_lease(&token, &key, &"b".repeat(64)).is_err());
        assert!(verify_lease(&lease(&signing, "xisland", &device, "lifetime", now, now + 86_400.0, None), &key, &device).is_err());
    }

    #[test]
    fn rejects_tampered_or_wrong_key_lease() {
        let (signing, key) = keypair();
        let device = "a".repeat(64);
        let now = now_seconds();
        let token = lease(&signing, "xnook", &device, "lifetime", now, now + 100.0, None);
        let mut parts = token.split('.').map(str::to_string).collect::<Vec<_>>();
        parts[1] = encode(b"{}");
        assert!(verify_lease(&parts.join("."), &key, &device).is_err());
        let other = SigningKey::from_bytes(&[9u8; 32]);
        assert!(verify_lease(&token, &other.verifying_key(), &device).is_err());
    }

    #[test]
    fn enforces_offline_and_entitlement_limits() {
        let (signing, key) = keypair();
        let device = "a".repeat(64);
        let now = now_seconds();
        assert!(verify_lease(&lease(&signing, "xnook", &device, "lifetime", now, now + MAX_OFFLINE_SECONDS + 1.0, None), &key, &device).is_err());
        assert!(verify_lease(&lease(&signing, "xnook", &device, "monthly", now, now + 10.0, Some(now + 9.0)), &key, &device).is_err());
        assert!(verify_lease(&lease(&signing, "xnook", &device, "trial", now, now + 10.0, Some(now + TRIAL_SECONDS + 1.0)), &key, &device).is_err());
    }

    #[test]
    fn legacy_invite_codes_are_not_server_leases() {
        assert!(verify_lease("XNK1-old", &keypair().1, &"a".repeat(64)).is_err());
    }

    #[test]
    fn session_state_distinguishes_active_expired_and_revoked() {
        let (signing, key) = keypair();
        let root = std::env::temp_dir().join(format!("xnook-license-state-{}", uuid::Uuid::new_v4()));
        let device = "a".repeat(64);
        let now = now_seconds();
        let store = Store::new(root.clone());
        let record = Record { lease: Some(lease(&signing, "xnook", &device, "lifetime", now, now + 100.0, None)), device_token: Some("token".into()), last_seen: now, server_blocked: false, server_blocked_reason: None };
        let mut session = Session { store, api: Api::new(), device_id: device.clone(), device_name: "test".into(), key: Some(key),
            record: record.clone(), anchor_time: now, anchor_instant: Instant::now(), state: State::Unconfigured, last_error: None, storage_failed: false, needs_reload: false };
        session.check_access();
        assert!(session.state.allows_access());
        let status = session.status();
        assert_eq!(status.state, "licensed");
        assert_eq!(status.kind, "lifetime");
        let mut expired = session.record.clone();
        expired.lease = Some(lease(&signing, "xnook", &device, "lifetime", now - 100.0, now - 1.0, None));
        expired.last_seen = now;
        let store = Store::new(root.clone());
        let mut session = Session { store, api: Api::new(), device_id: device.clone(), device_name: "test".into(), key: Some(key),
            record: expired, anchor_time: now, anchor_instant: Instant::now(), state: State::Unconfigured, last_error: None, storage_failed: false, needs_reload: false };
        session.check_access();
        assert!(matches!(session.state, State::Expired));
        session.record.server_blocked = true;
        session.last_error = Some("授权已撤销".into());
        session.check_access();
        assert!(matches!(session.state, State::Blocked(_)));
        let _ = std::fs::remove_dir_all(root);
    }

    #[test]
    fn status_maps_unconfigured_without_public_key() {
        let root = std::env::temp_dir().join(format!("xnook-license-test-{}", uuid::Uuid::new_v4()));
        let _ = std::fs::remove_dir_all(&root);
        let now = now_seconds();
        let store = Store::new(root.clone());
        let mut session = Session { store, api: Api::new(), device_id: "a".repeat(64), device_name: "test".into(), key: None,
            record: Record { last_seen: now, ..Default::default() }, anchor_time: now, anchor_instant: Instant::now(),
            state: State::Unconfigured, last_error: None, storage_failed: false, needs_reload: false };
        let status = session.status();
        assert_eq!(status.state, "unconfigured");
        assert!(!status.enforcement);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn trial_days_use_entitlement_not_the_shorter_offline_lease() {
        let (signing, key) = keypair();
        let root = std::env::temp_dir().join(format!("xnook-license-trial-{}", uuid::Uuid::new_v4()));
        let _ = std::fs::remove_dir_all(&root);
        let device = "a".repeat(64);
        let now = now_seconds();
        let lease = lease(&signing, "xnook", &device, "trial", now, now + 86_400.0, Some(now + TRIAL_SECONDS));
        let store = Store::new(root.clone());
        let mut session = Session { store, api: Api::new(), device_id: device, device_name: "test".into(), key: Some(key),
            record: Record { lease: Some(lease), device_token: Some("token".into()), last_seen: now, server_blocked: false, server_blocked_reason: None },
            anchor_time: now, anchor_instant: Instant::now(), state: State::Unconfigured, last_error: None,
            storage_failed: false, needs_reload: false };
        session.check_access();
        assert!(session.state.allows_access());
        let status = session.status();
        assert_eq!(status.state, "trial");
        assert_eq!(status.days_left, 7);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn unreadable_credentials_recover_only_by_reloading_the_store() {
        let (signing, key) = keypair();
        let root = std::env::temp_dir().join(format!("xnook-license-reload-{}", uuid::Uuid::new_v4()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::create_dir_all(root.join("License")).unwrap();
        std::fs::write(root.join("License").join("session.json"), b"{\"lease\":").unwrap();
        let device = "a".repeat(64);
        let now = now_seconds();
        let store = Store::new(root.clone());
        let mut session = Session { store, api: Api::new(), device_id: device.clone(), device_name: "test".into(), key: Some(key),
            record: Record { last_seen: now, ..Default::default() }, anchor_time: now, anchor_instant: Instant::now(),
            state: State::Unconfigured, last_error: Some("授权状态格式无效".into()), storage_failed: true, needs_reload: true };
        assert_eq!(session.status().state, "invalid");
        let record = Record { lease: Some(lease(&signing, "xnook", &device, "lifetime", now, now + 100.0, None)),
            device_token: Some("token".into()), last_seen: now, server_blocked: false, server_blocked_reason: None };
        std::fs::write(root.join("License").join("session.json"), serde_json::to_vec(&record).unwrap()).unwrap();
        let status = session.status();
        assert_eq!(status.state, "licensed");
        assert!(!session.storage_failed);
        let _ = std::fs::remove_dir_all(&root);
    }

    #[test]
    fn failed_write_never_reloads_a_stale_released_lease() {
        let root = std::env::temp_dir().join(format!("xnook-license-write-{}", uuid::Uuid::new_v4()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::write(&root, b"not a directory").unwrap();
        let (signing, key) = keypair();
        let device = "a".repeat(64);
        let now = now_seconds();
        let store = Store::new(root.clone());
        let mut session = Session { store, api: Api::new(), device_id: device.clone(), device_name: "test".into(), key: Some(key),
            record: Record { lease: Some(lease(&signing, "xnook", &device, "lifetime", now, now + 100.0, None)),
                device_token: Some("token".into()), last_seen: now, server_blocked: true, server_blocked_reason: Some("本机授权已解绑".into()) },
            anchor_time: now, anchor_instant: Instant::now(), state: State::Unconfigured,
            last_error: Some("本机授权已解绑".into()), storage_failed: true, needs_reload: false };
        let status = session.status();
        assert_eq!(status.state, "invalid");
        assert!(session.storage_failed);
        let _ = std::fs::remove_file(&root);
    }

    #[test]
    fn accepted_lease_is_never_reported_as_active_until_it_is_persisted() {
        let root = std::env::temp_dir().join(format!("xnook-license-accept-write-{}", uuid::Uuid::new_v4()));
        let _ = std::fs::remove_dir_all(&root);
        std::fs::write(&root, b"not a directory").unwrap();
        let (signing, key) = keypair();
        let device = "a".repeat(64);
        let now = now_seconds();
        let store = Store::new(root.clone());
        let mut session = Session { store, api: Api::new(), device_id: device.clone(), device_name: "test".into(), key: Some(key),
            record: Record { last_seen: now, ..Default::default() }, anchor_time: now, anchor_instant: Instant::now(),
            state: State::Unconfigured, last_error: None, storage_failed: false, needs_reload: false };
        let response = LeaseResponse { lease: lease(&signing, "xnook", &device, "lifetime", now, now + 100.0, None), device_token: "token".into() };
        assert!(session.accept(response).is_err());
        assert!(session.storage_failed);
        assert_eq!(session.status().state, "invalid");
        let _ = std::fs::remove_file(&root);
    }

    #[test]
    fn server_errors_are_shown_in_chinese() {
        assert!(chinese_message("device_limit_exceeded", Some("Too many devices")).contains("3 台"));
        assert!(chinese_message("invalid_code", Some("Bad code")).contains("激活码无效"));
        assert_eq!(chinese_message("unknown", Some("授权已撤销")), "授权已撤销");
        assert!(chinese_message("unknown", Some("Something broke")).contains("请稍后重试"));
    }
}
