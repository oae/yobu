use std::{
    collections::HashMap,
    env, fs,
    path::{Path, PathBuf},
};

use walkdir::WalkDir;

pub struct DesktopIdentity {
    pub name: String,
    pub icon: String,
}

pub fn identity_for_window_class(window_class: &str) -> Option<DesktopIdentity> {
    let window_class = window_class.trim();
    if window_class.is_empty() {
        return None;
    }
    for directory in application_dirs() {
        if !directory.exists() {
            continue;
        }
        for entry in WalkDir::new(directory)
            .max_depth(3)
            .follow_links(false)
            .into_iter()
            .filter_map(Result::ok)
            .filter(|entry| entry.path().extension().is_some_and(|ext| ext == "desktop"))
        {
            let Some(values) = desktop_values(entry.path()) else {
                continue;
            };
            let desktop_id = entry.path().file_stem().map(|stem| stem.to_string_lossy());
            let class_matches = [values.get("StartupWMClass"), values.get("X-GNOME-WMClass")]
                .into_iter()
                .flatten()
                .any(|class| class.eq_ignore_ascii_case(window_class));
            let id_matches = desktop_id
                .as_deref()
                .is_some_and(|id| id.eq_ignore_ascii_case(window_class));
            if class_matches || id_matches {
                return Some(DesktopIdentity {
                    name: values.get("Name")?.trim().to_string(),
                    icon: values
                        .get("Icon")
                        .cloned()
                        .unwrap_or_else(|| "application-x-executable".into()),
                });
            }
        }
    }
    None
}

fn application_dirs() -> Vec<PathBuf> {
    let mut paths = Vec::new();
    let data_home = env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| {
            PathBuf::from(env::var_os("HOME").unwrap_or_default()).join(".local/share")
        });
    paths.push(data_home.join("applications"));
    let data_dirs =
        env::var("XDG_DATA_DIRS").unwrap_or_else(|_| "/usr/local/share:/usr/share".into());
    paths.extend(
        data_dirs
            .split(':')
            .map(|directory| PathBuf::from(directory).join("applications")),
    );
    paths
}

fn desktop_values(path: &Path) -> Option<HashMap<String, String>> {
    let source = fs::read_to_string(path).ok()?;
    if source.len() > 1024 * 1024 {
        return None;
    }
    let mut values = HashMap::new();
    let mut in_entry = false;
    for line in source.lines() {
        let line = line.trim();
        if line == "[Desktop Entry]" {
            in_entry = true;
            continue;
        }
        if line.starts_with('[') && in_entry {
            break;
        }
        if !in_entry || line.starts_with('#') {
            continue;
        }
        if let Some((key, value)) = line.split_once('=') {
            values
                .entry(key.to_string())
                .or_insert_with(|| value.to_string());
        }
    }
    Some(values)
}
