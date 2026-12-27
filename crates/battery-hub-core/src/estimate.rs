use crate::types::{Estimate, HistoryPoint};

/// A small rise without a charging flag is wobble between coarse steps (e.g. DualSense 10% steps).
pub const WOBBLE: i32 = 15;
pub const RECENT_READING_MS: i64 = 7 * 24 * 3600 * 1000;

/// Average drain in % per hour across stored history: total % lost over total time spent
/// not charging. Flat heartbeat intervals count towards that time.
pub fn drain_rate_per_hour(history: &[HistoryPoint], in_use: bool) -> Option<f64> {
    if history.len() < 2 {
        return None;
    }
    let mut total_drop = 0.0_f64;
    let mut total_hours = 0.0_f64;

    for pair in history.windows(2) {
        let a = &pair[0];
        let b = &pair[1];
        if a.ch != 0 || b.ch != 0 {
            continue;
        }
        if in_use && b.off.unwrap_or(false) {
            continue;
        }
        let drop = a.c as i32 - b.c as i32;
        let hours = (b.t - a.t) as f64 / 3_600_000.0;
        if drop < -WOBBLE || hours <= 0.0 || hours > 72.0 {
            continue;
        }
        total_drop += drop as f64;
        total_hours += hours;
    }

    if total_drop < 2.0 || total_hours < 0.25 {
        return None;
    }
    Some(total_drop / total_hours)
}

pub fn estimate_hours_left(history: &[HistoryPoint], current_cap: Option<u8>, in_use: bool) -> Option<f64> {
    let cap = current_cap?;
    let rate = drain_rate_per_hour(history, in_use)?;
    if rate <= 0.0 {
        return None;
    }
    Some(cap as f64 / rate)
}

/// Last timestamp when the device was charging (explicit flag or rise > WOBBLE).
pub fn last_charged_at(history: &[HistoryPoint]) -> Option<i64> {
    for i in (0..history.len()).rev() {
        if history[i].ch != 0 {
            return Some(history[i].t);
        }
        if i > 0 && (history[i].c as i32 - history[i - 1].c as i32) > WOBBLE {
            return Some(history[i].t);
        }
    }
    None
}

pub fn compute_estimate(
    history: &[HistoryPoint],
    current_cap: Option<u8>,
    charging: bool,
    device_type: Option<&str>,
) -> Estimate {
    let in_use = matches!(device_type, Some("headset") | Some("controller"));
    let rate = drain_rate_per_hour(history, in_use);
    let hours_left = if charging {
        None
    } else {
        current_cap.and_then(|c| rate.filter(|r| *r > 0.0).map(|r| c as f64 / r))
    };
    Estimate {
        drain_per_hour: rate,
        hours_left,
        last_charged_at: last_charged_at(history),
        sample_count: history.len() as u32,
    }
}

pub fn has_recent_reading(last_reading_at: Option<i64>, now_ms: i64) -> bool {
    last_reading_at
        .map(|t| now_ms.saturating_sub(t) < RECENT_READING_MS)
        .unwrap_or(false)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_drain_rate_and_time_left_ignore_off_gaps_for_in_use_devices() {
        let h = 3_600_000_i64;
        let hist = vec![
            HistoryPoint { t: 0, c: 90, ch: 0, off: None },
            HistoryPoint { t: 2 * h, c: 80, ch: 0, off: None }, // 10% in 2h
            HistoryPoint { t: 10 * h, c: 80, ch: 0, off: Some(true) }, // off 8h
            HistoryPoint { t: 12 * h, c: 70, ch: 0, off: None }, // 10% in 2h
        ];
        // Headset (in_use=true): 20% over 4h = 5%/h
        let rate_in_use = drain_rate_per_hour(&hist, true).unwrap();
        assert!((rate_in_use - 5.0).abs() < 0.01);
        let left = estimate_hours_left(&hist, Some(50), true).unwrap();
        assert!((left - 10.0).abs() < 0.05);

        // Mouse (in_use=false): 20% over 12h = 1.666%/h
        let rate_clock = drain_rate_per_hour(&hist, false).unwrap();
        assert!((rate_clock - (20.0 / 12.0)).abs() < 0.01);
    }

    #[test]
    fn test_last_charged_detects_flag_and_unflagged_jump() {
        let h = 3_600_000_i64;
        let hist = vec![
            HistoryPoint { t: 0, c: 40, ch: 0, off: None },
            HistoryPoint { t: h, c: 95, ch: 0, off: None }, // +55 > WOBBLE
            HistoryPoint { t: 2 * h, c: 90, ch: 0, off: None },
        ];
        assert_eq!(last_charged_at(&hist), Some(h));
    }

    #[test]
    fn test_insufficient_signal_returns_none() {
        let hist = vec![
            HistoryPoint { t: 0, c: 80, ch: 0, off: None },
            HistoryPoint { t: 600_000, c: 79, ch: 0, off: None },
        ];
        assert!(drain_rate_per_hour(&hist, false).is_none());
    }
}
