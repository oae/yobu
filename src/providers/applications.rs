use std::{
    collections::{HashMap, HashSet},
    env, fs,
    path::{Path, PathBuf},
    process::Command,
};

use anyhow::{Context, Result, bail};
use walkdir::WalkDir;

use crate::model::{Action, ApplicationRecord, Item, QueryResponse};

pub struct DesktopIdentity {
    pub name: String,
    pub icon: String,
}

#[derive(Default)]
pub struct Applications {
    records: Vec<ApplicationRecord>,
}

impl Applications {
    pub fn scan() -> Self {
        let mut by_id = HashMap::new();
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
                if let Some(record) = parse_desktop(entry.path()) {
                    by_id.entry(record.id.clone()).or_insert(record);
                }
            }
        }
        let mut records: Vec<_> = by_id.into_values().collect();
        records.sort_by_key(|record| record.name.to_lowercase());
        Self { records }
    }

    pub fn query(&self, query: &str, limit: usize) -> QueryResponse {
        let started = std::time::Instant::now();
        let needle = query.trim().to_lowercase();
        let mut scored = self
            .records
            .iter()
            .filter_map(|record| {
                let name = record.name.to_lowercase();
                let haystack = format!("{} {} {}", name, record.comment.to_lowercase(), record.id);
                let score = if needle.is_empty() {
                    2
                } else if name.starts_with(&needle) {
                    0
                } else if name.contains(&needle) {
                    1
                } else if haystack.contains(&needle) {
                    2
                } else {
                    return None;
                };
                Some((score, record))
            })
            .collect::<Vec<_>>();
        scored.sort_by(|(a_score, a), (b_score, b)| {
            a_score.cmp(b_score).then_with(|| a.name.cmp(&b.name))
        });
        let items = scored
            .into_iter()
            .take(limit.clamp(1, 200))
            .map(|(_, record)| Item {
                id: record.id.clone(),
                provider: "applications".into(),
                kind: "application".into(),
                title: record.name.clone(),
                subtitle: record.comment.clone(),
                preview: record.desktop_file.clone(),
                icon: record.icon.clone(),
                created_at: 0,
                source: None,
                favorite: false,
                sensitive: false,
                placeholder: false,
                size: 0,
                tags: Vec::new(),
                collections: Vec::new(),
                actions: vec![Action {
                    id: "launch".into(),
                    label: "Launch".into(),
                    icon: "system-run".into(),
                    destructive: false,
                }],
            })
            .collect();
        QueryResponse {
            items,
            provider: "applications".into(),
            query: query.into(),
            memory_only: false,
            warning: None,
            elapsed_micros: started.elapsed().as_micros(),
        }
    }

    pub fn launch(&self, id: &str) -> Result<()> {
        let record = self
            .records
            .iter()
            .find(|record| record.id == id)
            .context("application not found")?;
        let (program, arguments) = record
            .exec
            .split_first()
            .context("empty application command")?;
        Command::new(program)
            .args(arguments)
            .spawn()
            .with_context(|| format!("unable to launch {}", record.name))?;
        Ok(())
    }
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

fn parse_desktop(path: &Path) -> Option<ApplicationRecord> {
    let values = desktop_values(path)?;
    if values
        .get("Type")
        .is_some_and(|value| value != "Application")
        || values.get("NoDisplay").is_some_and(|value| value == "true")
        || values.get("Hidden").is_some_and(|value| value == "true")
    {
        return None;
    }
    let name = values.get("Name")?.trim().to_string();
    let exec = sanitize_exec(values.get("Exec")?).ok()?;
    let id = path.file_stem()?.to_string_lossy().into_owned();
    Some(ApplicationRecord {
        id,
        name,
        comment: values.get("Comment").cloned().unwrap_or_default(),
        icon: values
            .get("Icon")
            .cloned()
            .unwrap_or_else(|| "application-x-executable".into()),
        exec,
        desktop_file: path.to_string_lossy().into_owned(),
    })
}

fn sanitize_exec(exec: &str) -> Result<Vec<String>> {
    let mut seen = HashSet::new();
    let arguments = shell_words::split(exec)?
        .into_iter()
        .filter_map(|argument| {
            if argument.starts_with('%') && argument.len() == 2 {
                None
            } else {
                Some(argument.replace("%%", "%"))
            }
        })
        .filter(|argument| seen.insert(argument.clone()) || !argument.starts_with("--"))
        .collect::<Vec<_>>();
    if arguments.is_empty() {
        bail!("desktop entry has no executable");
    }
    Ok(arguments)
}

#[cfg(test)]
mod tests {
    use super::sanitize_exec;

    #[test]
    fn strips_desktop_field_codes_without_shell() {
        assert_eq!(
            sanitize_exec("zen-browser --new-window %U").unwrap(),
            vec!["zen-browser", "--new-window"]
        );
    }
}
