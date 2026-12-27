use crate::types::Reading;
use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::thread::JoinHandle;

/// Native Rust event-driven listener cache for push-only headsets (replaces Python `headset_reader.py`).
pub struct EventListenerRegistry {
    latest: Arc<Mutex<HashMap<String, Reading>>>,
    #[allow(dead_code)]
    handles: HashMap<String, JoinHandle<()>>,
}

impl Default for EventListenerRegistry {
    fn default() -> Self {
        Self::new()
    }
}

impl EventListenerRegistry {
    pub fn new() -> Self {
        Self {
            latest: Arc::new(Mutex::new(HashMap::new())),
            handles: HashMap::new(),
        }
    }

    pub fn get_latest(&self, device_id: &str) -> Option<Reading> {
        self.latest.lock().ok()?.get(device_id).cloned()
    }

    pub fn record(&self, device_id: &str, reading: Reading) {
        if let Ok(mut map) = self.latest.lock() {
            map.insert(device_id.to_string(), reading);
        }
    }
}
