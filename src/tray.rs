use std::{
    path::PathBuf,
    process::{Command, Stdio},
    sync::Arc,
};

use anyhow::{Context, Result};
use zbus::{
    blocking::{Connection, Proxy, connection::Builder},
    zvariant::OwnedObjectPath,
};

use crate::ipc::Runtime;

type IconPixmap = Vec<(i32, i32, Vec<u8>)>;
type ToolTip = (String, IconPixmap, String, String);

pub struct TrayItem {
    runtime: Arc<Runtime>,
    executable: PathBuf,
}

#[zbus::interface(name = "org.kde.StatusNotifierItem")]
impl TrayItem {
    fn activate(&self, _x: i32, _y: i32) {
        self.open("clipboard");
    }

    fn secondary_activate(&self, _x: i32, _y: i32) {
        self.open("all");
    }

    fn context_menu(&self, _x: i32, _y: i32) {
        self.open("clipboard");
    }

    #[zbus(property)]
    fn category(&self) -> &str {
        "ApplicationStatus"
    }

    #[zbus(property)]
    fn id(&self) -> &str {
        "yobu"
    }

    #[zbus(property)]
    fn title(&self) -> &str {
        "Yobu"
    }

    #[zbus(property)]
    fn status(&self) -> &str {
        "Active"
    }

    #[zbus(property)]
    fn icon_name(&self) -> &str {
        "yobu"
    }

    #[zbus(property)]
    fn attention_icon_name(&self) -> &str {
        "yobu"
    }

    #[zbus(property)]
    fn overlay_icon_name(&self) -> &str {
        ""
    }

    #[zbus(property)]
    fn icon_pixmap(&self) -> IconPixmap {
        Vec::new()
    }

    #[zbus(property)]
    fn attention_icon_pixmap(&self) -> IconPixmap {
        Vec::new()
    }

    #[zbus(property)]
    fn overlay_icon_pixmap(&self) -> IconPixmap {
        Vec::new()
    }

    #[zbus(property)]
    fn item_is_menu(&self) -> bool {
        false
    }

    #[zbus(property)]
    fn menu(&self) -> OwnedObjectPath {
        OwnedObjectPath::try_from("/").expect("static object path")
    }

    #[zbus(property)]
    fn tool_tip(&self) -> ToolTip {
        let count = self
            .runtime
            .store
            .lock()
            .ok()
            .and_then(|store| store.stats().ok())
            .and_then(|stats| stats.get("items").and_then(serde_json::Value::as_i64))
            .unwrap_or_default();
        (
            "yobu".into(),
            Vec::new(),
            "Yobu".into(),
            format!("{count} clipboard items · Click to open"),
        )
    }
}

impl TrayItem {
    fn open(&self, provider: &str) {
        let _ = Command::new(&self.executable)
            .args(["toggle", provider])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .spawn();
    }
}

pub fn register(runtime: Arc<Runtime>, executable: PathBuf) -> Result<Connection> {
    let service = format!("org.kde.StatusNotifierItem-{}-1", std::process::id());
    let connection = Builder::session()?
        .name(service.as_str())?
        .serve_at(
            "/StatusNotifierItem",
            TrayItem {
                runtime,
                executable,
            },
        )?
        .build()?;
    let watcher = Proxy::new(
        &connection,
        "org.kde.StatusNotifierWatcher",
        "/StatusNotifierWatcher",
        "org.kde.StatusNotifierWatcher",
    )
    .context("StatusNotifierWatcher is unavailable")?;
    watcher.call_method("RegisterStatusNotifierItem", &(service.as_str(),))?;
    Ok(connection)
}
