use serde::{Deserialize, Serialize};

use crate::config::Config;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SourceApp {
    pub id: String,
    pub name: String,
    pub icon: String,
    pub confidence: f32,
}

impl Default for SourceApp {
    fn default() -> Self {
        Self {
            id: "unknown".into(),
            name: "Unknown application".into(),
            icon: "application-x-executable".into(),
            confidence: 0.0,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Action {
    pub id: String,
    pub label: String,
    pub icon: String,
    pub destructive: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Item {
    pub id: String,
    pub provider: String,
    pub kind: String,
    pub title: String,
    pub subtitle: String,
    pub preview: String,
    pub icon: String,
    pub created_at: i64,
    pub source: Option<SourceApp>,
    pub favorite: bool,
    pub sensitive: bool,
    pub placeholder: bool,
    pub size: i64,
    pub tags: Vec<String>,
    pub collections: Vec<String>,
    pub actions: Vec<Action>,
    #[serde(default)]
    pub metadata: ItemMetadata,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ItemMetadata {
    pub language: Option<String>,
    pub vision: Option<VisionSummary>,
}

#[derive(Debug, Clone, Default, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VisionSummary {
    pub state: String,
    pub has_text: bool,
    pub labels: Vec<VisionLabel>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VisionLabel {
    pub label: String,
    pub confidence: f32,
    pub count: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VisionDetails {
    pub id: String,
    pub state: String,
    pub ocr_text: String,
    pub labels: Vec<VisionLabel>,
    pub ocr_model: String,
    pub object_model: String,
    pub analyzed_at: Option<i64>,
    pub error_code: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct QueryResponse {
    pub items: Vec<Item>,
    pub provider: String,
    pub query: String,
    pub memory_only: bool,
    pub warning: Option<String>,
    pub elapsed_micros: u128,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct CaptureRecord {
    pub mime: String,
    pub kind: String,
    pub title: String,
    pub preview: String,
    pub payload: Option<Vec<u8>>,
    pub size: usize,
    pub placeholder: bool,
    pub sensitive: bool,
    pub source: SourceApp,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct WireCapture {
    pub mime: String,
    pub kind: String,
    pub title: String,
    pub preview: String,
    pub payload_base64: Option<String>,
    pub size: usize,
    pub placeholder: bool,
    pub sensitive: bool,
    pub source: SourceApp,
}

impl From<CaptureRecord> for WireCapture {
    fn from(record: CaptureRecord) -> Self {
        use base64::Engine;

        Self {
            mime: record.mime,
            kind: record.kind,
            title: record.title,
            preview: record.preview,
            payload_base64: record
                .payload
                .map(|payload| base64::engine::general_purpose::STANDARD.encode(payload)),
            size: record.size,
            placeholder: record.placeholder,
            sensitive: record.sensitive,
            source: record.source,
        }
    }
}

impl TryFrom<WireCapture> for CaptureRecord {
    type Error = base64::DecodeError;

    fn try_from(record: WireCapture) -> Result<Self, Self::Error> {
        use base64::Engine;

        Ok(Self {
            mime: record.mime,
            kind: record.kind,
            title: record.title,
            preview: record.preview,
            payload: record
                .payload_base64
                .map(|payload| base64::engine::general_purpose::STANDARD.decode(payload))
                .transpose()?,
            size: record.size,
            placeholder: record.placeholder,
            sensitive: record.sensitive,
            source: record.source,
        })
    }
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(tag = "method", content = "params", rename_all = "snake_case")]
pub enum Request {
    Query {
        query: String,
        limit: usize,
    },
    Action {
        id: String,
        action: String,
        value: Option<String>,
    },
    Ingest {
        record: WireCapture,
    },
    Thumbnail {
        id: String,
    },
    FilePreview {
        id: String,
    },
    UrlSource {
        id: String,
    },
    SettingsGet,
    SettingsUpdate {
        config: Config,
        base_revision: String,
    },
    VisionDetails {
        id: String,
    },
    VisionCommand {
        action: String,
        id: Option<String>,
    },
    VisionActivity {
        active: bool,
    },
    Status,
    Shutdown,
}

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Response {
    pub ok: bool,
    pub data: serde_json::Value,
    pub error: Option<String>,
}

impl Response {
    pub fn ok<T: Serialize>(data: T) -> Self {
        Self {
            ok: true,
            data: serde_json::to_value(data).unwrap_or_default(),
            error: None,
        }
    }

    pub fn error(error: impl Into<String>) -> Self {
        Self {
            ok: false,
            data: serde_json::Value::Null,
            error: Some(error.into()),
        }
    }
}
