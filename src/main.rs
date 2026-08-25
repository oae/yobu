mod capture;
mod code_detection;
mod code_presentation;
mod config;
mod desktop_identity;
mod ipc;
mod model;
mod plugins;
mod providers;
mod security;
mod store;
mod tray;
mod vision;

use std::{
    fs,
    io::Write,
    path::Path,
    process::{Command, Stdio},
    sync::{Arc, RwLock},
};

use anyhow::{Context, Result, bail};
use chrono::Utc;
use clap::{Parser, Subcommand};

use crate::{
    config::{Config, config_dir, runtime_dir, state_dir},
    ipc::Runtime,
    model::{Request, Response, WireCapture},
    store::Store,
};

#[derive(Parser)]
#[command(name = "yobu", version, about = "Secure clipboard shelf for Wayland")]
struct Cli {
    #[command(subcommand)]
    command: Commands,
}

#[derive(Subcommand)]
enum Commands {
    Daemon,
    #[command(hide = true)]
    Ingest {
        #[arg(long)]
        mime: String,
    },
    Query {
        #[arg(long, default_value = "")]
        query: String,
        #[arg(long, default_value_t = 80)]
        limit: usize,
    },
    Action {
        id: String,
        action: String,
        #[arg(long)]
        value: Option<String>,
    },
    #[command(hide = true)]
    Thumbnail {
        id: String,
    },
    #[command(hide = true)]
    FilePreview {
        id: String,
    },
    #[command(hide = true)]
    UrlPreview {
        id: String,
    },
    Show,
    Toggle,
    Hide,
    Pause {
        #[arg(long, default_value_t = 10)]
        minutes: u32,
    },
    Resume,
    Status,
    Doctor,
    Plugins,
    PluginCall {
        id: String,
        method: String,
        #[arg(default_value = "{}")]
        params: String,
    },
    Config,
    UiConfig,
    Settings,
    Vision {
        #[command(subcommand)]
        command: VisionCommands,
    },
    Clear,
}

#[derive(Subcommand)]
enum VisionCommands {
    Status,
    Reindex,
    Cancel,
}

fn main() {
    // Clipboard payloads, sockets, database sidecars, and state must never be
    // created with group/world access, even under an unusual login umask.
    unsafe {
        libc::umask(0o077);
    }
    if let Err(error) = run() {
        eprintln!("yobu: {error:#}");
        std::process::exit(1);
    }
}

fn run() -> Result<()> {
    let cli = Cli::parse();
    match cli.command {
        Commands::Daemon => daemon(),
        Commands::Ingest { mime } => ingest(&mime),
        Commands::Query { query, limit } => {
            print_response(ipc::request(&Request::Query { query, limit })?)
        }
        Commands::Action { id, action, value } => {
            print_response(ipc::request(&Request::Action { id, action, value })?)
        }
        Commands::Thumbnail { id } => print_response(ipc::request(&Request::Thumbnail { id })?),
        Commands::FilePreview { id } => print_response(ipc::request(&Request::FilePreview { id })?),
        Commands::UrlPreview { id } => {
            let config = Config::load()?;
            let permission = config.providers.get("url_preview");
            if !permission.is_some_and(|provider| provider.enabled && provider.network) {
                bail!("remote URL previews are disabled");
            }
            let response = ipc::request(&Request::UrlSource { id: id.clone() })?;
            if !response.ok {
                bail!(
                    response
                        .error
                        .unwrap_or_else(|| "URL is unavailable".into())
                );
            }
            let source = response.data["url"]
                .as_str()
                .context("daemon returned an invalid URL")?;
            println!(
                "{}",
                serde_json::to_string(&providers::url_preview::fetch(&id, source)?)?
            );
            Ok(())
        }
        Commands::Show => ui_command("show"),
        Commands::Toggle => ui_command("toggle"),
        Commands::Hide => ui_command("hide"),
        Commands::Pause { minutes } => pause(minutes),
        Commands::Resume => resume(),
        Commands::Status => print_response(ipc::request(&Request::Status)?),
        Commands::Doctor => doctor(),
        Commands::Plugins => {
            if !Config::load()?.plugins.enabled {
                bail!("plugins are disabled");
            }
            let manifests = plugins::discover()
                .into_iter()
                .map(|(_, manifest)| manifest)
                .collect::<Vec<_>>();
            println!("{}", serde_json::to_string_pretty(&manifests)?);
            Ok(())
        }
        Commands::PluginCall { id, method, params } => {
            if !Config::load()?.plugins.enabled {
                bail!("plugins are disabled");
            }
            let params = serde_json::from_str(&params).context("invalid plugin params JSON")?;
            println!(
                "{}",
                serde_json::to_string(&plugins::call(&id, &method, params)?)?
            );
            Ok(())
        }
        Commands::Config => {
            println!("{}", config_dir().join("config.toml").display());
            Ok(())
        }
        Commands::UiConfig => {
            let config = Config::load()?;
            println!(
                "{}",
                serde_json::json!({
                    "edge": config.edge,
                    "followFocusedMonitor": config.follow_focused_monitor,
                    "monitor": config.monitor,
                    "directPaste": config.direct_paste,
                    "themeSource": config.theme_source,
                    "vision": config.vision,
                    "urlPreview": {
                        "enabled": config.url_preview.enabled,
                        "showRawUrl": config.url_preview.show_raw_url,
                        "showSiteBadge": config.url_preview.show_site_badge,
                        "networkEnabled": config.providers.get("url_preview")
                            .is_some_and(|provider| provider.enabled && provider.network),
                    },
                    "paused": is_paused(),
                })
            );
            Ok(())
        }
        Commands::Settings => ui_command("settings"),
        Commands::Vision { command } => {
            let action = match command {
                VisionCommands::Status => "status",
                VisionCommands::Reindex => "reindex",
                VisionCommands::Cancel => "cancel",
            };
            print_response(ipc::request(&Request::VisionCommand {
                action: action.into(),
                id: None,
            })?)
        }
        Commands::Clear => print_response(ipc::request(&Request::Action {
            id: "0".into(),
            action: "clear".into(),
            value: None,
        })?),
    }
}

fn daemon() -> Result<()> {
    let config = Config::load()?;
    let monitor = runtime_dir().join("previous-monitor");
    if !monitor.exists() {
        security::write_private(&monitor, b"")?;
    }
    let store = Store::open()?;
    if let Some(warning) = &store.warning {
        eprintln!("yobu: warning: {warning}");
    }
    let vision = Arc::new(vision::VisionScheduler::new());
    let runtime = Arc::new(Runtime {
        store: std::sync::Mutex::new(store),
        code_detector: code_detection::CodeDetector::new(),
        thumbnail_lock: std::sync::Mutex::new(()),
        config: RwLock::new(config),
        vision: Arc::clone(&vision),
    });
    vision.start(Arc::clone(&runtime));
    let executable = std::env::current_exe()?;
    let _tray = tray::register(Arc::clone(&runtime), executable.clone())
        .map_err(|error| {
            eprintln!("yobu: tray unavailable: {error:#}");
            error
        })
        .ok();
    let mut watchers = ipc::spawn_capture_watchers(&executable);
    let result = ipc::serve(runtime);
    for watcher in &mut watchers {
        let _ = watcher.kill();
    }
    result
}

fn ingest(mime: &str) -> Result<()> {
    if is_paused() {
        return Ok(());
    }
    // File-manager selections commonly expose both a URI list and a plain-text
    // rendering of the same paths. Prefer the structured representation so a
    // single clipboard event cannot create two visually different records.
    if mime.starts_with("text/plain") && clipboard_offers("text/uri-list") {
        return Ok(());
    }
    let config = Config::load()?;
    if let Some(record) = capture::read_capture(mime, &config)? {
        let response = ipc::request(&Request::Ingest {
            record: WireCapture::from(record),
        })?;
        if !response.ok {
            bail!(response.error.unwrap_or_else(|| "capture rejected".into()));
        }
    }
    Ok(())
}

fn clipboard_offers(mime: &str) -> bool {
    Command::new("wl-paste")
        .arg("--list-types")
        .stdout(Stdio::piped())
        .stderr(Stdio::null())
        .output()
        .ok()
        .filter(|output| output.status.success())
        .and_then(|output| String::from_utf8(output.stdout).ok())
        .is_some_and(|types| types.lines().any(|offered| offered.trim() == mime))
}

fn print_response(response: Response) -> Result<()> {
    if response.ok {
        println!("{}", serde_json::to_string(&response.data)?);
        Ok(())
    } else {
        bail!(response.error.unwrap_or_else(|| "request failed".into()))
    }
}

fn ui_command(method: &str) -> Result<()> {
    if matches!(method, "show" | "toggle" | "settings") {
        remember_focus()?;
    }
    let _ = Command::new("systemctl")
        .args(["--user", "start", "yobu-ui.service"])
        .status();
    let ipc_method = match method {
        "show" => "openShelf",
        "toggle" => "toggleShelf",
        "hide" => "hide",
        "settings" => "openSettings",
        _ => bail!("unsupported UI command"),
    };
    let mut command = Command::new("qs");
    command.args(["-c", "yobu", "ipc", "call", "yobu", ipc_method]);
    let status = command.status().context("unable to call Yobu UI")?;
    if !status.success() {
        bail!("Yobu UI did not accept the command");
    }
    Ok(())
}

fn remember_focus() -> Result<()> {
    #[derive(serde::Deserialize)]
    struct Window {
        address: String,
    }
    let output = Command::new("hyprctl")
        .args(["activewindow", "-j"])
        .output()?;
    let window: Window = serde_json::from_slice(&output.stdout)?;
    security::write_private(
        &runtime_dir().join("previous-focus"),
        window.address.as_bytes(),
    )?;
    #[derive(serde::Deserialize)]
    struct Monitor {
        name: String,
        focused: bool,
    }
    if let Ok(output) = Command::new("hyprctl").args(["monitors", "-j"]).output()
        && let Ok(monitors) = serde_json::from_slice::<Vec<Monitor>>(&output.stdout)
        && let Some(monitor) = monitors.into_iter().find(|monitor| monitor.focused)
    {
        security::write_private(
            &runtime_dir().join("previous-monitor"),
            monitor.name.as_bytes(),
        )?;
    }
    Ok(())
}

fn pause(minutes: u32) -> Result<()> {
    let until = Utc::now().timestamp() + i64::from(minutes.min(24 * 60)) * 60;
    security::write_private(
        &state_dir().join("pause-until"),
        until.to_string().as_bytes(),
    )?;
    println!(
        "Clipboard capture paused for {} minute(s)",
        minutes.min(24 * 60)
    );
    Ok(())
}

fn resume() -> Result<()> {
    let path = state_dir().join("pause-until");
    if path.exists() {
        fs::remove_file(path)?;
    }
    println!("Clipboard capture resumed");
    Ok(())
}

fn is_paused() -> bool {
    let path = state_dir().join("pause-until");
    let Ok(contents) = fs::read_to_string(&path) else {
        return false;
    };
    let until = contents.trim().parse::<i64>().unwrap_or_default();
    if until > Utc::now().timestamp() {
        true
    } else {
        let _ = fs::remove_file(path);
        false
    }
}

fn doctor() -> Result<()> {
    let commands = [
        "quickshell",
        "wl-paste",
        "wl-copy",
        "hyprctl",
        "ydotool",
        "bwrap",
    ];
    let mut healthy = true;
    for command in commands {
        let found = command_exists(command);
        healthy &= found;
        println!("{:<12} {}", command, if found { "ok" } else { "missing" });
    }
    println!(
        "secret-service {}",
        if keyring::Entry::store_status().is_ok() {
            "ok"
        } else {
            "unavailable"
        }
    );
    let store = Store::open()?;
    println!(
        "storage      {}",
        if store.memory_only {
            "memory-only"
        } else {
            "SQLCipher"
        }
    );
    println!("database     {} bytes", store.file_size());
    println!(
        "plugins      {} valid manifest(s)",
        plugins::discover().len()
    );
    if !healthy {
        bail!("required dependencies are missing")
    }
    Ok(())
}

fn command_exists(name: &str) -> bool {
    Command::new("sh")
        .args(["-c", "command -v \"$1\" >/dev/null 2>&1", "sh", name])
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null())
        .status()
        .is_ok_and(|status| status.success())
}

#[allow(dead_code)]
fn write_stdin(child: &mut std::process::Child, data: &[u8]) -> Result<()> {
    child
        .stdin
        .take()
        .context("child stdin unavailable")?
        .write_all(data)?;
    Ok(())
}

#[allow(dead_code)]
fn is_regular_file(path: &Path) -> bool {
    fs::symlink_metadata(path).is_ok_and(|metadata| metadata.file_type().is_file())
}
