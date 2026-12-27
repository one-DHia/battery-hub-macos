use crate::types::ScanCandidate;
use std::collections::HashMap;

/// Tracks byte offsets that change or hold plausible battery values (1..=100)
/// during a 30-second unknown-device calibration scan.
#[derive(Debug, Default)]
pub struct ScanSession {
    pub device_id: String,
    pub path: String,
    pub started_at_ms: i64,
    pub active: bool,
    observations: HashMap<(u8, u32), (u8, u32)>, // (report_id, offset) -> (last_val, change_count)
}

impl ScanSession {
    pub fn start(device_id: String, path: String, now_ms: i64) -> Self {
        Self {
            device_id,
            path,
            started_at_ms: now_ms,
            active: true,
            observations: HashMap::new(),
        }
    }

    pub fn ingest_frame(&mut self, frame: &[u8]) {
        if !self.active || frame.len() < 2 {
            return;
        }
        let report_id = frame[0];
        for (idx, &val) in frame.iter().enumerate().skip(1) {
            if val == 0 || val > 100 {
                continue;
            }
            let key = (report_id, idx as u32);
            self.observations
                .entry(key)
                .and_modify(|(last, count)| {
                    if *last != val {
                        *last = val;
                        *count += 1;
                    }
                })
                .or_insert((val, 1));
        }
    }

    pub fn candidates(&self) -> Vec<ScanCandidate> {
        let mut list: Vec<ScanCandidate> = self
            .observations
            .iter()
            .map(|(&(report_id, byte_offset), &(value, change_count))| ScanCandidate {
                id: format!("{report_id}:{byte_offset}"),
                report_id,
                byte_offset,
                value,
                change_count,
                label: format!("Report 0x{report_id:02X} · Byte {byte_offset} = {value}%"),
            })
            .collect();
        // Prioritize bytes that changed during power-cycle, then plausible percentage values.
        list.sort_by(|a, b| {
            b.change_count
                .cmp(&a.change_count)
                .then_with(|| a.report_id.cmp(&b.report_id))
                .then_with(|| a.byte_offset.cmp(&b.byte_offset))
        });
        list.truncate(24);
        list
    }

    pub fn stop(&mut self) {
        self.active = false;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_scanner_ranks_changing_battery_byte_first() {
        let mut s = ScanSession::start("d".into(), "p".into(), 0);
        s.ingest_frame(&[0x03, 10, 80, 255, 0]);
        s.ingest_frame(&[0x03, 10, 79, 255, 0]);
        let cands = s.candidates();
        assert_eq!(cands[0].byte_offset, 2);
        assert_eq!(cands[0].value, 79);
        assert_eq!(cands[0].change_count, 2);
    }
}
