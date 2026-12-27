use crate::hid::DriverError;
use std::io::{Read, Write};
use std::time::Duration;

/// Send a command frame over a USB CDC/ACM serial port and return the response bytes.
pub fn serial_exchange(
    port_name: &str,
    baud_rate: u32,
    request: &[u8],
    timeout_ms: u64,
    max_reply_len: usize,
) -> Result<Vec<u8>, DriverError> {
    let mut port = serialport::new(port_name, baud_rate)
        .timeout(Duration::from_millis(timeout_ms))
        .open()
        .map_err(|e| DriverError::Io(e.to_string()))?;

    port.write_all(request)
        .map_err(|e| DriverError::Io(e.to_string()))?;
    let _ = port.flush();

    let mut buf = vec![0u8; max_reply_len.max(64)];
    match port.read(&mut buf) {
        Ok(n) if n > 0 => {
            buf.truncate(n);
            Ok(buf)
        }
        Ok(_) => Err(DriverError::NoAnswer("Serial device did not reply".into())),
        Err(e) if e.kind() == std::io::ErrorKind::TimedOut => {
            Err(DriverError::NoAnswer("Serial device timed out".into()))
        }
        Err(e) => Err(DriverError::Io(e.to_string())),
    }
}

/// Find a serial port matching a USB vendor/product ID pair on macOS (`/dev/cu.*`).
pub fn find_serial_port(vendor_id: u16, product_id: u16) -> Option<String> {
    let ports = serialport::available_ports().ok()?;
    for p in ports {
        if let serialport::SerialPortType::UsbPort(info) = p.port_type {
            if info.vid == vendor_id && info.pid == product_id {
                return Some(p.port_name);
            }
        }
    }
    None
}
