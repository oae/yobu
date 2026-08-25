use std::{collections::HashMap, fs, os::unix::fs::PermissionsExt, time::Instant};

#[cfg(test)]
use std::path::Path;

use anyhow::{Context, Result, bail};
use chrono::Utc;
use rusqlite::{Connection, OptionalExtension, params, params_from_iter};

use crate::{
    code_detection::CodeClassification,
    code_presentation::prettify_code_preview,
    config::{Config, data_dir},
    model::{
        Action, CaptureRecord, Item, ItemMetadata, QueryResponse, SourceApp, VisionDetails,
        VisionLabel, VisionSummary,
    },
    security::{database_key, secure_dir},
};

pub struct Store {
    connection: Connection,
    pub memory_only: bool,
    pub warning: Option<String>,
}

#[derive(Debug, Clone)]
pub struct VisionJob {
    pub clip_id: i64,
    pub revision: i64,
    pub mime: String,
    pub kind: String,
    pub payload: Vec<u8>,
}

impl Store {
    pub fn open() -> Result<Self> {
        let directory = data_dir();
        secure_dir(&directory)?;
        let (connection, memory_only, warning) = match database_key() {
            Ok(key) => {
                let path = directory.join("yobu.db");
                let connection = Connection::open(&path)
                    .with_context(|| format!("unable to open {}", path.display()))?;
                fs::set_permissions(&path, fs::Permissions::from_mode(0o600))?;
                let key = format!("x'{}'", hex::encode(key));
                connection.pragma_update(None, "key", key)?;
                let cipher: Option<String> = connection
                    .query_row("PRAGMA cipher_version", [], |row| row.get(0))
                    .optional()?;
                if cipher.as_deref().unwrap_or_default().is_empty() {
                    bail!("SQLCipher is not active; refusing persistent storage");
                }
                (connection, false, None)
            }
            Err(error) => (
                Connection::open_in_memory()?,
                true,
                Some(format!(
                    "Secret Service unavailable; clipboard history is memory-only ({error:#})"
                )),
            ),
        };
        let mut store = Self {
            connection,
            memory_only,
            warning,
        };
        store.initialize()?;
        if !store.memory_only {
            for name in ["yobu.db", "yobu.db-wal", "yobu.db-shm"] {
                let path = directory.join(name);
                if path.exists() {
                    fs::set_permissions(path, fs::Permissions::from_mode(0o600))?;
                }
            }
        }
        Ok(store)
    }

    #[cfg(test)]
    pub fn open_at(path: &Path, key: &[u8; 32]) -> Result<Self> {
        let connection = Connection::open(path)?;
        connection.pragma_update(None, "key", format!("x'{}'", hex::encode(key)))?;
        let mut store = Self {
            connection,
            memory_only: false,
            warning: None,
        };
        store.initialize()?;
        Ok(store)
    }

    fn initialize(&mut self) -> Result<()> {
        self.connection.execute_batch(
            "PRAGMA foreign_keys=ON;
             PRAGMA cipher_memory_security=ON;
             PRAGMA journal_mode=WAL;
             PRAGMA synchronous=NORMAL;
             PRAGMA secure_delete=ON;
             PRAGMA temp_store=MEMORY;
             CREATE TABLE IF NOT EXISTS clips (
               id INTEGER PRIMARY KEY,
               digest TEXT NOT NULL UNIQUE,
               mime TEXT NOT NULL,
               kind TEXT NOT NULL,
               title TEXT NOT NULL,
               preview TEXT NOT NULL,
               payload BLOB,
               size INTEGER NOT NULL,
               created_at INTEGER NOT NULL,
               updated_at INTEGER NOT NULL,
               source_id TEXT NOT NULL,
               source_name TEXT NOT NULL,
               source_icon TEXT NOT NULL,
               source_confidence REAL NOT NULL,
               favorite INTEGER NOT NULL DEFAULT 0,
               sensitive INTEGER NOT NULL DEFAULT 0,
               placeholder INTEGER NOT NULL DEFAULT 0,
               expires_at INTEGER,
               manual_order INTEGER NOT NULL DEFAULT 0
             );
             CREATE INDEX IF NOT EXISTS clips_created_idx ON clips(created_at DESC);
             CREATE INDEX IF NOT EXISTS clips_kind_idx ON clips(kind, created_at DESC);
             CREATE TABLE IF NOT EXISTS collections (
               id INTEGER PRIMARY KEY,
               name TEXT NOT NULL UNIQUE,
               color TEXT NOT NULL,
               position INTEGER NOT NULL DEFAULT 0
             );
             CREATE TABLE IF NOT EXISTS clip_collections (
               clip_id INTEGER NOT NULL REFERENCES clips(id) ON DELETE CASCADE,
               collection_id INTEGER NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
               position INTEGER NOT NULL DEFAULT 0,
               PRIMARY KEY (clip_id, collection_id)
             );
             CREATE TABLE IF NOT EXISTS tags (
               id INTEGER PRIMARY KEY,
               name TEXT NOT NULL UNIQUE
             );
             CREATE TABLE IF NOT EXISTS clip_tags (
               clip_id INTEGER NOT NULL REFERENCES clips(id) ON DELETE CASCADE,
               tag_id INTEGER NOT NULL REFERENCES tags(id) ON DELETE CASCADE,
               PRIMARY KEY (clip_id, tag_id)
             );
             CREATE TABLE IF NOT EXISTS clip_classifications (
               clip_id INTEGER PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE,
               detector TEXT NOT NULL,
               language TEXT NOT NULL,
               confidence REAL NOT NULL CHECK(confidence >= 0 AND confidence <= 1)
             );
             CREATE TABLE IF NOT EXISTS clip_vision (
               clip_id INTEGER PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE,
               revision INTEGER NOT NULL,
               state TEXT NOT NULL CHECK(state IN ('queued','running','complete','failed')),
               origin TEXT NOT NULL CHECK(origin IN ('capture','manual','bulk')),
               ocr_text TEXT NOT NULL DEFAULT '',
               object_terms TEXT NOT NULL DEFAULT '',
               ocr_model TEXT NOT NULL DEFAULT '',
               object_model TEXT NOT NULL DEFAULT '',
               analyzed_at INTEGER,
               requested_at INTEGER NOT NULL,
               error_code TEXT
             );
             CREATE INDEX IF NOT EXISTS clip_vision_queue_idx
               ON clip_vision(state,origin,requested_at);
             CREATE TABLE IF NOT EXISTS clip_vision_labels (
               clip_id INTEGER NOT NULL REFERENCES clip_vision(clip_id) ON DELETE CASCADE,
               label TEXT NOT NULL,
               confidence REAL NOT NULL CHECK(confidence >= 0 AND confidence <= 1),
               count INTEGER NOT NULL CHECK(count > 0),
               PRIMARY KEY (clip_id,label)
             );
             CREATE VIRTUAL TABLE IF NOT EXISTS clip_vision_fts USING fts5(
               ocr_text, object_terms, content='clip_vision', content_rowid='clip_id',
               tokenize='unicode61 remove_diacritics 2'
             );
             CREATE TRIGGER IF NOT EXISTS clip_vision_ai AFTER INSERT ON clip_vision BEGIN
               INSERT INTO clip_vision_fts(rowid,ocr_text,object_terms)
               VALUES(new.clip_id,new.ocr_text,new.object_terms);
             END;
             CREATE TRIGGER IF NOT EXISTS clip_vision_ad AFTER DELETE ON clip_vision BEGIN
               INSERT INTO clip_vision_fts(clip_vision_fts,rowid,ocr_text,object_terms)
               VALUES('delete',old.clip_id,old.ocr_text,old.object_terms);
             END;
             CREATE TRIGGER IF NOT EXISTS clip_vision_au AFTER UPDATE ON clip_vision BEGIN
               INSERT INTO clip_vision_fts(clip_vision_fts,rowid,ocr_text,object_terms)
               VALUES('delete',old.clip_id,old.ocr_text,old.object_terms);
               INSERT INTO clip_vision_fts(rowid,ocr_text,object_terms)
               VALUES(new.clip_id,new.ocr_text,new.object_terms);
             END;
             CREATE VIRTUAL TABLE IF NOT EXISTS clips_fts USING fts5(
               title, preview, source_name, content='clips', content_rowid='id',
               tokenize='unicode61 remove_diacritics 2'
             );
             CREATE TRIGGER IF NOT EXISTS clips_ai AFTER INSERT ON clips BEGIN
               INSERT INTO clips_fts(rowid,title,preview,source_name)
               VALUES(new.id,new.title,new.preview,new.source_name);
             END;
             CREATE TRIGGER IF NOT EXISTS clips_ad AFTER DELETE ON clips BEGIN
               INSERT INTO clips_fts(clips_fts,rowid,title,preview,source_name)
               VALUES('delete',old.id,old.title,old.preview,old.source_name);
             END;
             CREATE TRIGGER IF NOT EXISTS clips_au AFTER UPDATE ON clips BEGIN
               INSERT INTO clips_fts(clips_fts,rowid,title,preview,source_name)
               VALUES('delete',old.id,old.title,old.preview,old.source_name);
               INSERT INTO clips_fts(rowid,title,preview,source_name)
               VALUES(new.id,new.title,new.preview,new.source_name);
             END;
             UPDATE clip_vision SET state='queued' WHERE state='running';",
        )?;
        Ok(())
    }

    pub fn insert(
        &mut self,
        record: CaptureRecord,
        classification: Option<&CodeClassification>,
        config: &Config,
    ) -> Result<Option<i64>> {
        let now = Utc::now().timestamp();
        let digest = record
            .payload
            .as_ref()
            .map(|bytes| blake3::hash(bytes).to_hex().to_string())
            .unwrap_or_else(|| {
                blake3::hash(format!("{}:{now}:{}", record.mime, record.size).as_bytes())
                    .to_hex()
                    .to_string()
            });
        let existing: Option<i64> = self
            .connection
            .query_row("SELECT id FROM clips WHERE digest=?1", [&digest], |row| {
                row.get(0)
            })
            .optional()?;
        if let Some(id) = existing {
            self.connection.execute(
                "UPDATE clips SET updated_at=?1, created_at=?1, mime=?2, kind=?3,
                 preview=?4, size=?5, source_id=?6, source_name=?7,
                 source_icon=?8, source_confidence=?9, sensitive=?10 WHERE id=?11",
                params![
                    now,
                    record.mime,
                    record.kind,
                    record.preview,
                    record.size as i64,
                    record.source.id,
                    record.source.name,
                    record.source.icon,
                    record.source.confidence,
                    record.sensitive,
                    id
                ],
            )?;
            self.set_classification(id, classification)?;
            return Ok(Some(id));
        }
        let expires_at = record
            .placeholder
            .then_some(now + i64::from(config.oversize_expiry_hours) * 3600);
        self.connection.execute(
            "INSERT INTO clips (
               digest,mime,kind,title,preview,payload,size,created_at,updated_at,
               source_id,source_name,source_icon,source_confidence,sensitive,
               placeholder,expires_at
             ) VALUES (?1,?2,?3,?4,?5,?6,?7,?8,?8,?9,?10,?11,?12,?13,?14,?15)",
            params![
                digest,
                record.mime,
                record.kind,
                record.title,
                record.preview,
                record.payload,
                record.size as i64,
                now,
                record.source.id,
                record.source.name,
                record.source.icon,
                record.source.confidence,
                record.sensitive,
                record.placeholder,
                expires_at
            ],
        )?;
        let id = self.connection.last_insert_rowid();
        self.set_classification(id, classification)?;
        self.prune(config)?;
        Ok(Some(id))
    }

    fn set_classification(
        &self,
        clip_id: i64,
        classification: Option<&CodeClassification>,
    ) -> Result<()> {
        if let Some(classification) = classification {
            self.connection.execute(
                "INSERT INTO clip_classifications(clip_id,detector,language,confidence)
                 VALUES(?1,?2,?3,?4)
                 ON CONFLICT(clip_id) DO UPDATE SET detector=excluded.detector,
                 language=excluded.language,confidence=excluded.confidence",
                params![
                    clip_id,
                    classification.detector.as_str(),
                    classification.language.as_str(),
                    classification.confidence
                ],
            )?;
        } else {
            self.connection.execute(
                "DELETE FROM clip_classifications WHERE clip_id=?1",
                [clip_id],
            )?;
        }
        Ok(())
    }

    pub fn query_clipboard(&self, query: &str, limit: usize) -> Result<QueryResponse> {
        let started = Instant::now();
        let limit = limit.clamp(1, 200) as i64;
        let mut items = Vec::new();
        let query = query.trim();
        if query.is_empty() {
            let mut statement = self.connection.prepare(
                "SELECT c.id,c.mime,c.kind,c.title,c.preview,c.size,c.created_at,c.source_id,
                 c.source_name,c.source_icon,c.source_confidence,c.favorite,c.sensitive,
                 c.placeholder,cc.language
                 FROM clips c LEFT JOIN clip_classifications cc ON cc.clip_id=c.id
                 WHERE c.expires_at IS NULL OR c.expires_at>?1
                 ORDER BY c.favorite DESC,c.manual_order DESC,c.created_at DESC LIMIT ?2",
            )?;
            let rows = statement.query_map(params![Utc::now().timestamp(), limit], row_to_item)?;
            for row in rows {
                items.push(row?);
            }
        } else {
            let (scope, terms) = vision_query_scope(query);
            if !terms.is_empty() {
                let fts_query = fts_query(terms);
                let match_sql = match scope {
                VisionQueryScope::Ocr => {
                    "SELECT rowid AS id,rank
                     FROM clip_vision_fts WHERE clip_vision_fts MATCH ('ocr_text : (' || ?1 || ')')"
                }
                VisionQueryScope::Object => {
                    "SELECT rowid AS id,rank
                     FROM clip_vision_fts WHERE clip_vision_fts MATCH ('object_terms : (' || ?1 || ')')"
                }
                VisionQueryScope::Unified => {
                    "SELECT rowid AS id,rank
                     FROM clips_fts WHERE clips_fts MATCH ?1
                     UNION ALL
                     SELECT rowid AS id,rank
                     FROM clip_vision_fts WHERE clip_vision_fts MATCH ?1"
                }
                };
                let sql = format!(
                    "WITH matches AS ({match_sql}), ranked AS (
                   SELECT id,min(rank) AS rank FROM matches GROUP BY id
                 )
                 SELECT c.id,c.mime,c.kind,c.title,c.preview,c.size,c.created_at,
                 c.source_id,c.source_name,c.source_icon,c.source_confidence,
                 c.favorite,c.sensitive,c.placeholder,cc.language
                 FROM ranked r JOIN clips c ON c.id=r.id
                 LEFT JOIN clip_classifications cc ON cc.clip_id=c.id
                 WHERE c.expires_at IS NULL OR c.expires_at>?2
                 ORDER BY c.favorite DESC,r.rank,c.created_at DESC LIMIT ?3"
                );
                let mut statement = self.connection.prepare(&sql)?;
                let rows = statement.query_map(
                    params![fts_query, Utc::now().timestamp(), limit],
                    row_to_item,
                )?;
                for row in rows {
                    items.push(row?);
                }
            }
        }
        self.hydrate_relations(&mut items)?;
        self.hydrate_vision(&mut items)?;
        Ok(QueryResponse {
            items,
            provider: "clipboard".into(),
            query: query.into(),
            memory_only: self.memory_only,
            warning: self.warning.clone(),
            elapsed_micros: started.elapsed().as_micros(),
        })
    }

    pub fn payload(&self, id: i64) -> Result<Option<(String, Vec<u8>)>> {
        self.connection
            .query_row(
                "SELECT mime,payload FROM clips WHERE id=?1 AND placeholder=0",
                [id],
                |row| Ok((row.get(0)?, row.get(1)?)),
            )
            .optional()
            .map_err(Into::into)
    }

    pub fn enqueue_vision(&mut self, id: i64, origin: &str, include_files: bool) -> Result<bool> {
        if !matches!(origin, "capture" | "manual" | "bulk") {
            bail!("invalid vision queue origin");
        }
        let revision: Option<i64> = self
            .connection
            .query_row(
                "SELECT created_at FROM clips WHERE id=?1 AND placeholder=0 AND sensitive=0
                 AND (kind='image' OR (?2 AND kind='file' AND mime='text/uri-list'))",
                params![id, include_files],
                |row| row.get(0),
            )
            .optional()?;
        let Some(revision) = revision else {
            return Ok(false);
        };
        self.connection.execute(
            "INSERT INTO clip_vision(clip_id,revision,state,origin,requested_at)
             VALUES(?1,?2,'queued',?3,?4)
             ON CONFLICT(clip_id) DO UPDATE SET revision=excluded.revision,state='queued',
             origin=excluded.origin,requested_at=excluded.requested_at,error_code=NULL",
            params![id, revision, origin, Utc::now().timestamp_millis()],
        )?;
        Ok(true)
    }

    pub fn enqueue_vision_history(&mut self, include_files: bool) -> Result<usize> {
        let ids = {
            let mut statement = self.connection.prepare(
                "SELECT id FROM clips WHERE placeholder=0 AND sensitive=0
                 AND (kind='image' OR (?1 AND kind='file' AND mime='text/uri-list'))
                 ORDER BY created_at DESC",
            )?;
            statement
                .query_map([include_files], |row| row.get::<_, i64>(0))?
                .collect::<rusqlite::Result<Vec<_>>>()?
        };
        let mut count = 0;
        for id in ids {
            count += usize::from(self.enqueue_vision(id, "bulk", include_files)?);
        }
        Ok(count)
    }

    pub fn cancel_bulk_vision(&mut self) -> Result<usize> {
        self.connection
            .execute("UPDATE clip_vision SET state='failed',error_code='cancelled' WHERE state='queued' AND origin='bulk'", [])
            .map_err(Into::into)
    }

    pub fn cancel_queued_vision(&mut self) -> Result<usize> {
        self.connection
            .execute(
                "UPDATE clip_vision SET state='failed',error_code='cancelled' WHERE state='queued'",
                [],
            )
            .map_err(Into::into)
    }

    pub fn clear_vision(&mut self, id: Option<i64>) -> Result<usize> {
        match id {
            Some(id) => self
                .connection
                .execute("DELETE FROM clip_vision WHERE clip_id=?1", [id]),
            None => self.connection.execute("DELETE FROM clip_vision", []),
        }
        .map_err(Into::into)
    }

    pub fn next_vision_job(&mut self) -> Result<Option<VisionJob>> {
        let job = self
            .connection
            .query_row(
                "SELECT v.clip_id,v.revision,c.mime,c.kind,c.payload
                 FROM clip_vision v JOIN clips c ON c.id=v.clip_id
                 WHERE v.state='queued'
                 ORDER BY CASE v.origin WHEN 'capture' THEN 0 WHEN 'manual' THEN 1 ELSE 2 END,
                 v.requested_at LIMIT 1",
                [],
                |row| {
                    Ok(VisionJob {
                        clip_id: row.get(0)?,
                        revision: row.get(1)?,
                        mime: row.get(2)?,
                        kind: row.get(3)?,
                        payload: row.get(4)?,
                    })
                },
            )
            .optional()?;
        if let Some(job) = &job {
            self.connection.execute(
                "UPDATE clip_vision SET state='running',error_code=NULL WHERE clip_id=?1 AND revision=?2",
                params![job.clip_id, job.revision],
            )?;
        }
        Ok(job)
    }

    pub fn complete_vision(
        &mut self,
        job: &VisionJob,
        ocr_text: &str,
        labels: &[VisionLabel],
        ocr_model: &str,
        object_model: &str,
    ) -> Result<bool> {
        let transaction = self.connection.transaction()?;
        let changed = transaction.execute(
            "UPDATE clip_vision SET state='complete',ocr_text=?1,object_terms=?2,
             ocr_model=?3,object_model=?4,analyzed_at=?5,error_code=NULL
             WHERE clip_id=?6 AND revision=?7 AND state='running'
             AND EXISTS(SELECT 1 FROM clips WHERE id=?6 AND created_at=?7)",
            params![
                ocr_text,
                labels
                    .iter()
                    .map(|label| label.label.as_str())
                    .collect::<Vec<_>>()
                    .join(" "),
                ocr_model,
                object_model,
                Utc::now().timestamp(),
                job.clip_id,
                job.revision
            ],
        )?;
        if changed == 1 {
            transaction.execute(
                "DELETE FROM clip_vision_labels WHERE clip_id=?1",
                [job.clip_id],
            )?;
            for label in labels {
                transaction.execute(
                    "INSERT INTO clip_vision_labels(clip_id,label,confidence,count) VALUES(?1,?2,?3,?4)",
                    params![job.clip_id, label.label, label.confidence, label.count],
                )?;
            }
        }
        transaction.commit()?;
        Ok(changed == 1)
    }

    pub fn fail_vision(&mut self, job: &VisionJob, code: &str) -> Result<()> {
        let code = code.chars().take(48).collect::<String>();
        self.connection.execute(
            "UPDATE clip_vision SET state='failed',error_code=?1 WHERE clip_id=?2 AND revision=?3 AND state='running'",
            params![code, job.clip_id, job.revision],
        )?;
        Ok(())
    }

    pub fn mark_vision_sensitive(&mut self, id: i64) -> Result<()> {
        let transaction = self.connection.transaction()?;
        transaction.execute("UPDATE clips SET sensitive=1 WHERE id=?1", [id])?;
        transaction.execute("DELETE FROM clip_vision WHERE clip_id=?1", [id])?;
        transaction.commit()?;
        Ok(())
    }

    pub fn vision_details(&self, id: i64) -> Result<Option<VisionDetails>> {
        let details = self
            .connection
            .query_row(
                "SELECT clip_id,state,ocr_text,ocr_model,object_model,analyzed_at,error_code
             FROM clip_vision WHERE clip_id=?1",
                [id],
                |row| {
                    Ok(VisionDetails {
                        id: row.get::<_, i64>(0)?.to_string(),
                        state: row.get(1)?,
                        ocr_text: row.get(2)?,
                        labels: Vec::new(),
                        ocr_model: row.get(3)?,
                        object_model: row.get(4)?,
                        analyzed_at: row.get(5)?,
                        error_code: row.get(6)?,
                    })
                },
            )
            .optional()?;
        let Some(mut details) = details else {
            return Ok(None);
        };
        details.labels = self.vision_labels(id)?;
        Ok(Some(details))
    }

    pub fn vision_status(&self) -> Result<serde_json::Value> {
        let counts = |state: &str| -> Result<i64> {
            self.connection
                .query_row(
                    "SELECT count(*) FROM clip_vision WHERE state=?1",
                    [state],
                    |row| row.get(0),
                )
                .map_err(Into::into)
        };
        let eligible: i64 = self.connection.query_row(
            "SELECT count(*) FROM clips WHERE placeholder=0 AND sensitive=0
             AND (kind='image' OR (kind='file' AND mime='text/uri-list'))",
            [],
            |row| row.get(0),
        )?;
        Ok(serde_json::json!({
            "eligible": eligible,
            "queued": counts("queued")?,
            "running": counts("running")?,
            "complete": counts("complete")?,
            "failed": counts("failed")?,
            "ocrModel": crate::vision::OCR_MODEL,
            "objectModel": crate::vision::OBJECT_MODEL,
        }))
    }

    pub fn set_favorite(&mut self, id: i64, favorite: bool) -> Result<()> {
        self.connection.execute(
            "UPDATE clips SET favorite=?1, updated_at=?2 WHERE id=?3",
            params![favorite, Utc::now().timestamp(), id],
        )?;
        Ok(())
    }

    pub fn rename(&mut self, id: i64, title: &str) -> Result<()> {
        let title: String = title.chars().take(200).collect();
        self.connection.execute(
            "UPDATE clips SET title=?1, updated_at=?2 WHERE id=?3",
            params![title, Utc::now().timestamp(), id],
        )?;
        Ok(())
    }

    pub fn delete(&mut self, id: i64) -> Result<()> {
        self.connection
            .execute("DELETE FROM clips WHERE id=?1", [id])?;
        Ok(())
    }

    pub fn clear_unpinned(&mut self) -> Result<usize> {
        self.connection
            .execute(
                "DELETE FROM clips WHERE favorite=0 AND NOT EXISTS
                 (SELECT 1 FROM clip_collections cc WHERE cc.clip_id=clips.id)",
                [],
            )
            .map_err(Into::into)
    }

    #[allow(dead_code)]
    pub fn create_collection(&mut self, name: &str, color: &str) -> Result<i64> {
        let name: String = name.trim().chars().take(64).collect();
        if name.is_empty() {
            bail!("collection name cannot be empty");
        }
        self.connection.execute(
            "INSERT INTO collections(name,color) VALUES(?1,?2)
             ON CONFLICT(name) DO UPDATE SET color=excluded.color",
            params![name, color],
        )?;
        self.connection
            .query_row("SELECT id FROM collections WHERE name=?1", [name], |row| {
                row.get(0)
            })
            .map_err(Into::into)
    }

    #[allow(dead_code)]
    pub fn add_to_collection(&mut self, clip_id: i64, collection_id: i64) -> Result<()> {
        self.connection.execute(
            "INSERT OR IGNORE INTO clip_collections(clip_id,collection_id) VALUES(?1,?2)",
            params![clip_id, collection_id],
        )?;
        Ok(())
    }

    pub fn stats(&self) -> Result<serde_json::Value> {
        let (count, bytes): (i64, i64) = self.connection.query_row(
            "SELECT count(*),coalesce(sum(size),0) FROM clips",
            [],
            |row| Ok((row.get(0)?, row.get(1)?)),
        )?;
        Ok(serde_json::json!({
            "items": count,
            "bytes": bytes,
            "memoryOnly": self.memory_only,
            "warning": self.warning,
        }))
    }

    pub fn apply_retention(&mut self, config: &Config) -> Result<()> {
        self.prune(config)
    }

    fn prune(&mut self, config: &Config) -> Result<()> {
        let now = Utc::now().timestamp();
        let oldest = now - i64::from(config.retention_days) * 86400;
        self.connection.execute(
            "DELETE FROM clips WHERE favorite=0
             AND NOT EXISTS (SELECT 1 FROM clip_collections cc WHERE cc.clip_id=clips.id)
             AND ((expires_at IS NOT NULL AND expires_at<?1) OR created_at<?2)",
            params![now, oldest],
        )?;
        self.connection.execute(
            "DELETE FROM clips WHERE id IN (
               SELECT c.id FROM clips c
               WHERE c.favorite=0 AND NOT EXISTS
                 (SELECT 1 FROM clip_collections cc WHERE cc.clip_id=c.id)
               ORDER BY c.created_at DESC LIMIT -1 OFFSET ?1
             )",
            [config.max_unpinned_items as i64],
        )?;
        let budget = (config.soft_budget_mib * 1024 * 1024) as i64;
        let mut total: i64 = self.connection.query_row(
            "SELECT coalesce(sum(size),0) FROM clips WHERE favorite=0 AND NOT EXISTS
             (SELECT 1 FROM clip_collections cc WHERE cc.clip_id=clips.id)",
            [],
            |row| row.get(0),
        )?;
        while total > budget {
            let removed: Option<(i64, i64)> = self
                .connection
                .query_row(
                    "SELECT id,size FROM clips WHERE favorite=0 AND NOT EXISTS
                     (SELECT 1 FROM clip_collections cc WHERE cc.clip_id=clips.id)
                     ORDER BY created_at ASC LIMIT 1",
                    [],
                    |row| Ok((row.get(0)?, row.get(1)?)),
                )
                .optional()?;
            let Some((id, size)) = removed else { break };
            self.delete(id)?;
            total -= size;
        }
        Ok(())
    }

    fn hydrate_relations(&self, items: &mut [Item]) -> Result<()> {
        if items.is_empty() {
            return Ok(());
        }
        let ids = items
            .iter()
            .map(|item| item.id.parse::<i64>())
            .collect::<Result<Vec<_>, _>>()?;
        let indexes = ids
            .iter()
            .enumerate()
            .map(|(index, id)| (*id, index))
            .collect::<HashMap<_, _>>();
        let placeholders = (1..=ids.len())
            .map(|index| format!("?{index}"))
            .collect::<Vec<_>>()
            .join(",");

        let mut tag_statement = self.connection.prepare(&format!(
            "SELECT ct.clip_id,t.name FROM clip_tags ct
             JOIN tags t ON t.id=ct.tag_id
             WHERE ct.clip_id IN ({placeholders}) ORDER BY ct.clip_id,t.name"
        ))?;
        let tag_rows = tag_statement.query_map(params_from_iter(ids.iter()), |row| {
            Ok((row.get::<_, i64>(0)?, row.get::<_, String>(1)?))
        })?;
        for row in tag_rows {
            let (clip_id, name) = row?;
            if let Some(index) = indexes.get(&clip_id) {
                items[*index].tags.push(name);
            }
        }

        let mut collection_statement = self.connection.prepare(&format!(
            "SELECT cc.clip_id,c.name FROM clip_collections cc
             JOIN collections c ON c.id=cc.collection_id
             WHERE cc.clip_id IN ({placeholders})
             ORDER BY cc.clip_id,cc.position,c.name"
        ))?;
        let collection_rows = collection_statement
            .query_map(params_from_iter(ids.iter()), |row| {
                Ok((row.get::<_, i64>(0)?, row.get::<_, String>(1)?))
            })?;
        for row in collection_rows {
            let (clip_id, name) = row?;
            if let Some(index) = indexes.get(&clip_id) {
                items[*index].collections.push(name);
            }
        }
        Ok(())
    }

    fn hydrate_vision(&self, items: &mut [Item]) -> Result<()> {
        if items.is_empty() {
            return Ok(());
        }
        let indexes = items
            .iter()
            .enumerate()
            .map(|(index, item)| item.id.parse::<i64>().map(|id| (id, index)))
            .collect::<Result<HashMap<_, _>, _>>()?;
        let ids = indexes.keys().copied().collect::<Vec<_>>();
        let placeholders = (1..=ids.len())
            .map(|index| format!("?{index}"))
            .collect::<Vec<_>>()
            .join(",");
        let mut statement = self.connection.prepare(&format!(
            "SELECT clip_id,state,ocr_text!='' FROM clip_vision
             WHERE clip_id IN ({placeholders})"
        ))?;
        let rows = statement.query_map(params_from_iter(ids.iter()), |row| {
            Ok((
                row.get::<_, i64>(0)?,
                row.get::<_, String>(1)?,
                row.get::<_, bool>(2)?,
            ))
        })?;
        for row in rows {
            let (clip_id, state, has_text) = row?;
            if let Some(index) = indexes.get(&clip_id) {
                items[*index].metadata.vision = Some(VisionSummary {
                    state,
                    has_text,
                    labels: Vec::new(),
                });
            }
        }

        let mut label_statement = self.connection.prepare(&format!(
            "SELECT clip_id,label,confidence,count FROM clip_vision_labels
             WHERE clip_id IN ({placeholders})
             ORDER BY clip_id,confidence DESC,label"
        ))?;
        let label_rows = label_statement.query_map(params_from_iter(ids.iter()), |row| {
            Ok((
                row.get::<_, i64>(0)?,
                VisionLabel {
                    label: row.get(1)?,
                    confidence: row.get(2)?,
                    count: row.get::<_, i64>(3)? as u32,
                },
            ))
        })?;
        for row in label_rows {
            let (clip_id, label) = row?;
            if let Some(index) = indexes.get(&clip_id)
                && let Some(summary) = items[*index].metadata.vision.as_mut()
                && summary.labels.len() < 3
            {
                summary.labels.push(label);
            }
        }
        Ok(())
    }

    fn vision_labels(&self, id: i64) -> Result<Vec<VisionLabel>> {
        let mut statement = self.connection.prepare(
            "SELECT label,confidence,count FROM clip_vision_labels
             WHERE clip_id=?1 ORDER BY confidence DESC,label",
        )?;
        statement
            .query_map([id], |row| {
                Ok(VisionLabel {
                    label: row.get(0)?,
                    confidence: row.get(1)?,
                    count: row.get::<_, i64>(2)? as u32,
                })
            })?
            .collect::<rusqlite::Result<Vec<_>>>()
            .map_err(Into::into)
    }

    pub fn file_size(&self) -> u64 {
        if self.memory_only {
            0
        } else {
            fs::metadata(data_dir().join("yobu.db"))
                .map(|metadata| metadata.len())
                .unwrap_or(0)
        }
    }
}

fn row_to_item(row: &rusqlite::Row<'_>) -> rusqlite::Result<Item> {
    let placeholder: bool = row.get(13)?;
    let favorite: bool = row.get(11)?;
    let kind: String = row.get(2)?;
    let language: Option<String> = row.get(14)?;
    let mut actions = Vec::new();
    if !placeholder {
        actions.push(Action {
            id: "paste".into(),
            label: "Paste".into(),
            icon: "edit-paste".into(),
            destructive: false,
        });
        actions.push(Action {
            id: "copy".into(),
            label: "Copy".into(),
            icon: "edit-copy".into(),
            destructive: false,
        });
        if kind == "url" {
            actions.push(Action {
                id: "open".into(),
                label: "Copy and open".into(),
                icon: "internet-web-browser".into(),
                destructive: false,
            });
        }
    }
    actions.extend([
        Action {
            id: if favorite { "unfavorite" } else { "favorite" }.into(),
            label: if favorite { "Unfavorite" } else { "Favorite" }.into(),
            icon: "starred".into(),
            destructive: false,
        },
        Action {
            id: "delete".into(),
            label: "Delete".into(),
            icon: "user-trash".into(),
            destructive: true,
        },
    ]);
    let source_id: String = row.get(7)?;
    let raw_preview: String = row.get(4)?;
    let preview = if kind == "code" {
        prettify_code_preview(&raw_preview, language.as_deref())
    } else {
        raw_preview
    };
    let icon = kind_icon(&kind).into();
    Ok(Item {
        id: row.get::<_, i64>(0)?.to_string(),
        provider: "clipboard".into(),
        kind,
        title: row.get(3)?,
        subtitle: row.get(1)?,
        preview,
        icon,
        created_at: row.get(6)?,
        source: Some(SourceApp {
            icon: row.get(9)?,
            id: source_id,
            name: row.get(8)?,
            confidence: row.get(10)?,
        }),
        favorite,
        sensitive: row.get(12)?,
        placeholder,
        size: row.get(5)?,
        tags: Vec::new(),
        collections: Vec::new(),
        actions,
        metadata: ItemMetadata {
            language,
            vision: None,
        },
    })
}

fn kind_icon(kind: &str) -> &'static str {
    match kind {
        "url" => "internet-web-browser",
        "image" => "image-x-generic",
        "file" => "text-x-generic",
        "code" => "text-x-script",
        "color" => "applications-graphics",
        "emoji" => "face-smile",
        "html" => "text-html",
        "data-url" => "application-octet-stream",
        "email" => "mail-message-new",
        "phone" => "call-start",
        "oversize" => "dialog-warning",
        _ => "edit-paste",
    }
}

fn fts_query(query: &str) -> String {
    query
        .split_whitespace()
        .take(12)
        .map(|token| format!("\"{}\"*", token.replace('"', "\"\"")))
        .collect::<Vec<_>>()
        .join(" AND ")
}

#[derive(Clone, Copy)]
enum VisionQueryScope {
    Unified,
    Ocr,
    Object,
}

fn vision_query_scope(query: &str) -> (VisionQueryScope, &str) {
    if query
        .get(..4)
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case("ocr:"))
    {
        (VisionQueryScope::Ocr, query[4..].trim())
    } else if query
        .get(..7)
        .is_some_and(|prefix| prefix.eq_ignore_ascii_case("object:"))
    {
        (VisionQueryScope::Object, query[7..].trim())
    } else {
        (VisionQueryScope::Unified, query)
    }
}

#[cfg(test)]
mod tests {
    use chrono::Utc;
    use rusqlite::params;
    use tempfile::NamedTempFile;

    use super::Store;
    use crate::{
        code_detection::CodeClassification,
        config::Config,
        model::{CaptureRecord, SourceApp, VisionLabel},
    };

    #[test]
    fn inserts_searches_and_favorites() {
        let file = NamedTempFile::new().unwrap();
        let key = [7_u8; 32];
        let mut store = Store::open_at(file.path(), &key).unwrap();
        let id = store
            .insert(
                CaptureRecord {
                    mime: "text/plain".into(),
                    kind: "text".into(),
                    title: "hello".into(),
                    preview: "hello searchable world".into(),
                    payload: Some(b"hello searchable world".to_vec()),
                    size: 22,
                    placeholder: false,
                    sensitive: false,
                    source: SourceApp::default(),
                },
                None,
                &Config::default(),
            )
            .unwrap()
            .unwrap();
        assert_eq!(
            store.query_clipboard("searchable", 20).unwrap().items.len(),
            1
        );
        store.set_favorite(id, true).unwrap();
        assert!(store.query_clipboard("", 20).unwrap().items[0].favorite);
        store
            .connection
            .execute("INSERT INTO tags(name) VALUES('snippet')", [])
            .unwrap();
        store
            .connection
            .execute(
                "INSERT INTO clip_tags(clip_id,tag_id) VALUES(?1,(SELECT id FROM tags WHERE name='snippet'))",
                [id],
            )
            .unwrap();
        store
            .connection
            .execute(
                "INSERT INTO collections(name,color) VALUES('work','#123456')",
                [],
            )
            .unwrap();
        store
            .connection
            .execute(
                "INSERT INTO clip_collections(clip_id,collection_id) VALUES(?1,(SELECT id FROM collections WHERE name='work'))",
                [id],
            )
            .unwrap();
        let related = store.query_clipboard("searchable", 20).unwrap().items;
        assert_eq!(related[0].tags, ["snippet"]);
        assert_eq!(related[0].collections, ["work"]);

        let url = b"https://example.com".to_vec();
        store
            .insert(
                CaptureRecord {
                    mime: "text/plain".into(),
                    kind: "url".into(),
                    title: "example.com".into(),
                    preview: "https://example.com".into(),
                    payload: Some(url.clone()),
                    size: url.len(),
                    placeholder: false,
                    sensitive: false,
                    source: SourceApp::default(),
                },
                None,
                &Config::default(),
            )
            .unwrap();
        let url_item = store.query_clipboard("example.com", 20).unwrap().items;
        assert!(url_item[0].actions.iter().any(|action| action.id == "open"));
    }

    #[test]
    fn duplicate_payload_refreshes_its_classification() {
        let file = NamedTempFile::new().unwrap();
        let key = [8_u8; 32];
        let mut store = Store::open_at(file.path(), &key).unwrap();
        let config = Config::default();
        let payload = "🤗".as_bytes().to_vec();
        let old_id = store
            .insert(
                CaptureRecord {
                    mime: "text/plain".into(),
                    kind: "text".into(),
                    title: "🤗".into(),
                    preview: "🤗".into(),
                    payload: Some(payload.clone()),
                    size: payload.len(),
                    placeholder: false,
                    sensitive: false,
                    source: SourceApp::default(),
                },
                None,
                &config,
            )
            .unwrap()
            .unwrap();
        let refreshed_id = store
            .insert(
                CaptureRecord {
                    mime: "text/plain;charset=utf-8".into(),
                    kind: "emoji".into(),
                    title: "Emoji".into(),
                    preview: "🤗".into(),
                    payload: Some(payload.clone()),
                    size: payload.len(),
                    placeholder: false,
                    sensitive: false,
                    source: SourceApp::default(),
                },
                None,
                &config,
            )
            .unwrap()
            .unwrap();

        let items = store.query_clipboard("", 20).unwrap().items;
        assert_eq!(refreshed_id, old_id);
        assert_eq!(items.len(), 1);
        assert_eq!(items[0].kind, "emoji");
    }

    #[test]
    fn indexes_ocr_and_object_labels_without_changing_the_clip_preview() {
        let file = NamedTempFile::new().unwrap();
        let key = [11_u8; 32];
        let mut store = Store::open_at(file.path(), &key).unwrap();
        let payload = b"synthetic image bytes".to_vec();
        let id = store
            .insert(
                CaptureRecord {
                    mime: "image/png".into(),
                    kind: "image".into(),
                    title: "Image".into(),
                    preview: "image/png".into(),
                    payload: Some(payload.clone()),
                    size: payload.len(),
                    placeholder: false,
                    sensitive: false,
                    source: SourceApp::default(),
                },
                None,
                &Config::default(),
            )
            .unwrap()
            .unwrap();
        assert!(store.enqueue_vision(id, "manual", true).unwrap());
        let job = store.next_vision_job().unwrap().unwrap();
        store
            .complete_vision(
                &job,
                "İstanbul departure board",
                &[VisionLabel {
                    label: "train".into(),
                    confidence: 0.91,
                    count: 2,
                }],
                "ocr-test",
                "objects-test",
            )
            .unwrap();

        assert_eq!(
            store.query_clipboard("departure", 20).unwrap().items.len(),
            1
        );
        assert_eq!(
            store
                .query_clipboard("ocr:istanbul", 20)
                .unwrap()
                .items
                .len(),
            1
        );
        let object = store.query_clipboard("object:train", 20).unwrap().items;
        assert_eq!(object.len(), 1);
        assert_eq!(object[0].preview, "image/png");
        assert_eq!(
            object[0].metadata.vision.as_ref().unwrap().labels[0].count,
            2
        );
        assert!(
            store
                .query_clipboard("ocr:train", 20)
                .unwrap()
                .items
                .is_empty()
        );
        assert!(store.query_clipboard("özel", 20).is_ok());
        assert!(store.query_clipboard("ocr:", 20).unwrap().items.is_empty());
        assert!(
            store
                .query_clipboard("object:   ", 20)
                .unwrap()
                .items
                .is_empty()
        );

        store.delete(id).unwrap();
        assert!(store.vision_details(id).unwrap().is_none());
    }

    #[test]
    fn stores_language_and_only_prettifies_the_wire_preview() {
        let file = NamedTempFile::new().unwrap();
        let key = [10_u8; 32];
        let mut store = Store::open_at(file.path(), &key).unwrap();
        let payload = b"\n\tfn main() {\n\t\tprintln!(\"hello\");\n\t}\n".to_vec();
        let id = store
            .insert(
                CaptureRecord {
                    mime: "text/plain".into(),
                    kind: "code".into(),
                    title: "Rust code".into(),
                    preview: String::from_utf8_lossy(&payload).into_owned(),
                    payload: Some(payload.clone()),
                    size: payload.len(),
                    placeholder: false,
                    sensitive: false,
                    source: SourceApp::default(),
                },
                Some(&CodeClassification {
                    detector: "magika-standard_v3_3".into(),
                    language: "rust".into(),
                    confidence: 0.94,
                }),
                &Config::default(),
            )
            .unwrap()
            .unwrap();

        let item = store.query_clipboard("", 20).unwrap().items.remove(0);
        assert_eq!(item.metadata.language.as_deref(), Some("rust"));
        assert_eq!(item.preview, "fn main() {\n    println!(\"hello\");\n}");
        assert_eq!(store.payload(id).unwrap().unwrap().1, payload);

        store.delete(id).unwrap();
        let classifications: i64 = store
            .connection
            .query_row("SELECT count(*) FROM clip_classifications", [], |row| {
                row.get(0)
            })
            .unwrap();
        assert_eq!(classifications, 0);
    }

    #[test]
    fn search_10k_meets_interactive_budget() {
        let file = NamedTempFile::new().unwrap();
        let key = [9_u8; 32];
        let mut store = Store::open_at(file.path(), &key).unwrap();
        let now = Utc::now().timestamp();
        let transaction = store.connection.transaction().unwrap();
        {
            let mut insert = transaction
                .prepare(
                    "INSERT INTO clips (
                       digest,mime,kind,title,preview,size,created_at,updated_at,
                       source_id,source_name,source_icon,source_confidence
                     ) VALUES (?1,'text/plain','text',?2,?3,32,?4,?4,
                       'test','Test','application-x-executable',1.0)",
                )
                .unwrap();
            for index in 0..10_000 {
                insert
                    .execute(params![
                        format!("digest-{index}"),
                        format!("Synthetic {index}"),
                        format!("bounded benchmark needle{index}"),
                        now + i64::from(index)
                    ])
                    .unwrap();
            }
        }
        transaction.commit().unwrap();
        let response = store.query_clipboard("needle9999", 80).unwrap();
        assert_eq!(response.items.len(), 1);
        assert!(
            response.elapsed_micros < 25_000,
            "10k search took {} µs",
            response.elapsed_micros
        );
    }
}
