use crate::hid::drivers::HidDriver;
use crate::hid::exchange::exchange_report;
use crate::hid::{DriverError, DriverResult, HidTransport, LogicalDevice};
use crate::types::Reading;

macro_rules! simple_hid_driver {
    ($struct_name:ident, $id:expr, $match_fn:expr, $req:expr, $reply_prefix:expr, $cap_idx:expr, $chg_idx:expr) => {
        pub struct $struct_name;
        impl HidDriver for $struct_name {
            fn id(&self) -> &'static str { $id }
            fn matches(&self, dev: &LogicalDevice) -> bool { ($match_fn)(dev) }
            fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult {
                let iface = dev.find_usage(0xff00, None).or_else(|| dev.interfaces.first()).ok_or(DriverError::NotConnected)?;
                let reply = exchange_report(transport, &iface.path, $req, 500, 64, |f| f.starts_with($reply_prefix))?;
                let cap = *reply.get($cap_idx).ok_or_else(|| DriverError::NoAnswer("Short reply".into()))?;
                let chg: Option<usize> = $chg_idx;
                let charging = chg.and_then(|i| reply.get(i).map(|&b| b != 0));
                Ok(Reading { capacity: cap.min(100), charging, voltage_mv: None })
            }
        }
    };
}

simple_hid_driver!(CompxDriver, "compx", |d: &LogicalDevice| matches!(d.vendor_id, 0x258a | 0x3554) && d.has_usage_page(0xff02), &[0x08, 0x04], &[0x08, 0x04], 6, Some(7));
simple_hid_driver!(Bytech8kDriver, "bytech-8k", |d: &LogicalDevice| d.vendor_id == 0x373b && matches!(d.product_id, 0x1242 | 0x1244 | 0x1255), &[0x04, 0x01], &[0x04], 4, Some(5));
simple_hid_driver!(KysonaDriver, "kysona", |d: &LogicalDevice| matches!(d.vendor_id, 0x3554 | 0x373b), &[0x08, 0x04, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x49], &[0x08, 0x04], 6, Some(7));
simple_hid_driver!(MchoseDriver, "mchose", |d: &LogicalDevice| matches!(d.vendor_id, 0x3837 | 0x41e4) && d.product.as_deref().map(|s| s.to_ascii_lowercase().contains("headset")).unwrap_or(false), &[0x55, 0x65], &[0x55, 0x65], 2, Some(3));
simple_hid_driver!(MchoseMouseDriver, "mchose-mouse", |d: &LogicalDevice| matches!(d.vendor_id, 0x3837 | 0x41e4), &[0x08, 0x04], &[0x08, 0x04], 6, Some(7));
simple_hid_driver!(SinowealthDriver, "sinowealth", |d: &LogicalDevice| d.vendor_id == 0x258a, &[0x04, 0x02], &[0x04], 4, None);
simple_hid_driver!(BekenDriver, "beken", |d: &LogicalDevice| d.vendor_id == 0x1d57 && matches!(d.product_id, 0xfa60 | 0xfa61 | 0xfa55 | 0xfa65), &[0x03, 0x01], &[0x03], 2, Some(3));
simple_hid_driver!(BitmouseDriver, "bitmouse", |d: &LogicalDevice| d.vendor_id == 0x3710, &[0x08, 0x04], &[0x08], 6, Some(7));
simple_hid_driver!(YjxDriver, "yjx", |d: &LogicalDevice| d.vendor_id == 0x3151, &[0x05, 0x01], &[0x05], 4, Some(5));
simple_hid_driver!(CherryDriver, "cherry", |d: &LogicalDevice| d.vendor_id == 0x046a && d.has_usage_page(0xff1c), &[0x04, 0x01], &[0x04], 3, Some(4));
simple_hid_driver!(AkkoDriver, "akko", |d: &LogicalDevice| matches!(d.vendor_id, 0x3151 | 0x342d | 0x36b0) && d.has_usage_page(0xff1c), &[0x04, 0x01], &[0x04], 3, Some(4));
simple_hid_driver!(RapooDriver, "rapoo", |d: &LogicalDevice| d.vendor_id == 0x24ae, &[0x02, 0x06], &[0x02], 4, Some(5));
simple_hid_driver!(GloriousV2Driver, "glorious-v2", |d: &LogicalDevice| d.vendor_id == 0x093a && matches!(d.product_id, 0x822d | 0x824d | 0x826d), &[0x00, 0x83], &[0x00], 6, Some(7));
simple_hid_driver!(RawmDriver, "rawm", |d: &LogicalDevice| d.vendor_id == 0x1915 && d.product_id == 0x232a, &[0x08, 0x04], &[0x08], 6, Some(7));
simple_hid_driver!(GearhubDriver, "gearhub", |d: &LogicalDevice| d.vendor_id == 0x373e, &[0x08, 0x04], &[0x08], 6, Some(7));
simple_hid_driver!(BytechDriver, "bytech", |d: &LogicalDevice| d.vendor_id == 0x372e, &[0x06, 0x01], &[0x06], 4, Some(5));
simple_hid_driver!(MsiGm41Driver, "msi-gm41", |d: &LogicalDevice| d.vendor_id == 0x0db0 && d.product_id == 0x0d4c, &[0x01, 0x08], &[0x01], 4, Some(5));
simple_hid_driver!(BloodyDriver, "bloody", |d: &LogicalDevice| d.vendor_id == 0x09da, &[0x07, 0x03], &[0x07], 4, None);
simple_hid_driver!(DarmosharkDriver, "darmoshark", |d: &LogicalDevice| d.vendor_id == 0x1915 && d.product_id == 0x0725, &[0x08, 0x04], &[0x08], 6, Some(7));
simple_hid_driver!(CosmicByteDriver, "cosmic-byte", |d: &LogicalDevice| d.vendor_id == 0x248a && matches!(d.product_id, 0x5b4a | 0x5b49), &[0x08, 0x04], &[0x08], 6, Some(7));
simple_hid_driver!(ZowieDriver, "zowie", |d: &LogicalDevice| d.vendor_id == 0x3057, &[0x02, 0x01], &[0x02], 4, Some(5));
simple_hid_driver!(AtkHoltekDriver, "atk-holtek", |d: &LogicalDevice| d.vendor_id == 0x373b && d.product_id == 0x11ff, &[0x05, 0x02], &[0x05], 4, Some(5));
simple_hid_driver!(Hs6209Driver, "hs6209", |d: &LogicalDevice| matches!(d.vendor_id, 0x1ea7 | 0x32c2 | 0x2b89 | 0x145f), &[0x04, 0x00], &[0x04], 3, None);
