pub mod alerts;
pub mod diagnostics;
pub mod estimate;
pub mod hid;
pub mod history;
pub mod identity;
pub mod poller;
pub mod scale;
pub mod scanner;
pub mod serial;
pub mod store;
pub mod types;
pub mod widget_snapshot;

use crate::alerts::AlertTracker;
use crate::diagnostics::build_local_diagnostics;
use crate::estimate::compute_estimate;
use crate::hid::catalog::{group_interfaces, guess_device_type};
use crate::hid::drivers::generic::read_calibrated;
use crate::hid::drivers::{detect_driver, driver_by_id};
use crate::hid::session::SessionPool;
use crate::hid::LogicalDevice;
use crate::history::push_history;
use crate::identity::compute_identity_key;
use crate::poller::sort_device_views;
use crate::scanner::ScanSession;
use crate::store::Store;
use crate::types::*;
use crate::widget_snapshot::{default_snapshot_path, write_snapshot};
use std::path::PathBuf;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, SystemTime, UNIX_EPOCH};

uniffi::setup_scaffolding!();

fn now_ms() -> i64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as i64)
        .unwrap_or(0)
}

#[uniffi::export(callback_interface)]
pub trait EngineObserver: Send + Sync {
    fn on_state_changed(&self, state: EngineState);
    fn on_alert(&self, alert: AlertEvent);
}

struct Inner {
    store: Store,
    alerts: AlertTracker,
    scanner: Option<ScanSession>,
    observer: Option<Box<dyn EngineObserver>>,
    snapshot_path: PathBuf,
}

#[derive(uniffi::Object)]
pub struct BatteryHubEngine {
    inner: Arc<Mutex<Inner>>,
    sessions: Arc<SessionPool>,
    running: Arc<AtomicBool>,
}

#[uniffi::export]
impl BatteryHubEngine {
    #[uniffi::constructor]
    pub fn new() -> Arc<Self> {
        Self::with_store_path(Store::default_path().to_string_lossy().into_owned())
    }

    #[uniffi::constructor]
    pub fn with_store_path(store_path: String) -> Arc<Self> {
        let store_pb = PathBuf::from(&store_path);
        let snapshot_path = store_pb
            .parent()
            .map(|p| p.join("widget-snapshot.json"))
            .unwrap_or_else(default_snapshot_path);
        let mut store = Store::open(store_pb);
        deduplicate_store(&mut store);
        let _ = store.save_if_dirty();
        Arc::new(Self {
            inner: Arc::new(Mutex::new(Inner {
                store,
                alerts: AlertTracker::new(),
                scanner: None,
                observer: None,
                snapshot_path,
            })),
            sessions: Arc::new(SessionPool::new()),
            running: Arc::new(AtomicBool::new(false)),
        })
    }

    pub fn set_observer(&self, observer: Box<dyn EngineObserver>) {
        if let Ok(mut inner) = self.inner.lock() {
            inner.observer = Some(observer);
        }
    }

    pub fn start(&self) {
        if self.running.swap(true, Ordering::SeqCst) {
            return;
        }
        let inner_arc = Arc::clone(&self.inner);
        let sessions = Arc::clone(&self.sessions);
        let running = Arc::clone(&self.running);

        thread::spawn(move || {
            while running.load(Ordering::SeqCst) {
                poll_once(&inner_arc, &sessions);
                let interval = inner_arc
                    .lock()
                    .map(|g| g.store.get_settings().poll_interval_sec.clamp(10, 600))
                    .unwrap_or(60);
                let mut elapsed = 0u32;
                while elapsed < interval && running.load(Ordering::SeqCst) {
                    thread::sleep(Duration::from_secs(1));
                    elapsed += 1;
                }
            }
        });
    }

    pub fn stop(&self) {
        self.running.store(false, Ordering::SeqCst);
    }

    pub fn refresh_now(&self) {
        poll_once(&self.inner, &self.sessions);
    }

    pub fn on_usb_changed(&self) {
        let _ = self.sessions.refresh_api();
        poll_once(&self.inner, &self.sessions);
    }

    pub fn on_system_wake(&self) {
        let _ = self.sessions.refresh_api();
        poll_once(&self.inner, &self.sessions);
    }

    pub fn get_state(&self) -> EngineState {
        let inner = self.inner.lock().unwrap();
        build_state(&inner.store)
    }

    pub fn update_settings(&self, settings: Settings) {
        let (state, observer_notify) = {
            let mut inner = self.inner.lock().unwrap();
            inner.store.update_settings(settings);
            let _ = inner.store.save_if_dirty();
            let s = build_state(&inner.store);
            let _ = write_snapshot(&inner.snapshot_path, &s.devices, s.updated_at_ms);
            (s, inner.observer.is_some())
        };
        if observer_notify {
            if let Ok(inner) = self.inner.lock() {
                if let Some(obs) = inner.observer.as_ref() {
                    obs.on_state_changed(state);
                }
            }
        }
    }

    pub fn ingest_external_readings(&self, readings: Vec<ExternalReading>) {
        let now = now_ms();
        let mut fired_alerts = Vec::new();
        let state = {
            let mut inner = self.inner.lock().unwrap();
            let settings = inner.store.get_settings().clone();
            for ext in readings {
                // Reject spurious 0% reports from passive bluetooth-native sources (e.g. IOBluetooth KVC default 0).
                if ext.transport == "bluetooth-native" && ext.capacity == 0 && ext.charging != Some(true) {
                    continue;
                }
                let incoming_identity = compute_identity_key(
                    None,
                    ext.mac_address.as_deref(),
                    ext.bluetooth_uuid.as_deref(),
                );
                let norm_name = normalize_product_name(&ext.product);
                // Match an existing card by id, unique identity, or exact normalized product name
                // so a device seen over HID + IOBluetooth + CoreBluetooth GATT stays ONE card.
                let matched_id = inner.store.get_device(&ext.id).map(|d| d.id.clone()).or_else(|| {
                    inner.store.get_devices().into_iter().find(|d| {
                        if let (Some(ka), Some(kb)) = (d.identity.as_deref(), incoming_identity.as_deref()) {
                            if ka == kb {
                                return true;
                            }
                        }
                        !norm_name.is_empty() && normalize_product_name(&d.product) == norm_name
                    }).map(|d| d.id)
                });
                let target_id = matched_id.unwrap_or_else(|| ext.id.clone());

                let mut rec = inner.store.get_device(&target_id).cloned().unwrap_or_else(|| {
                    let order = inner.store.get_devices().len() as i32;
                    DeviceRecord {
                        id: target_id.clone(),
                        product: ext.product.clone(),
                        manufacturer: ext.manufacturer.clone(),
                        driver_id: ext.transport.clone(),
                        profile: None,
                        vendor_id: ext.vendor_id,
                        product_id: ext.product_id,
                        transport: ext.transport.clone(),
                        identity: incoming_identity.clone(),
                        device_type: ext.device_type.clone(),
                        custom_name: None,
                        custom_icon: None,
                        order,
                        hidden: false,
                        alert_threshold: None,
                        stale_alert_override: None,
                        scale: None,
                        last_reading: None,
                        last_reading_at: None,
                        last_error: None,
                        status: "ok".into(),
                        history: Vec::new(),
                        links: Vec::new(),
                    }
                });

                if rec.hidden {
                    continue;
                }
                let away = rec.status != "ok";
                let charging = ext.charging.unwrap_or(false);
                let cap = ext.capacity.min(100);
                // Prefer live GATT / higher-priority transport over a stale/permission-denied HID slot.
                rec.product = ext.product;
                if rec.transport == "hid" && rec.last_reading.is_none() || ext.transport == "ble-gatt" {
                    rec.transport = ext.transport.clone();
                    rec.driver_id = ext.transport.clone();
                }
                if rec.device_type.is_none() {
                    rec.device_type = ext.device_type;
                }
                if rec.identity.is_none() {
                    rec.identity = incoming_identity;
                }
                rec.last_reading = Some(Reading {
                    capacity: cap,
                    charging: ext.charging,
                    voltage_mv: ext.voltage_mv,
                });
                rec.last_reading_at = Some(now);
                rec.last_error = None;
                rec.status = "ok".into();
                rec.history = push_history(&rec.history, cap, charging, now, away);

                let evs = inner.alerts.evaluate(&rec, &settings, now);
                fired_alerts.extend(evs);
                inner.store.upsert_device(rec);
            }
            deduplicate_store(&mut inner.store);
            let _ = inner.store.save_if_dirty();
            let s = build_state(&inner.store);
            let _ = write_snapshot(&inner.snapshot_path, &s.devices, s.updated_at_ms);
            s
        };

        if let Ok(inner) = self.inner.lock() {
            if let Some(obs) = inner.observer.as_ref() {
                obs.on_state_changed(state);
                for alert in fired_alerts {
                    obs.on_alert(alert);
                }
            }
        }
    }

    pub fn rename_device(&self, id: String, custom_name: Option<String>) {
        self.mutate_device(&id, |d| d.custom_name = custom_name.filter(|s| !s.trim().is_empty()));
    }

    pub fn set_device_icon(&self, id: String, custom_icon: Option<String>) {
        self.mutate_device(&id, |d| d.custom_icon = custom_icon);
    }

    pub fn set_device_hidden(&self, id: String, hidden: bool) {
        self.mutate_device(&id, |d| d.hidden = hidden);
    }

    pub fn set_device_alert_override(
        &self,
        id: String,
        threshold: Option<u8>,
        stale_override: Option<bool>,
    ) {
        self.mutate_device(&id, |d| {
            d.alert_threshold = threshold;
            d.stale_alert_override = stale_override;
        });
    }

    pub fn set_device_order(&self, ordered_ids: Vec<String>) {
        let state = {
            let mut inner = self.inner.lock().unwrap();
            for (idx, id) in ordered_ids.iter().enumerate() {
                if let Some(mut d) = inner.store.get_device(id).cloned() {
                    d.order = idx as i32;
                    inner.store.upsert_device(d);
                }
            }
            let _ = inner.store.save_if_dirty();
            let s = build_state(&inner.store);
            let _ = write_snapshot(&inner.snapshot_path, &s.devices, s.updated_at_ms);
            s
        };
        if let Ok(inner) = self.inner.lock() {
            if let Some(obs) = inner.observer.as_ref() {
                obs.on_state_changed(state);
            }
        }
    }

    pub fn remove_device(&self, id: String) {
        let state = {
            let mut inner = self.inner.lock().unwrap();
            inner.store.remove_device(&id);
            let _ = inner.store.save_if_dirty();
            let s = build_state(&inner.store);
            let _ = write_snapshot(&inner.snapshot_path, &s.devices, s.updated_at_ms);
            s
        };
        if let Ok(inner) = self.inner.lock() {
            if let Some(obs) = inner.observer.as_ref() {
                obs.on_state_changed(state);
            }
        }
    }

    pub fn add_supported_device(&self, device_id: String) -> bool {
        let logical = group_interfaces(self.sessions.api_device_list());
        let Some(dev) = logical.into_iter().find(|d| d.id == device_id) else {
            return false;
        };
        let Some(driver) = detect_driver(&dev) else {
            return false;
        };
        let rec = DeviceRecord {
            id: dev.id.clone(),
            product: dev.product.clone().unwrap_or_else(|| format!("{:04x}:{:04x}", dev.vendor_id, dev.product_id)),
            manufacturer: dev.manufacturer.clone(),
            driver_id: driver.id().into(),
            profile: None,
            vendor_id: Some(dev.vendor_id),
            product_id: Some(dev.product_id),
            transport: if dev.is_bluetooth { "bluetooth".into() } else { "hid".into() },
            identity: compute_identity_key(dev.serial_number.as_deref(), None, None),
            device_type: Some(guess_device_type(&dev).into()),
            custom_name: None,
            custom_icon: None,
            order: self.inner.lock().unwrap().store.get_devices().len() as i32,
            hidden: false,
            alert_threshold: None,
            stale_alert_override: None,
            scale: None,
            last_reading: None,
            last_reading_at: None,
            last_error: None,
            status: "pending".into(),
            history: Vec::new(),
            links: Vec::new(),
        };
        {
            let mut inner = self.inner.lock().unwrap();
            inner.store.upsert_device(rec);
            let _ = inner.store.save_if_dirty();
        }
        poll_once(&self.inner, &self.sessions);
        true
    }

    pub fn list_discovered_devices(&self) -> Vec<DiscoveredDevice> {
        let logical = group_interfaces(self.sessions.api_device_list());
        let added_ids: std::collections::HashSet<String> = self
            .inner
            .lock()
            .unwrap()
            .store
            .get_devices()
            .into_iter()
            .map(|d| d.id)
            .collect();

        logical
            .into_iter()
            .map(|d| {
                let drv = detect_driver(&d);
                DiscoveredDevice {
                    already_added: added_ids.contains(&d.id),
                    product: d
                        .product
                        .clone()
                        .unwrap_or_else(|| format!("{:04X}:{:04X}", d.vendor_id, d.product_id)),
                    manufacturer: d.manufacturer.clone(),
                    vendor_id: d.vendor_id,
                    product_id: d.product_id,
                    driver_id: drv.map(|x| x.id().to_string()),
                    supported: drv.is_some(),
                    device_type: Some(guess_device_type(&d).into()),
                    path: d.primary_path().unwrap_or("").to_string(),
                    id: d.id,
                }
            })
            .collect()
    }

    pub fn start_calibration_scan(&self, device_id: String) -> bool {
        let logical = group_interfaces(self.sessions.api_device_list());
        let Some(dev) = logical.into_iter().find(|d| d.id == device_id) else {
            return false;
        };
        let Some(path) = dev.primary_path().map(str::to_string) else {
            return false;
        };
        let mut inner = self.inner.lock().unwrap();
        inner.scanner = Some(ScanSession::start(device_id, path, now_ms()));
        true
    }

    pub fn poll_calibration_candidates(&self) -> Vec<ScanCandidate> {
        let path = {
            let inner = self.inner.lock().unwrap();
            let Some(scan) = inner.scanner.as_ref().filter(|s| s.active) else {
                return Vec::new();
            };
            scan.path.clone()
        };
        let frames = self.sessions.read_queued(&path, 64, 16);
        let mut inner = self.inner.lock().unwrap();
        let Some(scan) = inner.scanner.as_mut() else {
            return Vec::new();
        };
        for f in frames {
            scan.ingest_frame(&f);
        }
        scan.candidates()
    }

    pub fn stop_calibration_scan(&self) {
        if let Ok(mut inner) = self.inner.lock() {
            if let Some(scan) = inner.scanner.as_mut() {
                scan.stop();
            }
        }
    }

    pub fn save_calibration(&self, device_id: String, candidate: ScanCandidate, real_percent: u8) -> bool {
        let logical = group_interfaces(self.sessions.api_device_list());
        let Some(dev) = logical.into_iter().find(|d| d.id == device_id) else {
            return false;
        };
        let scale_max = if real_percent > 0 && candidate.value > 0 {
            ((candidate.value as f64 / real_percent as f64) * 100.0)
                .round()
                .clamp(1.0, 255.0) as u8
        } else {
            100
        };
        let rec = DeviceRecord {
            id: dev.id.clone(),
            product: dev.product.clone().unwrap_or_else(|| format!("{:04X}:{:04X}", dev.vendor_id, dev.product_id)),
            manufacturer: dev.manufacturer.clone(),
            driver_id: "generic".into(),
            profile: None,
            vendor_id: Some(dev.vendor_id),
            product_id: Some(dev.product_id),
            transport: if dev.is_bluetooth { "bluetooth".into() } else { "hid".into() },
            identity: compute_identity_key(dev.serial_number.as_deref(), None, None),
            device_type: Some(guess_device_type(&dev).into()),
            custom_name: None,
            custom_icon: None,
            order: self.inner.lock().unwrap().store.get_devices().len() as i32,
            hidden: false,
            alert_threshold: None,
            stale_alert_override: None,
            scale: Some(ScaleConfig {
                report_id: Some(candidate.report_id),
                byte_offset: candidate.byte_offset,
                scale_min: 0,
                scale_max,
                usage_page: dev.interfaces.first().map(|i| i.usage_page),
                usage: dev.interfaces.first().map(|i| i.usage),
            }),
            last_reading: Some(Reading {
                capacity: real_percent.min(100),
                charging: None,
                voltage_mv: None,
            }),
            last_reading_at: Some(now_ms()),
            last_error: None,
            status: "ok".into(),
            history: Vec::new(),
            links: Vec::new(),
        };
        {
            let mut inner = self.inner.lock().unwrap();
            inner.scanner = None;
            inner.store.upsert_device(rec);
            let _ = inner.store.save_if_dirty();
        }
        self.refresh_now();
        true
    }

    pub fn run_local_diagnostics(
        &self,
        bluetooth_status: String,
        input_monitoring_ok: bool,
    ) -> DiagnosticsReport {
        let hid_count = group_interfaces(self.sessions.api_device_list()).len() as u32;
        let inner = self.inner.lock().unwrap();
        build_local_diagnostics(
            &inner.store,
            hid_count,
            bluetooth_status,
            input_monitoring_ok,
            now_ms(),
        )
    }
}

impl BatteryHubEngine {
    fn mutate_device<F: FnOnce(&mut DeviceRecord)>(&self, id: &str, f: F) {
        let state = {
            let mut inner = self.inner.lock().unwrap();
            if let Some(mut d) = inner.store.get_device(id).cloned() {
                f(&mut d);
                inner.store.upsert_device(d);
                let _ = inner.store.save_if_dirty();
            }
            let s = build_state(&inner.store);
            let _ = write_snapshot(&inner.snapshot_path, &s.devices, s.updated_at_ms);
            s
        };
        if let Ok(inner) = self.inner.lock() {
            if let Some(obs) = inner.observer.as_ref() {
                obs.on_state_changed(state);
            }
        }
    }
}

fn normalize_product_name(name: &str) -> String {
    name.trim()
        .to_ascii_lowercase()
        .replace('_', " ")
        .split_whitespace()
        .collect::<Vec<_>>()
        .join(" ")
}

fn route_score(d: &DeviceRecord) -> (u8, u8, usize) {
    let has_valid_reading = match d.last_reading.as_ref() {
        Some(r) if r.capacity > 0 || r.charging == Some(true) => 2,
        Some(_) => 1,
        None => 0,
    };
    let transport_rank = match d.transport.as_str() {
        "ble-gatt" => 3,
        "system" => 3,
        "bluetooth-native" => 2,
        "hid" if d.status == "ok" => 3,
        _ => 1,
    };
    (has_valid_reading, transport_rank, d.history.len())
}

/// Automatically folds duplicate cards that represent the same physical device across
/// HID, IOBluetooth, and CoreBluetooth GATT (e.g. "Accs up" appearing 3 times).
fn deduplicate_store(store: &mut Store) {
    let devices = store.get_devices();
    let mut groups: std::collections::BTreeMap<String, Vec<DeviceRecord>> = std::collections::BTreeMap::new();
    for d in devices {
        let key = if let Some(id) = d.identity.as_deref().filter(|s| !s.is_empty()) {
            // Still group by normalized name if a device is seen across BLE UUID + IOKit MAC
            let norm = normalize_product_name(&d.product);
            if !norm.is_empty() && norm != "bluetooth device" && norm != "ble device" {
                format!("name:{norm}")
            } else {
                id.to_string()
            }
        } else {
            let norm = normalize_product_name(&d.product);
            if !norm.is_empty() && norm != "bluetooth device" && norm != "ble device" {
                format!("name:{norm}")
            } else {
                format!("id:{}", d.id)
            }
        };
        groups.entry(key).or_default().push(d);
    }
    for (_key, mut group) in groups {
        if group.len() < 2 {
            continue;
        }
        group.sort_by(|a, b| route_score(b).cmp(&route_score(a)));
        let keep_id = group[0].id.clone();
        for dup in group.into_iter().skip(1) {
            store.merge_devices(&keep_id, &dup.id);
        }
    }
}

fn build_state(store: &Store) -> EngineState {
    let settings = store.get_settings().clone();
    let mut devices: Vec<DeviceView> = store
        .get_devices()
        .into_iter()
        .map(|record| {
            let cap = record.last_reading.as_ref().map(|r| r.capacity);
            let charging = record
                .last_reading
                .as_ref()
                .and_then(|r| r.charging)
                .unwrap_or(false);
            let estimate = compute_estimate(&record.history, cap, charging, record.device_type.as_deref());
            let display_name = record.display_name().to_string();
            DeviceView {
                record,
                estimate,
                display_name,
            }
        })
        .collect();
    sort_device_views(&mut devices, &settings.sort_mode);
    EngineState {
        devices,
        settings,
        updated_at_ms: now_ms(),
    }
}

fn lock_unpoison<T>(m: &Mutex<T>) -> std::sync::MutexGuard<'_, T> {
    m.lock().unwrap_or_else(|e| e.into_inner())
}

static POLL_IN_FLIGHT: AtomicBool = AtomicBool::new(false);

fn poll_once(inner_arc: &Arc<Mutex<Inner>>, sessions: &Arc<SessionPool>) {
    // Coalesce overlapping poll requests (e.g. rapid USB/wake/manual refresh).
    if POLL_IN_FLIGHT.swap(true, Ordering::SeqCst) {
        return;
    }
    struct Guard;
    impl Drop for Guard {
        fn drop(&mut self) {
            POLL_IN_FLIGHT.store(false, Ordering::SeqCst);
        }
    }
    let _guard = Guard;

    let logical: Vec<LogicalDevice> = group_interfaces(sessions.api_device_list());
    let tracked: Vec<DeviceRecord> = lock_unpoison(inner_arc).store.get_devices();

    let now = now_ms();
    let mut fired_alerts = Vec::new();
    let mut updates: Vec<DeviceRecord> = Vec::new();

    for mut rec in tracked {
        if rec.hidden || matches!(rec.transport.as_str(), "system" | "bluetooth-native" | "ble-gatt") {
            continue;
        }
        let Some(dev) = logical.iter().find(|d| d.id == rec.id) else {
            if rec.status != "offline" {
                rec.status = "offline".into();
                rec.last_error = Some("Not connected".into());
                updates.push(rec);
            }
            continue;
        };

        let result = if rec.driver_id == "generic" {
            match rec.scale.as_ref() {
                Some(cfg) => read_calibrated(dev, sessions.as_ref(), cfg),
                None => continue,
            }
        } else {
            let drv = driver_by_id(&rec.driver_id);
            drv.read(dev, sessions.as_ref())
        };

        match result {
            Ok(reading) => {
                let away = rec.status != "ok";
                let charging = reading.charging.unwrap_or(false);
                let cap = reading.capacity.min(100);
                rec.history = push_history(&rec.history, cap, charging, now, away);
                rec.last_reading = Some(reading);
                rec.last_reading_at = Some(now);
                rec.last_error = None;
                rec.status = "ok".into();
                updates.push(rec);
            }
            Err(e) => {
                rec.status = "offline".into();
                rec.last_error = Some(e.to_string());
                updates.push(rec);
            }
        }
    }

    let state = {
        let mut inner = inner_arc.lock().unwrap();
        let settings = inner.store.get_settings().clone();
        for rec in updates {
            let evs = inner.alerts.evaluate(&rec, &settings, now);
            fired_alerts.extend(evs);
            inner.store.upsert_device(rec);
        }
        let _ = inner.store.save_if_dirty();
        let s = build_state(&inner.store);
        let _ = write_snapshot(&inner.snapshot_path, &s.devices, s.updated_at_ms);
        s
    };

    if let Ok(inner) = inner_arc.lock() {
        if let Some(obs) = inner.observer.as_ref() {
            obs.on_state_changed(state);
            for alert in fired_alerts {
                obs.on_alert(alert);
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::atomic::AtomicUsize;

    struct TestObserver {
        states: Arc<AtomicUsize>,
        alerts: Arc<AtomicUsize>,
    }

    impl EngineObserver for TestObserver {
        fn on_state_changed(&self, _state: EngineState) {
            self.states.fetch_add(1, Ordering::SeqCst);
        }
        fn on_alert(&self, _alert: AlertEvent) {
            self.alerts.fetch_add(1, Ordering::SeqCst);
        }
    }

    #[test]
    fn test_engine_end_to_end_external_ingest_alerts_and_widget_snapshot() {
        let dir = std::env::temp_dir().join("bh-engine-e2e");
        let _ = std::fs::remove_dir_all(&dir);
        let store_path = dir.join("battery-hub.json");
        let engine = BatteryHubEngine::with_store_path(store_path.to_string_lossy().into_owned());

        let states = Arc::new(AtomicUsize::new(0));
        let alerts = Arc::new(AtomicUsize::new(0));
        engine.set_observer(Box::new(TestObserver {
            states: Arc::clone(&states),
            alerts: Arc::clone(&alerts),
        }));

        engine.ingest_external_readings(vec![ExternalReading {
            id: "sys:internal".into(),
            product: "MacBook Battery".into(),
            manufacturer: Some("Apple".into()),
            transport: "system".into(),
            device_type: Some("laptop".into()),
            bluetooth_uuid: None,
            mac_address: None,
            vendor_id: None,
            product_id: None,
            capacity: 15,
            charging: Some(false),
            voltage_mv: None,
        }]);

        let st = engine.get_state();
        assert_eq!(st.devices.len(), 1);
        assert_eq!(st.devices[0].record.last_reading.as_ref().unwrap().capacity, 15);
        assert!(states.load(Ordering::SeqCst) >= 1);
        assert!(alerts.load(Ordering::SeqCst) >= 1); // <= 20% threshold triggers LowBattery
        assert!(dir.join("widget-snapshot.json").exists());

        let diag = engine.run_local_diagnostics("poweredOn".into(), true);
        assert!(diag.store_ok);
        assert_eq!(diag.tracked_device_count, 1);

        let _ = std::fs::remove_dir_all(&dir);
    }

    #[test]
    fn test_deduplicates_same_device_across_transports_and_ignores_bogus_bt_zero() {
        let dir = std::env::temp_dir().join("bh-engine-dedup");
        let _ = std::fs::remove_dir_all(&dir);
        let engine = BatteryHubEngine::with_store_path(dir.join("battery-hub.json").to_string_lossy().into_owned());

        // Bogus 0% from passive IOBluetooth is ignored.
        engine.ingest_external_readings(vec![ExternalReading {
            id: "bt:aa:bb".into(),
            product: "Accs up".into(),
            manufacturer: None,
            transport: "bluetooth-native".into(),
            device_type: Some("mouse".into()),
            bluetooth_uuid: None,
            mac_address: Some("aa:bb:cc:dd:ee:ff".into()),
            vendor_id: None,
            product_id: None,
            capacity: 0,
            charging: None,
            voltage_mv: None,
        }]);
        assert_eq!(engine.get_state().devices.len(), 0);

        // Real 71% from CoreBluetooth GATT is kept as ONE card.
        engine.ingest_external_readings(vec![ExternalReading {
            id: "ble:1234-uuid".into(),
            product: "Accs up".into(),
            manufacturer: None,
            transport: "ble-gatt".into(),
            device_type: Some("mouse".into()),
            bluetooth_uuid: Some("1234-UUID".into()),
            mac_address: None,
            vendor_id: None,
            product_id: None,
            capacity: 71,
            charging: None,
            voltage_mv: None,
        }]);
        let st = engine.get_state();
        assert_eq!(st.devices.len(), 1);
        assert_eq!(st.devices[0].record.last_reading.as_ref().unwrap().capacity, 71);
        assert_eq!(st.devices[0].record.transport, "ble-gatt");

        let _ = std::fs::remove_dir_all(&dir);
    }
}
