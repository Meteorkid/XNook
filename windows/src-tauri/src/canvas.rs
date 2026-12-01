//! 12 列画布布局的原生校验，镜像前端 canvas.ts 与 mac PanelLayoutConfiguration。

use serde_json::Value;

pub const MODULES: [&str; 6] = ["media", "calendar", "notes", "tray", "currentTask", "recentTasks"];
pub const ALLOWED_COLUMNS: [u64; 4] = [4, 6, 8, 12];
pub const ALLOWED_ROWS: [u64; 4] = [3, 4, 6, 8];
pub const COLUMN_COUNT: u64 = 12;
pub const MAXIMUM_ROWS: u64 = 64;
pub const MAXIMUM_PROFILES: usize = 50;
pub const MAXIMUM_NAME_LENGTH: usize = 40;
pub const MAXIMUM_LIBRARY_BYTES: usize = 512 * 1024;

fn minimum_rows(id: &str) -> Option<u64> {
    match id {
        "media" | "calendar" | "notes" => Some(4),
        "tray" | "currentTask" | "recentTasks" => Some(3),
        _ => None,
    }
}

fn field<'a>(value: &'a Value, name: &str) -> Option<&'a Value> { value.as_object()?.get(name) }

fn integer(value: Option<&Value>, minimum: u64, maximum: u64) -> Option<u64> {
    value?.as_u64().filter(|number| *number >= minimum && *number <= maximum)
}

fn placement(value: &Value) -> Option<(String, u64, u64, u64, u64, bool)> {
    let id = field(value, "id")?.as_str()?.to_string();
    let minimum = minimum_rows(&id)?;
    let column = integer(field(value, "column"), 0, COLUMN_COUNT - 4)?;
    let row = integer(field(value, "row"), 0, MAXIMUM_ROWS - minimum)?;
    let columns = field(value, "columns")?.as_u64().filter(|value| ALLOWED_COLUMNS.contains(value))?;
    let rows = field(value, "rows")?.as_u64().filter(|value| ALLOWED_ROWS.contains(value))?;
    if rows < minimum || column + columns > COLUMN_COUNT || row + rows > MAXIMUM_ROWS { return None; }
    let visible = field(value, "isVisible")?.as_bool()?;
    Some((id, column, row, columns, rows, visible))
}

fn overlaps(left: &(String, u64, u64, u64, u64, bool), right: &(String, u64, u64, u64, u64, bool)) -> bool {
    left.1 < right.1 + right.3 && right.1 < left.1 + left.3 && left.2 < right.2 + right.4 && right.2 < left.2 + left.4
}

pub fn validate_layout(value: &Value) -> bool {
    if !value.is_object() || field(value, "version").and_then(Value::as_u64) != Some(1) { return false; }
    if field(value, "fitsContent").is_some_and(|flag| !flag.is_boolean()) { return false; }
    let Some(items) = field(value, "items").and_then(Value::as_array) else { return false; };
    if items.len() != MODULES.len() { return false; }
    let Some(parsed) = items.iter().map(placement).collect::<Option<Vec<_>>>() else { return false; };
    let mut ids = std::collections::HashSet::new();
    if !parsed.iter().all(|item| ids.insert(item.0.clone())) { return false; }
    let visible: Vec<_> = parsed.iter().filter(|item| item.5).collect();
    for (index, item) in visible.iter().enumerate() {
        if visible[index + 1..].iter().any(|other| overlaps(item, other)) { return false; }
    }
    true
}

fn profile_name(value: &Value) -> Option<String> {
    let name = field(value, "name")?.as_str()?.trim();
    (!name.is_empty() && name.chars().count() <= MAXIMUM_NAME_LENGTH
        && !name.chars().any(char::is_control)).then(|| name.to_string())
}

pub fn validate_profiles(value: &Value) -> bool {
    let Some(profiles) = value.as_array() else { return false; };
    if profiles.len() > MAXIMUM_PROFILES { return false; }
    let mut ids = std::collections::HashSet::new();
    let mut names = std::collections::HashSet::new();
    for profile in profiles {
        let Some(profile_id) = field(profile, "id").and_then(Value::as_str) else { return false; };
        if profile_id.trim().is_empty() || profile_id.len() > 64 || !ids.insert(profile_id.to_string()) { return false; }
        let Some(name) = profile_name(profile) else { return false; };
        if !names.insert(name.to_lowercase()) { return false; }
        let Some(configuration) = field(profile, "configuration") else { return false; };
        if !validate_layout(configuration) { return false; }
    }
    serde_json::to_vec(value).is_ok_and(|bytes| bytes.len() <= MAXIMUM_LIBRARY_BYTES)
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::json;

    fn layout() -> Value {
        json!({"version":1,"fitsContent":true,"items":[
            {"id":"media","column":0,"row":0,"columns":4,"rows":4,"isVisible":true},
            {"id":"calendar","column":4,"row":0,"columns":4,"rows":4,"isVisible":true},
            {"id":"tray","column":8,"row":0,"columns":4,"rows":4,"isVisible":true},
            {"id":"notes","column":0,"row":0,"columns":4,"rows":4,"isVisible":false},
            {"id":"currentTask","column":0,"row":4,"columns":12,"rows":3,"isVisible":true},
            {"id":"recentTasks","column":0,"row":7,"columns":12,"rows":3,"isVisible":true}
        ]})
    }

    #[test]
    fn accepts_valid_layout() { assert!(validate_layout(&layout())); }

    #[test]
    fn rejects_overlap_and_bad_size() {
        let mut value = layout();
        value["items"][3]["isVisible"] = json!(true);
        assert!(!validate_layout(&value));
        let mut value = layout();
        value["items"][0]["columns"] = json!(5);
        assert!(!validate_layout(&value));
    }

    #[test]
    fn profiles_enforce_names_and_shape() {
        let profiles = json!([{"id":"a","name":"标准","configuration":layout()}]);
        assert!(validate_profiles(&profiles));
        assert!(!validate_profiles(&json!([{"id":"a","name":"","configuration":layout()}])));
        assert!(!validate_profiles(&json!([{"id":"a","name":"A","configuration":layout()},{"id":"b","name":"a","configuration":layout()}])));
    }
}
