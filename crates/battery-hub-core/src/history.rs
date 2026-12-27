use crate::types::HistoryPoint;

pub const HISTORY_MAX_POINTS: usize = 600;
pub const HISTORY_MAX_AGE_MS: i64 = 7 * 24 * 60 * 60 * 1000;
pub const HISTORY_MIN_GAP_MS: i64 = 20 * 60 * 1000;
pub const FALSE_ZERO_ABOVE: u8 = 35;

/// A receiver that lost its sleeping device can answer with zeros (e.g. HyperX Cloud III Wireless).
/// No battery goes from > 35% to 0% between two readings while not charging.
pub fn is_false_zero(last: Option<&HistoryPoint>, capacity: u8, charging: bool) -> bool {
    capacity == 0 && !charging && last.map(|p| p.c > FALSE_ZERO_ABOVE).unwrap_or(false)
}

/// Remove previously saved false zeros and mark the following real reading as `off: true`.
pub fn without_false_zeros(history: &[HistoryPoint]) -> Vec<HistoryPoint> {
    let mut out: Vec<HistoryPoint> = Vec::with_capacity(history.len());
    let mut dropped = false;
    for p in history {
        if is_false_zero(out.last(), p.c, p.ch != 0) {
            dropped = true;
            continue;
        }
        let mut next = p.clone();
        if dropped {
            next.off = Some(true);
        }
        out.push(next);
        dropped = false;
    }
    out
}

/// Append a capacity sample to a device's rolling history with delta deduplication,
/// 20-minute heartbeat, false-zero filtering, 7-day pruning, and 600-point cap.
pub fn push_history(
    existing: &[HistoryPoint],
    capacity: u8,
    charging: bool,
    now_ms: i64,
    away: bool,
) -> Vec<HistoryPoint> {
    let mut hist = without_false_zeros(existing);
    if is_false_zero(hist.last(), capacity, charging) {
        return prune(hist, now_ms);
    }

    let ch = if charging { 1 } else { 0 };
    let should_push = match hist.last() {
        None => true,
        Some(last) => {
            let diff = last.c.abs_diff(capacity);
            let changed = diff > 1 || (last.c != capacity && last.ch != ch);
            changed || (now_ms - last.t) >= HISTORY_MIN_GAP_MS
        }
    };

    if should_push {
        let has_prev = !hist.is_empty();
        hist.push(HistoryPoint {
            t: now_ms,
            c: capacity.min(100),
            ch,
            off: if away && has_prev { Some(true) } else { None },
        });
    }

    prune(hist, now_ms)
}

fn prune(hist: Vec<HistoryPoint>, now_ms: i64) -> Vec<HistoryPoint> {
    let cutoff = now_ms - HISTORY_MAX_AGE_MS;
    let mut pruned: Vec<HistoryPoint> = hist.into_iter().filter(|p| p.t >= cutoff).collect();
    if pruned.len() > HISTORY_MAX_POINTS {
        let start = pruned.len() - HISTORY_MAX_POINTS;
        pruned.drain(0..start);
    }
    pruned
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_push_history_heartbeat_20min() {
        let t0 = 1_700_000_000_000;
        let h1 = push_history(&[], 80, false, t0, false);
        assert_eq!(h1.len(), 1);
        let h2 = push_history(&h1, 80, false, t0 + 10 * 60 * 1000, false);
        assert_eq!(h2.len(), 1);
        let h3 = push_history(&h2, 80, false, t0 + HISTORY_MIN_GAP_MS, false);
        assert_eq!(h3.len(), 2);
    }

    #[test]
    fn test_push_history_skips_1pct_oscillation_without_charge_change() {
        let t0 = 1_700_000_000_000;
        let h1 = push_history(&[], 50, false, t0, false);
        let h2 = push_history(&h1, 51, false, t0 + 60_000, false);
        assert_eq!(h2.len(), 1);
        // Same 1% change WITH charging transition MUST record.
        let h3 = push_history(&h2, 51, true, t0 + 120_000, false);
        assert_eq!(h3.len(), 2);
        // >=2% jump MUST record immediately.
        let h4 = push_history(&h3, 48, false, t0 + 180_000, false);
        assert_eq!(h4.len(), 3);
    }

    #[test]
    fn test_push_history_drops_false_zero_above_35_and_marks_next_off() {
        let t0 = 1_700_000_000_000;
        let raw = vec![
            HistoryPoint { t: t0, c: 70, ch: 0, off: None },
            HistoryPoint { t: t0 + 60_000, c: 0, ch: 0, off: None },
            HistoryPoint { t: t0 + 120_000, c: 68, ch: 0, off: None },
        ];
        let cleaned = without_false_zeros(&raw);
        assert_eq!(cleaned.len(), 2);
        assert_eq!(cleaned[0].c, 70);
        assert_eq!(cleaned[1].c, 68);
        assert_eq!(cleaned[1].off, Some(true));

        let pushed = push_history(&[raw[0].clone()], 0, false, t0 + 60_000, false);
        assert_eq!(pushed.len(), 1);
        assert_eq!(pushed[0].c, 70);
    }

    #[test]
    fn test_push_history_keeps_real_zero_when_charging_or_low() {
        let t0 = 1_700_000_000_000;
        let h1 = vec![HistoryPoint { t: t0, c: 70, ch: 0, off: None }];
        let charging_zero = push_history(&h1, 0, true, t0 + 60_000, false);
        assert_eq!(charging_zero.len(), 2);

        let h2 = vec![HistoryPoint { t: t0, c: 30, ch: 0, off: None }];
        let low_zero = push_history(&h2, 0, false, t0 + 60_000, false);
        assert_eq!(low_zero.len(), 2);
    }

    #[test]
    fn test_push_history_prunes_age_and_max_600_points() {
        let now = 1_700_000_000_000;
        let old = vec![HistoryPoint { t: now - HISTORY_MAX_AGE_MS - 1, c: 90, ch: 0, off: None }];
        let h = push_history(&old, 80, false, now, false);
        assert_eq!(h.len(), 1);
        assert_eq!(h[0].c, 80);

        let many: Vec<HistoryPoint> = (0..650)
            .map(|i| HistoryPoint {
                t: now - (650 - i) * 60_000,
                c: (i % 100) as u8,
                ch: 0,
                off: None,
            })
            .collect();
        let capped = push_history(&many, 42, false, now, false);
        assert_eq!(capped.len(), HISTORY_MAX_POINTS);
        assert_eq!(capped.last().unwrap().c, 42);
    }
}
