use std::sync::Mutex;

use crate::model::CaptureRecord;

const SAMPLE_EDGE_BYTES: usize = 1024;

#[derive(Debug, Clone, PartialEq)]
pub struct CodeClassification {
    pub detector: String,
    pub language: String,
    pub confidence: f32,
}

pub struct CodeDetector {
    session: Option<Mutex<magika::Session>>,
}

impl CodeDetector {
    pub fn new() -> Self {
        let session = match magika::Session::new() {
            Ok(session) => Some(Mutex::new(session)),
            Err(_) => {
                // Keep this diagnostic static: inference failures must never expose
                // clipboard data or internal model details in logs.
                eprintln!("yobu: warning: local code detection is unavailable");
                None
            }
        };
        Self { session }
    }

    pub fn classify(&self, record: &mut CaptureRecord) -> Option<CodeClassification> {
        if !eligible(record) {
            return None;
        }
        let payload = record.payload.as_deref()?;
        let sample = bounded_sample(payload);
        let result = self
            .session
            .as_ref()?
            .lock()
            .ok()?
            .identify_content_sync(sample.as_slice())
            .ok()?;
        apply_code_result(
            record,
            result.info().label,
            result.info().group,
            result.score(),
        )
    }
}

fn eligible(record: &CaptureRecord) -> bool {
    let mime = record.mime.split(';').next().unwrap_or_default();
    matches!(record.kind.as_str(), "text" | "code")
        && (mime == "text/plain" || record.mime == "UTF8_STRING")
        && !record.sensitive
        && !record.placeholder
        && record.payload.is_some()
}

fn bounded_sample(payload: &[u8]) -> Vec<u8> {
    if payload.len() <= SAMPLE_EDGE_BYTES * 2 {
        return payload.to_vec();
    }
    let mut sample = Vec::with_capacity(SAMPLE_EDGE_BYTES * 2);
    sample.extend_from_slice(&payload[..SAMPLE_EDGE_BYTES]);
    sample.extend_from_slice(&payload[payload.len() - SAMPLE_EDGE_BYTES..]);
    sample
}

fn apply_code_result(
    record: &mut CaptureRecord,
    label: &str,
    group: &str,
    confidence: f32,
) -> Option<CodeClassification> {
    if group != "code" {
        return None;
    }
    let language = canonical_language(label).to_owned();
    record.kind = "code".into();
    record.title = format!("{} code", display_language(&language));
    Some(CodeClassification {
        detector: format!("magika-{}", magika::MODEL_NAME),
        language,
        confidence: confidence.clamp(0.0, 1.0),
    })
}

fn canonical_language(label: &str) -> &str {
    match label {
        "cs" | "csproj" => "csharp",
        "ipynb" => "python",
        "erb" | "gemfile" | "gemspec" => "ruby",
        "objectivec" => "objective-c",
        other => other,
    }
}

fn display_language(language: &str) -> String {
    match language {
        "asm" => "Assembly".into(),
        "cpp" => "C++".into(),
        "csharp" => "C#".into(),
        "css" => "CSS".into(),
        "dockerfile" => "Dockerfile".into(),
        "go" => "Go".into(),
        "html" => "HTML".into(),
        "javascript" => "JavaScript".into(),
        "json" => "JSON".into(),
        "jsonl" => "JSON Lines".into(),
        "objective-c" => "Objective-C".into(),
        "php" => "PHP".into(),
        "powershell" => "PowerShell".into(),
        "sql" => "SQL".into(),
        "typescript" => "TypeScript".into(),
        "xml" => "XML".into(),
        language => {
            let mut characters = language.chars();
            characters
                .next()
                .map(|first| first.to_uppercase().collect::<String>() + characters.as_str())
                .unwrap_or_else(|| "Code".into())
        }
    }
}

#[cfg(test)]
mod tests {
    use super::{CodeDetector, SAMPLE_EDGE_BYTES, apply_code_result, bounded_sample, eligible};
    use crate::model::{CaptureRecord, SourceApp};

    fn record(kind: &str) -> CaptureRecord {
        CaptureRecord {
            mime: "text/plain;charset=utf-8".into(),
            kind: kind.into(),
            title: "Text".into(),
            preview: "fn main() {}".into(),
            payload: Some(b"fn main() {}".to_vec()),
            size: 12,
            placeholder: false,
            sensitive: false,
            source: SourceApp::default(),
        }
    }

    #[test]
    fn samples_only_bounded_edges() {
        let payload = (0..5000)
            .map(|index| (index % 251) as u8)
            .collect::<Vec<_>>();
        let sample = bounded_sample(&payload);
        assert_eq!(sample.len(), SAMPLE_EDGE_BYTES * 2);
        assert_eq!(&sample[..SAMPLE_EDGE_BYTES], &payload[..SAMPLE_EDGE_BYTES]);
        assert_eq!(
            &sample[SAMPLE_EDGE_BYTES..],
            &payload[payload.len() - SAMPLE_EDGE_BYTES..]
        );
    }

    #[test]
    fn only_plain_non_sensitive_text_is_eligible() {
        assert!(eligible(&record("text")));
        let mut sensitive = record("code");
        sensitive.sensitive = true;
        assert!(!eligible(&sensitive));
        let mut url = record("url");
        url.mime = "text/plain".into();
        assert!(!eligible(&url));
        let mut html = record("text");
        html.mime = "text/html".into();
        assert!(!eligible(&html));
    }

    #[test]
    fn code_result_promotes_and_normalizes_language() {
        let mut capture = record("text");
        let classification = apply_code_result(&mut capture, "cs", "code", 0.82).unwrap();
        assert_eq!(capture.kind, "code");
        assert_eq!(capture.title, "C# code");
        assert_eq!(classification.language, "csharp");
        assert_eq!(classification.confidence, 0.82);
    }

    #[test]
    fn non_code_result_does_not_override_heuristic_code() {
        let mut capture = record("code");
        assert!(apply_code_result(&mut capture, "txt", "text", 0.99).is_none());
        assert_eq!(capture.kind, "code");
    }

    #[test]
    fn embedded_model_detects_representative_languages() {
        let fixtures = [
            (
                "python",
                "import pathlib\n\ndef collect_files(root: pathlib.Path):\n    results = []\n    for path in root.rglob('*.py'):\n        if path.is_file():\n            results.append(path)\n    return sorted(results)\n",
            ),
            (
                "rust",
                "use std::collections::HashMap;\n\n#[derive(Debug, Clone)]\npub struct Registry { entries: HashMap<String, usize> }\nimpl Registry {\n    pub fn insert(&mut self, key: String) { *self.entries.entry(key).or_default() += 1; }\n}\n",
            ),
            (
                "javascript",
                "export async function loadUsers(endpoint) {\n  const response = await fetch(endpoint);\n  if (!response.ok) throw new Error('request failed');\n  return response.json();\n}\n",
            ),
            (
                "typescript",
                "interface User { id: number; name: string; active: boolean }\nexport function activeNames(users: User[]): string[] {\n  return users.filter((user: User) => user.active).map(user => user.name);\n}\n",
            ),
            (
                "shell",
                "#!/bin/sh\nset -eu\nfor file in \"$@\"; do\n  if [ -f \"$file\" ]; then\n    printf '%s\\n' \"$file\"\n  fi\ndone\n",
            ),
            (
                "json",
                "{\"name\":\"yobu\",\"features\":[\"clipboard\",\"search\"],\"enabled\":true,\"limits\":{\"text\":2097152}}",
            ),
            (
                "sql",
                "CREATE TABLE clips (id INTEGER PRIMARY KEY, title TEXT NOT NULL);\nSELECT id, title FROM clips WHERE title LIKE '%needle%' ORDER BY id DESC;\n",
            ),
        ];
        let detector = CodeDetector::new();
        for (expected, source) in fixtures {
            let mut capture = record("text");
            capture.preview = source.into();
            capture.payload = Some(source.as_bytes().to_vec());
            capture.size = source.len();

            let classification = detector
                .classify(&mut capture)
                .unwrap_or_else(|| panic!("fixture was not identified as {expected}"));
            assert_eq!(capture.kind, "code");
            assert_eq!(classification.language, expected);
        }

        let mut prose = record("text");
        let source = "A quiet afternoon is a good time to organize notes, review tomorrow's schedule, and make tea.";
        prose.preview = source.into();
        prose.payload = Some(source.as_bytes().to_vec());
        prose.size = source.len();
        assert!(detector.classify(&mut prose).is_none());
        assert_eq!(prose.kind, "text");
    }
}
