use std::{
    fs,
    io::{BufRead, BufReader, Read, Write},
    os::unix::{
        fs::PermissionsExt,
        net::{UnixListener, UnixStream},
    },
    path::PathBuf,
    process::{Command, Stdio},
    sync::{Arc, Mutex, RwLock},
    thread,
    time::{Duration, UNIX_EPOCH},
};

use anyhow::{Context, Result, bail};

use crate::{
    code_detection::CodeDetector,
    config::{Config, runtime_dir},
    model::{Request, Response},
    store::Store,
};

pub struct Runtime {
    pub store: Mutex<Store>,
    pub code_detector: CodeDetector,
    pub thumbnail_lock: Mutex<()>,
    pub config: RwLock<Config>,
    pub vision: Arc<crate::vision::VisionScheduler>,
}

pub fn socket_path() -> PathBuf {
    runtime_dir().join("control.sock")
}

pub fn serve(runtime: Arc<Runtime>) -> Result<()> {
    crate::security::secure_dir(&runtime_dir())?;
    publish_generation()?;
    publish_preview_session()?;
    for cache_name in ["previews", "url-previews", "file-previews"] {
        let previews = runtime_dir().join(cache_name);
        if previews.exists() {
            fs::remove_dir_all(&previews).context("unable to clear stale preview cache")?;
        }
        crate::security::secure_dir(&previews)?;
    }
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
        Request::Query { query, limit } => {
            let result = runtime
                .store
                .lock()
                .unwrap()
                .query_clipboard(&query, limit)?;
            Ok(Response::ok(result))
        }
        Request::Action { id, action, value } => {
            let id: i64 = id.parse().context("invalid clipboard item ID")?;
            let mut store = runtime.store.lock().unwrap();
            match action.as_str() {
                "copy" => copy_item(&store, id, false)?,
                "paste" => copy_item(&store, id, runtime.config.read().unwrap().direct_paste)?,
                "open" => copy_and_open_url(&store, id)?,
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
            let config = runtime.config.read().unwrap().clone();
            let limit = config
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
            let mut record = crate::model::CaptureRecord::try_from(record)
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
            // Inference is local and bounded, but potentially slower than a SQL
            // write. Keep it outside the store lock so queries stay responsive.
            let classification = runtime.code_detector.classify(&mut record);
            let mut store = runtime.store.lock().unwrap();
            let id = store.insert(record, classification.as_ref(), &config)?;
            if config.vision.enabled
                && (config.vision.ocr_enabled || config.vision.object_detection_enabled)
                && let Some(id) = id
            {
                store.enqueue_vision(id, "capture", config.vision.analyze_local_image_files)?;
                runtime.vision.notify();
            }
            drop(store);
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
            let _thumbnail_guard = runtime.thumbnail_lock.lock().unwrap();
            let cached = fs::symlink_metadata(&path).ok().is_some_and(|metadata| {
                metadata.file_type().is_file()
                    && metadata.len() > 0
                    && metadata.len() <= 8 * 1024 * 1024
            });
            if !cached {
                let thumbnail = render_png_thumbnail(&bytes)?;
                let temporary = preview_dir.join(format!(".{id}-{}.tmp", rand::random::<u64>()));
                crate::security::write_private(&temporary, &thumbnail)?;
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
        Request::FilePreview { id } => {
            const MAX_FILE_PREVIEW_BYTES: u64 = 16 * 1024 * 1024;
            const MAX_TEXT_PREVIEW_BYTES: u64 = 256 * 1024;

            let id: i64 = id.parse().context("invalid clipboard item ID")?;
            let (mime, payload) = runtime
                .store
                .lock()
                .unwrap()
                .payload(id)?
                .context("item has no file reference payload")?;
            if mime != "text/uri-list" || payload.len() > 1024 * 1024 {
                bail!("item is not a bounded file reference");
            }
            let uri_list = std::str::from_utf8(&payload).context("file URI list is not UTF-8")?;
            let uris = uri_list
                .lines()
                .map(str::trim)
                .filter(|line| !line.is_empty() && !line.starts_with('#'))
                .collect::<Vec<_>>();
            if uris.len() != 1 {
                const MAX_COLLECTION_ENTRIES: usize = 64;
                let entry_kinds = uris
                    .iter()
                    .take(MAX_COLLECTION_ENTRIES)
                    .map(|uri| match crate::security::open_safe_local_uri(uri) {
                        Ok(crate::security::SafeLocalUri::Directory { .. }) => "directory",
                        Ok(crate::security::SafeLocalUri::RegularFile { .. }) => "file",
                        Err(_) => "unknown",
                    })
                    .collect::<Vec<_>>();
                let directory_count = entry_kinds
                    .iter()
                    .filter(|kind| **kind == "directory")
                    .count();
                let file_count = entry_kinds.iter().filter(|kind| **kind == "file").count();
                let unknown_count = entry_kinds.len() - directory_count - file_count;
                return Ok(Response::ok(serde_json::json!({
                    "previewKind": "collection",
                    "entryKinds": entry_kinds,
                    "directoryCount": directory_count,
                    "fileCount": file_count,
                    "unknownCount": unknown_count,
                    "inspectedCount": directory_count + file_count + unknown_count,
                    "total": uris.len()
                })));
            }

            let (file, path) = match crate::security::open_safe_local_uri(uris[0])? {
                crate::security::SafeLocalUri::Directory { .. } => {
                    return Ok(Response::ok(serde_json::json!({
                        "previewKind": "directory"
                    })));
                }
                crate::security::SafeLocalUri::RegularFile { file, path } => (file, path),
            };
            let metadata = file.metadata()?;
            let size = metadata.len();
            let read_limit = size.min(MAX_FILE_PREVIEW_BYTES);
            let mut bytes = Vec::with_capacity(read_limit as usize);
            file.take(MAX_FILE_PREVIEW_BYTES + 1)
                .read_to_end(&mut bytes)?;
            if size <= MAX_FILE_PREVIEW_BYTES && bytes.len() as u64 != size {
                bail!("file changed while generating its preview");
            }

            if size <= MAX_FILE_PREVIEW_BYTES
                && let Ok(format) = image::guess_format(&bytes)
                && matches!(
                    format,
                    image::ImageFormat::Png | image::ImageFormat::Jpeg | image::ImageFormat::WebP
                )
            {
                let modified = metadata
                    .modified()
                    .ok()
                    .and_then(|value| value.duration_since(UNIX_EPOCH).ok())
                    .map_or(0, |value| value.as_secs());
                let preview_dir = runtime_dir().join("file-previews");
                crate::security::secure_dir(&preview_dir)?;
                let preview_path = preview_dir.join(format!("{id}-{size}-{modified}.png"));
                let _thumbnail_guard = runtime.thumbnail_lock.lock().unwrap();
                let cached = fs::symlink_metadata(&preview_path)
                    .ok()
                    .is_some_and(|cached| {
                        cached.file_type().is_file()
                            && cached.len() > 0
                            && cached.len() <= 8 * 1024 * 1024
                    });
                let (width, height) = image_dimensions(&bytes, format)?;
                if !cached {
                    let thumbnail = render_image_thumbnail(&bytes, format)?;
                    let temporary =
                        preview_dir.join(format!(".{id}-{}.tmp", rand::random::<u64>()));
                    crate::security::write_private(&temporary, &thumbnail)?;
                    fs::rename(&temporary, &preview_path)
                        .context("unable to publish file preview atomically")?;
                }
                return Ok(Response::ok(serde_json::json!({
                    "previewKind": "image",
                    "path": preview_path,
                    "width": width,
                    "height": height,
                    "size": size
                })));
            }

            let mut sample_end = bytes.len().min(MAX_TEXT_PREVIEW_BYTES as usize);
            while sample_end > 0
                && sample_end < bytes.len()
                && bytes[sample_end] & 0b1100_0000 == 0b1000_0000
            {
                sample_end -= 1;
            }
            if let Ok(text) = std::str::from_utf8(&bytes[..sample_end])
                && !text.contains('\0')
                && !text.chars().any(|character| {
                    character.is_control() && !matches!(character, '\n' | '\r' | '\t')
                })
                && !crate::security::looks_sensitive(text)
            {
                let mut characters = text.chars();
                let mut excerpt = characters.by_ref().take(1_600).collect::<String>();
                if characters.next().is_some() {
                    excerpt.pop();
                    excerpt.push('…');
                }
                return Ok(Response::ok(serde_json::json!({
                    "previewKind": "text",
                    "excerpt": excerpt,
                    "size": size,
                    "name": path.file_name().and_then(|name| name.to_str())
                })));
            }

            Ok(Response::ok(serde_json::json!({
                "previewKind": "none",
                "size": size
            })))
        }
        Request::UrlSource { id } => {
            let id: i64 = id.parse().context("invalid clipboard item ID")?;
            let (mime, bytes) = runtime
                .store
                .lock()
                .unwrap()
                .payload(id)?
                .context("item has no URL payload")?;
            if !mime.starts_with("text/") || bytes.len() > 16 * 1024 {
                bail!("item is not a bounded URL");
            }
            let source = std::str::from_utf8(&bytes)
                .context("URL is not valid UTF-8")?
                .trim();
            let parsed = url::Url::parse(source).context("item is not a URL")?;
            if parsed.scheme() != "https" || parsed.host_str().is_none() {
                bail!("only HTTPS URL previews are supported");
            }
            Ok(Response::ok(serde_json::json!({"url": source})))
        }
        Request::SettingsGet => {
            let snapshot = Config::snapshot()?;
            let vision_status = runtime.store.lock().unwrap().vision_status()?;
            Ok(Response::ok(serde_json::json!({
                "config": snapshot.config,
                "defaults": Config::default(),
                "revision": snapshot.revision,
                "visionStatus": vision_status,
            })))
        }
        Request::SettingsUpdate {
            config,
            base_revision,
        } => {
            let revision = config.save(&base_revision)?;
            {
                let mut store = runtime.store.lock().unwrap();
                store.apply_retention(&config)?;
                if !config.vision.enabled
                    || (!config.vision.ocr_enabled && !config.vision.object_detection_enabled)
                {
                    store.cancel_queued_vision()?;
                }
            }
            *runtime.config.write().unwrap() = config;
            runtime.vision.notify();
            publish_generation()?;
            Ok(Response::ok(serde_json::json!({"revision": revision})))
        }
        Request::VisionDetails { id } => {
            let id: i64 = id.parse().context("invalid clipboard item ID")?;
            let details = runtime
                .store
                .lock()
                .unwrap()
                .vision_details(id)?
                .context("image analysis is unavailable")?;
            Ok(Response::ok(details))
        }
        Request::VisionCommand { action, id } => {
            let vision_config = runtime.config.read().unwrap().vision.clone();
            let mut store = runtime.store.lock().unwrap();
            let data = match action.as_str() {
                "status" => store.vision_status()?,
                "reindex" => {
                    let count =
                        store.enqueue_vision_history(vision_config.analyze_local_image_files)?;
                    serde_json::json!({"queued": count})
                }
                "cancel" => {
                    let count = store.cancel_bulk_vision()?;
                    serde_json::json!({"cancelled": count})
                }
                "reanalyze" => {
                    let id: i64 = id.context("missing clipboard item ID")?.parse()?;
                    let queued = store.enqueue_vision(
                        id,
                        "manual",
                        vision_config.analyze_local_image_files,
                    )?;
                    serde_json::json!({"queued": queued})
                }
                "clear" => {
                    let id = id.map(|id| id.parse()).transpose()?;
                    let removed = store.clear_vision(id)?;
                    serde_json::json!({"removed": removed})
                }
                _ => bail!("unsupported vision command"),
            };
            drop(store);
            runtime.vision.notify();
            publish_generation()?;
            Ok(Response::ok(data))
        }
        Request::VisionActivity { active } => {
            runtime.vision.set_interaction_active(active);
            Ok(Response::ok(serde_json::json!({"active": active})))
        }
        Request::Status => {
            let store = runtime.store.lock().unwrap();
            let mut status = store.stats()?;
            status["vision"] = store.vision_status()?;
            Ok(Response::ok(status))
        }
        Request::Shutdown => {
            thread::spawn(|| {
                thread::sleep(Duration::from_millis(30));
                std::process::exit(0);
            });
            Ok(Response::ok(serde_json::json!({"shutdown": true})))
        }
    }
}

pub(crate) fn publish_generation() -> Result<()> {
    let token = format!(
        "{}-{}\n",
        chrono::Utc::now().timestamp_micros(),
        rand::random::<u64>()
    );
    crate::security::write_private(&runtime_dir().join("generation"), token.as_bytes())
}

fn publish_preview_session() -> Result<()> {
    let token = format!("{:032x}\n", rand::random::<u128>());
    crate::security::write_private(&runtime_dir().join("preview-session"), token.as_bytes())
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

fn render_png_thumbnail(bytes: &[u8]) -> Result<Vec<u8>> {
    render_image_thumbnail(bytes, image::ImageFormat::Png)
}

fn image_dimensions(bytes: &[u8], format: image::ImageFormat) -> Result<(u32, u32)> {
    use std::io::Cursor;

    let dimensions = image::ImageReader::with_format(Cursor::new(bytes), format)
        .into_dimensions()
        .context("unable to read image preview dimensions")?;
    let pixels = u64::from(dimensions.0) * u64::from(dimensions.1);
    if dimensions.0 == 0
        || dimensions.1 == 0
        || dimensions.0 > 8_192
        || dimensions.1 > 8_192
        || pixels > 20_000_000
    {
        bail!("image preview dimensions exceed the safe bound");
    }
    Ok(dimensions)
}

fn render_image_thumbnail(bytes: &[u8], format: image::ImageFormat) -> Result<Vec<u8>> {
    use std::io::Cursor;

    image_dimensions(bytes, format)?;
    let decoded = image::load_from_memory_with_format(bytes, format)
        .context("unable to decode bounded image preview")?;
    let thumbnail = decoded.thumbnail(640, 480);
    let mut encoded = Cursor::new(Vec::new());
    thumbnail
        .write_to(&mut encoded, image::ImageFormat::Png)
        .context("unable to encode PNG thumbnail")?;
    Ok(encoded.into_inner())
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

fn copy_and_open_url(store: &Store, id: i64) -> Result<()> {
    let (mime, bytes) = store.payload(id)?.context("item has no URL payload")?;
    if !mime.starts_with("text/") || bytes.len() > 16 * 1024 {
        bail!("item is not a bounded URL");
    }
    let value = std::str::from_utf8(&bytes)
        .context("URL is not valid UTF-8")?
        .trim();
    let parsed = url::Url::parse(value).context("item is not a URL")?;
    if !matches!(parsed.scheme(), "http" | "https") || parsed.host_str().is_none() {
        bail!("only HTTP and HTTPS links can be opened");
    }
    copy_item(store, id, false)?;
    Command::new("xdg-open")
        .arg(parsed.as_str())
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .spawn()
        .context("unable to open URL with the default browser")?;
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
        ("text/uri-list", "text/uri-list"),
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
    use std::io::Cursor;

    use image::{DynamicImage, ImageFormat};

    use super::{render_png_thumbnail, validate_png_preview};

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

    #[test]
    fn cached_preview_is_a_small_thumbnail() {
        let source = DynamicImage::new_rgba8(2_000, 1_000);
        let mut encoded = Cursor::new(Vec::new());
        source.write_to(&mut encoded, ImageFormat::Png).unwrap();

        let thumbnail = render_png_thumbnail(&encoded.into_inner()).unwrap();
        let decoded = image::load_from_memory_with_format(&thumbnail, ImageFormat::Png).unwrap();
        assert_eq!((decoded.width(), decoded.height()), (640, 320));
    }
}
