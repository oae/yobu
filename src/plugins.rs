use std::{
    env, fs,
    io::{Read, Write},
    os::unix::{fs::MetadataExt, process::CommandExt},
    path::{Path, PathBuf},
    process::{Command, Stdio},
    thread,
    time::{Duration, Instant},
};

use anyhow::{Context, Result, bail};
use serde::{Deserialize, Serialize};

use crate::config::home_dir;

const MAX_MANIFEST_BYTES: u64 = 64 * 1024;
const KNOWN_CAPABILITIES: &[&str] = &["query", "activate", "theme.read", "clipboard.metadata"];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct Manifest {
    pub schema: u32,
    pub id: String,
    pub name: String,
    pub version: String,
    pub executable: String,
    #[serde(default)]
    pub capabilities: Vec<String>,
    #[serde(default)]
    pub filesystem: Vec<String>,
}

pub fn discover() -> Vec<(PathBuf, Manifest)> {
    plugin_roots()
        .into_iter()
        .filter_map(|root| fs::read_dir(root).ok())
        .flatten()
        .filter_map(Result::ok)
        .filter_map(|entry| {
            let directory = entry.path();
            load_manifest(&directory.join("manifest.json"))
                .ok()
                .map(|manifest| (directory, manifest))
        })
        .collect()
}

pub fn load_manifest(path: &Path) -> Result<Manifest> {
    let metadata = fs::symlink_metadata(path)?;
    if !metadata.file_type().is_file()
        || metadata.len() > MAX_MANIFEST_BYTES
        || metadata.uid() != unsafe { libc::geteuid() }
        || metadata.mode() & 0o022 != 0
    {
        bail!("invalid plugin manifest type or size");
    }
    let manifest: Manifest = serde_json::from_slice(&fs::read(path)?)?;
    if manifest.schema != 1
        || !is_valid_id(&manifest.id)
        || manifest.name.chars().count() > 80
        || manifest.version.chars().count() > 40
        || Path::new(&manifest.executable).is_absolute()
        || manifest.executable.contains("..")
    {
        bail!("invalid plugin manifest fields");
    }
    for capability in &manifest.capabilities {
        if !KNOWN_CAPABILITIES.contains(&capability.as_str()) {
            bail!("unknown plugin capability: {capability}");
        }
    }
    Ok(manifest)
}

pub fn sandbox_command(directory: &Path, manifest: &Manifest) -> Result<Command> {
    let directory_metadata = fs::symlink_metadata(directory)?;
    if !directory_metadata.file_type().is_dir()
        || directory_metadata.uid() != unsafe { libc::geteuid() }
        || directory_metadata.mode() & 0o022 != 0
    {
        bail!("plugin directory must be a private user-owned directory");
    }
    let executable = directory.join(&manifest.executable);
    let metadata = fs::symlink_metadata(&executable).context("plugin executable is missing")?;
    if !metadata.file_type().is_file()
        || metadata.uid() != unsafe { libc::geteuid() }
        || metadata.mode() & 0o111 == 0
        || metadata.mode() & 0o022 != 0
    {
        bail!("plugin executable must be a user-owned regular file");
    }
    let mut command = Command::new("bwrap");
    command.args([
        "--die-with-parent",
        "--new-session",
        "--unshare-all",
        "--clearenv",
        "--setenv",
        "PATH",
        "/usr/bin",
        "--ro-bind",
        "/usr",
        "/usr",
        "--proc",
        "/proc",
        "--dev",
        "/dev",
        "--tmpfs",
        "/tmp",
        "--ro-bind",
    ]);
    command.arg(directory).arg("/plugin");
    if !manifest.filesystem.is_empty() {
        bail!("plugin filesystem grants require an explicit user policy");
    }
    command.arg(format!("/plugin/{}", manifest.executable));
    command
        .stdin(Stdio::piped())
        .stdout(Stdio::piped())
        .stderr(Stdio::null());
    // SAFETY: `setrlimit` is async-signal-safe and the closure performs no
    // allocation or locking between fork and exec.
    unsafe {
        command.pre_exec(|| {
            let limits = [
                (libc::RLIMIT_AS, 256 * 1024 * 1024),
                (libc::RLIMIT_CPU, 2),
                (libc::RLIMIT_FSIZE, 2 * 1024 * 1024),
                (libc::RLIMIT_NOFILE, 64),
                (libc::RLIMIT_NPROC, 32),
                (libc::RLIMIT_CORE, 0),
            ];
            for (resource, value) in limits {
                let limit = libc::rlimit {
                    rlim_cur: value,
                    rlim_max: value,
                };
                if libc::setrlimit(resource, &limit) != 0 {
                    return Err(std::io::Error::last_os_error());
                }
            }
            Ok(())
        });
    }
    Ok(command)
}

pub fn call(id: &str, method: &str, params: serde_json::Value) -> Result<serde_json::Value> {
    let (directory, manifest) = discover()
        .into_iter()
        .find(|(_, manifest)| manifest.id == id)
        .context("plugin not found")?;
    let required = match method {
        "provider.initialize" | "provider.search" => "query",
        "provider.actions" | "provider.activate" => "activate",
        _ => bail!("plugin method is not allowed"),
    };
    if !manifest.capabilities.iter().any(|item| item == required) {
        bail!("plugin did not declare the required capability");
    }
    let request = serde_json::json!({
        "jsonrpc": "2.0",
        "id": 1,
        "method": method,
        "params": params,
    });
    let encoded = serde_json::to_vec(&request)?;
    if encoded.len() > 64 * 1024 {
        bail!("plugin request exceeds 64 KiB");
    }
    let mut child = sandbox_command(&directory, &manifest)?.spawn()?;
    child
        .stdin
        .take()
        .context("plugin stdin is unavailable")?
        .write_all(&[encoded, b"\n".to_vec()].concat())?;
    let stdout = child
        .stdout
        .take()
        .context("plugin stdout is unavailable")?;
    let reader = thread::spawn(move || {
        let mut output = Vec::new();
        stdout
            .take(1024 * 1024 + 1)
            .read_to_end(&mut output)
            .map(|_| output)
    });
    let deadline = Instant::now() + Duration::from_secs(2);
    loop {
        if let Some(status) = child.try_wait()? {
            if !status.success() {
                bail!("plugin exited unsuccessfully");
            }
            break;
        }
        if Instant::now() >= deadline {
            let _ = child.kill();
            let _ = child.wait();
            bail!("plugin request timed out");
        }
        thread::sleep(Duration::from_millis(10));
    }
    let output = reader
        .join()
        .map_err(|_| anyhow::anyhow!("plugin reader failed"))??;
    if output.len() > 1024 * 1024 {
        bail!("plugin response exceeds 1 MiB");
    }
    let response: serde_json::Value = serde_json::from_slice(&output)?;
    if response.get("jsonrpc").and_then(serde_json::Value::as_str) != Some("2.0")
        || response.get("id").and_then(serde_json::Value::as_i64) != Some(1)
    {
        bail!("invalid plugin JSON-RPC response");
    }
    if let Some(error) = response.get("error") {
        bail!("plugin returned an error: {error}");
    }
    Ok(response
        .get("result")
        .cloned()
        .unwrap_or(serde_json::Value::Null))
}

fn is_valid_id(id: &str) -> bool {
    !id.is_empty()
        && id.len() <= 128
        && id.contains('.')
        && id
            .bytes()
            .all(|byte| byte.is_ascii_alphanumeric() || matches!(byte, b'.' | b'-' | b'_'))
}

fn plugin_roots() -> Vec<PathBuf> {
    let data_home = env::var_os("XDG_DATA_HOME")
        .map(PathBuf::from)
        .unwrap_or_else(|| home_dir().join(".local/share"));
    vec![
        data_home.join("yobu/plugins"),
        PathBuf::from("/usr/share/yobu/plugins"),
    ]
}

#[cfg(test)]
mod tests {
    use super::is_valid_id;

    #[test]
    fn validates_plugin_ids() {
        assert!(is_valid_id("dev.yobu.commands"));
        assert!(!is_valid_id("../escape"));
    }
}
