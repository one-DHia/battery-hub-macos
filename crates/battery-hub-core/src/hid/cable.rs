use crate::hid::LogicalDevice;

/// Returns true if a device is likely plugged in directly via USB cable rather than
/// running over a wireless dongle or Bluetooth.
pub fn is_likely_wired(dev: &LogicalDevice, wireless_pids: &[u16]) -> bool {
    if dev.is_bluetooth {
        return false;
    }
    if wireless_pids.contains(&dev.product_id) {
        return false;
    }
    if let Some(name) = dev.product.as_deref() {
        let lower = name.to_ascii_lowercase();
        if lower.contains("receiver") || lower.contains("dongle") || lower.contains("wireless") {
            return false;
        }
    }
    true
}
