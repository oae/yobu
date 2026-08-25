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
    } else if config.capture.unknown_binary {
        "unknown"
    } else {
        bail!("unsupported clipboard MIME type")
    };
    let size = bytes.len();
    Ok(Some(CaptureRecord {
        mime: mime.into(),
        kind: kind.into(),
        title: if kind == "image" {
            "Image".into()
        } else {
            "Binary clipboard item".into()
        },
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
    if is_emoji_text(text) {
        return ("emoji".into(), "Emoji".into());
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
    if looks_like_code(text) {
        return ("code".into(), "Code snippet".into());
    }
    let first = text.lines().next().unwrap_or("Text");
    ("text".into(), bounded_preview(first, 80))
}

fn looks_like_code(text: &str) -> bool {
    if serde_json::from_str::<serde_json::Value>(text)
        .is_ok_and(|value| value.is_array() || value.is_object())
    {
        return true;
    }
    let multiline_markers = [
        "fn ", "const ", "let ", "class ", "def ", "#!/", "{\n", ";\n",
    ];
    if text.lines().count() > 1 && multiline_markers.iter().any(|marker| text.contains(marker)) {
        return true;
    }

    [
        r"^\s*(?:pub\s+)?fn\s+[A-Za-z_]\w*\s*\([^)]*\).*[{}]\s*$",
        r"^\s*(?:func|function)\s+[$A-Za-z_]\w*\s*\([^)]*\).*[{}]\s*$",
        r"^\s*def\s+[A-Za-z_]\w*\s*\([^)]*\)\s*(?:->[^:]+)?\s*:\s*$",
        r"^\s*(?:const|let|var)\s+[$A-Za-z_]\w*\s*=.*(?:;|=>|[{}])\s*$",
        r"(?i)^\s*select\s+.+\s+from\s+.+;?\s*$",
        r"^\s*#!\s*/(?:usr/)?bin/(?:env\s+)?[A-Za-z0-9_.+-]+\s*$",
    ]
    .iter()
    .any(|pattern| {
        Regex::new(pattern)
            .expect("static code regex")
            .is_match(text)
    })
}

fn is_emoji_text(text: &str) -> bool {
    let mut has_emoji = false;
    let mut has_keycap_base = false;
    let mut has_keycap = false;
    let mut count = 0;

    for character in text.chars() {
        count += 1;
        if count > 64 || character.is_whitespace() {
            return false;
        }
        let code = character as u32;
        if is_emoji_base(code) {
            has_emoji = true;
        } else if matches!(character, '#' | '*' | '0'..='9') {
            has_keycap_base = true;
        } else if code == 0x20e3 {
            has_keycap = true;
        } else if !matches!(code, 0x200d | 0xfe0e | 0xfe0f | 0x1f3fb..=0x1f3ff) {
            return false;
        }
    }

    count > 0 && (has_emoji || (has_keycap_base && has_keycap))
}

fn is_emoji_base(code: u32) -> bool {
    matches!(
        code,
        0x00a9
            | 0x00ae
            | 0x203c
            | 0x2049
            | 0x2122
            | 0x2139
            | 0x2194..=0x21ff
            | 0x2300..=0x23ff
            | 0x25aa..=0x25ff
            | 0x2600..=0x27bf
            | 0x2b00..=0x2bff
            | 0x1f000..=0x1faff
    )
}

fn bounded_preview(text: &str, max_chars: usize) -> String {
    let normalized = text.replace('\0', "");
    if max_chars == 0 {
        return String::new();
    }
    let mut chars = normalized.chars();
    let mut preview: String = chars.by_ref().take(max_chars).collect();
    if chars.next().is_some() {
        preview.pop();
        preview.push('…');
    }
    preview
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
    use super::{bounded_preview, classify_text};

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
        assert_eq!(classify_text("😀", "text/plain").0, "emoji");
        assert_eq!(classify_text("👨‍👩‍👧‍👦", "text/plain").0, "emoji");
        assert_eq!(classify_text("🇹🇷", "text/plain").0, "emoji");
        assert_eq!(classify_text("hello 😀", "text/plain").0, "text");
        assert_eq!(classify_text("1", "text/plain").0, "text");
        assert_eq!(classify_text("file:///tmp/a", "text/uri-list").0, "file");
        assert_eq!(classify_text("fn main() {}", "text/plain").0, "code");
        assert_eq!(classify_text("def greet(name):", "text/plain").0, "code");
        assert_eq!(classify_text("let me know", "text/plain").0, "text");
    }

    #[test]
    fn bounded_preview_includes_ellipsis_in_limit() {
        assert_eq!(bounded_preview("abcdef", 5), "abcd…");
        assert_eq!(bounded_preview("abcdef", 0), "");
        assert_eq!(bounded_preview("😀😀😀", 2).chars().count(), 2);
    }
}
