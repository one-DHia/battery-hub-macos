use crate::hid::drivers::razer_devices::lookup_razer;
use crate::hid::drivers::HidDriver;
use crate::hid::exchange::exchange_report;
use crate::hid::{DriverError, DriverResult, HidTransport, LogicalDevice};
use crate::types::Reading;

// -------- Logitech HID++ 2.0 --------
pub struct HidppDriver;
const LOGITECH: u16 = 0x046d;
const HIDPP_LONG: u8 = 0x11;
const HIDPP_SW_ID: u8 = 0x0b;
const HIDPP_FEAT_BATTERY_LEVEL: u16 = 0x1000;
const HIDPP_FEAT_UNIFIED_BATTERY: u16 = 0x1004;
const HIDPP_FEAT_ADC_MEASUREMENT: u16 = 0x1f20;

fn hidpp_packet(dev_idx: u8, feat_idx: u8, func: u8, params: &[u8]) -> [u8; 20] {
    let mut pkt = [0u8; 20];
    pkt[0] = HIDPP_LONG;
    pkt[1] = dev_idx;
    pkt[2] = feat_idx;
    pkt[3] = (func << 4) | HIDPP_SW_ID;
    for (i, &b) in params.iter().take(16).enumerate() {
        pkt[4 + i] = b;
    }
    pkt
}

pub fn decode_hidpp_unified_battery(frame: &[u8]) -> Option<Reading> {
    if frame.len() < 7 || frame[0] != HIDPP_LONG {
        return None;
    }
    let capacity = frame[4].min(100);
    let status = frame[6]; // 0=discharging, 1..=3=recharging/full
    let charging = match status {
        0 => Some(false),
        1..=3 => Some(true),
        _ => None,
    };
    Some(Reading { capacity, charging, voltage_mv: None })
}

pub fn decode_hidpp_voltage_mv(mv: u16) -> u8 {
    // Li-ion single-cell approximate curve matching exchange.js fromVoltage()
    const CURVE: &[(u16, u8)] = &[
        (4186, 100), (4067, 90), (3989, 80), (3922, 70), (3859, 60),
        (3811, 50), (3778, 40), (3751, 30), (3717, 20), (3671, 10),
        (3646, 5), (3500, 0),
    ];
    if mv >= CURVE[0].0 {
        return 100;
    }
    for w in CURVE.windows(2) {
        let (vh, ph) = w[0];
        let (vl, pl) = w[1];
        if mv >= vl {
            let ratio = (mv - vl) as f64 / (vh - vl) as f64;
            return (pl as f64 + ratio * (ph - pl) as f64).round() as u8;
        }
    }
    0
}

impl HidDriver for HidppDriver {
    fn id(&self) -> &'static str { "hidpp" }

    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == LOGITECH && (dev.has_usage_page(0xff00) || dev.has_usage_page(0xff43))
    }

    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev
            .find_usage(0xff00, Some(0x02))
            .or_else(|| dev.find_usage(0xff00, None))
            .or_else(|| dev.find_usage(0xff43, None))
            .ok_or(DriverError::NotConnected)?;
        let dev_idx = dev.receiver_slot.unwrap_or(0xff);

        // Try Unified Battery (0x1004), then Battery Level Status (0x1000), then ADC (0x1f20)
        for &feat_id in &[HIDPP_FEAT_UNIFIED_BATTERY, HIDPP_FEAT_BATTERY_LEVEL, HIDPP_FEAT_ADC_MEASUREMENT] {
            let get_idx = hidpp_packet(dev_idx, 0x00, 0x00, &[(feat_id >> 8) as u8, (feat_id & 0xff) as u8]);
            let Ok(reply) = exchange_report(transport, &iface.path, &get_idx, 400, 20, |f| f[0] == HIDPP_LONG && f[1] == dev_idx) else {
                continue;
            };
            let feat_idx = reply.get(4).copied().unwrap_or(0);
            if feat_idx == 0 {
                continue;
            }
            let func = if feat_id == HIDPP_FEAT_UNIFIED_BATTERY { 0x01 } else { 0x00 };
            let req = hidpp_packet(dev_idx, feat_idx, func, &[]);
            if let Ok(batt) = exchange_report(transport, &iface.path, &req, 400, 20, |f| f[0] == HIDPP_LONG && f[1] == dev_idx && f[2] == feat_idx) {
                if feat_id == HIDPP_FEAT_ADC_MEASUREMENT && batt.len() >= 7 {
                    let mv = u16::from_be_bytes([batt[4], batt[5]]);
                    let charging = Some((batt[6] & 0x80) != 0);
                    return Ok(Reading {
                        capacity: decode_hidpp_voltage_mv(mv),
                        charging,
                        voltage_mv: Some(mv as u32),
                    });
                }
                if let Some(reading) = decode_hidpp_unified_battery(&batt) {
                    return Ok(reading);
                }
            }
        }
        Err(DriverError::NoAnswer("Device is not answering".into()))
    }
}

// -------- Razer (90-byte feature report, OpenRazer protocol) --------
pub struct RazerDriver;
const RAZER_VID: u16 = 0x1532;

pub fn build_razer_report(tx_id: u8, cmd_class: u8, cmd_id: u8, data_size: u8) -> [u8; 90] {
    let mut r = [0u8; 90];
    r[1] = tx_id;
    r[5] = data_size;
    r[6] = cmd_class;
    r[7] = cmd_id;
    let mut crc = 0u8;
    for &b in &r[2..88] {
        crc ^= b;
    }
    r[88] = crc;
    r
}

pub fn decode_razer_battery(reply: &[u8]) -> Option<u8> {
    if reply.len() < 10 || reply[0] != 0x02 {
        return None;
    }
    let raw = reply[9] as f64;
    Some(((raw / 255.0) * 100.0).round().clamp(0.0, 100.0) as u8)
}

impl HidDriver for RazerDriver {
    fn id(&self) -> &'static str { "razer" }

    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == RAZER_VID && lookup_razer(dev.product_id).is_some()
    }

    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let info = lookup_razer(dev.product_id).ok_or(DriverError::Unsupported)?;
        let iface = dev.find_interface(0).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;

        let batt_req = build_razer_report(info.tx_id, 0x07, 0x80, 0x02);
        let mut pkt = vec![0x00u8];
        pkt.extend_from_slice(&batt_req);
        transport.send_feature_report(&iface.path, &pkt)?;
        std::thread::sleep(std::time::Duration::from_millis(50));
        let reply = transport.get_feature_report(&iface.path, 0x00, 91)?;
        let payload = if reply.len() > 90 { &reply[1..] } else { &reply };
        let capacity = decode_razer_battery(payload).ok_or_else(|| DriverError::NoAnswer("Device is not answering".into()))?;

        let chg_req = build_razer_report(info.tx_id, 0x07, 0x84, 0x02);
        let mut chg_pkt = vec![0x00u8];
        chg_pkt.extend_from_slice(&chg_req);
        let charging = if transport.send_feature_report(&iface.path, &chg_pkt).is_ok() {
            std::thread::sleep(std::time::Duration::from_millis(40));
            transport.get_feature_report(&iface.path, 0x00, 91).ok().and_then(|r| {
                let p = if r.len() > 90 { &r[1..] } else { &r };
                if p.len() >= 10 && p[0] == 0x02 { Some(p[9] != 0) } else { None }
            })
        } else {
            None
        };

        Ok(Reading { capacity, charging, voltage_mv: None })
    }
}

// -------- PlayStation (DualSense / DualSense Edge / DualShock 4) --------
pub struct PlayStationDriver;

pub fn decode_dualsense_battery(frame: &[u8]) -> Option<Reading> {
    let status = match frame.first().copied()? {
        0x01 if frame.len() > 53 => frame[53],
        0x31 if frame.len() > 54 => frame[54],
        _ => return None,
    };
    let level = (status & 0x0f).min(10);
    let capacity = (level * 10 + 5).min(100);
    let state = (status >> 4) & 0x0f;
    let charging = Some(state == 1 || state == 2);
    Some(Reading { capacity, charging, voltage_mv: None })
}

pub fn decode_ds4_battery(frame: &[u8]) -> Option<Reading> {
    let status = match frame.first().copied()? {
        0x01 if frame.len() > 30 => frame[30],
        0x11 if frame.len() > 32 => frame[32],
        _ => return None,
    };
    let cable = (status & 0x10) != 0;
    let level = status & 0x0f;
    let capacity = if cable {
        (level * 10).min(100)
    } else {
        (level * 10 + 5).min(100)
    };
    Some(Reading { capacity, charging: Some(cable), voltage_mv: None })
}

impl HidDriver for PlayStationDriver {
    fn id(&self) -> &'static str { "playstation" }

    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x054c && matches!(dev.product_id, 0x0ce6 | 0x0df2 | 0x05c4 | 0x09cc | 0x0ba0)
    }

    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.primary_path().ok_or(DriverError::NotConnected)?;
        let is_ds5 = matches!(dev.product_id, 0x0ce6 | 0x0df2);
        // Trigger full Bluetooth report mode if needed via calibration feature report 0x05 (DS5) / 0x02 (DS4).
        if dev.is_bluetooth {
            let _ = transport.get_feature_report(iface, if is_ds5 { 0x05 } else { 0x02 }, 41);
        }
        let frame = transport.read_timeout(iface, 78, 600)?;
        if frame.is_empty() {
            return Err(DriverError::NoAnswer("Controller is asleep or off".into()));
        }
        let parsed = if is_ds5 { decode_dualsense_battery(&frame) } else { decode_ds4_battery(&frame) };
        parsed.ok_or_else(|| DriverError::NoAnswer("No battery field in report".into()))
    }
}

// -------- Nintendo (Switch Pro Controller & Joy-Con) --------
pub struct NintendoDriver;

pub fn decode_nintendo_battery(frame: &[u8]) -> Option<Reading> {
    if frame.len() < 3 || !matches!(frame[0], 0x21 | 0x30) {
        return None;
    }
    let b = frame[2];
    let level_nibble = (b >> 5) & 0x07;
    let charging = (b & 0x10) != 0;
    let capacity = match level_nibble {
        0 => 5,
        1 => 25,
        2 => 50,
        3 => 75,
        4 => 100,
        _ => return None,
    };
    Some(Reading { capacity, charging: Some(charging), voltage_mv: None })
}

impl HidDriver for NintendoDriver {
    fn id(&self) -> &'static str { "nintendo" }

    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x057e && matches!(dev.product_id, 0x2006 | 0x2007 | 0x2009 | 0x200e)
    }

    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let path = dev.primary_path().ok_or(DriverError::NotConnected)?;
        let frame = transport.read_timeout(path, 64, 500)?;
        if let Some(r) = decode_nintendo_battery(&frame) {
            return Ok(r);
        }
        Err(DriverError::NoAnswer("Controller is asleep or off".into()))
    }
}

// -------- Game Controllers (Flydigi, 8BitDo, Steam, NVIDIA, Luna, SInput) --------
pub struct ControllersDriver;

impl HidDriver for ControllersDriver {
    fn id(&self) -> &'static str { "controllers" }

    fn matches(&self, dev: &LogicalDevice) -> bool {
        matches!(
            (dev.vendor_id, dev.product_id),
            (0x04b4, _) | (0x37d7, _) | (0x2dc8, _) | (0x28de, _) | (0x0955, _) | (0x0171, _) | (0x2e8a, _)
        )
    }

    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let path = dev.primary_path().ok_or(DriverError::NotConnected)?;
        let frame = transport.read_timeout(path, 64, 500)?;
        if frame.is_empty() {
            return Err(DriverError::DeviceOff("Controller is asleep or off".into()));
        }
        // Best-effort battery byte per controller family (8BitDo / Steam / Flydigi)
        if dev.vendor_id == 0x2dc8 && frame.len() >= 15 {
            return Ok(Reading { capacity: frame[14].min(100), charging: None, voltage_mv: None });
        }
        if dev.vendor_id == 0x37d7 && frame.len() >= 5 {
            let cap = (frame[4].min(5)) * 20;
            return Ok(Reading { capacity: cap, charging: None, voltage_mv: None });
        }
        Err(DriverError::NoAnswer("Device is not answering".into()))
    }
}

// -------- Logitech F2 wrapper (G735, Astro A30) --------
pub struct LogitechF2Driver;
impl HidDriver for LogitechF2Driver {
    fn id(&self) -> &'static str { "logitech-f2" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        matches!((dev.vendor_id, dev.product_id), (0x046d, 0x0ad8) | (0x9886, 0x0062))
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.find_usage(0xff03, Some(0x0001)).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
        let mut req = [0u8; 271];
        req[..16].copy_from_slice(&[0xf2, 0x01, 0x05, 0x1e, 0xfa, 0x82, 0x40, 0xce, 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0x00]);
        req[16] = 0x06;
        req[17] = 0x1a;
        let reply = exchange_report(transport, &iface.path, &req, 600, 271, |f| f[0] == 0xf2)?;
        if reply.len() > 20 {
            return Ok(Reading { capacity: reply[19].min(100), charging: None, voltage_mv: None });
        }
        Err(DriverError::NoAnswer("Headset is off".into()))
    }
}

// -------- Razer Barracuda X (2022, Airoha RACE) --------
pub struct BarracudaXDriver;
impl HidDriver for BarracudaXDriver {
    fn id(&self) -> &'static str { "barracuda-x" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x1532 && matches!(dev.product_id, 0x054a | 0x0552 | 0x0555 | 0x0564)
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.find_usage(0xff00, None).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
        let req = [0x00, 0x50, 0x41, 0x05, 0x00, 0x00, 0x00];
        let reply = exchange_report(transport, &iface.path, &req, 600, 64, |f| f.len() >= 14 && f[0] == 0x50 && f[1] == 0x49)?;
        let mv = u16::from_le_bytes([reply[12], reply[13]]);
        Ok(Reading { capacity: decode_hidpp_voltage_mv(mv), charging: None, voltage_mv: Some(mv as u32) })
    }
}

// -------- ASUS ROG Omni / Wireless --------
pub struct RogOmniDriver;
impl HidDriver for RogOmniDriver {
    fn id(&self) -> &'static str { "rog-omni" }
    fn matches(&self, dev: &LogicalDevice) -> bool {
        dev.vendor_id == 0x0b05 && dev.has_usage_page(0xff00)
    }
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
        let iface = dev.find_usage(0xff00, None).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
        let mut req = [0u8; 65];
        req[0] = 0x00;
        req[1] = 0x12;
        req[2] = 0x07;
        let reply = exchange_report(transport, &iface.path, &req, 500, 65, |f| f.len() >= 6 && f[0] == 0x12)?;
        let cap = reply[4].min(100);
        let charging = Some(reply[5] != 0);
        Ok(Reading { capacity: cap, charging, voltage_mv: None })
    }
}
