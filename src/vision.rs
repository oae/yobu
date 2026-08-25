use std::{
    collections::{HashMap, VecDeque},
    io::{Cursor, Read},
    os::unix::fs::MetadataExt,
    sync::{Arc, Condvar, Mutex},
    thread,
    time::{Duration, Instant},
};

use anyhow::{Context, Result, anyhow, bail};
use image::{DynamicImage, GenericImageView, ImageFormat, RgbImage, imageops::FilterType};
use ort::{session::Session, value::Tensor};

use crate::{
    config::VisionConfig,
    model::VisionLabel,
    security::{SafeLocalUri, looks_sensitive, open_safe_local_uri},
    store::VisionJob,
};

pub const OCR_MODEL: &str = "PP-OCRv5-mobile-det+latin-rec";
pub const OBJECT_MODEL: &str = "YOLOX-Nano-COCO";

const OCR_DET_MODEL: &[u8] = include_bytes!("models/ppocrv5-mobile-det.onnx");
const OCR_REC_MODEL: &[u8] = include_bytes!("models/ppocrv5-latin-mobile-rec.onnx");
const OCR_REC_CONFIG: &str = include_str!("models/ppocrv5-latin-mobile-rec.yml");
const YOLOX_MODEL: &[u8] = include_bytes!("models/yolox-nano.onnx");

const MAX_DIRECT_IMAGE_BYTES: usize = 25 * 1024 * 1024;
const MAX_LOCAL_IMAGE_BYTES: u64 = 16 * 1024 * 1024;
const MAX_IMAGE_SIDE: u32 = 8_192;
const MAX_IMAGE_PIXELS: u64 = 20_000_000;
const MAX_OCR_BOXES: usize = 64;
const MAX_OCR_CHARACTERS: usize = 8_192;

#[derive(Default)]
struct SchedulerState {
    interaction_until: Option<Instant>,
}

pub struct VisionScheduler {
    state: Mutex<SchedulerState>,
    wake: Condvar,
}

impl VisionScheduler {
    pub fn new() -> Self {
        Self {
            state: Mutex::new(SchedulerState::default()),
            wake: Condvar::new(),
        }
    }

    pub fn notify(&self) {
        self.wake.notify_one();
    }

    pub fn set_interaction_active(&self, active: bool) {
        let mut state = self.state.lock().unwrap();
        state.interaction_until = active.then(|| Instant::now() + Duration::from_secs(2));
        self.wake.notify_one();
    }

    pub fn start(self: &Arc<Self>, runtime: Arc<crate::ipc::Runtime>) {
        let scheduler = Arc::clone(self);
        thread::Builder::new()
            .name("yobu-vision".into())
            .spawn(move || scheduler.worker(runtime))
            .expect("unable to start vision worker");
    }

    fn worker(&self, runtime: Arc<crate::ipc::Runtime>) {
        // This applies only to the worker thread on Linux.
        unsafe {
            libc::setpriority(libc::PRIO_PROCESS, libc::gettid() as u32, 10);
        }
        let mut engine = VisionEngine::new();
        loop {
            let config = runtime.config.read().unwrap().vision.clone();
            if !config.enabled || (!config.ocr_enabled && !config.object_detection_enabled) {
                self.wait(Duration::from_secs(30));
                continue;
            }
            if config.pause_while_yobu_visible {
                let active_for = self
                    .state
                    .lock()
                    .unwrap()
                    .interaction_until
                    .and_then(|until| until.checked_duration_since(Instant::now()));
                if let Some(duration) = active_for {
                    self.wait(duration.min(Duration::from_secs(2)));
                    continue;
                }
            }
            let next_job = {
                let mut store = runtime.store.lock().unwrap();
                store.next_vision_job()
            };
            let job = match next_job {
                Ok(Some(job)) => job,
                Ok(None) => {
                    self.wait(Duration::from_secs(30));
                    continue;
                }
                Err(_) => {
                    self.wait(Duration::from_secs(2));
                    continue;
                }
            };
            let result = engine.analyze(&job, &config);
            match result {
                Ok(output) if output.sensitive => {
                    let mut store = runtime.store.lock().unwrap();
                    let _ = store.mark_vision_sensitive(job.clip_id);
                }
                Ok(output) => {
                    let current = runtime.config.read().unwrap().vision.clone();
                    let mut store = runtime.store.lock().unwrap();
                    if current.enabled
                        && current.ocr_enabled == config.ocr_enabled
                        && current.object_detection_enabled == config.object_detection_enabled
                        && current.analyze_local_image_files == config.analyze_local_image_files
                    {
                        let _ = store.complete_vision(
                            &job,
                            &output.ocr_text,
                            &output.labels,
                            output.ocr_model,
                            output.object_model,
                        );
                    } else {
                        let _ = store.fail_vision(&job, "cancelled");
                    }
                }
                Err(error) => {
                    let mut store = runtime.store.lock().unwrap();
                    let _ = store.fail_vision(&job, classify_error(&error));
                }
            }
            let _ = crate::ipc::publish_generation();
        }
    }

    fn wait(&self, duration: Duration) {
        let state = self.state.lock().unwrap();
        let _unused = self.wake.wait_timeout(state, duration).unwrap();
    }
}

fn classify_error(error: &anyhow::Error) -> &'static str {
    for code in [
        "image_too_large",
        "unsupported_source",
        "invalid_uri_list",
        "source_changed",
        "unsupported_image",
        "unsafe_dimensions",
        "decode_failed",
    ] {
        if error.chain().any(|cause| cause.to_string() == code) {
            return code;
        }
    }
    "inference_failed"
}

#[derive(Debug)]
pub struct VisionOutput {
    pub ocr_text: String,
    pub labels: Vec<VisionLabel>,
    pub ocr_model: &'static str,
    pub object_model: &'static str,
    pub sensitive: bool,
}

pub struct VisionEngine {
    detector: Option<Session>,
    recognizer: Option<Session>,
    objects: Option<Session>,
    characters: Vec<String>,
}

impl VisionEngine {
    pub fn new() -> Self {
        Self {
            detector: None,
            recognizer: None,
            objects: None,
            characters: parse_character_dictionary(OCR_REC_CONFIG),
        }
    }

    pub fn analyze(&mut self, job: &VisionJob, config: &VisionConfig) -> Result<VisionOutput> {
        let bytes = load_job_image(job, config)?;
        let image = decode_bounded_image(&bytes)?;
        let ocr_text = if config.ocr_enabled {
            self.run_ocr(&image)?
        } else {
            String::new()
        };
        if !ocr_text.is_empty() && looks_sensitive(&ocr_text) {
            return Ok(VisionOutput {
                ocr_text: String::new(),
                labels: Vec::new(),
                ocr_model: OCR_MODEL,
                object_model: OBJECT_MODEL,
                sensitive: true,
            });
        }
        let labels = if config.object_detection_enabled {
            self.run_objects(&image)?
        } else {
            Vec::new()
        };
        Ok(VisionOutput {
            ocr_text,
            labels,
            ocr_model: if config.ocr_enabled { OCR_MODEL } else { "" },
            object_model: if config.object_detection_enabled {
                OBJECT_MODEL
            } else {
                ""
            },
            sensitive: false,
        })
    }

    fn detector(&mut self) -> Result<&mut Session> {
        if self.detector.is_none() {
            self.detector = Some(load_session(OCR_DET_MODEL)?);
        }
        Ok(self.detector.as_mut().expect("detector initialized"))
    }

    fn recognizer(&mut self) -> Result<&mut Session> {
        if self.recognizer.is_none() {
            self.recognizer = Some(load_session(OCR_REC_MODEL)?);
        }
        Ok(self.recognizer.as_mut().expect("recognizer initialized"))
    }

    fn object_detector(&mut self) -> Result<&mut Session> {
        if self.objects.is_none() {
            self.objects = Some(load_session(YOLOX_MODEL)?);
        }
        Ok(self.objects.as_mut().expect("object detector initialized"))
    }

    fn run_ocr(&mut self, image: &DynamicImage) -> Result<String> {
        let (input, height, width, scale_x, scale_y) = detection_input(image);
        let output = self.detector()?.run(ort::inputs![Tensor::from_array((
            [1_usize, 3, height, width],
            input,
        ))?])?;
        let (shape, probabilities) = output[0].try_extract_tensor::<f32>()?;
        if shape.len() != 4 || shape[0] != 1 || shape[1] != 1 {
            bail!("unexpected OCR detector output");
        }
        let output_height = shape[2] as usize;
        let output_width = shape[3] as usize;
        let probabilities = probabilities.to_vec();
        drop(output);
        let boxes = detection_boxes(
            &probabilities,
            output_height,
            output_width,
            scale_x,
            scale_y,
            image.width(),
            image.height(),
        );
        if boxes.is_empty() {
            return Ok(String::new());
        }

        let rgb = image.to_rgb8();
        let mut lines = Vec::new();
        for batch in boxes.chunks(8) {
            let crops = batch
                .iter()
                .map(|bounds| crop_box(&rgb, *bounds))
                .collect::<Vec<_>>();
            let (tensor, batch_size, width) = recognition_input(&crops);
            let output = self.recognizer()?.run(ort::inputs![Tensor::from_array((
                [batch_size, 3, 48, width],
                tensor,
            ))?])?;
            let (shape, values) = output[0].try_extract_tensor::<f32>()?;
            if shape.len() != 3 || shape[0] as usize != batch_size {
                bail!("unexpected OCR recognizer output");
            }
            let output_batch = shape[0] as usize;
            let output_steps = shape[1] as usize;
            let output_classes = shape[2] as usize;
            let values = values.to_vec();
            drop(output);
            lines.extend(decode_ctc(
                &values,
                output_batch,
                output_steps,
                output_classes,
                &self.characters,
            ));
        }

        let mut text = String::new();
        for (line, confidence) in lines {
            if confidence < 0.50 || line.trim().is_empty() {
                continue;
            }
            if !text.is_empty() {
                text.push('\n');
            }
            for character in line.chars().filter(|character| {
                !character.is_control() || matches!(character, '\n' | '\r' | '\t')
            }) {
                if text.chars().count() >= MAX_OCR_CHARACTERS {
                    break;
                }
                text.push(character);
            }
            if text.chars().count() >= MAX_OCR_CHARACTERS {
                break;
            }
        }
        Ok(text)
    }

    fn run_objects(&mut self, image: &DynamicImage) -> Result<Vec<VisionLabel>> {
        let (input, ratio) = yolox_input(image);
        let output = self
            .object_detector()?
            .run(ort::inputs![Tensor::from_array((
                [1_usize, 3, 416, 416],
                input,
            ))?])?;
        let (shape, values) = output[0].try_extract_tensor::<f32>()?;
        if shape.len() != 3 || shape[0] != 1 || shape[2] != 85 {
            bail!("unexpected object detector output");
        }
        let mut detections = decode_yolox(values, ratio);
        detections.sort_by(|left, right| right.score.total_cmp(&left.score));
        let mut kept: Vec<Detection> = Vec::new();
        for detection in detections {
            if kept.len() >= 20 {
                break;
            }
            if kept.iter().any(|existing| {
                existing.class == detection.class
                    && intersection_over_union(existing, &detection) > 0.45
            }) {
                continue;
            }
            kept.push(detection);
        }
        let mut aggregated: HashMap<usize, (f32, u32)> = HashMap::new();
        for detection in kept {
            let entry = aggregated.entry(detection.class).or_insert((0.0, 0));
            entry.0 = entry.0.max(detection.score);
            entry.1 += 1;
        }
        let mut labels = aggregated
            .into_iter()
            .filter_map(|(class, (confidence, count))| {
                COCO_CLASSES.get(class).map(|label| VisionLabel {
                    label: (*label).into(),
                    confidence,
                    count,
                })
            })
            .collect::<Vec<_>>();
        labels.sort_by(|left, right| right.confidence.total_cmp(&left.confidence));
        Ok(labels)
    }
}

fn load_session(model: &[u8]) -> Result<Session> {
    Session::builder()
        .map_err(|_| anyhow!("unable to configure embedded vision model"))?
        .with_intra_threads(1)
        .map_err(|_| anyhow!("unable to configure embedded vision model"))?
        .with_inter_threads(1)
        .map_err(|_| anyhow!("unable to configure embedded vision model"))?
        .commit_from_memory(model)
        .context("unable to initialize embedded vision model")
}

fn load_job_image(job: &VisionJob, config: &VisionConfig) -> Result<Vec<u8>> {
    if job.kind == "image" {
        if job.payload.len() > MAX_DIRECT_IMAGE_BYTES {
            bail!("image_too_large");
        }
        return Ok(job.payload.clone());
    }
    if job.kind != "file" || job.mime != "text/uri-list" || !config.analyze_local_image_files {
        bail!("unsupported_source");
    }
    let list = std::str::from_utf8(&job.payload).context("invalid_uri_list")?;
    let uris = list
        .lines()
        .map(str::trim)
        .filter(|line| !line.is_empty() && !line.starts_with('#'))
        .collect::<Vec<_>>();
    if uris.len() != 1 {
        bail!("unsupported_source");
    }
    let SafeLocalUri::RegularFile { mut file, .. } = open_safe_local_uri(uris[0])? else {
        bail!("unsupported_source");
    };
    let before = file.metadata()?;
    if before.len() > MAX_LOCAL_IMAGE_BYTES {
        bail!("image_too_large");
    }
    let mut bytes = Vec::with_capacity(before.len() as usize);
    file.by_ref()
        .take(MAX_LOCAL_IMAGE_BYTES + 1)
        .read_to_end(&mut bytes)?;
    let after = file.metadata()?;
    if bytes.len() as u64 != before.len()
        || after.len() != before.len()
        || after.mtime() != before.mtime()
        || after.mtime_nsec() != before.mtime_nsec()
        || after.ino() != before.ino()
    {
        bail!("source_changed");
    }
    Ok(bytes)
}

fn decode_bounded_image(bytes: &[u8]) -> Result<DynamicImage> {
    let format = image::guess_format(bytes).context("unsupported_image")?;
    if !matches!(
        format,
        ImageFormat::Png | ImageFormat::Jpeg | ImageFormat::WebP
    ) {
        bail!("unsupported_image");
    }
    let (width, height) = image::ImageReader::new(Cursor::new(bytes))
        .with_guessed_format()?
        .into_dimensions()?;
    if width == 0
        || height == 0
        || width > MAX_IMAGE_SIDE
        || height > MAX_IMAGE_SIDE
        || u64::from(width) * u64::from(height) > MAX_IMAGE_PIXELS
    {
        bail!("unsafe_dimensions");
    }
    image::load_from_memory_with_format(bytes, format).context("decode_failed")
}

fn detection_input(image: &DynamicImage) -> (Vec<f32>, usize, usize, f32, f32) {
    let (original_width, original_height) = image.dimensions();
    let scale = (960.0 / original_width.max(original_height) as f32).min(1.0);
    let width = ((original_width as f32 * scale).round() as u32)
        .max(32)
        .div_ceil(32)
        * 32;
    let height = ((original_height as f32 * scale).round() as u32)
        .max(32)
        .div_ceil(32)
        * 32;
    let resized = image
        .resize_exact(width, height, FilterType::Triangle)
        .to_rgb8();
    let plane = width as usize * height as usize;
    let mut input = vec![0.0; plane * 3];
    let mean = [0.485, 0.456, 0.406];
    let std = [0.229, 0.224, 0.225];
    for (index, pixel) in resized.pixels().enumerate() {
        let bgr = [pixel[2], pixel[1], pixel[0]];
        for channel in 0..3 {
            input[channel * plane + index] =
                (bgr[channel] as f32 / 255.0 - mean[channel]) / std[channel];
        }
    }
    (
        input,
        height as usize,
        width as usize,
        original_width as f32 / width as f32,
        original_height as f32 / height as f32,
    )
}

#[derive(Debug, Clone, Copy)]
struct TextBox {
    left: u32,
    top: u32,
    right: u32,
    bottom: u32,
}

fn detection_boxes(
    probabilities: &[f32],
    height: usize,
    width: usize,
    scale_x: f32,
    scale_y: f32,
    original_width: u32,
    original_height: u32,
) -> Vec<TextBox> {
    let mut visited = vec![false; width * height];
    let mut boxes = Vec::new();
    for start in 0..probabilities.len().min(visited.len()) {
        if visited[start] || probabilities[start] < 0.3 {
            continue;
        }
        let mut queue = VecDeque::from([start]);
        visited[start] = true;
        let (mut left, mut right, mut top, mut bottom) = (width, 0, height, 0);
        let (mut score, mut count) = (0.0_f32, 0_usize);
        while let Some(index) = queue.pop_front() {
            let x = index % width;
            let y = index / width;
            left = left.min(x);
            right = right.max(x);
            top = top.min(y);
            bottom = bottom.max(y);
            score += probabilities[index];
            count += 1;
            for (nx, ny) in [
                (x.wrapping_sub(1), y),
                (x + 1, y),
                (x, y.wrapping_sub(1)),
                (x, y + 1),
            ] {
                if nx < width && ny < height {
                    let next = ny * width + nx;
                    if !visited[next] && probabilities[next] >= 0.3 {
                        visited[next] = true;
                        queue.push_back(next);
                    }
                }
            }
        }
        if count == 0
            || score / (count as f32) < 0.6
            || right.saturating_sub(left) < 2
            || bottom.saturating_sub(top) < 2
        {
            continue;
        }
        let expand_x = ((right - left + 1) as f32 * 0.25).ceil() as usize;
        let expand_y = ((bottom - top + 1) as f32 * 0.25).ceil() as usize;
        let left = left.saturating_sub(expand_x);
        let top = top.saturating_sub(expand_y);
        let right = (right + expand_x + 1).min(width);
        let bottom = (bottom + expand_y + 1).min(height);
        let bounds = TextBox {
            left: (left as f32 * scale_x).floor() as u32,
            top: (top as f32 * scale_y).floor() as u32,
            right: ((right as f32 * scale_x).ceil() as u32).min(original_width),
            bottom: ((bottom as f32 * scale_y).ceil() as u32).min(original_height),
        };
        if bounds.right > bounds.left && bounds.bottom > bounds.top {
            boxes.push(bounds);
        }
    }
    boxes.sort_by_key(|bounds| (bounds.top / 12, bounds.left));
    boxes.truncate(MAX_OCR_BOXES);
    boxes
}

fn crop_box(image: &RgbImage, bounds: TextBox) -> RgbImage {
    image::imageops::crop_imm(
        image,
        bounds.left,
        bounds.top,
        bounds.right - bounds.left,
        bounds.bottom - bounds.top,
    )
    .to_image()
}

fn recognition_input(crops: &[RgbImage]) -> (Vec<f32>, usize, usize) {
    let widths = crops
        .iter()
        .map(|crop| {
            ((48.0 * crop.width() as f32 / crop.height().max(1) as f32).ceil() as usize)
                .clamp(1, 3200)
        })
        .collect::<Vec<_>>();
    let max_width = widths.iter().copied().max().unwrap_or(1);
    let plane = 48 * max_width;
    let mut input = vec![0.0; crops.len() * 3 * plane];
    for (batch, (crop, width)) in crops.iter().zip(widths).enumerate() {
        let resized = image::imageops::resize(crop, width as u32, 48, FilterType::Triangle);
        for (index, pixel) in resized.pixels().enumerate() {
            for channel in 0..3 {
                input
                    [(batch * 3 + channel) * plane + (index / width) * max_width + index % width] =
                    pixel[2 - channel] as f32 / 127.5 - 1.0;
            }
        }
    }
    (input, crops.len(), max_width)
}

fn parse_character_dictionary(config: &str) -> Vec<String> {
    let mut in_dictionary = false;
    let mut characters = config
        .lines()
        .filter_map(|line| {
            if line.trim() == "character_dict:" {
                in_dictionary = true;
                return None;
            }
            if !in_dictionary {
                return None;
            }
            let value = line.strip_prefix("  - ")?.trim();
            if value.starts_with('\'') && value.ends_with('\'') && value.len() >= 2 {
                Some(value[1..value.len() - 1].replace("''", "'"))
            } else if value.starts_with('"') && value.ends_with('"') {
                serde_json::from_str(value).ok()
            } else {
                Some(value.to_owned())
            }
        })
        .collect::<Vec<_>>();
    // PaddleOCR recognition models reserve the last non-blank class for space.
    characters.push(" ".into());
    characters
}

fn decode_ctc(
    values: &[f32],
    batch: usize,
    steps: usize,
    classes: usize,
    characters: &[String],
) -> Vec<(String, f32)> {
    (0..batch)
        .map(|batch_index| {
            let mut text = String::new();
            let mut previous = usize::MAX;
            let mut confidence = 0.0;
            let mut count = 0;
            for step in 0..steps {
                let offset = (batch_index * steps + step) * classes;
                let Some((class, score)) = values[offset..offset + classes]
                    .iter()
                    .copied()
                    .enumerate()
                    .max_by(|left, right| left.1.total_cmp(&right.1))
                else {
                    continue;
                };
                if class != 0
                    && class != previous
                    && let Some(character) = characters.get(class - 1)
                {
                    text.push_str(character);
                    confidence += score;
                    count += 1;
                }
                previous = class;
            }
            (
                text,
                if count == 0 {
                    0.0
                } else {
                    confidence / count as f32
                },
            )
        })
        .collect()
}

fn yolox_input(image: &DynamicImage) -> (Vec<f32>, f32) {
    let rgb = image.to_rgb8();
    let ratio = (416.0 / rgb.width() as f32).min(416.0 / rgb.height() as f32);
    let width = (rgb.width() as f32 * ratio) as u32;
    let height = (rgb.height() as f32 * ratio) as u32;
    let resized = image::imageops::resize(&rgb, width, height, FilterType::Triangle);
    let plane = 416 * 416;
    let mut input = vec![114.0; 3 * plane];
    for (index, pixel) in resized.pixels().enumerate() {
        let x = index % width as usize;
        let y = index / width as usize;
        let target = y * 416 + x;
        input[target] = pixel[2] as f32;
        input[plane + target] = pixel[1] as f32;
        input[plane * 2 + target] = pixel[0] as f32;
    }
    (input, ratio)
}

#[derive(Clone)]
struct Detection {
    class: usize,
    score: f32,
    left: f32,
    top: f32,
    right: f32,
    bottom: f32,
}

fn decode_yolox(values: &[f32], ratio: f32) -> Vec<Detection> {
    let mut detections = Vec::new();
    let mut anchor = 0;
    for stride in [8_usize, 16, 32] {
        let cells = 416 / stride;
        for y in 0..cells {
            for x in 0..cells {
                let offset = anchor * 85;
                anchor += 1;
                let objectness = values.get(offset + 4).copied().unwrap_or(0.0);
                let Some((class, class_score)) = values
                    .get(offset + 5..offset + 85)
                    .unwrap_or_default()
                    .iter()
                    .copied()
                    .enumerate()
                    .max_by(|left, right| left.1.total_cmp(&right.1))
                else {
                    continue;
                };
                let score = objectness * class_score;
                if score < 0.35 {
                    continue;
                }
                let center_x = (values[offset] + x as f32) * stride as f32 / ratio;
                let center_y = (values[offset + 1] + y as f32) * stride as f32 / ratio;
                let width = values[offset + 2].exp() * stride as f32 / ratio;
                let height = values[offset + 3].exp() * stride as f32 / ratio;
                detections.push(Detection {
                    class,
                    score,
                    left: center_x - width / 2.0,
                    top: center_y - height / 2.0,
                    right: center_x + width / 2.0,
                    bottom: center_y + height / 2.0,
                });
            }
        }
    }
    detections
}

fn intersection_over_union(left: &Detection, right: &Detection) -> f32 {
    let intersection_width = (left.right.min(right.right) - left.left.max(right.left)).max(0.0);
    let intersection_height = (left.bottom.min(right.bottom) - left.top.max(right.top)).max(0.0);
    let intersection = intersection_width * intersection_height;
    let left_area = (left.right - left.left).max(0.0) * (left.bottom - left.top).max(0.0);
    let right_area = (right.right - right.left).max(0.0) * (right.bottom - right.top).max(0.0);
    intersection / (left_area + right_area - intersection).max(f32::EPSILON)
}

const COCO_CLASSES: [&str; 80] = [
    "person",
    "bicycle",
    "car",
    "motorcycle",
    "airplane",
    "bus",
    "train",
    "truck",
    "boat",
    "traffic light",
    "fire hydrant",
    "stop sign",
    "parking meter",
    "bench",
    "bird",
    "cat",
    "dog",
    "horse",
    "sheep",
    "cow",
    "elephant",
    "bear",
    "zebra",
    "giraffe",
    "backpack",
    "umbrella",
    "handbag",
    "tie",
    "suitcase",
    "frisbee",
    "skis",
    "snowboard",
    "sports ball",
    "kite",
    "baseball bat",
    "baseball glove",
    "skateboard",
    "surfboard",
    "tennis racket",
    "bottle",
    "wine glass",
    "cup",
    "fork",
    "knife",
    "spoon",
    "bowl",
    "banana",
    "apple",
    "sandwich",
    "orange",
    "broccoli",
    "carrot",
    "hot dog",
    "pizza",
    "donut",
    "cake",
    "chair",
    "couch",
    "potted plant",
    "bed",
    "dining table",
    "toilet",
    "tv",
    "laptop",
    "mouse",
    "remote",
    "keyboard",
    "cell phone",
    "microwave",
    "oven",
    "toaster",
    "sink",
    "refrigerator",
    "book",
    "clock",
    "vase",
    "scissors",
    "teddy bear",
    "hair drier",
    "toothbrush",
];

#[cfg(test)]
mod tests {
    use image::{DynamicImage, Rgb, RgbImage};

    use super::{
        COCO_CLASSES, OCR_REC_CONFIG, VisionEngine, decode_ctc, parse_character_dictionary,
    };

    #[test]
    fn embedded_latin_dictionary_matches_model_output() {
        let characters = parse_character_dictionary(OCR_REC_CONFIG);
        assert_eq!(characters.len(), 837);
        assert!(characters.iter().any(|character| character == "İ"));
        assert!(characters.iter().any(|character| character == "ş"));
        assert_eq!(COCO_CLASSES.len(), 80);
    }

    #[test]
    fn ctc_decoder_removes_blanks_and_repeats() {
        let characters = vec!["a".into(), "b".into()];
        let values = [0.0, 0.9, 0.1, 0.0, 0.8, 0.2, 0.9, 0.05, 0.05, 0.0, 0.1, 0.9];
        let decoded = decode_ctc(&values, 1, 4, 3, &characters);
        assert_eq!(decoded[0].0, "ab");
    }

    #[test]
    fn recognition_input_uses_the_models_bgr_channel_order() {
        let crop = RgbImage::from_pixel(1, 1, Rgb([255, 127, 0]));
        let (input, batch, width) = super::recognition_input(&[crop]);
        assert_eq!((batch, width), (1, 48));
        assert_eq!(input[0], -1.0);
        assert!((input[48 * width] - (127.0 / 127.5 - 1.0)).abs() < f32::EPSILON);
        assert_eq!(input[2 * 48 * width], 1.0);
    }

    #[test]
    fn embedded_models_accept_a_bounded_blank_image() {
        let image = DynamicImage::ImageRgb8(RgbImage::from_pixel(320, 180, Rgb([255; 3])));
        let mut engine = VisionEngine::new();
        assert!(engine.run_ocr(&image).unwrap().is_empty());
        assert!(engine.run_objects(&image).unwrap().is_empty());
    }
}
