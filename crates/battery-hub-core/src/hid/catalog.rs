use crate::hid::{HidInterface, LogicalDevice};
use std::collections::BTreeMap;

/// Group raw OS HID interfaces into physical `LogicalDevice` entries keyed by `vid:pid:serial`.
/// Interfaces with no serial are grouped by `vid:pid:product` (or path prefix) so distinct
/// dongles stay separated when possible.
pub fn group_interfaces(interfaces: Vec<HidInterface>) -> Vec<LogicalDevice> {
    let mut groups: BTreeMap<String, LogicalDevice> = BTreeMap::new();

    for iface in interfaces {
        let serial_part = iface
            .serial_number
            .as_deref()
            .filter(|s| !s.is_empty())
            .unwrap_or("");
        let key = format!("{:04x}:{:04x}:{}", iface.vendor_id, iface.product_id, serial_part);

        let entry = groups.entry(key.clone()).or_insert_with(|| LogicalDevice {
            id: key,
            vendor_id: iface.vendor_id,
            product_id: iface.product_id,
            serial_number: iface.serial_number.clone(),
            manufacturer: iface.manufacturer.clone(),
            product: iface.product.clone(),
            is_bluetooth: iface.is_bluetooth,
            interfaces: Vec::new(),
            receiver_slot: None,
        });

        if entry.product.is_none() && iface.product.is_some() {
            entry.product = iface.product.clone();
        }
        if entry.manufacturer.is_none() && iface.manufacturer.is_some() {
            entry.manufacturer = iface.manufacturer.clone();
        }
        entry.is_bluetooth |= iface.is_bluetooth;
        entry.interfaces.push(iface);
    }

    groups.into_values().collect()
}

pub fn guess_device_type(dev: &LogicalDevice) -> &'static str {
    let name = dev
        .product
        .as_deref()
        .unwrap_or("")
        .to_ascii_lowercase();
    if name.contains("headset")
        || name.contains("headphone")
        || name.contains("arctis")
        || name.contains("cloud")
        || name.contains("kraken")
        || name.contains("blackshark")
        || name.contains("barracuda")
        || name.contains("inzone")
        || name.contains("pulse 3d")
        || name.contains("maxwell")
        || name.contains("void")
        || name.contains("virtuoso")
        || name.contains("quantum")
        || name.contains("astro")
    {
        return "headset";
    }
    if name.contains("keyboard")
        || name.contains("keychron")
        || name.contains("nuphy")
        || name.contains("blackwidow")
        || name.contains("apex pro")
        || name.contains("azoth")
    {
        return "keyboard";
    }
    if name.contains("controller")
        || name.contains("dualsense")
        || name.contains("dualshock")
        || name.contains("joy-con")
        || name.contains("pro controller")
        || name.contains("xbox")
        || name.contains("gamepad")
        || name.contains("vader")
    {
        return "controller";
    }
    if name.contains("mouse")
        || name.contains("deathadder")
        || name.contains("viper")
        || name.contains("basilisk")
        || name.contains("mx master")
        || name.contains("superlight")
        || name.contains("aerox")
        || name.contains("dragonfly")
    {
        return "mouse";
    }
    if name.contains("tablet") || name.contains("pen") || name.contains("deco") {
        return "tablet";
    }
    // Fallback to HID usage page hints (Generic Desktop 0x01)
    if dev.find_usage(0x01, Some(0x05)).is_some() || dev.find_usage(0x01, Some(0x04)).is_some() {
        return "controller";
    }
    if dev.find_usage(0x01, Some(0x02)).is_some() {
        return "mouse";
    }
    if dev.find_usage(0x01, Some(0x06)).is_some() {
        return "keyboard";
    }
    "other"
}

#[cfg(test)]
mod tests {
    use super::*;

    fn iface(vid: u16, pid: u16, serial: Option<&str>, usage_page: u16, usage: u16, path: &str) -> HidInterface {
        HidInterface {
            path: path.to_string(),
            vendor_id: vid,
            product_id: pid,
            serial_number: serial.map(str::to_string),
            manufacturer: Some("Test".to_string()),
            product: Some("Wireless Mouse".to_string()),
            interface_number: 0,
            usage_page,
            usage,
            release_number: 1,
            is_bluetooth: false,
        }
    }

    #[test]
    fn test_group_interfaces_combines_same_physical_device() {
        let grouped = group_interfaces(vec![
            iface(0x046d, 0xc548, Some("ABC"), 0x01, 0x02, "p1"),
            iface(0x046d, 0xc548, Some("ABC"), 0xff00, 0x01, "p2"),
            iface(0x046d, 0xc548, Some("XYZ"), 0x01, 0x02, "p3"),
        ]);
        assert_eq!(grouped.len(), 2);
        let abc = grouped.iter().find(|d| d.serial_number.as_deref() == Some("ABC")).unwrap();
        assert_eq!(abc.interfaces.len(), 2);
    }

    #[test]
    fn test_guess_device_type_from_name_and_usage() {
        let d = group_interfaces(vec![iface(0x1038, 0x12e0, None, 0xffc0, 0x01, "p1")]);
        assert_eq!(guess_device_type(&d[0]), "mouse"); // name contains "Mouse"
    }
}
