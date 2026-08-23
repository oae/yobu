use std::{
    fs,
    os::unix::fs::OpenOptionsExt,
    path::{Component, Path, PathBuf},
    process::Command,
};

use anyhow::{Context, Result, bail};
use serde::Deserialize;

use crate::model::SourceApp;

pub fn database_key() -> Result<[u8; 32]> {
    let entry = keyring::Entry::new("dev.yobu.database", "sqlcipher")
        .context("Secret Service is unavailable")?;
    match entry.get_secret() {
        Ok(secret) if secret.len() == 32 => {
            let mut key = [0_u8; 32];
            key.copy_from_slice(&secret);
            Ok(key)
        }
        Ok(_) => bail!("Secret Service returned a malformed Yobu database key"),
        Err(keyring::Error::NoEntry) => {
            let key: [u8; 32] = rand::random();
            entry
                .set_secret(&key)
                .context("unable to store the Yobu database key")?;
            Ok(key)
        }
        Err(error) => Err(error).context("unable to read the Yobu database key"),
    }
}

#[derive(Deserialize)]
struct HyprWindow {
    class: Option<String>,
    #[serde(rename = "initialClass")]
    initial_class: Option<String>,
}

pub fn active_source() -> SourceApp {
    let output = Command::new("hyprctl")
        .args(["activewindow", "-j"])
        .output();
    let Ok(output) = output else {
        return SourceApp::default();
    };
    let Ok(window) = serde_json::from_slice::<HyprWindow>(&output.stdout) else {
        return SourceApp::default();
    };
    let raw_id = window
        .class
        .filter(|value| !value.is_empty())
        .or(window.initial_class)
        .unwrap_or_else(|| "unknown".into());
    let id = sanitize_identifier(&raw_id);
    SourceApp {
        name: friendly_app_name(&id),
        icon: source_icon(&id, &id.to_lowercase()),
        id,
        confidence: 0.75,
    }
}

pub fn source_icon(id: &str, fallback: &str) -> String {
    match id.to_ascii_lowercase().as_str() {
        "zen" | "zen-browser" => "zen-browser".into(),
        "com.mitchellh.ghostty" | "ghostty" => "com.mitchellh.ghostty".into(),
        "code" | "visual-studio-code" => "visual-studio-code".into(),
        "vesktop" => "vesktop".into(),
        "spotify" => "spotify".into(),
        "1password" => "1password".into(),
        _ if fallback.is_empty() => "application-x-executable".into(),
        _ => fallback.into(),
    }
}

fn sanitize_identifier(raw: &str) -> String {
    let sanitized = raw
        .chars()
        .filter(|character| {
            character.is_ascii_alphanumeric() || matches!(character, '.' | '-' | '_')
        })
        .take(128)
        .collect::<String>();
    if sanitized.is_empty() {
        "unknown".into()
    } else {
        sanitized
    }
}

fn friendly_app_name(id: &str) -> String {
    match id.to_ascii_lowercase().as_str() {
        "zen" | "zen-browser" => "Zen Browser".into(),
        "com.mitchellh.ghostty" => "Ghostty".into(),
        "code" | "visual-studio-code" => "Visual Studio Code".into(),
        "vesktop" => "Vesktop".into(),
        "spotify" => "Spotify".into(),
        "1password" => "1Password".into(),
        other => other
            .split(['.', '-', '_'])
            .filter(|part| !part.is_empty())
            .map(|part| {
                let mut chars = part.chars();
                chars
                    .next()
                    .map(|first| first.to_uppercase().collect::<String>() + chars.as_str())
                    .unwrap_or_default()
            })
            .collect::<Vec<_>>()
            .join(" "),
    }
}

pub fn secure_dir(path: &Path) -> Result<()> {
    fs::create_dir_all(path)?;
    let permissions = std::os::unix::fs::PermissionsExt::from_mode(0o700);
    fs::set_permissions(path, permissions)?;
    Ok(())
}

pub fn write_private(path: &Path, contents: &[u8]) -> Result<()> {
    let parent = path.parent().context("private path has no parent")?;
    secure_dir(parent)?;
    let mut options = fs::OpenOptions::new();
    options
        .create(true)
        .truncate(true)
        .write(true)
        .mode(0o600)
        .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC);
    std::io::Write::write_all(&mut options.open(path)?, contents)?;
    Ok(())
}

pub fn looks_sensitive(text: &str) -> bool {
    let sample = text.chars().take(16 * 1024).collect::<String>();
    let patterns = [
        "-----BEGIN PRIVATE KEY-----",
        "-----BEGIN OPENSSH PRIVATE KEY-----",
        "AKIA",
        "ghp_",
        "github_pat_",
        "sk-proj-",
    ];
    patterns.iter().any(|needle| sample.contains(needle))
}

pub fn safe_local_file_uri(uri: &str) -> bool {
    let Ok(parsed) = url::Url::parse(uri) else {
        return false;
    };
    if parsed.scheme() != "file" || parsed.host_str().is_some_and(|host| !host.is_empty()) {
        return false;
    }
    let Ok(path) = parsed.to_file_path() else {
        return false;
    };
    if path
        .components()
        .any(|component| matches!(component, Component::ParentDir))
        || !is_local_mount(&path)
    {
        return false;
    }
    let Ok(metadata) = fs::symlink_metadata(&path) else {
        return false;
    };
    if metadata.file_type().is_symlink() || !metadata.file_type().is_file() {
        return false;
    }
    fs::OpenOptions::new()
        .read(true)
        .custom_flags(libc::O_NOFOLLOW | libc::O_CLOEXEC)
        .open(path)
        .is_ok()
}

fn is_local_mount(path: &Path) -> bool {
    let Ok(mountinfo) = fs::read_to_string("/proc/self/mountinfo") else {
        return false;
    };
    let mut best: Option<(usize, String)> = None;
    for line in mountinfo.lines() {
        let Some((before, after)) = line.split_once(" - ") else {
            continue;
        };
        let Some(encoded_mount) = before.split_whitespace().nth(4) else {
            continue;
        };
        let Some(filesystem) = after.split_whitespace().next() else {
            continue;
        };
        let mount = PathBuf::from(
            encoded_mount
                .replace("\\040", " ")
                .replace("\\011", "\t")
                .replace("\\012", "\n")
                .replace("\\134", "\\"),
        );
        if path.starts_with(&mount) {
            let depth = mount.components().count();
            if best.as_ref().is_none_or(|(current, _)| depth > *current) {
                best = Some((depth, filesystem.to_string()));
            }
        }
    }
    let Some((_, filesystem)) = best else {
        return false;
    };
    !matches!(
        filesystem.as_str(),
        "9p" | "afs"
            | "autofs"
            | "ceph"
            | "cifs"
            | "davfs"
            | "fuse"
            | "gfs"
            | "gfs2"
            | "glusterfs"
            | "lustre"
            | "ncpfs"
            | "nfs"
            | "nfs4"
            | "ocfs2"
            | "smb3"
            | "sshfs"
    ) && !filesystem.starts_with("fuse.")
}

#[cfg(test)]
mod tests {
    use std::{fs, os::unix::fs::symlink};

    use super::{source_icon, write_private};

    #[test]
    fn normalizes_known_source_icons() {
        assert_eq!(source_icon("zen", "zen"), "zen-browser");
        assert_eq!(
            source_icon("com.mitchellh.ghostty", "com.mitchellh.ghostty"),
            "com.mitchellh.ghostty"
        );
        assert_eq!(source_icon("custom-app", "custom-icon"), "custom-icon");
    }

    #[test]
    fn private_write_refuses_symlink_target() {
        let directory = tempfile::tempdir().unwrap();
        let target = directory.path().join("target");
        let link = directory.path().join("link");
        fs::write(&target, b"original").unwrap();
        symlink(&target, &link).unwrap();

        assert!(write_private(&link, b"replacement").is_err());
        assert_eq!(fs::read(target).unwrap(), b"original");
    }
}
