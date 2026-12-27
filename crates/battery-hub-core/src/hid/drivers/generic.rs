use crate::hid::drivers::HidDriver;
use crate::hid::{DriverError, DriverResult, HidTransport, LogicalDevice};
use crate::scale::frame_to_reading;
use crate::types::ScaleConfig;

pub struct GenericDriver;

impl HidDriver for GenericDriver {
    fn id(&self) -> &'static str {
        "generic"
    }

    fn matches(&self, _dev: &LogicalDevice) -> bool {
        false
    }

    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let path = dev.primary_path().ok_or(DriverError::NotConnected)?;
        let frame = transport.read_timeout(path, 64, 500)?;
        if frame.is_empty() {
            return Err(DriverError::NoAnswer("Device is not answering".into()));
        }
        Err(DriverError::NoAnswer("Calibration profile required".into()))
    }
}

pub fn read_calibrated(dev: &LogicalDevice, transport: &dyn HidTransport, cfg: &ScaleConfig) -> DriverResult {
    let iface = match (cfg.usage_page, cfg.usage) {
        (Some(up), u) => dev.find_usage(up, u),
        _ => None,
    }
    .or_else(|| dev.interfaces.first())
    .ok_or(DriverError::NotConnected)?;

    let frame = transport.read_timeout(&iface.path, 64, 600)?;
    if frame.is_empty() {
        return Err(DriverError::NoAnswer("Device is not answering".into()));
    }
    frame_to_reading(&frame, cfg).ok_or_else(|| DriverError::NoAnswer("No valid battery byte in report".into()))
}
