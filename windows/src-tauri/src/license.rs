//! Windows 本地授权状态与 XNK1 邀请码校验。
//!
//! 生产构建通过 `XNOOK_LICENSE_PUBLIC_KEY` 注入 32 字节 Ed25519 公钥（Base64）；
//! `XNOOK_LICENSE_ENFORCE=1` 时界面会显示到期阻断提示。未注入公钥的开发包只展示
//! 试用状态，不会把用户锁在外面。XNK1 邀请码与 macOS 管理后台使用同一格式：
//! `XNK1` + Crockford Base32(6 字节载荷 + 64 字节签名)，签名为域名分隔符 + 载荷。

use base64::{engine::general_purpose::STANDARD, Engine};
use ed25519_dalek::{Signature, VerifyingKey};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::path::PathBuf;
use time::{format_description::well_known::Rfc3339, OffsetDateTime};

const DOMAIN: &[u8] = b"XNook-License-v1";
const PREFIX: &str = "XNK1";
const ALPHABET: &[u8; 32] = b"0123456789ABCDEFGHJKMNPQRSTVWXYZ";
const TRIAL_SECONDS: i64 = 14 * 24 * 60 * 60;
const MAX_CODE_CHARS: usize = 256;

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct LicenseRecord {
    version: u8,
    trial_started_at: i64,
    device_id: String,
    code: Option<String>,
    serial: Option<u32>,
    flags: u8,
    activated_at: Option<i64>,
}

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
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ParsedCode {
    pub code: String,
    pub serial: u32,
    pub flags: u8,
}

pub struct LicenseManager {
    directory: PathBuf,
    key: Option<VerifyingKey>,
}

impl LicenseManager {
    pub fn new(directory: PathBuf) -> Self {
        Self { directory, key: embedded_key() }
    }

    fn file(&self) -> PathBuf { self.directory.join("license.json") }

    fn load(&self) -> Result<LicenseRecord, String> {
        let path = self.file();
        if !path.exists() {
            let record = LicenseRecord {
                version: 1, trial_started_at: now_seconds(), device_id: device_id(),
                code: None, serial: None, flags: 0, activated_at: None,
            };
            self.save(&record)?;
            return Ok(record);
        }
        let bytes = std::fs::read(&path).map_err(|error| format!("授权状态读取失败：{error}"))?;
        if bytes.len() > 64 * 1024 { return Err("授权状态文件超过 64 KiB".into()); }
        let record: LicenseRecord = serde_json::from_slice(&bytes).map_err(|error| format!("授权状态格式无效：{error}"))?;
        if record.version != 1 { return Err("授权状态版本不受支持".into()); }
        if record.device_id.is_empty() || record.device_id.len() > 128 { return Err("授权状态设备标识无效".into()); }
        Ok(record)
    }

    fn save(&self, record: &LicenseRecord) -> Result<(), String> {
        std::fs::create_dir_all(&self.directory).map_err(|error| format!("授权目录创建失败：{error}"))?;
        let text = serde_json::to_vec(record).map_err(|error| error.to_string())?;
        crate::storage::atomic_write(&self.file(), &text).map_err(|error| format!("授权状态保存失败：{error}"))
    }

    pub fn status(&self) -> Result<LicenseStatus, String> {
        let record = self.load()?;
        Ok(self.status_at(&record, now_seconds()))
    }

    fn status_at(&self, record: &LicenseRecord, now: i64) -> LicenseStatus {
        let trial_end = record.trial_started_at.saturating_add(TRIAL_SECONDS);
        let days_left = if now >= trial_end { 0 } else { (trial_end - now + 86_399) / 86_400 };
        let enforcement = self.enforcement();
        let mut state = "trial";
        let mut kind = "trial";
        let mut message = format!("试用剩余 {days_left} 天");

        if let Some(code) = &record.code {
            match self.key.as_ref().and_then(|key| verify_code(code, key).ok()) {
                Some(parsed) => {
                    state = "licensed";
                    kind = if parsed.flags & 1 != 0 { "perpetual" } else { "licensed" };
                    message = "已激活".into();
                }
                None => { state = "invalid"; message = "本机保存的授权码无法验证；请重新输入或联系管理员".into(); }
            }
        } else if self.key.is_none() {
            state = "unconfigured"; message = "开发版未配置授权公钥，不启用授权阻断".into();
        } else if now >= trial_end {
            state = "expired"; message = "试用已到期；请激活后继续使用".into();
        }

        LicenseStatus {
            state: state.into(), kind: kind.into(), serial: record.serial,
            flags: record.flags, days_left, trial_ends_at: iso(trial_end),
            activated_at: record.activated_at.map(iso), device_id: short_device(&record.device_id),
            enforcement, message,
        }
    }

    pub fn activate(&self, code: &str) -> Result<LicenseStatus, String> {
        let key = self.key.as_ref().ok_or("当前构建未配置授权公钥，不能离线激活")?;
        let parsed = verify_code(code, key)?;
        let mut record = self.load()?;
        record.code = Some(parsed.code);
        record.serial = Some(parsed.serial);
        record.flags = parsed.flags;
        record.activated_at = Some(now_seconds());
        self.save(&record)?;
        Ok(self.status_at(&record, now_seconds()))
    }

    fn enforcement(&self) -> bool {
        self.key.is_some() && license_enforced()
    }
}

fn license_enforced() -> bool {
    std::env::var("XNOOK_LICENSE_ENFORCE").ok().as_deref() == Some("1")
        || option_env!("XNOOK_LICENSE_ENFORCE") == Some("1")
}

fn embedded_key() -> Option<VerifyingKey> {
    let value = std::env::var("XNOOK_LICENSE_PUBLIC_KEY").ok()
        .or_else(|| option_env!("XNOOK_LICENSE_PUBLIC_KEY").map(str::to_string))?;
    let bytes = STANDARD.decode(value.trim()).ok()?;
    let bytes: [u8; 32] = bytes.as_slice().try_into().ok()?;
    VerifyingKey::from_bytes(&bytes).ok()
}

pub fn verify_code(raw: &str, key: &VerifyingKey) -> Result<ParsedCode, String> {
    let clean = raw.trim();
    if clean.is_empty() || clean.len() > MAX_CODE_CHARS { return Err("授权码长度无效".into()); }
    let body = normalize_body(clean)?;
    let bytes = decode_base32(&body)?;
    if bytes.len() != 70 { return Err("授权码长度无效".into()); }
    if bytes[0] != 1 { return Err("授权码版本不受支持".into()); }
    let serial = u32::from_be_bytes([bytes[1], bytes[2], bytes[3], bytes[4]]);
    let flags = bytes[5];
    if flags & 0xf8 != 0 { return Err("授权码包含未知权限位".into()); }
    let payload = &bytes[..6];
    let signature = Signature::from_slice(&bytes[6..]).map_err(|_| "授权码签名格式无效")?;
    let mut message = Vec::with_capacity(DOMAIN.len() + payload.len());
    message.extend_from_slice(DOMAIN);
    message.extend_from_slice(payload);
    key.verify_strict(&message, &signature).map_err(|_| "授权码签名校验失败".to_string())?;
    Ok(ParsedCode { code: format_code(&body), serial, flags })
}

fn normalize_body(raw: &str) -> Result<String, String> {
    let upper = raw.to_ascii_uppercase();
    let upper = upper.strip_prefix(PREFIX).unwrap_or(&upper);
    let mut out = String::with_capacity(upper.len());
    for character in upper.chars() {
        if character == '-' || character.is_ascii_whitespace() { continue; }
        out.push(match character { 'O' => '0', 'I' | 'L' => '1', other => other });
    }
    if out.len() != 112 { return Err("授权码长度无效".into()); }
    if !out.bytes().all(|byte| ALPHABET.contains(&byte)) { return Err("授权码包含无效字符".into()); }
    Ok(out)
}

fn decode_base32(value: &str) -> Result<Vec<u8>, String> {
    let mut bits = 0u32;
    let mut count = 0u8;
    let mut out = Vec::with_capacity(70);
    for byte in value.bytes() {
        let index = ALPHABET.iter().position(|candidate| *candidate == byte).ok_or("授权码包含无效字符")? as u32;
        bits = (bits << 5) | index;
        count += 5;
        while count >= 8 {
            count -= 8;
            out.push((bits >> count) as u8);
            bits &= (1 << count) - 1;
        }
    }
    if count != 0 && bits != 0 { return Err("授权码尾部校验失败".into()); }
    Ok(out)
}

fn format_code(body: &str) -> String {
    let groups: Vec<&str> = body.as_bytes().chunks(4).map(|chunk| std::str::from_utf8(chunk).unwrap_or("")).collect();
    format!("{PREFIX}-{}", groups.join("-"))
}

fn now_seconds() -> i64 { OffsetDateTime::now_utc().unix_timestamp() }

fn iso(seconds: i64) -> String {
    OffsetDateTime::from_unix_timestamp(seconds).ok()
        .and_then(|time| time.format(&Rfc3339).ok()).unwrap_or_default()
}

fn short_device(value: &str) -> String { value.chars().take(12).collect() }

fn device_id() -> String {
    let material = machine_guid().unwrap_or_else(|| {
        format!("{}-{}", std::env::var("COMPUTERNAME").unwrap_or_default(), std::env::var("USERNAME").unwrap_or_default())
    });
    let mut hasher = Sha256::new();
    hasher.update(b"XNook-device-v1");
    hasher.update(material.as_bytes());
    hasher.finalize().iter().map(|byte| format!("{byte:02x}")).collect()
}

#[cfg(windows)]
fn machine_guid() -> Option<String> {
    use winreg::{enums::HKEY_LOCAL_MACHINE, RegKey};
    let key = RegKey::predef(HKEY_LOCAL_MACHINE).open_subkey("SOFTWARE\\Microsoft\\Cryptography").ok()?;
    key.get_value::<String, _>("MachineGuid").ok().filter(|value| !value.trim().is_empty())
}

#[cfg(not(windows))]
fn machine_guid() -> Option<String> { None }

#[cfg(test)]
mod tests {
    use super::*;
    use ed25519_dalek::{Signer, SigningKey};

    fn encode_body(bytes: &[u8]) -> String {
        let mut bits = 0u32;
        let mut count = 0u8;
        let mut out = String::new();
        for byte in bytes {
            bits = (bits << 8) | *byte as u32;
            count += 8;
            while count >= 5 {
                count -= 5;
                out.push(ALPHABET[((bits >> count) & 31) as usize] as char);
                bits &= (1 << count) - 1;
            }
        }
        if count > 0 { out.push(ALPHABET[((bits << (5 - count)) & 31) as usize] as char); }
        out
    }

    fn code_for(key: &SigningKey, serial: u32, flags: u8) -> String {
        let mut payload = vec![1u8];
        payload.extend_from_slice(&serial.to_be_bytes());
        payload.push(flags);
        let mut message = DOMAIN.to_vec();
        message.extend_from_slice(&payload);
        let signature = key.sign(&message);
        let mut full = payload;
        full.extend_from_slice(&signature.to_bytes());
        format_code(&encode_body(&full))
    }

    #[test]
    fn valid_xnk1_codes_round_trip_and_tampering_is_rejected() {
        let key = SigningKey::from_bytes(&[7u8; 32]);
        let code = code_for(&key, 42, 5);
        let parsed = verify_code(&code, &key.verifying_key()).unwrap();
        assert_eq!(parsed.serial, 42);
        assert_eq!(parsed.flags, 5);
        assert_eq!(verify_code(&code.replace('-', ""), &key.verifying_key()).unwrap(), parsed);
        let tampered = code.replacen('A', "B", 1);
        assert!(verify_code(&tampered, &key.verifying_key()).is_err());
    }

    #[test]
    fn invalid_shapes_are_rejected_before_signature_work() {
        let key = SigningKey::from_bytes(&[9u8; 32]);
        for code in ["", "XNK1", "XNK1-1234", "XNK2-AAAA", "XNK1-0000-0000"] {
            assert!(verify_code(code, &key.verifying_key()).is_err(), "{code}");
        }
        let mut bytes = vec![1u8];
        bytes.extend_from_slice(&7u32.to_be_bytes());
        bytes.push(0xf8);
        bytes.extend_from_slice(&[0u8; 64]);
        let code = format_code(&encode_body(&bytes));
        assert!(verify_code(&code, &key.verifying_key()).is_err());
    }

    #[test]
    fn trial_expiry_and_tampered_state_stay_deterministic() {
        let key = SigningKey::from_bytes(&[1u8; 32]).verifying_key();
        let manager = LicenseManager { directory: PathBuf::new(), key: Some(key) };
        let start = 1_700_000_000i64;
        let record = LicenseRecord { version: 1, trial_started_at: start, device_id: "d".repeat(64),
            code: None, serial: None, flags: 0, activated_at: None };
        assert_eq!(manager.status_at(&record, start + 13 * 86_400).days_left, 1);
        assert_eq!(manager.status_at(&record, start + TRIAL_SECONDS).state, "expired");
        let unconfigured = LicenseManager { directory: PathBuf::new(), key: None };
        assert_eq!(unconfigured.status_at(&record, start).state, "unconfigured");
    }

    #[test]
    fn invalid_code_is_not_committed() {
        let root = std::env::temp_dir().join(format!("xnook-license-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir_all(&root).unwrap();
        let key = SigningKey::from_bytes(&[3u8; 32]);
        let manager = LicenseManager { directory: root.clone(), key: Some(key.verifying_key()) };
        assert!(manager.activate("XNK1-BAD").is_err());
        assert!(!manager.file().exists());
        std::fs::remove_dir_all(root).unwrap();
    }
}
