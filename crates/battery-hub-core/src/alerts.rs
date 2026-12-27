use crate::types::{AlertEvent, AlertKind, DeviceRecord, Settings};
use std::collections::HashMap;

const DAY_MS: i64 = 24 * 60 * 60 * 1000;

#[derive(Debug, Default)]
struct DeviceAlertState {
    low_sent: bool,
    charging: Option<bool>,
    charged_sent: bool,
    stale_sent: bool,
}

#[derive(Debug, Default)]
pub struct AlertTracker {
    states: HashMap<String, DeviceAlertState>,
}

impl AlertTracker {
    pub fn new() -> Self {
        Self::default()
    }

    /// Evaluate transition-based notifications for a device. Fires each alert once per transition.
    pub fn evaluate(
        &mut self,
        device: &DeviceRecord,
        settings: &Settings,
        now_ms: i64,
    ) -> Vec<AlertEvent> {
        if !settings.notify_enabled || device.hidden {
            return Vec::new();
        }
        let state = self.states.entry(device.id.clone()).or_default();
        let mut out = Vec::new();
        let name = device.display_name().to_string();

        // Stale reading alert
        let stale_enabled = device.stale_alert_override.unwrap_or(settings.notify_stale);
        if stale_enabled && settings.notify_stale_days > 0 {
            if let Some(last_at) = device.last_reading_at {
                let age_ms = now_ms.saturating_sub(last_at);
                let threshold_ms = settings.notify_stale_days as i64 * DAY_MS;
                if age_ms >= threshold_ms {
                    if !state.stale_sent {
                        state.stale_sent = true;
                        out.push(AlertEvent {
                            device_id: device.id.clone(),
                            device_name: name.clone(),
                            kind: AlertKind::StaleReading,
                            capacity: device.last_reading.as_ref().map(|r| r.capacity),
                            threshold: None,
                            stale_days: Some((age_ms / DAY_MS) as u32),
                        });
                    }
                } else {
                    state.stale_sent = false;
                }
            }
        } else {
            state.stale_sent = false;
        }

        let Some(reading) = device.last_reading.as_ref() else {
            return out;
        };

        let charging = reading.charging.unwrap_or(false);
        let threshold = device.alert_threshold.unwrap_or(settings.notify_threshold);

        // Low battery alert (hysteresis reset at threshold + 5 or when charging)
        if !charging && reading.capacity <= threshold {
            if !state.low_sent {
                state.low_sent = true;
                out.push(AlertEvent {
                    device_id: device.id.clone(),
                    device_name: name.clone(),
                    kind: AlertKind::LowBattery,
                    capacity: Some(reading.capacity),
                    threshold: Some(threshold),
                    stale_days: None,
                });
            }
        } else if charging || reading.capacity >= threshold.saturating_add(5) {
            state.low_sent = false;
        }

        // Charging started alert
        if let Some(prev_charging) = state.charging {
            if settings.notify_charging && !prev_charging && charging {
                out.push(AlertEvent {
                    device_id: device.id.clone(),
                    device_name: name.clone(),
                    kind: AlertKind::ChargingStarted,
                    capacity: Some(reading.capacity),
                    threshold: None,
                    stale_days: None,
                });
            }
        }
        state.charging = Some(charging);

        // Charged full alert
        if settings.notify_charged && charging && reading.capacity >= 100 {
            if !state.charged_sent {
                state.charged_sent = true;
                out.push(AlertEvent {
                    device_id: device.id.clone(),
                    device_name: name,
                    kind: AlertKind::ChargedFull,
                    capacity: Some(100),
                    threshold: None,
                    stale_days: None,
                });
            }
        } else if reading.capacity < 98 {
            state.charged_sent = false;
        }

        out
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::types::Reading;

    fn dev(cap: u8, charging: bool, last_at: i64) -> DeviceRecord {
        DeviceRecord {
            id: "d1".to_string(),
            product: "Headset".to_string(),
            manufacturer: None,
            driver_id: "hidpp".to_string(),
            profile: None,
            vendor_id: None,
            product_id: None,
            transport: "hid".to_string(),
            identity: None,
            device_type: Some("headset".to_string()),
            custom_name: None,
            custom_icon: None,
            order: 0,
            hidden: false,
            alert_threshold: None,
            stale_alert_override: None,
            scale: None,
            last_reading: Some(Reading { capacity: cap, charging: Some(charging), voltage_mv: None }),
            last_reading_at: Some(last_at),
            last_error: None,
            status: "ok".to_string(),
            history: vec![],
            links: vec![],
        }
    }

    #[test]
    fn test_alerts_fire_once_per_transition() {
        let mut tracker = AlertTracker::new();
        let mut settings = Settings::default();
        settings.notify_threshold = 20;
        settings.notify_charging = true;
        settings.notify_charged = true;
        settings.notify_stale = true;
        settings.notify_stale_days = 2;

        // First low reading triggers LowBattery
        let ev1 = tracker.evaluate(&dev(18, false, 0), &settings, 1000);
        assert!(ev1.iter().any(|e| e.kind == AlertKind::LowBattery));
        // Repeated low reading does not spam
        let ev2 = tracker.evaluate(&dev(17, false, 1000), &settings, 2000);
        assert!(ev2.is_empty());
        // Charging transition triggers ChargingStarted and resets low
        let ev3 = tracker.evaluate(&dev(18, true, 2000), &settings, 3000);
        assert!(ev3.iter().any(|e| e.kind == AlertKind::ChargingStarted));
        // Reaching 100% triggers ChargedFull once
        let ev4 = tracker.evaluate(&dev(100, true, 3000), &settings, 4000);
        assert!(ev4.iter().any(|e| e.kind == AlertKind::ChargedFull));
        let ev5 = tracker.evaluate(&dev(100, true, 4000), &settings, 5000);
        assert!(ev5.is_empty());
        // Stale alert after 2+ days
        let ev6 = tracker.evaluate(&dev(100, true, 0), &settings, 3 * DAY_MS);
        assert!(ev6.iter().any(|e| e.kind == AlertKind::StaleReading));
    }
}
