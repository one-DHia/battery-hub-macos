use crate::types::DeviceRecord;

/// Compute a stable identity key for cross-transport deduplication.
/// On macOS, CoreBluetooth hides raw MAC addresses behind per-Mac UUIDs, so we prioritize:
/// 1. Explicit serial number
/// 2. Explicit MAC address (normalized lowercase, stripped separators)
/// 3. macOS CoreBluetooth UUID
/// 4. Fallback `vid:pid` (only used when matching, never to falsely merge two identical devices)
pub fn compute_identity_key(
    serial: Option<&str>,
    mac_address: Option<&str>,
    bluetooth_uuid: Option<&str>,
) -> Option<String> {
    if let Some(s) = serial.map(str::trim).filter(|s| s.len() >= 4) {
        return Some(format!("sn:{}", s.to_ascii_lowercase()));
    }
    if let Some(mac) = mac_address {
        let norm: String = mac
            .chars()
            .filter(|c| c.is_ascii_hexdigit())
            .collect::<String>()
            .to_ascii_lowercase();
        if norm.len() == 12 {
            return Some(format!("mac:{norm}"));
        }
    }
    if let Some(uuid) = bluetooth_uuid.map(str::trim).filter(|s| !s.is_empty()) {
        return Some(format!("btuuid:{}", uuid.to_ascii_lowercase()));
    }
    None
}

/// Only merge two records when they share an explicit, unique hardware identity key.
pub fn can_merge(a: &DeviceRecord, b: &DeviceRecord) -> bool {
    if a.id == b.id {
        return false;
    }
    match (a.identity.as_deref(), b.identity.as_deref()) {
        (Some(ka), Some(kb)) if !ka.is_empty() => ka == kb,
        _ => false,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_identity_priority_and_ble_uuid() {
        assert_eq!(
            compute_identity_key(Some("ABC123"), Some("AA:BB:CC:DD:EE:FF"), Some("uuid-1")),
            Some("sn:abc123".to_string())
        );
        assert_eq!(
            compute_identity_key(None, Some("AA-BB-CC-DD-EE-FF"), Some("uuid-1")),
            Some("mac:aabbccddeeff".to_string())
        );
        assert_eq!(
            compute_identity_key(None, None, Some("1234-ABCD")),
            Some("btuuid:1234-abcd".to_string())
        );
        assert_eq!(compute_identity_key(None, None, None), None);
    }

    #[test]
    fn test_can_merge_never_merges_without_unique_identity() {
        let make = |id: &str, identity: Option<&str>| DeviceRecord {
            id: id.to_string(),
            product: "Identical Mouse".to_string(),
            manufacturer: None,
            driver_id: "hidpp".to_string(),
            profile: None,
            vendor_id: Some(0x046d),
            product_id: Some(0xc548),
            transport: "hid".to_string(),
            identity: identity.map(str::to_string),
            device_type: Some("mouse".to_string()),
            custom_name: None,
            custom_icon: None,
            order: 0,
            hidden: false,
            alert_threshold: None,
            stale_alert_override: None,
            scale: None,
            last_reading: None,
            last_reading_at: None,
            last_error: None,
            status: "ok".to_string(),
            history: vec![],
            links: vec![],
        };
        assert!(!can_merge(&make("m1", None), &make("m2", None)));
        assert!(!can_merge(&make("m1", Some("btuuid:aaa")), &make("m2", Some("btuuid:bbb"))));
        assert!(can_merge(&make("m1", Some("btuuid:aaa")), &make("m2", Some("btuuid:aaa"))));
    }
}
