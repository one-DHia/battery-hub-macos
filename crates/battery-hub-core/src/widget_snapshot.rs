use crate::types::DeviceView;
use serde::{Deserialize, Serialize};
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WidgetDeviceEntry {
    pub id: String,
    pub name: String,
    pub device_type: String,
    pub capacity: Option<u8>,
    pub charging: bool,
    pub online: bool,
    pub hours_left: Option<f64>,
    pub last_reading_at: Option<i64>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct WidgetSnapshot {
    pub updated_at_ms: i64,
    pub devices: Vec<WidgetDeviceEntry>,
}

pub fn default_snapshot_path() -> PathBuf {
    dirs::data_local_dir()
        .or_else(dirs::home_dir)
        .unwrap_or_else(|| PathBuf::from("."))
        .join("Battery Hub")
        .join("widget-snapshot.json")
}

pub fn write_snapshot(path: &Path, views: &[DeviceView], now_ms: i64) -> std::io::Result<()> {
    let entries: Vec<WidgetDeviceEntry> = views
        .iter()
        .filter(|v| !v.record.hidden)
        .take(12)
        .map(|v| {
            let cap = v.record.last_reading.as_ref().map(|r| r.capacity);
            let charging = v
                .record
                .last_reading
                .as_ref()
                .and_then(|r| r.charging)
                .unwrap_or(false);
            let online = v.record.status == "ok";
            WidgetDeviceEntry {
                id: v.record.id.clone(),
                name: v.display_name.clone(),
                device_type: v
                    .record
                    .device_type
                    .clone()
                    .unwrap_or_else(|| "other".into()),
                capacity: cap,
                charging,
                online,
                hours_left: v.estimate.hours_left,
                last_reading_at: v.record.last_reading_at,
            }
        })
        .collect();

    let snapshot = WidgetSnapshot {
        updated_at_ms: now_ms,
        devices: entries,
    };
    if let Some(parent) = path.parent() {
        fs::create_dir_all(parent)?;
    }
    let bytes = serde_json::to_vec_pretty(&snapshot)
        .map_err(|e| std::io::Error::new(std::io::ErrorKind::InvalidData, e))?;
    let tmp = path.with_extension("json.tmp");
    let mut f = fs::File::create(&tmp)?;
    f.write_all(&bytes)?;
    f.sync_all()?;
    fs::rename(&tmp, path)?;
    Ok(())
}
