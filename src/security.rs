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
    let desktop = crate::desktop_identity::identity_for_window_class(&id);
    SourceApp {
        name: desktop
            .as_ref()
            .map(|identity| identity.name.clone())
            .unwrap_or_else(|| friendly_app_name(&id)),
        icon: desktop
            .map(|identity| identity.icon)
            .unwrap_or_else(|| id.to_lowercase()),
        id,
        confidence: 0.75,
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
    open_safe_local_uri(uri).is_ok()
}

pub enum SafeLocalUri {
    RegularFile { file: fs::File, path: PathBuf },
    Directory { _handle: fs::File },
}

pub fn open_safe_local_uri(uri: &str) -> Result<SafeLocalUri> {
    let Ok(parsed) = url::Url::parse(uri) else {
        bail!("invalid local file URI");
    };
    if parsed.scheme() != "file" || parsed.host_str().is_some_and(|host| !host.is_empty()) {
        bail!("only hostless local file URIs are allowed");
    }
    let Ok(path) = parsed.to_file_path() else {
        bail!("file URI cannot be converted to a local path");
    };
    if path
        .components()
        .any(|component| matches!(component, Component::ParentDir))
        || !is_local_mount(&path)
    {
        bail!("file is outside the local preview boundary");
    }
    let metadata = fs::symlink_metadata(&path).context("unable to inspect local file")?;
    if metadata.file_type().is_symlink()
        || (!metadata.file_type().is_file() && !metadata.file_type().is_dir())
    {
        bail!("file preview target must be a regular file or directory");
    }
    let mut options = fs::OpenOptions::new();
    options.read(true).custom_flags(
        libc::O_NOFOLLOW
            | libc::O_CLOEXEC
            | if metadata.file_type().is_dir() {
                libc::O_DIRECTORY
            } else {
                0
            },
    );
    let handle = options
        .open(&path)
        .context("unable to open local preview target safely")?;
    let opened_type = handle.metadata()?.file_type();
    if metadata.file_type().is_dir() {
        if !opened_type.is_dir() {
            bail!("opened preview target changed type");
        }
        return Ok(SafeLocalUri::Directory { _handle: handle });
    }
    if !opened_type.is_file() {
        bail!("opened preview target changed type");
    }
    Ok(SafeLocalUri::RegularFile { file: handle, path })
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

    use super::{SafeLocalUri, open_safe_local_uri, write_private};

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

    #[test]
    fn local_uri_distinguishes_regular_files_and_directories() {
        let directory = tempfile::tempdir().unwrap();
        let file = directory.path().join("sample");
        let link = directory.path().join("link");
        fs::write(&file, b"preview").unwrap();
        symlink(directory.path(), &link).unwrap();

        let file_uri = url::Url::from_file_path(&file).unwrap();
        let directory_uri = url::Url::from_directory_path(directory.path()).unwrap();
        let link_uri = url::Url::from_file_path(&link).unwrap();

        assert!(matches!(
            open_safe_local_uri(file_uri.as_str()).unwrap(),
            SafeLocalUri::RegularFile { .. }
        ));
        assert!(matches!(
            open_safe_local_uri(directory_uri.as_str()).unwrap(),
            SafeLocalUri::Directory { .. }
        ));
        assert!(open_safe_local_uri(link_uri.as_str()).is_err());
    }
}
