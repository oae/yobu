use std::io::{self, Read};

use anyhow::{Context, Result, bail};
use regex::Regex;

use crate::{
    config::Config,
    model::CaptureRecord,
    security::{active_source, looks_sensitive, safe_local_file_uri},
};

pub fn read_capture(mime: &str, config: &Config) -> Result<Option<CaptureRecord>> {
    let Some(limit) = config.mime_limit(mime) else {
        return Ok(None);
    };
    let source = active_source();
    if config
        .capture
        .excluded_apps
        .iter()
        .any(|item| item.eq_ignore_ascii_case(&source.id))
    {
        return Ok(None);
    }

    let mut reader = io::stdin().lock().take((limit + 1) as u64);
    let mut bytes = Vec::with_capacity(limit.min(256 * 1024));
    reader
        .read_to_end(&mut bytes)
        .context("unable to stream clipboard data")?;
    let oversize = bytes.len() > limit;
    if oversize {
        return Ok(Some(CaptureRecord {
            mime: mime.into(),
            kind: "oversize".into(),
            title: "Large clipboard item".into(),
            preview: format!("{} · larger than {} MiB", mime, limit / 1024 / 1024),
            payload: None,
            size: bytes.len(),
            placeholder: true,
            sensitive: false,
            source,
        }));
    }
    if bytes.is_empty() {
        return Ok(None);
    }

    if mime.starts_with("text/") || mime == "UTF8_STRING" {
        let text = String::from_utf8(bytes.clone()).context("clipboard text is not valid UTF-8")?;
        let normalized = text.replace('\0', "");
        if normalized.trim().is_empty() {
            return Ok(None);
        }
        let (kind, title) = classify_text(normalized.trim(), mime);
        let preview = bounded_preview(&normalized, 1200);
        let sensitive = looks_sensitive(&normalized);
        let payload = normalized.into_bytes();
        let size = payload.len();
        return Ok(Some(CaptureRecord {
            mime: mime.into(),
            kind,
            title,
            preview,
            payload: Some(payload),
            size,
            placeholder: false,
            sensitive,
            source,
        }));
    }

    let kind = if mime.starts_with("image/") {
        let valid = match mime {
            "image/png" => bytes.starts_with(b"\x89PNG\r\n\x1a\n"),
            "image/jpeg" => bytes.starts_with(b"\xff\xd8\xff"),
            "image/webp" => bytes.len() >= 12 && &bytes[..4] == b"RIFF" && &bytes[8..12] == b"WEBP",
            _ => false,
        };
        if !valid {
            bail!("clipboard image signature does not match its MIME type");
        }
        "image"
    } else {
        bail!("unsupported clipboard MIME type")
    };
    let size = bytes.len();
    Ok(Some(CaptureRecord {
        mime: mime.into(),
        kind: kind.into(),
        title: "Image".into(),
        preview: format!("{} · {}", mime, human_size(bytes.len())),
        payload: Some(bytes),
        size,
        placeholder: false,
        sensitive: false,
        source,
    }))
}

fn classify_text(text: &str, mime: &str) -> (String, String) {
    if mime == "text/uri-list" {
        let first = text
            .lines()
            .find(|line| !line.starts_with('#'))
            .unwrap_or(text);
        let safe = safe_local_file_uri(first);
        return (
            "file".into(),
            if safe { "Local file" } else { "File reference" }.into(),
        );
    }
    if mime.contains("html") {
        return ("html".into(), "Rich text".into());
    }
    if text.starts_with("data:") {
        return ("data-url".into(), "Data URL (not decoded)".into());
    }
    if let Ok(url) = url::Url::parse(text)
        && matches!(url.scheme(), "http" | "https")
    {
        return ("url".into(), url.host_str().unwrap_or("Link").into());
    }
    let email = Regex::new(r"^[^\s@]+@[^\s@]+\.[^\s@]+$").expect("static email regex");
    if email.is_match(text) {
        return ("email".into(), "Email address".into());
    }
    let color = Regex::new(r"^#(?:[0-9a-fA-F]{3,4}|[0-9a-fA-F]{6}|[0-9a-fA-F]{8})$")
        .expect("static color regex");
    if color.is_match(text) {
        return ("color".into(), text.into());
    }
    let phone = Regex::new(r"^\+?[0-9][0-9 ()-]{6,19}$").expect("static phone regex");
    if phone.is_match(text) {
        return ("phone".into(), "Phone number".into());
    }
    let code_markers = [
        "fn ", "const ", "let ", "class ", "def ", "#!/", "{\n", ";\n",
    ];
    if text.lines().count() > 1 && code_markers.iter().any(|marker| text.contains(marker)) {
        return ("code".into(), "Code snippet".into());
    }
    let first = text.lines().next().unwrap_or("Text");
    ("text".into(), bounded_preview(first, 80))
}

fn bounded_preview(text: &str, max_chars: usize) -> String {
    let normalized = text.replace('\0', "");
    let mut chars = normalized.chars();
    let preview: String = chars.by_ref().take(max_chars).collect();
    if chars.next().is_some() {
        format!("{preview}…")
    } else {
        preview
    }
}

fn human_size(bytes: usize) -> String {
    if bytes >= 1024 * 1024 {
        format!("{:.1} MiB", bytes as f64 / 1024.0 / 1024.0)
    } else if bytes >= 1024 {
        format!("{:.1} KiB", bytes as f64 / 1024.0)
    } else {
        format!("{bytes} B")
    }
}

#[cfg(test)]
mod tests {
    use super::classify_text;

    #[test]
    fn classifies_without_fetching() {
        assert_eq!(
            classify_text("https://example.com/a", "text/plain").0,
            "url"
        );
        assert_eq!(classify_text("#aabbcc", "text/plain").0, "color");
        assert_eq!(
            classify_text("data:image/png;base64,AAAA", "text/plain").0,
            "data-url"
        );
    }
}
