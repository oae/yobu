use std::{collections::HashMap, env, fs, path::PathBuf};

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Config {
    pub edge: String,
    #[serde(default = "default_follow_focused_monitor")]
    pub follow_focused_monitor: bool,
    #[serde(default)]
    pub monitor: String,
    pub direct_paste: bool,
    pub retention_days: u32,
    pub max_unpinned_items: usize,
    pub soft_budget_mib: usize,
    pub oversize_expiry_hours: u32,
    pub theme_source: String,
    #[serde(default)]
    pub vision: VisionConfig,
    #[serde(default)]
    pub url_preview: UrlPreviewConfig,
    #[serde(default = "default_providers")]
    pub providers: HashMap<String, ProviderPermission>,
    pub capture: CaptureConfig,
    pub plugins: PluginConfig,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UrlPreviewConfig {
    pub enabled: bool,
    pub show_raw_url: bool,
    pub show_site_badge: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct VisionConfig {
    pub enabled: bool,
    pub ocr_enabled: bool,
    pub object_detection_enabled: bool,
    pub analyze_local_image_files: bool,
    pub pause_while_yobu_visible: bool,
}

impl Default for VisionConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            ocr_enabled: true,
            object_detection_enabled: true,
            analyze_local_image_files: true,
            pause_while_yobu_visible: true,
        }
    }
}

impl Default for UrlPreviewConfig {
    fn default() -> Self {
        Self {
            enabled: true,
            show_raw_url: true,
            show_site_badge: true,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ProviderPermission {
    pub enabled: bool,
    pub network: bool,
}

fn default_providers() -> HashMap<String, ProviderPermission> {
    HashMap::from([(
        "url_preview".into(),
        ProviderPermission {
            enabled: true,
            network: false,
        },
    )])
}

const fn default_follow_focused_monitor() -> bool {
    true
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct CaptureConfig {
    pub text_limit_mib: usize,
    pub html_limit_mib: usize,
    pub image_limit_mib: usize,
    pub uri_list_limit_mib: usize,
    pub event_hard_limit_mib: usize,
    pub capture_once_hard_limit_mib: usize,
    pub unknown_binary: bool,
    pub excluded_apps: Vec<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PluginConfig {
    pub enabled: bool,
    pub network: bool,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            edge: "right".into(),
            follow_focused_monitor: default_follow_focused_monitor(),
            monitor: String::new(),
            direct_paste: true,
            retention_days: 30,
            max_unpinned_items: 1000,
            soft_budget_mib: 256,
            oversize_expiry_hours: 24,
            theme_source: "auto".into(),
            vision: VisionConfig::default(),
            url_preview: UrlPreviewConfig::default(),
            providers: default_providers(),
            capture: CaptureConfig {
                text_limit_mib: 2,
                html_limit_mib: 2,
                image_limit_mib: 25,
                uri_list_limit_mib: 1,
                event_hard_limit_mib: 32,
                capture_once_hard_limit_mib: 128,
                unknown_binary: false,
                excluded_apps: vec!["1password".into(), "org.keepassxc.KeePassXC".into()],
            },
            plugins: PluginConfig {
                enabled: true,
                network: false,
            },
        }
    }
}

impl Config {
    pub fn load() -> Result<Self> {
        let path = config_dir().join("config.toml");
        if !path.exists() {
            return Ok(Self::default());
        }
        let source = fs::read_to_string(&path)
            .with_context(|| format!("unable to read {}", path.display()))?;
        let config: Self =
            toml::from_str(&source).with_context(|| format!("invalid {}", path.display()))?;
        config.validate()?;
        Ok(config)
    }

    pub fn snapshot() -> Result<ConfigSnapshot> {
        let path = config_dir().join("config.toml");
        let source = if path.exists() {
            fs::read_to_string(&path)
                .with_context(|| format!("unable to read {}", path.display()))?
        } else {
            String::new()
        };
        Ok(ConfigSnapshot {
            config: Self::load()?,
            revision: blake3::hash(source.as_bytes()).to_hex().to_string(),
        })
    }

    pub fn save(&self, base_revision: &str) -> Result<String> {
        self.validate()?;
        let directory = config_dir();
        crate::security::secure_dir(&directory)?;
        let path = directory.join("config.toml");
        let existing = if path.exists() {
            fs::read_to_string(&path)?
        } else {
            String::new()
        };
        let revision = blake3::hash(existing.as_bytes()).to_hex().to_string();
        if revision != base_revision {
            bail!("configuration changed outside the settings window");
        }

        let mut document = existing
            .parse::<toml_edit::DocumentMut>()
            .unwrap_or_default();
        let serialized = toml_edit::ser::to_document(self)?;
        merge_document(&mut document, &serialized);
        document.remove("ocr_enabled");
        document.remove("shelf_width");
        document.remove("shelf_height");
        document.remove("shelf_width_percent");
        document.remove("shelf_height_percent");
        document.remove("shelf_length_percent");
        document.remove("shelf_depth_percent");
        let encoded = document.to_string();
        let temporary = directory.join(format!(".config-{}.tmp", rand::random::<u64>()));
        crate::security::write_private(&temporary, encoded.as_bytes())?;
        fs::rename(&temporary, &path)?;
        Ok(blake3::hash(encoded.as_bytes()).to_hex().to_string())
    }

    pub fn validate(&self) -> Result<()> {
        if !matches!(self.edge.as_str(), "left" | "right" | "top" | "bottom") {
            bail!("edge must be left, right, top, or bottom");
        }
        if self.monitor.len() > 128 || self.monitor.chars().any(char::is_control) {
            bail!("monitor name is invalid");
        }
        if !matches!(self.theme_source.as_str(), "auto" | "caelestia" | "builtin") {
            bail!("theme source must be auto, caelestia, or builtin");
        }
        if !(1..=3650).contains(&self.retention_days)
            || !(1..=100_000).contains(&self.max_unpinned_items)
            || !(16..=8192).contains(&self.soft_budget_mib)
            || !(1..=168).contains(&self.oversize_expiry_hours)
        {
            bail!("history settings are outside their safe bounds");
        }
        let capture = &self.capture;
        if capture.event_hard_limit_mib == 0
            || capture.event_hard_limit_mib > 32
            || capture.capture_once_hard_limit_mib < capture.event_hard_limit_mib
            || capture.capture_once_hard_limit_mib > 128
            || [
                capture.text_limit_mib,
                capture.html_limit_mib,
                capture.image_limit_mib,
                capture.uri_list_limit_mib,
            ]
            .into_iter()
            .any(|limit| limit == 0 || limit > capture.event_hard_limit_mib)
            || capture.excluded_apps.len() > 256
            || capture
                .excluded_apps
                .iter()
                .any(|app| app.is_empty() || app.len() > 128 || app.contains(['\n', '\r', '\0']))
        {
            bail!("capture settings are outside their safe bounds");
        }
        // Plugin networking remains unavailable until per-plugin grants exist.
        if self.plugins.network {
            bail!("plugin network access is not available");
        }
        Ok(())
    }

    pub fn mime_limit(&self, mime: &str) -> Option<usize> {
        let mib = 1024 * 1024;
        let declared = if mime == "text/uri-list" {
            self.capture.uri_list_limit_mib
        } else if mime.contains("html") {
            self.capture.html_limit_mib
        } else if mime.starts_with("text/") || mime == "UTF8_STRING" {
            self.capture.text_limit_mib
        } else if matches!(mime, "image/png" | "image/jpeg" | "image/webp") {
            self.capture.image_limit_mib
        } else if self.capture.unknown_binary {
            self.capture.event_hard_limit_mib
        } else {
            return None;
        };
        Some(declared.min(self.capture.event_hard_limit_mib) * mib)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ConfigSnapshot {
    pub config: Config,
    pub revision: String,
}

fn merge_document(target: &mut toml_edit::DocumentMut, source: &toml_edit::DocumentMut) {
    fn merge_table(target: &mut toml_edit::Table, source: &toml_edit::Table) {
        for (key, value) in source {
            if let (Some(target_table), Some(source_table)) = (
                target.get_mut(key).and_then(toml_edit::Item::as_table_mut),
                value.as_table(),
            ) {
                merge_table(target_table, source_table);
            } else {
                target.insert(key, value.clone());
            }
        }
    }
    merge_table(target.as_table_mut(), source.as_table());
}

pub fn home_dir() -> PathBuf {
    PathBuf::from(env::var_os("HOME").unwrap_or_else(|| "/tmp".into()))
}

pub fn config_dir() -> PathBuf {
    env::var_os("XDG_CONFIG_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".config"))
        .join("yobu")
}

pub fn data_dir() -> PathBuf {
    env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/share"))
        .join("yobu")
}

pub fn runtime_dir() -> PathBuf {
    env::var_os("XDG_RUNTIME_DIR")
        .map(PathBuf::from)
        .unwrap_or_else(|| PathBuf::from(format!("/run/user/{}", unsafe { libc::geteuid() })))
        .join("yobu")
}

pub fn state_dir() -> PathBuf {
    env::var_os("XDG_STATE_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/state"))
        .join("yobu")
}

#[cfg(test)]
mod tests {
    use super::Config;

    #[test]
    fn legacy_config_uses_safe_url_preview_defaults() {
        let mut value = toml::Value::try_from(Config::default()).expect("serialize config");
        value
            .as_table_mut()
            .expect("config table")
            .remove("url_preview");
        value
            .as_table_mut()
            .expect("config table")
            .remove("providers");
        value
            .as_table_mut()
            .expect("config table")
            .remove("follow_focused_monitor");
        value
            .as_table_mut()
            .expect("config table")
            .remove("monitor");

        let parsed: Config = value.try_into().expect("parse legacy config");
        assert!(parsed.url_preview.enabled);
        assert!(parsed.url_preview.show_raw_url);
        assert!(parsed.url_preview.show_site_badge);
        assert!(!parsed.providers["url_preview"].network);
        assert!(parsed.vision.enabled);
        assert!(parsed.vision.ocr_enabled);
        assert!(parsed.follow_focused_monitor);
        assert!(parsed.monitor.is_empty());
    }

    #[test]
    fn rejects_unsafe_capture_and_plugin_network_settings() {
        let mut config = Config::default();
        config.capture.image_limit_mib = 33;
        assert!(config.validate().is_err());
        config.capture.image_limit_mib = 25;
        config.plugins.network = true;
        assert!(config.validate().is_err());
    }

    #[test]
    fn rejects_invalid_monitor_names() {
        let config = Config {
            monitor: "DP-1\nspoof".into(),
            ..Config::default()
        };
        assert!(config.validate().is_err());
    }
}
