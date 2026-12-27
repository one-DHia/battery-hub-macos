pub mod cable;
pub mod catalog;
pub mod drivers;
pub mod exchange;
pub mod listen;
pub mod session;

use crate::types::Reading;

#[derive(Debug, Clone)]
pub struct HidInterface {
    pub path: String,
    pub vendor_id: u16,
    pub product_id: u16,
    pub serial_number: Option<String>,
    pub manufacturer: Option<String>,
    pub product: Option<String>,
    pub interface_number: i32,
    pub usage_page: u16,
    pub usage: u16,
    pub release_number: u16,
    pub is_bluetooth: bool,
}

#[derive(Debug, Clone)]
pub struct LogicalDevice {
    pub id: String,
    pub vendor_id: u16,
    pub product_id: u16,
    pub serial_number: Option<String>,
    pub manufacturer: Option<String>,
    pub product: Option<String>,
    pub is_bluetooth: bool,
    pub interfaces: Vec<HidInterface>,
    /// Optional receiver slot (1..=6) for Lightspeed / Bolt / Unifying / OMNI children.
    pub receiver_slot: Option<u8>,
}

impl LogicalDevice {
    pub fn find_usage(&self, usage_page: u16, usage: Option<u16>) -> Option<&HidInterface> {
        self.interfaces.iter().find(|i| {
            i.usage_page == usage_page && usage.map(|u| i.usage == u).unwrap_or(true)
        })
    }

    pub fn find_interface(&self, iface: i32) -> Option<&HidInterface> {
        self.interfaces.iter().find(|i| i.interface_number == iface)
    }

    pub fn has_usage_page(&self, usage_page: u16) -> bool {
        self.interfaces.iter().any(|i| i.usage_page == usage_page)
    }

    pub fn primary_path(&self) -> Option<&str> {
        self.interfaces.first().map(|i| i.path.as_str())
    }
}

#[derive(Debug, Clone)]
pub enum DriverError {
    NotConnected,
    DeviceOff(String),
    PermissionDenied(String),
    NoAnswer(String),
    Io(String),
    Unsupported,
}

impl std::fmt::Display for DriverError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        match self {
            DriverError::NotConnected => write!(f, "Device not connected"),
            DriverError::DeviceOff(m) => write!(f, "{m}"),
            DriverError::PermissionDenied(m) => write!(f, "Permission denied: {m}"),
            DriverError::NoAnswer(m) => write!(f, "{m}"),
            DriverError::Io(m) => write!(f, "I/O error: {m}"),
            DriverError::Unsupported => write!(f, "Unsupported device"),
        }
    }
}

pub type DriverResult = Result<Reading, DriverError>;

/// Abstract HID transport so every protocol driver can be unit-tested without physical hardware.
pub trait HidTransport: Send + Sync {
    fn write(&self, path: &str, bytes: &[u8]) -> Result<usize, DriverError>;
    fn read_timeout(&self, path: &str, buf_len: usize, timeout_ms: i32) -> Result<Vec<u8>, DriverError>;
    fn get_feature_report(&self, path: &str, report_id: u8, length: usize) -> Result<Vec<u8>, DriverError>;
    fn send_feature_report(&self, path: &str, bytes: &[u8]) -> Result<(), DriverError>;
}
