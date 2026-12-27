use crate::hid::{DriverError, HidTransport};
use hidapi::{HidApi, HidDevice};
use std::collections::HashMap;
use std::sync::Mutex;

/// Thread-safe, long-lived HID handle pool wrapping `hidapi::HidApi` on macOS (IOKit).
/// Drops a handle only on error so active polling avoids open/close churn.
pub struct SessionPool {
    api: Mutex<Option<HidApi>>,
    handles: Mutex<HashMap<String, HidDevice>>,
}

impl Default for SessionPool {
    fn default() -> Self {
        Self::new()
    }
}

impl SessionPool {
    pub fn new() -> Self {
        let api = HidApi::new().ok();
        Self {
            api: Mutex::new(api),
            handles: Mutex::new(HashMap::new()),
        }
    }

    pub fn refresh_api(&self) -> Result<(), DriverError> {
        let mut guard = self.api.lock().map_err(|_| DriverError::Io("api lock poisoned".into()))?;
        match guard.as_mut() {
            Some(api) => {
                api.refresh_devices().map_err(|e| DriverError::Io(e.to_string()))?;
                Ok(())
            }
            None => {
                *guard = Some(HidApi::new().map_err(|e| DriverError::Io(e.to_string()))?);
                Ok(())
            }
        }
    }

    pub fn api_device_list(&self) -> Vec<crate::hid::HidInterface> {
        let Ok(mut guard) = self.api.lock() else {
            return Vec::new();
        };
        if guard.is_none() {
            *guard = HidApi::new().ok();
        }
        let Some(api) = guard.as_mut() else {
            return Vec::new();
        };
        let _ = api.refresh_devices();
        api.device_list()
            .map(|info| {
                let path = info.path().to_string_lossy().into_owned();
                let is_bluetooth = matches!(info.bus_type(), hidapi::BusType::Bluetooth);
                crate::hid::HidInterface {
                    path,
                    vendor_id: info.vendor_id(),
                    product_id: info.product_id(),
                    serial_number: info.serial_number().map(str::to_string).filter(|s| !s.is_empty()),
                    manufacturer: info.manufacturer_string().map(str::to_string).filter(|s| !s.is_empty()),
                    product: info.product_string().map(str::to_string).filter(|s| !s.is_empty()),
                    interface_number: info.interface_number(),
                    usage_page: info.usage_page(),
                    usage: info.usage(),
                    release_number: info.release_number(),
                    is_bluetooth,
                }
            })
            .collect()
    }

    fn with_device<T, F>(&self, path: &str, f: F) -> Result<T, DriverError>
    where
        F: FnOnce(&HidDevice) -> Result<T, DriverError>,
    {
        let mut handles = self
            .handles
            .lock()
            .map_err(|_| DriverError::Io("handles lock poisoned".into()))?;
        if !handles.contains_key(path) {
            let mut api_guard = self
                .api
                .lock()
                .map_err(|_| DriverError::Io("api lock poisoned".into()))?;
            let api = match api_guard.as_mut() {
                Some(a) => a,
                None => {
                    *api_guard = Some(HidApi::new().map_err(|e| DriverError::Io(e.to_string()))?);
                    api_guard.as_mut().unwrap()
                }
            };
            let c_path = std::ffi::CString::new(path)
                .map_err(|_| DriverError::Io("invalid HID path".into()))?;
            let dev = api.open_path(&c_path).map_err(|e| {
                let msg = e.to_string();
                if msg.to_lowercase().contains("permission")
                    || msg.to_lowercase().contains("not permitted")
                    || msg.to_lowercase().contains("open failed")
                {
                    DriverError::PermissionDenied(msg)
                } else {
                    DriverError::Io(msg)
                }
            })?;
            handles.insert(path.to_string(), dev);
        }

        let dev = handles.get(path).unwrap();
        let res = f(dev);
        if res.is_err() {
            handles.remove(path);
        }
        res
    }

    pub fn drop_handle(&self, path: &str) {
        if let Ok(mut handles) = self.handles.lock() {
            handles.remove(path);
        }
    }

    pub fn read_queued(&self, path: &str, buf_len: usize, max_frames: usize) -> Vec<Vec<u8>> {
        let mut out = Vec::new();
        for _ in 0..max_frames {
            match self.read_timeout(path, buf_len, 0) {
                Ok(frame) if !frame.is_empty() => out.push(frame),
                _ => break,
            }
        }
        out
    }
}

impl HidTransport for SessionPool {
    fn write(&self, path: &str, bytes: &[u8]) -> Result<usize, DriverError> {
        self.with_device(path, |dev| {
            dev.write(bytes).map_err(|e| DriverError::Io(e.to_string()))
        })
    }

    fn read_timeout(&self, path: &str, buf_len: usize, timeout_ms: i32) -> Result<Vec<u8>, DriverError> {
        self.with_device(path, |dev| {
            let mut buf = vec![0u8; buf_len.max(64)];
            match dev.read_timeout(&mut buf, timeout_ms) {
                Ok(0) => Ok(Vec::new()),
                Ok(n) => {
                    buf.truncate(n);
                    Ok(buf)
                }
                Err(e) => Err(DriverError::Io(e.to_string())),
            }
        })
    }

    fn get_feature_report(&self, path: &str, report_id: u8, length: usize) -> Result<Vec<u8>, DriverError> {
        self.with_device(path, |dev| {
            let mut buf = vec![0u8; length.max(16)];
            buf[0] = report_id;
            match dev.get_feature_report(&mut buf) {
                Ok(n) => {
                    buf.truncate(n);
                    Ok(buf)
                }
                Err(e) => Err(DriverError::Io(e.to_string())),
            }
        })
    }

    fn send_feature_report(&self, path: &str, bytes: &[u8]) -> Result<(), DriverError> {
        self.with_device(path, |dev| {
            dev.send_feature_report(bytes).map_err(|e| DriverError::Io(e.to_string()))
        })
    }
}
