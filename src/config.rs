use std::{collections::HashMap, env, fs, path::PathBuf};

use anyhow::{Context, Result};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Config {
    pub edge: String,
    pub direct_paste: bool,
    pub retention_days: u32,
    pub max_unpinned_items: usize,
    pub soft_budget_mib: usize,
    pub oversize_expiry_hours: u32,
    pub ocr_enabled: bool,
    pub theme_source: String,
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
            direct_paste: true,
            retention_days: 30,
            max_unpinned_items: 1000,
            soft_budget_mib: 256,
            oversize_expiry_hours: 24,
            ocr_enabled: false,
            theme_source: "auto".into(),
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
        toml::from_str(&source).with_context(|| format!("invalid {}", path.display()))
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

        let parsed: Config = value.try_into().expect("parse legacy config");
        assert!(parsed.url_preview.enabled);
        assert!(parsed.url_preview.show_raw_url);
        assert!(parsed.url_preview.show_site_badge);
        assert!(!parsed.providers["url_preview"].network);
    }
}
