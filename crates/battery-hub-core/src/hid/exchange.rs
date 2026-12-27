use crate::hid::{DriverError, HidTransport};

/// Drain any stale queued input frames, send an output report, then wait up to `timeout_ms`
/// for a matching reply frame.
pub fn exchange_report<F>(
    transport: &dyn HidTransport,
    path: &str,
    request: &[u8],
    timeout_ms: i32,
    buf_len: usize,
    matcher: F,
) -> Result<Vec<u8>, DriverError>
where
    F: Fn(&[u8]) -> bool,
{
    // Flush stale buffered reports (non-blocking)
    for _ in 0..8 {
        match transport.read_timeout(path, buf_len, 0) {
            Ok(f) if !f.is_empty() => continue,
            _ => break,
        }
    }

    transport.write(path, request)?;

    let attempts = (timeout_ms / 50).clamp(1, 20);
    let step_ms = (timeout_ms / attempts).max(10);
    for _ in 0..attempts {
        let frame = transport.read_timeout(path, buf_len, step_ms)?;
        if !frame.is_empty() && matcher(&frame) {
            return Ok(frame);
        }
    }
    Err(DriverError::NoAnswer("Device is not answering".to_string()))
}

/// Send a feature report and read back the matching feature report reply.
pub fn exchange_feature(
    transport: &dyn HidTransport,
    path: &str,
    request: &[u8],
    reply_report_id: u8,
    reply_len: usize,
) -> Result<Vec<u8>, DriverError> {
    transport.send_feature_report(path, request)?;
    std::thread::sleep(std::time::Duration::from_millis(25));
    transport.get_feature_report(path, reply_report_id, reply_len)
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::sync::Mutex;

    struct MockTransport {
        replies: Mutex<Vec<Vec<u8>>>,
    }

    impl HidTransport for MockTransport {
        fn write(&self, _path: &str, _bytes: &[u8]) -> Result<usize, DriverError> {
            Ok(_bytes.len())
        }
        fn read_timeout(&self, _path: &str, _len: usize, timeout_ms: i32) -> Result<Vec<u8>, DriverError> {
            if timeout_ms == 0 {
                return Ok(Vec::new());
            }
            let mut q = self.replies.lock().unwrap();
            if q.is_empty() { Ok(Vec::new()) } else { Ok(q.remove(0)) }
        }
        fn get_feature_report(&self, _path: &str, _id: u8, _len: usize) -> Result<Vec<u8>, DriverError> {
            Ok(vec![])
        }
        fn send_feature_report(&self, _path: &str, _bytes: &[u8]) -> Result<(), DriverError> {
            Ok(())
        }
    }

    #[test]
    fn test_exchange_skips_non_matching_frames() {
        let mock = MockTransport {
            replies: Mutex::new(vec![vec![0x01, 0x00], vec![0x02, 0x55, 88]]),
        };
        let frame = exchange_report(&mock, "p", &[0x02, 0x01], 200, 64, |f| f[0] == 0x02 && f[1] == 0x55).unwrap();
        assert_eq!(frame[2], 88);
    }
}
