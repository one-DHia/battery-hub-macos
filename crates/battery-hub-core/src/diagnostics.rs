use crate::store::Store;
use crate::types::{DiagnosticsItem, DiagnosticsReport};

pub fn build_local_diagnostics(
    store: &Store,
    hid_device_count: u32,
    bluetooth_status: String,
    input_monitoring_ok: bool,
    now_ms: i64,
) -> DiagnosticsReport {
    let devices = store.get_devices();
    let tracked = devices.len() as u32;
    let errors = devices
        .iter()
        .filter(|d| d.last_error.as_deref().map(|e| !e.is_empty()).unwrap_or(false))
        .count() as u32;
    let store_ok = !store.recovered_from_corrupt();
    let bt_ok = bluetooth_status == "poweredOn" || bluetooth_status == "authorized";

    let items = vec![
        DiagnosticsItem {
            key: "store".into(),
            label: "Local database".into(),
            ok: store_ok,
            detail: if store_ok {
                format!("OK ({tracked} tracked devices)")
            } else {
                "Recovered from a corrupted file (backup saved)".into()
            },
        },
        DiagnosticsItem {
            key: "hid".into(),
            label: "USB / HID enumeration".into(),
            ok: hid_device_count > 0 || tracked == 0,
            detail: format!("{hid_device_count} logical HID devices detected"),
        },
        DiagnosticsItem {
            key: "input_monitoring".into(),
            label: "Input Monitoring permission".into(),
            ok: input_monitoring_ok,
            detail: if input_monitoring_ok {
                "Granted".into()
            } else {
                "Grant in System Settings > Privacy & Security > Input Monitoring".into()
            },
        },
        DiagnosticsItem {
            key: "bluetooth".into(),
            label: "Bluetooth / CoreBluetooth".into(),
            ok: bt_ok,
            detail: bluetooth_status.clone(),
        },
        DiagnosticsItem {
            key: "poll_errors".into(),
            label: "Device read health".into(),
            ok: errors == 0,
            detail: if errors == 0 {
                "All tracked devices healthy".into()
            } else {
                format!("{errors} device(s) reporting read errors or sleeping")
            },
        },
    ];

    DiagnosticsReport {
        generated_at_ms: now_ms,
        store_path: store.path().to_string_lossy().into_owned(),
        store_ok,
        hid_device_count,
        tracked_device_count: tracked,
        error_device_count: errors,
        bluetooth_status,
        input_monitoring_ok,
        items,
    }
}
