//! 只读 HTTPS iCalendar 订阅。
//!
//! Windows Calendar / Outlook 的账户 API 需要 MSIX 包身份与受限 appointments
//! 能力，当前 NSIS 安装不满足；这里用账户自己发布的 ICS 地址作为可用的
//! 跨账户路径。只允许 HTTPS、拒绝本机/私网目标、限制大小和超时，且不跟随
//! 重定向，避免把订阅地址变成 SSRF 入口或把日历内容写到磁盘。

use crate::files::{CalendarFile, MAX_CALENDAR_BYTES};
use reqwest::Url;
use std::net::IpAddr;
use std::time::Duration;

const MAX_URL_BYTES: usize = 4096;
const MAX_NAME_CHARS: usize = 120;

fn private_ip(ip: IpAddr) -> bool {
    match ip {
        IpAddr::V4(ip) => ip.is_private() || ip.is_loopback() || ip.is_link_local()
            || ip.is_broadcast() || ip.is_unspecified() || ip.is_multicast()
            || ip.is_documentation(),
        IpAddr::V6(ip) => ip.is_loopback() || ip.is_unspecified() || ip.is_multicast()
            || ip.is_unique_local() || ip.is_unicast_link_local(),
    }
}

/// 校验订阅 URL 的协议、凭据、端口与主机字面量。
/// 域名解析后的私网检查在 `read` 中进行，因为这里必须保持同步、无网络。
pub fn validate_url(raw: &str) -> Result<Url, String> {
    if raw.is_empty() || raw.len() > MAX_URL_BYTES || raw.chars().any(|c| c.is_control() || c == '\0') {
        return Err("日历订阅地址无效".into());
    }
    let url = Url::parse(raw).map_err(|_| "日历订阅地址必须是完整的 HTTPS 地址")?;
    if url.scheme() != "https" { return Err("日历订阅只允许 HTTPS".into()); }
    if !url.username().is_empty() || url.password().is_some() { return Err("日历订阅地址不能包含账号密码".into()); }
    if url.port().is_some_and(|port| port != 443) { return Err("日历订阅只允许 HTTPS 443 端口".into()); }
    let host = url.host_str().ok_or("日历订阅地址缺少主机")?.trim_end_matches('.');
    if host.is_empty() || host.len() > 253 || host.to_ascii_lowercase() != host {
        return Err("日历订阅主机无效".into());
    }
    let lower = host.to_ascii_lowercase();
    if lower == "localhost" || lower.ends_with(".localhost") || lower.ends_with(".local") || lower.ends_with(".internal") {
        return Err("日历订阅不能指向本机或内网主机".into());
    }
    let host = url.host_str().ok_or("日历订阅地址缺少主机")?.trim_end_matches('.');
    let literal = host.strip_prefix('[').and_then(|value| value.strip_suffix(']')).unwrap_or(host);
    if literal.parse::<IpAddr>().is_ok_and(private_ip) {
        return Err("日历订阅不能指向本机或内网地址".into());
    }
    Ok(url)
}

fn display_name(url: &Url) -> String {
    let raw = url.path_segments().and_then(|mut segments| segments.rfind(|part| !part.is_empty()))
        .filter(|part| !part.trim().is_empty())
        .unwrap_or_else(|| url.host_str().unwrap_or("calendar"));
    let decoded = percent_decode(raw);
    let clean: String = decoded.chars().filter(|c| !c.is_control() && *c != '\0').take(MAX_NAME_CHARS).collect();
    let clean = clean.trim();
    if clean.is_empty() { "calendar.ics".into() } else { clean.to_string() }
}

fn percent_decode(value: &str) -> String {
    let bytes = value.as_bytes();
    let mut out = Vec::with_capacity(bytes.len());
    let mut index = 0;
    while index < bytes.len() {
        if bytes[index] == b'%' && index + 2 < bytes.len() {
            let hex = &bytes[index + 1..index + 3];
            if let Ok(byte) = u8::from_str_radix(std::str::from_utf8(hex).unwrap_or(""), 16) {
                out.push(byte);
                index += 3;
                continue;
            }
        }
        out.push(bytes[index]);
        index += 1;
    }
    String::from_utf8_lossy(&out).into_owned()
}

fn validate_calendar(content: &str) -> Result<(), String> {
    if !content.lines().any(|line| line.trim().eq_ignore_ascii_case("BEGIN:VCALENDAR"))
        || !content.lines().any(|line| line.trim().eq_ignore_ascii_case("END:VCALENDAR")) {
        return Err("订阅内容不包含完整的 VCALENDAR 日历".into());
    }
    Ok(())
}

pub async fn read(raw: &str) -> Result<CalendarFile, String> {
    let url = validate_url(raw)?;
    let host = url.host_str().ok_or("日历订阅地址缺少主机")?;
    let port = url.port_or_known_default().ok_or("日历订阅地址缺少端口")?;
    let resolved = tokio::time::timeout(
        Duration::from_secs(5),
        tokio::net::lookup_host((host, port)),
    ).await.map_err(|_| "日历订阅域名解析超时")?
        .map_err(|error| format!("日历订阅域名解析失败：{error}"))?;
    let addresses: Vec<_> = resolved.collect();
    if addresses.is_empty() || addresses.iter().any(|address| private_ip(address.ip())) {
        return Err("日历订阅域名解析到了本机或内网地址".into());
    }

    let client = reqwest::Client::builder()
        .timeout(Duration::from_secs(20))
        .redirect(reqwest::redirect::Policy::none())
        .build()
        .map_err(|error| format!("无法创建订阅连接：{error}"))?;
    let response = client.get(url.clone()).header("Accept", "text/calendar, text/plain;q=0.8")
        .send().await.map_err(|error| format!("日历订阅下载失败：{error}"))?;
    if !response.status().is_success() {
        return Err(format!("日历订阅返回 HTTP {}；请使用发布日历的最终 HTTPS 地址", response.status().as_u16()));
    }
    if response.content_length().is_some_and(|length| length > MAX_CALENDAR_BYTES as u64) {
        return Err("日历订阅超过 5 MiB".into());
    }
    let mut bytes = Vec::new();
    let mut response = response;
    while let Some(chunk) = response.chunk().await.map_err(|error| format!("日历订阅下载中断：{error}"))? {
        if bytes.len().saturating_add(chunk.len()) > MAX_CALENDAR_BYTES {
            return Err("日历订阅超过 5 MiB".into());
        }
        bytes.extend_from_slice(&chunk);
    }
    let content = String::from_utf8(bytes).map_err(|_| "日历订阅必须使用 UTF-8 编码")?;
    let content = content.trim_start_matches('\u{feff}').to_string();
    validate_calendar(&content)?;
    Ok(CalendarFile { path: url.to_string(), name: display_name(&url), content })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_public_https_subscriptions_are_accepted() {
        assert!(validate_url("https://calendar.example.com/feed.ics").is_ok());
        assert!(validate_url("https://203.0.113.1/feed.ics").is_err());
        for url in [
            "http://calendar.example.com/feed.ics",
            "https://localhost/feed.ics",
            "https://127.0.0.1/feed.ics",
            "https://[::1]/feed.ics",
            "https://192.168.1.5/feed.ics",
            "https://user:pass@calendar.example.com/feed.ics",
            "https://calendar.example.com:8443/feed.ics",
        ] { assert!(validate_url(url).is_err(), "{url}"); }
    }

    #[test]
    fn names_are_bounded_and_decode_percent_escapes() {
        assert_eq!(display_name(&Url::parse("https://example.com/a/%E6%97%A5%E5%8E%86.ics").unwrap()), "日历.ics");
        assert_eq!(display_name(&Url::parse("https://example.com/").unwrap()), "example.com");
        assert!(display_name(&Url::parse(&format!("https://example.com/{}.ics", "a".repeat(200))).unwrap()).chars().count() <= 120);
    }

    #[test]
    fn incomplete_calendar_is_rejected() {
        assert!(validate_calendar("BEGIN:VCALENDAR\nEND:VCALENDAR").is_ok());
        assert!(validate_calendar("BEGIN:VCALENDAR").is_err());
    }
}
