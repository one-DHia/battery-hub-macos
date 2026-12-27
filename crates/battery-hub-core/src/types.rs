use serde::{Deserialize, Serialize};
use std::collections::HashMap;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct Reading {
    pub capacity: u8,
    pub charging: Option<bool>,
    pub voltage_mv: Option<u32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct HistoryPoint {
    /// Epoch milliseconds.
    pub t: i64,
    /// Capacity percentage (0..=100).
    pub c: u8,
    /// 1 if charging, 0 otherwise.
    pub ch: u8,
    /// True if the device was asleep/off/disconnected before this point.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub off: Option<bool>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct ScaleConfig {
    pub report_id: Option<u8>,
    pub byte_offset: u32,
    pub scale_min: u8,
    pub scale_max: u8,
    pub usage_page: Option<u16>,
    pub usage: Option<u16>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct DeviceLink {
    pub id: String,
    pub driver_id: String,
    pub profile: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, uniffi::Record)]
pub struct DeviceRecord {
    pub id: String,
    pub product: String,
    pub manufacturer: Option<String>,
    pub driver_id: String,
    pub profile: Option<String>,
    pub vendor_id: Option<u16>,
    pub product_id: Option<u16>,
    pub transport: String,
    pub identity: Option<String>,
    pub device_type: Option<String>,
    pub custom_name: Option<String>,
    pub custom_icon: Option<String>,
    pub order: i32,
    pub hidden: bool,
    pub alert_threshold: Option<u8>,
    pub stale_alert_override: Option<bool>,
    pub scale: Option<ScaleConfig>,
    pub last_reading: Option<Reading>,
    pub last_reading_at: Option<i64>,
    pub last_error: Option<String>,
    pub status: String,
    #[serde(default)]
    pub history: Vec<HistoryPoint>,
    #[serde(default)]
    pub links: Vec<DeviceLink>,
}

impl DeviceRecord {
    pub fn display_name(&self) -> &str {
        self.custom_name
            .as_deref()
            .filter(|s| !s.trim().is_empty())
            .unwrap_or(&self.product)
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Enum)]
pub enum ThemeMode {
    System,
    Light,
    Dark,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Enum)]
pub enum CardDensity {
    Detailed,
    Compact,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Enum)]
pub enum SortMode {
    Urgent,
    Manual,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Enum)]
pub enum TrayMode {
    List,
    PerDevice,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct Settings {
    pub poll_interval_sec: u32,
    pub theme: ThemeMode,
    pub density: CardDensity,
    pub sort_mode: SortMode,
    pub reduce_motion: bool,
    pub notify_enabled: bool,
    /// "system" | "en" | "es" | "zh" | "he" | "pt" | "ru"
    pub language: String,
    pub notify_threshold: u8,
    pub notify_charging: bool,
    pub notify_charged: bool,
    pub notify_stale: bool,
    pub notify_stale_days: u32,
    pub tray_enabled: bool,
    pub tray_mode: TrayMode,
    pub tray_show_type: bool,
    pub close_to_tray: bool,
    pub launch_at_login: bool,
    pub start_minimized: bool,
    #[serde(default)]
    pub extra: HashMap<String, String>,
}

impl Default for Settings {
    fn default() -> Self {
        Self {
            poll_interval_sec: 60,
            theme: ThemeMode::System,
            density: CardDensity::Detailed,
            sort_mode: SortMode::Urgent,
            reduce_motion: false,
            notify_enabled: true,
            language: "system".to_string(),
            notify_threshold: 20,
            notify_charging: true,
            notify_charged: false,
            notify_stale: false,
            notify_stale_days: 2,
            tray_enabled: true,
            tray_mode: TrayMode::List,
            tray_show_type: true,
            close_to_tray: true,
            launch_at_login: false,
            start_minimized: false,
            extra: HashMap::new(),
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, uniffi::Record)]
pub struct Estimate {
    pub drain_per_hour: Option<f64>,
    pub hours_left: Option<f64>,
    pub last_charged_at: Option<i64>,
    pub sample_count: u32,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, uniffi::Record)]
pub struct DeviceView {
    pub record: DeviceRecord,
    pub estimate: Estimate,
    pub display_name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Enum)]
pub enum AlertKind {
    LowBattery,
    ChargingStarted,
    ChargedFull,
    StaleReading,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct AlertEvent {
    pub device_id: String,
    pub device_name: String,
    pub kind: AlertKind,
    pub capacity: Option<u8>,
    pub threshold: Option<u8>,
    pub stale_days: Option<u32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct ExternalReading {
    pub id: String,
    pub product: String,
    pub manufacturer: Option<String>,
    pub transport: String,
    pub device_type: Option<String>,
    pub bluetooth_uuid: Option<String>,
    pub mac_address: Option<String>,
    pub vendor_id: Option<u16>,
    pub product_id: Option<u16>,
    pub capacity: u8,
    pub charging: Option<bool>,
    pub voltage_mv: Option<u32>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct DiscoveredDevice {
    pub id: String,
    pub product: String,
    pub manufacturer: Option<String>,
    pub vendor_id: u16,
    pub product_id: u16,
    pub driver_id: Option<String>,
    pub supported: bool,
    pub already_added: bool,
    pub device_type: Option<String>,
    pub path: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct ScanCandidate {
    pub id: String,
    pub report_id: u8,
    pub byte_offset: u32,
    pub value: u8,
    pub change_count: u32,
    pub label: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct DiagnosticsItem {
    pub key: String,
    pub label: String,
    pub ok: bool,
    pub detail: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq, uniffi::Record)]
pub struct DiagnosticsReport {
    pub generated_at_ms: i64,
    pub store_path: String,
    pub store_ok: bool,
    pub hid_device_count: u32,
    pub tracked_device_count: u32,
    pub error_device_count: u32,
    pub bluetooth_status: String,
    pub input_monitoring_ok: bool,
    pub items: Vec<DiagnosticsItem>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, uniffi::Record)]
pub struct EngineState {
    pub devices: Vec<DeviceView>,
    pub settings: Settings,
    pub updated_at_ms: i64,
}
