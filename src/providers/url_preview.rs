use std::{
    fs,
    io::Cursor,
    net::{IpAddr, Ipv4Addr, Ipv6Addr, ToSocketAddrs},
    os::unix::fs::FileTypeExt,
    path::Path,
    process::{Command, Stdio},
};

use anyhow::{Context, Result, bail};
use image::ImageFormat;
use regex::Regex;
use serde::{Deserialize, Serialize};
use url::Url;

use crate::{config::runtime_dir, security};

const HTML_LIMIT: usize = 2 * 1024 * 1024;
const IMAGE_LIMIT: usize = 4 * 1024 * 1024;
const MAX_PIXELS: u64 = 20_000_000;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct UrlPreview {
    title: String,
    description: String,
    host: String,
    image_path: String,
}

struct Download {
    body: Vec<u8>,
    content_type: String,
    final_url: Url,
}

pub fn fetch(id: &str, source: &str) -> Result<UrlPreview> {
    if id.is_empty() || !id.bytes().all(|byte| byte.is_ascii_digit()) {
        bail!("invalid URL preview ID");
    }
    let cache_dir = runtime_dir().join("url-previews");
    security::secure_dir(&cache_dir)?;
    let metadata_path = cache_dir.join(format!("{id}.json"));
    if let Some(cached) = read_cached(&metadata_path)? {
        return Ok(cached);
    }

    let url = validate_url(Url::parse(source).context("invalid preview URL")?)?;
    if let Some(preview) = youtube_preview(id, &cache_dir, &url)? {
        write_atomic(&metadata_path, &serde_json::to_vec(&preview)?)?;
        return Ok(preview);
    }
    let page = download(url, HTML_LIMIT, "text/html,application/xhtml+xml", 2)?;
    if !page.content_type.starts_with("text/html")
        && !page.content_type.starts_with("application/xhtml+xml")
    {
        bail!("URL did not return an HTML page");
    }
    let html = String::from_utf8_lossy(&page.body);
    let title = metadata(&html, &["og:title", "twitter:title"])
        .or_else(|| element_text(&html, "title"))
        .unwrap_or_default();
    let description =
        metadata(&html, &["og:description", "twitter:description"]).unwrap_or_default();
    let image_path = if let Some(image_source) =
        metadata(&html, &["og:image", "twitter:image", "twitter:image:src"])
    {
        fetch_image(id, &cache_dir, &page.final_url, &image_source).unwrap_or_default()
    } else {
        String::new()
    };
    let preview = UrlPreview {
        title: bounded_text(&title, 180),
        description: bounded_text(&description, 360),
        host: page
            .final_url
            .host_str()
            .unwrap_or_default()
            .trim_start_matches("www.")
            .to_string(),
        image_path,
    };
    write_atomic(&metadata_path, &serde_json::to_vec(&preview)?)?;
    Ok(preview)
}

fn youtube_preview(id: &str, cache_dir: &Path, source: &Url) -> Result<Option<UrlPreview>> {
    let host = source
        .host_str()
        .unwrap_or_default()
        .trim_start_matches("www.");
    if !matches!(host, "youtube.com" | "youtu.be") {
        return Ok(None);
    }
    #[derive(Deserialize)]
    struct OEmbed {
        title: String,
        author_name: String,
        thumbnail_url: String,
    }

    let mut endpoint = Url::parse("https://www.youtube.com/oembed")?;
    endpoint
        .query_pairs_mut()
        .append_pair("url", source.as_str())
        .append_pair("format", "json");
    let response = download(endpoint, 128 * 1024, "application/json", 1)?;
    if !response.content_type.starts_with("application/json") {
        bail!("YouTube preview returned an invalid content type");
    }
    let metadata: OEmbed = serde_json::from_slice(&response.body)
        .context("YouTube preview returned invalid metadata")?;
    let image_path = fetch_image(id, cache_dir, &response.final_url, &metadata.thumbnail_url)
        .unwrap_or_default();
    Ok(Some(UrlPreview {
        title: bounded_text(&metadata.title, 180),
        description: bounded_text(&format!("Video by {}", metadata.author_name), 360),
        host: "youtube.com".into(),
        image_path,
    }))
}

fn read_cached(path: &Path) -> Result<Option<UrlPreview>> {
    let Ok(metadata) = fs::symlink_metadata(path) else {
        return Ok(None);
    };
    if !metadata.file_type().is_file()
        || metadata.file_type().is_symlink()
        || metadata.file_type().is_socket()
        || metadata.len() > 16 * 1024
    {
        return Ok(None);
    }
    let preview = serde_json::from_slice(&fs::read(path)?)?;
    Ok(Some(preview))
}

fn fetch_image(id: &str, cache_dir: &Path, page: &Url, source: &str) -> Result<String> {
    let url = validate_url(page.join(source).context("invalid preview image URL")?)?;
    let image = download(
        url,
        IMAGE_LIMIT,
        "image/avif,image/webp,image/png,image/jpeg",
        1,
    )?;
    if !image.content_type.starts_with("image/") {
        bail!("preview image has an invalid content type");
    }
    let format = image::guess_format(&image.body).context("unknown preview image format")?;
    if !matches!(
        format,
        ImageFormat::Png | ImageFormat::Jpeg | ImageFormat::WebP
    ) {
        bail!("preview image format is not supported");
    }
    let reader = image::ImageReader::with_format(Cursor::new(&image.body), format);
    let (width, height) = reader.into_dimensions()?;
    if width == 0
        || height == 0
        || width > 8_192
        || height > 8_192
        || u64::from(width) * u64::from(height) > MAX_PIXELS
    {
        bail!("preview image dimensions exceed the safe bound");
    }
    let thumbnail = image::load_from_memory_with_format(&image.body, format)?.thumbnail(640, 360);
    let mut encoded = Cursor::new(Vec::new());
    thumbnail.write_to(&mut encoded, ImageFormat::Png)?;
    let path = cache_dir.join(format!("{id}.png"));
    write_atomic(&path, &encoded.into_inner())?;
    Ok(path.to_string_lossy().into_owned())
}

fn download(mut url: Url, limit: usize, accept: &str, redirects: usize) -> Result<Download> {
    for attempt in 0..=redirects {
        url = validate_url(url)?;
        let host = url.host_str().context("URL has no host")?.to_string();
        let addresses = resolve_public(&host)?;
        let pinned = addresses
            .iter()
            .find(|address| address.is_ipv4())
            .or_else(|| addresses.first())
            .context("URL host did not resolve")?;
        let resolved = match pinned.ip() {
            IpAddr::V4(ip) => format!("{host}:443:{ip}"),
            IpAddr::V6(ip) => format!("{host}:443:[{ip}]"),
        };
        let marker = format!("\nYOBU_META_{}:", rand::random::<u64>());
        let write_out = format!("{marker}%{{http_code}}\n%{{content_type}}\n%{{redirect_url}}\n");
        let output = Command::new("curl")
            .args([
                "--silent",
                "--fail-with-body",
                "--noproxy",
                "*",
                "--proto",
                "=https",
                "--proto-redir",
                "=https",
                "--connect-timeout",
                "2",
                "--max-time",
                "6",
                "--max-filesize",
                &limit.to_string(),
                "--max-redirs",
                "0",
                "--header",
                &format!("Accept: {accept}"),
                "--header",
                "Accept-Language: en",
                "--user-agent",
                "Yobu URL Preview/0.1",
                "--resolve",
                &resolved,
                "--write-out",
                &write_out,
                url.as_str(),
            ])
            .stdin(Stdio::null())
            .stderr(Stdio::null())
            .output()
            .context("unable to start the bounded URL preview client")?;
        if output.stdout.len() > limit + 4 * 1024 {
            bail!("URL preview response exceeded its bound");
        }
        let marker_index = find_last(&output.stdout, marker.as_bytes())
            .context("URL preview response was malformed")?;
        let body = output.stdout[..marker_index].to_vec();
        let fields = String::from_utf8_lossy(&output.stdout[marker_index + marker.len()..]);
        let mut fields = fields.lines();
        let status: u16 = fields
            .next()
            .unwrap_or_default()
            .parse()
            .unwrap_or_default();
        let content_type = fields
            .next()
            .unwrap_or_default()
            .split(';')
            .next()
            .unwrap_or_default()
            .trim()
            .to_ascii_lowercase();
        let redirect = fields.next().unwrap_or_default().trim();
        if (300..400).contains(&status) && !redirect.is_empty() && attempt < redirects {
            url = Url::parse(redirect).context("invalid URL preview redirect")?;
            continue;
        }
        if !output.status.success() || !(200..300).contains(&status) {
            bail!("URL preview request failed with HTTP status {status}");
        }
        return Ok(Download {
            body,
            content_type,
            final_url: url,
        });
    }
    bail!("too many URL preview redirects")
}

fn validate_url(url: Url) -> Result<Url> {
    if url.scheme() != "https"
        || url.host_str().is_none()
        || url.username() != ""
        || url.password().is_some()
        || url.port_or_known_default() != Some(443)
    {
        bail!("only credential-free HTTPS URLs on port 443 can be previewed");
    }
    Ok(url)
}

fn resolve_public(host: &str) -> Result<Vec<std::net::SocketAddr>> {
    let addresses = (host, 443)
        .to_socket_addrs()
        .context("unable to resolve URL preview host")?
        .collect::<Vec<_>>();
    if addresses.is_empty() || addresses.iter().any(|address| !is_public(address.ip())) {
        bail!("URL preview host resolves to a non-public address");
    }
    Ok(addresses)
}

fn is_public(address: IpAddr) -> bool {
    match address {
        IpAddr::V4(ip) => is_public_v4(ip),
        IpAddr::V6(ip) => is_public_v6(ip),
    }
}

fn is_public_v4(ip: Ipv4Addr) -> bool {
    let [a, b, c, _] = ip.octets();
    !(a == 0
        || a == 10
        || a == 127
        || a >= 224
        || (a == 100 && (64..=127).contains(&b))
        || (a == 169 && b == 254)
        || (a == 172 && (16..=31).contains(&b))
        || (a == 192 && b == 0 && c == 0)
        || (a == 192 && b == 0 && c == 2)
        || (a == 192 && b == 168)
        || (a == 198 && (b == 18 || b == 19))
        || (a == 198 && b == 51 && c == 100)
        || (a == 203 && b == 0 && c == 113))
}

fn is_public_v6(ip: Ipv6Addr) -> bool {
    if let Some(mapped) = ip.to_ipv4_mapped() {
        return is_public_v4(mapped);
    }
    let segments = ip.segments();
    !(ip.is_unspecified()
        || ip.is_loopback()
        || ip.is_multicast()
        || (segments[0] & 0xfe00) == 0xfc00
        || (segments[0] & 0xffc0) == 0xfe80
        || (segments[0] == 0x2001 && segments[1] == 0x0db8))
}

fn metadata(html: &str, keys: &[&str]) -> Option<String> {
    let tag_pattern = Regex::new(r"(?is)<meta\s+([^>]+)>").unwrap();
    let attribute_pattern =
        Regex::new(r#"(?i)([a-z][a-z0-9:_-]*)\s*=\s*["']([^"']*)["']"#).unwrap();
    for captures in tag_pattern.captures_iter(html) {
        let mut key = String::new();
        let mut content = String::new();
        for attribute in attribute_pattern.captures_iter(&captures[1]) {
            match attribute[1].to_ascii_lowercase().as_str() {
                "property" | "name" => key = attribute[2].to_ascii_lowercase(),
                "content" => content = attribute[2].to_string(),
                _ => {}
            }
        }
        if keys.iter().any(|candidate| *candidate == key) && !content.is_empty() {
            return Some(html_escape::decode_html_entities(&content).into_owned());
        }
    }
    None
}

fn element_text(html: &str, element: &str) -> Option<String> {
    let pattern = Regex::new(&format!(r"(?is)<{element}[^>]*>(.*?)</{element}>")).ok()?;
    let value = pattern.captures(html)?.get(1)?.as_str();
    Some(html_escape::decode_html_entities(value).into_owned())
}

fn bounded_text(value: &str, limit: usize) -> String {
    value
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
        .chars()
        .take(limit)
        .collect()
}

fn find_last(haystack: &[u8], needle: &[u8]) -> Option<usize> {
    haystack
        .windows(needle.len())
        .rposition(|window| window == needle)
}

fn write_atomic(path: &Path, contents: &[u8]) -> Result<()> {
    let parent = path.parent().context("preview path has no parent")?;
    let temporary = parent.join(format!(".{}.tmp", rand::random::<u64>()));
    security::write_private(&temporary, contents)?;
    fs::rename(&temporary, path).context("unable to publish URL preview atomically")
}

#[cfg(test)]
mod tests {
    use super::{is_public, metadata};
    use std::net::IpAddr;

    #[test]
    fn blocks_private_and_local_destinations() {
        for address in ["127.0.0.1", "10.0.0.1", "169.254.1.2", "::1", "fe80::1"] {
            assert!(!is_public(address.parse::<IpAddr>().unwrap()));
        }
        assert!(is_public("1.1.1.1".parse().unwrap()));
        assert!(is_public("2606:4700:4700::1111".parse().unwrap()));
    }

    #[test]
    fn parses_metadata_regardless_of_attribute_order() {
        let html = r#"<meta content="A &amp; B" property="og:title"><meta name="twitter:image" content="https://cdn.example/a.jpg">"#;
        assert_eq!(metadata(html, &["og:title"]).as_deref(), Some("A & B"));
        assert_eq!(
            metadata(html, &["twitter:image"]).as_deref(),
            Some("https://cdn.example/a.jpg")
        );
    }
}
