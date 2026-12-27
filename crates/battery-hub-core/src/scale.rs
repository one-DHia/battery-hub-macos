use crate::types::{Reading, ScaleConfig};

/// Convert a raw byte to a clamped 0..=100 percentage using a calibration profile.
pub fn to_percent(raw: u8, cfg: &ScaleConfig) -> u8 {
    if cfg.scale_max == cfg.scale_min {
        return raw.min(100);
    }
    let pct = ((raw as f64 - cfg.scale_min as f64) / (cfg.scale_max as f64 - cfg.scale_min as f64)) * 100.0;
    pct.round().clamp(0.0, 100.0) as u8
}

/// Turn a raw HID frame into a reading using a calibration profile, or `None` if untrusted.
/// Rejects short frames and all-zero payloads (which indicate "not ready", not 0% battery).
pub fn frame_to_reading(frame: &[u8], cfg: &ScaleConfig) -> Option<Reading> {
    let idx = cfg.byte_offset as usize;
    let raw = *frame.get(idx)?;
    if frame.len() > 1 && frame[1..].iter().all(|&b| b == 0) {
        return None;
    }
    Some(Reading {
        capacity: to_percent(raw, cfg),
        charging: None,
        voltage_mv: None,
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_scale_linear_and_clamped() {
        let cfg = ScaleConfig {
            report_id: Some(1),
            byte_offset: 3,
            scale_min: 1,
            scale_max: 5,
            usage_page: None,
            usage: None,
        };
        assert_eq!(to_percent(1, &cfg), 0);
        assert_eq!(to_percent(3, &cfg), 50);
        assert_eq!(to_percent(5, &cfg), 100);
        assert_eq!(to_percent(9, &cfg), 100);
    }

    #[test]
    fn test_frame_to_reading_rejects_short_and_all_zero_payload() {
        let cfg = ScaleConfig {
            report_id: Some(2),
            byte_offset: 4,
            scale_min: 0,
            scale_max: 100,
            usage_page: None,
            usage: None,
        };
        assert!(frame_to_reading(&[2, 50], &cfg).is_none());
        assert!(frame_to_reading(&[2, 0, 0, 0, 0], &cfg).is_none());
        assert_eq!(frame_to_reading(&[2, 1, 0, 0, 73], &cfg).unwrap().capacity, 73);
    }
}
