use crate::hid::drivers::table::lookup_table;
use crate::hid::drivers::HidDriver;
use crate::hid::exchange::exchange_report;
use crate::hid::{DriverError, DriverResult, HidTransport, LogicalDevice};
use crate::serial::{find_serial_port, serial_exchange};
use crate::types::Reading;

// -------- Table-driven driver (SteelSeries, HyperX, Corsair, Logitech headsets, etc.) --------
pub struct TabledDriver;
impl HidDriver for TabledDriver {
    fn id(&self) -> &'static str { "tabled" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        lookup_table(dev.vendor_id, dev.product_id).is_some()
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let entry = lookup_table(dev.vendor_id, dev.product_id).ok_or(DriverError::Unsupported)?;
        let iface = entry
            .usage_page
            .and_then(|up| dev.find_usage(up, None))
            .or_else(|| dev.interfaces.first())
            .ok_or(DriverError::NotConnected)?;

        let reply = if entry.use_feature_report {
            transport.send_feature_report(&iface.path, entry.request)?;
            std::thread::sleep(std::time::Duration::from_millis(30));
            transport.get_feature_report(&iface.path, entry.request[0], 64)?
        } else {
            exchange_report(transport, &iface.path, entry.request, 500, 64, |f| {
                f.starts_with(entry.reply_prefix)
            })?
        };

        let raw = *reply.get(entry.battery_offset).ok_or_else(|| DriverError::NoAnswer("Short reply".into()))?;
        let cleaned = if entry.charging_mask == 0x80 && entry.charging_offset == Some(entry.battery_offset) {
            raw & 0x7f
        } else {
            raw
        };
        let capacity = if entry.scale_max > 0 && entry.scale_max != 100 {
            ((cleaned as f64 / entry.scale_max as f64) * 100.0).round().clamp(0.0, 100.0) as u8
        } else {
            cleaned.min(100)
        };
        let charging = entry.charging_offset.and_then(|off| {
            reply.get(off).map(|&b| (b & entry.charging_mask) != 0)
        });
        Ok(Reading { capacity, charging, voltage_mv: None })
    }
}

// -------- Audeze Maxwell / Maxwell 2 --------
pub struct AudezeDriver;
impl HidDriver for AudezeDriver {
    fn id(&self) -> &'static str { "audeze" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x3329 && matches!(dev.product_id, 0x4b18..=0x4b2f)
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.find_usage(0xff13, None).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
        let mut req = [0u8; 62];
        req[..10].copy_from_slice(&[0x06, 0x07, 0x00, 0x05, 0x5d, 0x03, 0x00, 0xd6, 0x0c, 0x00]);
        let reply = exchange_report(transport, &iface.path, &req, 600, 62, |f| f.len() >= 10 && f[3] == 0x05 && f[4] == 0x5d)?;
        Ok(Reading { capacity: reply[9].min(100), charging: None, voltage_mv: None })
    }
}

// -------- Sony INZONE Buds (054c:0ec2) --------
pub struct InzoneDriver;
impl HidDriver for InzoneDriver {
    fn id(&self) -> &'static str { "inzone" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x054c && matches!(dev.product_id, 0x0ec2 | 0x0e5e | 0x0fa4)
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.find_usage(0xff04, Some(0x0001)).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
        let mut req = [0u8; 64];
        req[..13].copy_from_slice(&[0x02, 0x0c, 0x01, 0x00, 0xfc, 0x08, 0x96, 0xc3, 0x41, 0x04, 0x01, 0x01, 0x00]);
        req[13] = req[2..13].iter().fold(0u8, |acc, &b| acc.wrapping_add(b));
        let reply = exchange_report(transport, &iface.path, &req, 600, 64, |f| f.len() >= 18 && f[0] == 0x02 && f[9] == 0x04)?;
        let left = reply[13].min(100);
        let right = reply[15].min(100);
        let capacity = left.min(right);
        Ok(Reading { capacity, charging: None, voltage_mv: None })
    }
}

// -------- Sony INZONE H9 (first gen, serial port) --------
pub struct InzoneSerialDriver;
impl HidDriver for InzoneSerialDriver {
    fn id(&self) -> &'static str { "inzone-serial" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x054c && matches!(dev.product_id, 0x0e6a | 0x0e6b)
    }
    fn read(&self, dev: &LogicalDevice, _transport: &dyn HidTransport) -> DriverResult {
        let port = find_serial_port(dev.vendor_id, dev.product_id)
            .ok_or_else(|| DriverError::NoAnswer("Serial port unavailable (close INZONE Hub)".into()))?;
        let reply = serial_exchange(&port, 115_200, &[0x01, 0x04, 0x00], 500, 64)?;
        if reply.len() >= 5 {
            return Ok(Reading { capacity: reply[4].min(100), charging: None, voltage_mv: None });
        }
        Err(DriverError::DeviceOff("Headset is off".into()))
    }
}

// -------- Sony PULSE 3D / Gold / Platinum (push report 0xB0) --------
pub struct Pulse3dDriver;
impl HidDriver for Pulse3dDriver {
    fn id(&self) -> &'static str { "pulse3d" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        matches!((dev.vendor_id, dev.product_id), (0x054c, 0x0d5e) | (0x12ba, 0x0035) | (0x12ba, 0x0050))
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.find_usage(0xff01, Some(0x0020)).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
        let frame = transport.read_timeout(&iface.path, 16, 400)?;
        if frame.len() >= 5 && frame[0] == 0xb0 {
            let connected = (frame[4] & 0x08) != 0;
            if !connected {
                return Err(DriverError::DeviceOff("Headset is off".into()));
            }
            if frame[3] == 0x80 {
                return Ok(Reading { capacity: 100, charging: Some(true), voltage_mv: None });
            }
            return Ok(Reading { capacity: frame[3].min(100), charging: Some(false), voltage_mv: None });
        }
        Err(DriverError::NoAnswer("Waiting for headset report".into()))
    }
}

// -------- ATK N9 Serial Headsets --------
pub struct AtkSerialDriver;
impl HidDriver for AtkSerialDriver {
    fn id(&self) -> &'static str { "atk-serial" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x373b && matches!(dev.product_id, 0x10b8 | 0x10b9 | 0x10ba | 0x10bb)
    }
    fn read(&self, dev: &LogicalDevice, _transport: &dyn HidTransport) -> DriverResult {
        let port = find_serial_port(dev.vendor_id, dev.product_id)
            .ok_or_else(|| DriverError::NoAnswer("ATK serial port not found".into()))?;
        let reply = serial_exchange(&port, 115_200, &[0xaa, 0x01, 0x00], 500, 64)?;
        if reply.len() >= 4 {
            return Ok(Reading { capacity: reply[3].min(100), charging: None, voltage_mv: None });
        }
        Err(DriverError::DeviceOff("Headset is off".into()))
    }
}

// -------- Razer Kraken V4 Pro / Serial --------
pub struct KrakenSerialDriver;
impl HidDriver for KrakenSerialDriver {
    fn id(&self) -> &'static str { "kraken-serial" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x1532 && matches!(dev.product_id, 0x056a | 0x056b)
    }
    fn read(&self, dev: &LogicalDevice, _transport: &dyn HidTransport) -> DriverResult {
        let port = find_serial_port(dev.vendor_id, dev.product_id)
            .ok_or_else(|| DriverError::NoAnswer("Kraken serial port not found".into()))?;
        let reply = serial_exchange(&port, 115_200, &[0x05, 0x01], 500, 64)?;
        if reply.len() >= 4 {
            return Ok(Reading { capacity: reply[3].min(100), charging: None, voltage_mv: None });
        }
        Err(DriverError::DeviceOff("Headset is off".into()))
    }
}

// -------- Turtle Beach Burst II Air / Pure Air / Stealth --------
pub struct TurtleBeachDriver;
impl HidDriver for TurtleBeachDriver {
    fn id(&self) -> &'static str { "turtle-beach" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x10f5
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.find_usage(0xff00, Some(0x0001)).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
        let mut req = [0u8; 64];
        req[0] = 0x03;
        req[2] = 0x80;
        let _ = transport.send_feature_report(&iface.path, &req);
        let reply = transport.get_feature_report(&iface.path, 0x03, 64)?;
        if reply.len() >= 6 && reply[0] == 0x03 {
            return Ok(Reading { capacity: reply[5].min(100), charging: None, voltage_mv: None });
        }
        Err(DriverError::NoAnswer("Device is not answering".into()))
    }
}

// -------- Corsair K63 Wireless (NXP legacy) --------
pub struct CorsairNxpDriver;
impl HidDriver for CorsairNxpDriver {
    fn id(&self) -> &'static str { "corsair-nxp" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x1b1c && dev.product_id == 0x1b50
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.find_usage(0xffc2, Some(0x0003)).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
        let reply = exchange_report(transport, &iface.path, &[0x0e, 0x50], 500, 64, |f| f.len() >= 6 && f[0] == 0x0e && f[1] == 0x50)?;
        let capacity = match reply[4] {
            0 => 0,
            1 => 15,
            2 => 30,
            3 => 50,
            _ => 100,
        };
        let charging = match reply[5] {
            1 => Some(false),
            2 | 3 => Some(true),
            _ => None,
        };
        Ok(Reading { capacity, charging, voltage_mv: None })
    }
}

// -------- ELECOM BlueLED Mouse (standard Battery Strength input report 0x03) --------
pub struct ElecomDriver;
impl HidDriver for ElecomDriver {
    fn id(&self) -> &'static str { "elecom" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x056e && dev.product_id == 0x00e5
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let path = dev.primary_path().ok_or(DriverError::NotConnected)?;
        let frame = transport.read_timeout(path, 8, 500)?;
        if frame.len() >= 2 && frame[0] == 0x03 {
            return Ok(Reading { capacity: frame[1].min(100), charging: None, voltage_mv: None });
        }
        Err(DriverError::NoAnswer("Device is not answering".into()))
    }
}
