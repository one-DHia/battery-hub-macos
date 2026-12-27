use crate::types::{DeviceRecord, Settings};
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::fs;
use std::io::Write;
use std::path::{Path, PathBuf};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum StoreError {
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
    #[error("JSON error: {0}")]
    Json(#[from] serde_json::Error),
}

#[derive(Debug, Clone, Serialize, Deserialize, Default)]
struct StoreData {
    #[serde(default)]
    devices: HashMap<String, DeviceRecord>,
    #[serde(default)]
    settings: Settings,
}

pub struct Store {
    path: PathBuf,
    data: StoreData,
    dirty: bool,
    recovered_from_corrupt: bool,
}

impl Store {
    pub fn default_path() -> PathBuf {
        dirs::data_local_dir()
            .or_else(dirs::home_dir)
            .unwrap_or_else(|| PathBuf::from("."))
            .join("Battery Hub")
            .join("battery-hub.json")
    }

    pub fn open(path: impl Into<PathBuf>) -> Self {
        let path = path.into();
        let (data, recovered_from_corrupt) = Self::load_or_default(&path);
        Self {
            path,
            data,
            dirty: false,
            recovered_from_corrupt,
        }
    }

    pub fn path(&self) -> &Path {
        &self.path
    }

    pub fn recovered_from_corrupt(&self) -> bool {
        self.recovered_from_corrupt
    }

    fn load_or_default(path: &Path) -> (StoreData, bool) {
        let Ok(raw) = fs::read_to_string(path) else {
            return (StoreData::default(), false);
        };
        match serde_json::from_str::<StoreData>(&raw) {
            Ok(data) => (data, false),
            Err(_) => {
                // Back up corrupted store file so user data isn't silently lost.
                let backup = path.with_extension("json.corrupt.bak");
                let _ = fs::copy(path, backup);
                (StoreData::default(), true)
            }
        }
    }

    pub fn get_devices(&self) -> Vec<DeviceRecord> {
        self.data.devices.values().cloned().collect()
    }

    pub fn get_device(&self, id: &str) -> Option<&DeviceRecord> {
        self.data.devices.get(id)
    }

    pub fn upsert_device(&mut self, record: DeviceRecord) {
        if let Some(existing) = self.data.devices.get(&record.id) {
            if existing == &record {
                return;
            }
        }
        self.data.devices.insert(record.id.clone(), record);
        self.dirty = true;
    }

    pub fn remove_device(&mut self, id: &str) -> Option<DeviceRecord> {
        let removed = self.data.devices.remove(id);
        if removed.is_some() {
            self.dirty = true;
        }
        removed
    }

    /// Fold `drop_id` into `keep_id` when two entries turn out to be the same physical device.
    pub fn merge_devices(&mut self, keep_id: &str, drop_id: &str) -> bool {
        if keep_id == drop_id {
            return false;
        }
        let Some(drop_dev) = self.data.devices.remove(drop_id) else {
            return false;
        };
        let Some(keep_dev) = self.data.devices.get_mut(keep_id) else {
            self.data.devices.insert(drop_id.to_string(), drop_dev);
            return false;
        };

        let drop_newer = drop_dev.last_reading_at.unwrap_or(0) > keep_dev.last_reading_at.unwrap_or(0);
        if keep_dev.custom_name.is_none() {
            keep_dev.custom_name = drop_dev.custom_name;
        }
        if keep_dev.custom_icon.is_none() {
            keep_dev.custom_icon = drop_dev.custom_icon;
        }
        if keep_dev.alert_threshold.is_none() {
            keep_dev.alert_threshold = drop_dev.alert_threshold;
        }
        if keep_dev.stale_alert_override.is_none() {
            keep_dev.stale_alert_override = drop_dev.stale_alert_override;
        }
        if keep_dev.identity.is_none() {
            keep_dev.identity = drop_dev.identity;
        }
        if keep_dev.device_type.is_none() {
            keep_dev.device_type = drop_dev.device_type;
        }
        if keep_dev.product.contains('_') && !drop_dev.product.contains('_') {
            keep_dev.product = drop_dev.product;
        }
        keep_dev.order = keep_dev.order.min(drop_dev.order);
        keep_dev.hidden = keep_dev.hidden && drop_dev.hidden;
        if drop_newer {
            keep_dev.last_reading = drop_dev.last_reading;
            keep_dev.last_reading_at = drop_dev.last_reading_at;
        }
        keep_dev.history.extend(drop_dev.history);
        keep_dev.history.sort_by_key(|p| p.t);
        keep_dev.links.push(crate::types::DeviceLink {
            id: drop_dev.id,
            driver_id: drop_dev.driver_id,
            profile: drop_dev.profile,
        });
        keep_dev.links.extend(drop_dev.links);

        self.dirty = true;
        true
    }

    pub fn get_settings(&self) -> &Settings {
        &self.data.settings
    }

    pub fn update_settings(&mut self, settings: Settings) {
        if self.data.settings != settings {
            self.data.settings = settings;
            self.dirty = true;
        }
    }

    pub fn is_dirty(&self) -> bool {
        self.dirty
    }

    /// Atomically write store to disk only when modified.
    pub fn save_if_dirty(&mut self) -> Result<bool, StoreError> {
        if !self.dirty {
            return Ok(false);
        }
        if let Some(parent) = self.path.parent() {
            fs::create_dir_all(parent)?;
        }
        let json = serde_json::to_vec_pretty(&self.data)?;
        let tmp_path = self.path.with_extension("json.tmp");
        let mut file = fs::File::create(&tmp_path)?;
        file.write_all(&json)?;
        file.sync_all()?;
        fs::rename(&tmp_path, &self.path)?;
        self.dirty = false;
        Ok(true)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::types::{HistoryPoint, Reading};

    fn sample_device(id: &str, name: &str, t: i64, c: u8) -> DeviceRecord {
        DeviceRecord {
            id: id.to_string(),
            product: name.to_string(),
            manufacturer: None,
            driver_id: "hidpp".to_string(),
            profile: None,
            vendor_id: Some(0x046d),
            product_id: Some(0xc548),
            transport: "hid".to_string(),
            identity: None,
            device_type: Some("mouse".to_string()),
            custom_name: None,
            custom_icon: None,
            order: 0,
            hidden: false,
            alert_threshold: None,
            stale_alert_override: None,
            scale: None,
            last_reading: Some(Reading { capacity: c, charging: Some(false), voltage_mv: None }),
            last_reading_at: Some(t),
            last_error: None,
            status: "ok".to_string(),
            history: vec![HistoryPoint { t, c, ch: 0, off: None }],
            links: vec![],
        }
    }

    #[test]
    fn test_corrupt_json_recovers_to_defaults_with_backup() {
        let dir = std::env::temp_dir().join("bh-store-corrupt-test");
        let _ = fs::remove_dir_all(&dir);
        fs::create_dir_all(&dir).unwrap();
        let path = dir.join("battery-hub.json");
        fs::write(&path, "{not valid json!!!").unwrap();

        let store = Store::open(&path);
        assert!(store.recovered_from_corrupt());
        assert!(store.get_devices().is_empty());
        assert!(path.with_extension("json.corrupt.bak").exists());
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_atomic_save_and_dirty_check() {
        let dir = std::env::temp_dir().join("bh-store-dirty-test");
        let _ = fs::remove_dir_all(&dir);
        let path = dir.join("battery-hub.json");

        let mut store = Store::open(&path);
        assert!(!store.save_if_dirty().unwrap());

        let d = sample_device("dev1", "MX Master", 1000, 80);
        store.upsert_device(d.clone());
        assert!(store.is_dirty());
        assert!(store.save_if_dirty().unwrap());
        assert!(!store.is_dirty());

        // Re-upserting identical record stays clean.
        store.upsert_device(d);
        assert!(!store.is_dirty());

        let reloaded = Store::open(&path);
        assert_eq!(reloaded.get_devices().len(), 1);
        assert_eq!(reloaded.get_device("dev1").unwrap().product, "MX Master");
        let _ = fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_merge_devices_combines_history_and_metadata() {
        let dir = std::env::temp_dir().join("bh-store-merge-test");
        let _ = fs::remove_dir_all(&dir);
        let mut store = Store::open(dir.join("battery-hub.json"));

        let mut a = sample_device("a", "MX_Master_4", 1000, 80);
        a.order = 5;
        let mut b = sample_device("b", "MX Master 4", 2000, 75);
        b.custom_name = Some("Work Mouse".to_string());
        b.order = 2;

        store.upsert_device(a);
        store.upsert_device(b);
        assert!(store.merge_devices("a", "b"));

        let merged = store.get_device("a").unwrap();
        assert_eq!(merged.custom_name.as_deref(), Some("Work Mouse"));
        assert_eq!(merged.product, "MX Master 4");
        assert_eq!(merged.order, 2);
        assert_eq!(merged.last_reading.as_ref().unwrap().capacity, 75);
        assert_eq!(merged.history.len(), 2);
        assert_eq!(merged.links.len(), 1);
        assert!(store.get_device("b").is_none());
        let _ = fs::remove_dir_all(&dir);
    }
}
