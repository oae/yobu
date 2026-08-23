use std::{
    fs,
    io::{BufRead, BufReader, Read, Write},
    os::unix::{
        fs::PermissionsExt,
        net::{UnixListener, UnixStream},
    },
    path::PathBuf,
    process::{Command, Stdio},
    sync::{Arc, Mutex},
    thread,
    time::Duration,
};

use anyhow::{Context, Result, bail};

use crate::{
    config::{Config, runtime_dir},
    model::{Request, Response},
    providers::applications::Applications,
    store::Store,
};

pub struct Runtime {
    pub store: Mutex<Store>,
    pub applications: Applications,
    pub config: Config,
}

pub fn socket_path() -> PathBuf {
    runtime_dir().join("control.sock")
}

pub fn serve(runtime: Arc<Runtime>) -> Result<()> {
    crate::security::secure_dir(&runtime_dir())?;
    publish_generation()?;
    let previews = runtime_dir().join("previews");
    if previews.exists() {
        fs::remove_dir_all(&previews).context("unable to clear stale thumbnail cache")?;
    }
    crate::security::secure_dir(&previews)?;
    let socket = socket_path();
    if socket.exists() {
        match UnixStream::connect(&socket) {
            Ok(_) => bail!("Yobu daemon is already running"),
            Err(_) => fs::remove_file(&socket)?,
        }
    }
    let listener = UnixListener::bind(&socket)?;
    fs::set_permissions(&socket, fs::Permissions::from_mode(0o600))?;
    for stream in listener.incoming() {
        match stream {
            Ok(stream) => {
                let runtime = Arc::clone(&runtime);
                thread::spawn(move || {
                    if let Err(error) = handle_client(stream, &runtime) {
                        let broken_pipe = error.chain().any(|cause| {
                            cause
                                .downcast_ref::<std::io::Error>()
                                .is_some_and(|io| io.kind() == std::io::ErrorKind::BrokenPipe)
                        });
                        if !broken_pipe {
                            eprintln!("yobu: control request failed: {error:#}");
                        }
                    }
                });
            }
            Err(error) => eprintln!("yobu: socket accept failed: {error}"),
        }
    }
    Ok(())
}

pub fn request(request: &Request) -> Result<Response> {
    let mut stream = UnixStream::connect(socket_path()).context("Yobu daemon is not running")?;
    stream.set_read_timeout(Some(Duration::from_secs(3)))?;
    serde_json::to_writer(&mut stream, request)?;
    stream.write_all(b"\n")?;
    let mut response = String::new();
    BufReader::new(stream).read_line(&mut response)?;
    serde_json::from_str(&response).context("invalid response from Yobu daemon")
}

fn handle_client(mut stream: UnixStream, runtime: &Runtime) -> Result<()> {
    let mut line = String::new();
    BufReader::new(stream.try_clone()?)
        .take(48 * 1024 * 1024)
        .read_line(&mut line)?;
    let response = match serde_json::from_str::<Request>(&line) {
        Ok(request) => {
            dispatch(request, runtime).unwrap_or_else(|error| Response::error(format!("{error:#}")))
        }
        Err(error) => Response::error(format!("invalid request: {error}")),
    };
    serde_json::to_writer(&mut stream, &response)?;
    stream.write_all(b"\n")?;
    Ok(())
}

fn dispatch(request: Request, runtime: &Runtime) -> Result<Response> {
    match request {
        Request::Query {
            provider,
            query,
            limit,
        } => {
            let result = match provider.as_str() {
                "clipboard" => runtime
                    .store
                    .lock()
                    .unwrap()
                    .query_clipboard(&query, limit)?,
                "applications" => runtime.applications.query(&query, limit),
                "all" => {
                    let mut clipboard = runtime
                        .store
                        .lock()
                        .unwrap()
                        .query_clipboard(&query, limit)?;
                    let applications = runtime.applications.query(&query, limit);
                    clipboard.items.extend(applications.items);
                    clipboard.items.truncate(limit);
                    clipboard.provider = "all".into();
                    clipboard
                }
                _ => bail!("unknown provider"),
            };
            Ok(Response::ok(result))
        }
        Request::Action {
            provider,
            id,
            action,
            value,
        } => {
            if provider == "applications" {
                if action != "launch" {
                    bail!("unsupported application action")
                }
                runtime.applications.launch(&id)?;
                return Ok(Response::ok(serde_json::json!({"activated": id})));
            }
            if provider != "clipboard" {
                bail!("unknown provider")
            }
            let id: i64 = id.parse().context("invalid clipboard item ID")?;
            let mut store = runtime.store.lock().unwrap();
            match action.as_str() {
                "copy" => copy_item(&store, id, false)?,
                "paste" => copy_item(&store, id, runtime.config.direct_paste)?,
                "favorite" => store.set_favorite(id, true)?,
                "unfavorite" => store.set_favorite(id, false)?,
                "rename" => store.rename(id, value.as_deref().context("missing title")?)?,
                "delete" => store.delete(id)?,
                "clear" => {
                    store.clear_unpinned()?;
                }
                _ => bail!("unsupported clipboard action"),
            }
            publish_generation()?;
            Ok(Response::ok(
                serde_json::json!({"activated": id, "action": action}),
            ))
        }
        Request::Ingest { record } => {
            let limit = runtime
                .config
                .mime_limit(&record.mime)
                .context("capture MIME type is disabled")?;
            if record.mime.len() > 128
                || record.kind.len() > 32
                || record.title.chars().count() > 200
                || record.preview.chars().count() > 1_200
                || record.source.id.len() > 128
                || record.source.name.chars().count() > 128
                || record.source.icon.len() > 256
                || record
                    .payload_base64
                    .as_ref()
                    .is_some_and(|payload| payload.len() > (limit.div_ceil(3) * 4 + 4))
            {
                bail!("capture metadata or payload exceeds its bound");
            }
            let record = crate::model::CaptureRecord::try_from(record)
                .context("invalid capture payload encoding")?;
            if record.placeholder {
                if record.payload.is_some() || record.size <= limit {
                    bail!("invalid oversized placeholder");
                }
            } else if record
                .payload
                .as_ref()
                .is_none_or(|payload| payload.len() != record.size || payload.len() > limit)
            {
                bail!("capture size does not match its payload");
            }
            let id = runtime
                .store
                .lock()
                .unwrap()
                .insert(record, &runtime.config)?;
            publish_generation()?;
            Ok(Response::ok(serde_json::json!({"id": id})))
        }
        Request::Thumbnail { id } => {
            let id: i64 = id.parse().context("invalid clipboard item ID")?;
            let (mime, bytes) = runtime
                .store
                .lock()
                .unwrap()
                .payload(id)?
                .context("item has no previewable payload")?;
            if mime != "image/png" {
                bail!("thumbnail format is not supported")
            }
            let (width, height) = validate_png_preview(&bytes)?;
            let preview_dir = runtime_dir().join("previews");
            crate::security::secure_dir(&preview_dir)?;
            let path = preview_dir.join(format!("{id}.png"));
            let cached = fs::symlink_metadata(&path).ok().is_some_and(|metadata| {
                metadata.file_type().is_file() && metadata.len() == bytes.len() as u64
            });
            if !cached {
                let temporary = preview_dir.join(format!(".{id}-{}.tmp", rand::random::<u64>()));
                crate::security::write_private(&temporary, &bytes)?;
                fs::rename(&temporary, &path).context("unable to publish thumbnail atomically")?;
            }
            Ok(Response::ok(serde_json::json!({
                "path": path,
                "width": width,
                "height": height,
                "mime": mime,
                "size": bytes.len()
            })))
        }
        Request::Status => Ok(Response::ok(runtime.store.lock().unwrap().stats()?)),
        Request::Shutdown => {
            thread::spawn(|| {
                thread::sleep(Duration::from_millis(30));
                std::process::exit(0);
            });
            Ok(Response::ok(serde_json::json!({"shutdown": true})))
        }
    }
}

fn publish_generation() -> Result<()> {
    let token = format!(
        "{}-{}\n",
        chrono::Utc::now().timestamp_micros(),
        rand::random::<u64>()
    );
    crate::security::write_private(&runtime_dir().join("generation"), token.as_bytes())
}

fn validate_png_preview(bytes: &[u8]) -> Result<(u32, u32)> {
    const PNG_SIGNATURE: &[u8; 8] = b"\x89PNG\r\n\x1a\n";
    if bytes.len() < 24 || &bytes[..8] != PNG_SIGNATURE || &bytes[12..16] != b"IHDR" {
        bail!("invalid PNG preview")
    }
    let width = u32::from_be_bytes(bytes[16..20].try_into().unwrap());
    let height = u32::from_be_bytes(bytes[20..24].try_into().unwrap());
    let pixels = u64::from(width) * u64::from(height);
    if width == 0 || height == 0 || width > 8_192 || height > 8_192 || pixels > 20_000_000 {
        bail!("PNG preview dimensions exceed the safe bound")
    }
    Ok((width, height))
}

fn copy_item(store: &Store, id: i64, paste: bool) -> Result<()> {
    let (mime, bytes) = store
        .payload(id)?
        .context("item has no pasteable payload")?;
    let mut child = Command::new("wl-copy")
        .args(["--type", &mime])
        .stdin(Stdio::piped())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .context("unable to start wl-copy")?;
    child
        .stdin
        .take()
        .context("wl-copy stdin unavailable")?
        .write_all(&bytes)?;
    let status = child.wait()?;
    if !status.success() {
        bail!("wl-copy failed")
    }
    if paste {
        restore_focus_and_paste()?;
    }
    Ok(())
}

fn restore_focus_and_paste() -> Result<()> {
    let focus_path = runtime_dir().join("previous-focus");
    let address = fs::read_to_string(&focus_path).context("previous focus is unavailable")?;
    let address = address.trim();
    if !address.starts_with("0x") || !address[2..].bytes().all(|byte| byte.is_ascii_hexdigit()) {
        bail!("previous focus token is invalid");
    }
    let status = Command::new("hyprctl")
        .args(["dispatch", "focuswindow", &format!("address:{address}")])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()?;
    if !status.success() {
        bail!("unable to restore focus")
    }
    thread::sleep(Duration::from_millis(35));
    let status = Command::new("ydotool")
        .args(["key", "29:1", "47:1", "47:0", "29:0"])
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()?;
    if !status.success() {
        bail!("ydotool paste failed")
    }
    Ok(())
}

pub fn spawn_capture_watchers(executable: &std::path::Path) -> Vec<std::process::Child> {
    [
        ("text", "text/plain;charset=utf-8"),
        ("image/png", "image/png"),
    ]
    .into_iter()
    .filter_map(|(requested, recorded)| {
        Command::new("wl-paste")
            .args(["--no-newline", "--type", requested, "--watch"])
            .arg(executable)
            .args(["ingest", "--mime", recorded])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::inherit())
            .spawn()
            .ok()
    })
    .collect()
}

#[cfg(test)]
mod tests {
    use super::validate_png_preview;

    fn png_header(width: u32, height: u32) -> Vec<u8> {
        let mut bytes = b"\x89PNG\r\n\x1a\n\0\0\0\rIHDR".to_vec();
        bytes.extend(width.to_be_bytes());
        bytes.extend(height.to_be_bytes());
        bytes
    }

    #[test]
    fn bounds_png_preview_dimensions() {
        assert_eq!(
            validate_png_preview(&png_header(5_120, 2_160)).unwrap(),
            (5_120, 2_160)
        );
        assert!(validate_png_preview(&png_header(20_000, 20_000)).is_err());
        assert!(validate_png_preview(b"not a png").is_err());
    }
}
