/// Declarative protocol entries ported from `src/main/hid/drivers/table.js`.
/// Covers SteelSeries, HyperX, Corsair, Logitech headsets, JBL, Astro, Jabra, Poly, EPOS, etc.
#[derive(Debug, Clone, Copy)]
pub struct TableEntry {
    pub vendor_id: u16,
    pub product_id: u16,
    pub usage_page: Option<u16>,
    pub request: &'static [u8],
    pub reply_prefix: &'static [u8],
    pub battery_offset: usize,
    pub charging_offset: Option<usize>,
    pub charging_mask: u8,
    pub scale_max: u8,
    pub use_feature_report: bool,
    pub name: &'static str,
}

pub const TABLE_ENTRIES: &[TableEntry] = &[
    // SteelSeries Arctis / Nova headsets (0x1038)
    TableEntry { vendor_id: 0x1038, product_id: 0x12ad, usage_page: Some(0xff43), request: &[0x06, 0x18], reply_prefix: &[0x06, 0x18], battery_offset: 2, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Arctis 7" },
    TableEntry { vendor_id: 0x1038, product_id: 0x12c2, usage_page: Some(0xff43), request: &[0x06, 0x18], reply_prefix: &[0x06, 0x18], battery_offset: 2, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Arctis 9" },
    TableEntry { vendor_id: 0x1038, product_id: 0x12b3, usage_page: Some(0xff43), request: &[0x06, 0x18], reply_prefix: &[0x06, 0x18], battery_offset: 2, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Arctis 1 Wireless" },
    TableEntry { vendor_id: 0x1038, product_id: 0x2202, usage_page: Some(0xffc0), request: &[0x00, 0xb0], reply_prefix: &[0x00, 0xb0], battery_offset: 2, charging_offset: Some(3), charging_mask: 0x01, scale_max: 4, use_feature_report: false, name: "Arctis Nova 7" },
    TableEntry { vendor_id: 0x1038, product_id: 0x2206, usage_page: Some(0xffc0), request: &[0x00, 0xb0], reply_prefix: &[0x00, 0xb0], battery_offset: 2, charging_offset: Some(3), charging_mask: 0x01, scale_max: 4, use_feature_report: false, name: "Arctis Nova 7X" },
    TableEntry { vendor_id: 0x1038, product_id: 0x220a, usage_page: Some(0xffc0), request: &[0x00, 0xb0], reply_prefix: &[0x00, 0xb0], battery_offset: 2, charging_offset: Some(3), charging_mask: 0x01, scale_max: 4, use_feature_report: false, name: "Arctis Nova 7P" },
    TableEntry { vendor_id: 0x1038, product_id: 0x12e0, usage_page: Some(0xffc0), request: &[0x06, 0xb0], reply_prefix: &[0x06, 0xb0], battery_offset: 6, charging_offset: Some(15), charging_mask: 0x08, scale_max: 8, use_feature_report: false, name: "Arctis Nova Pro Wireless" },
    TableEntry { vendor_id: 0x1038, product_id: 0x2232, usage_page: Some(0xffc0), request: &[0x00, 0xb0], reply_prefix: &[0x00, 0xb0], battery_offset: 3, charging_offset: Some(4), charging_mask: 0x01, scale_max: 100, use_feature_report: false, name: "Arctis Nova 5" },
    TableEntry { vendor_id: 0x1038, product_id: 0x12d7, usage_page: Some(0xff43), request: &[0x00, 0xb0], reply_prefix: &[0x00, 0xb0], battery_offset: 2, charging_offset: Some(3), charging_mask: 0x01, scale_max: 100, use_feature_report: false, name: "Arctis 7+" },
    // SteelSeries mice
    TableEntry { vendor_id: 0x1038, product_id: 0x183a, usage_page: Some(0xffc0), request: &[0x00, 0x92], reply_prefix: &[0x00, 0x92], battery_offset: 1, charging_offset: Some(1), charging_mask: 0x80, scale_max: 100, use_feature_report: false, name: "Aerox 3 Wireless" },
    TableEntry { vendor_id: 0x1038, product_id: 0x1854, usage_page: Some(0xffc0), request: &[0x00, 0x92], reply_prefix: &[0x00, 0x92], battery_offset: 1, charging_offset: Some(1), charging_mask: 0x80, scale_max: 100, use_feature_report: false, name: "Aerox 5 Wireless" },
    TableEntry { vendor_id: 0x1038, product_id: 0x185a, usage_page: Some(0xffc0), request: &[0x00, 0x92], reply_prefix: &[0x00, 0x92], battery_offset: 1, charging_offset: Some(1), charging_mask: 0x80, scale_max: 100, use_feature_report: false, name: "Aerox 9 Wireless" },
    TableEntry { vendor_id: 0x1038, product_id: 0x1830, usage_page: Some(0xffc0), request: &[0x00, 0x92], reply_prefix: &[0x00, 0x92], battery_offset: 1, charging_offset: Some(1), charging_mask: 0x80, scale_max: 100, use_feature_report: false, name: "Rival 3 Wireless" },
    TableEntry { vendor_id: 0x1038, product_id: 0x1826, usage_page: Some(0xffc0), request: &[0x00, 0x92], reply_prefix: &[0x00, 0x92], battery_offset: 1, charging_offset: Some(1), charging_mask: 0x80, scale_max: 100, use_feature_report: false, name: "Rival 650 Wireless" },
    // HyperX Cloud headsets (0x0951 / 0x03f0)
    TableEntry { vendor_id: 0x0951, product_id: 0x1718, usage_page: Some(0xff90), request: &[0x06, 0x00, 0x02, 0x00, 0x9a, 0x00, 0x00, 0x68, 0x4a, 0x8e, 0x0a, 0x00, 0x00, 0x00, 0xbb, 0x02], reply_prefix: &[0x06], battery_offset: 7, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Cloud II Wireless" },
    TableEntry { vendor_id: 0x03f0, product_id: 0x018b, usage_page: Some(0xff90), request: &[0x06, 0x00, 0x02, 0x00, 0x9a, 0x00, 0x00, 0x68, 0x4a, 0x8e, 0x0a, 0x00, 0x00, 0x00, 0xbb, 0x02], reply_prefix: &[0x06], battery_offset: 7, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Cloud II Wireless (HP)" },
    TableEntry { vendor_id: 0x03f0, product_id: 0x098d, usage_page: Some(0xff90), request: &[0x21, 0xbb, 0x0b], reply_prefix: &[0x21, 0xbb, 0x0b], battery_offset: 3, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Cloud Alpha Wireless" },
    TableEntry { vendor_id: 0x03f0, product_id: 0x05b7, usage_page: Some(0xff90), request: &[0x66, 0x89], reply_prefix: &[0x66, 0x89], battery_offset: 4, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Cloud III Wireless" },
    TableEntry { vendor_id: 0x0951, product_id: 0x16c4, usage_page: Some(0xff00), request: &[0x21, 0xff, 0x05], reply_prefix: &[0x21, 0xff, 0x05], battery_offset: 4, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Cloud Flight" },
    TableEntry { vendor_id: 0x0951, product_id: 0x16ea, usage_page: Some(0xff90), request: &[0x06, 0x00, 0x02], reply_prefix: &[0x06], battery_offset: 7, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Cloud Flight S" },
    // Logitech headsets (0x046d) - checked BEFORE general hidpp
    TableEntry { vendor_id: 0x046d, product_id: 0x0a66, usage_page: Some(0xff43), request: &[0x11, 0xff, 0x08, 0x1a], reply_prefix: &[0x11, 0xff, 0x08], battery_offset: 6, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "G533" },
    TableEntry { vendor_id: 0x046d, product_id: 0x0ac4, usage_page: Some(0xff43), request: &[0x11, 0xff, 0x06, 0x1a], reply_prefix: &[0x11, 0xff, 0x06], battery_offset: 6, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "G535" },
    TableEntry { vendor_id: 0x046d, product_id: 0x0ab5, usage_page: Some(0xff43), request: &[0x11, 0xff, 0x08, 0x1a], reply_prefix: &[0x11, 0xff, 0x08], battery_offset: 6, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "G733" },
    TableEntry { vendor_id: 0x046d, product_id: 0x0a87, usage_page: Some(0xff43), request: &[0x11, 0xff, 0x08, 0x1a], reply_prefix: &[0x11, 0xff, 0x08], battery_offset: 6, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "G935" },
    TableEntry { vendor_id: 0x046d, product_id: 0x0aaa, usage_page: Some(0xff43), request: &[0x11, 0xff, 0x08, 0x1a], reply_prefix: &[0x11, 0xff, 0x08], battery_offset: 6, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "G PRO X Wireless" },
    TableEntry { vendor_id: 0x046d, product_id: 0x0af7, usage_page: Some(0xff43), request: &[0x11, 0xff, 0x06, 0x1a], reply_prefix: &[0x11, 0xff, 0x06], battery_offset: 6, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "G PRO X 2 LIGHTSPEED" },
    TableEntry { vendor_id: 0x046d, product_id: 0x0b18, usage_page: Some(0xff43), request: &[0x11, 0xff, 0x06, 0x1a], reply_prefix: &[0x11, 0xff, 0x06], battery_offset: 6, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "G522 LIGHTSPEED" },
    // Corsair headsets & mice (0x1b1c)
    TableEntry { vendor_id: 0x1b1c, product_id: 0x0a14, usage_page: Some(0xff00), request: &[0xc9, 0x64], reply_prefix: &[0x64], battery_offset: 2, charging_offset: Some(4), charging_mask: 0x01, scale_max: 100, use_feature_report: false, name: "Corsair Void Wireless" },
    TableEntry { vendor_id: 0x1b1c, product_id: 0x0a51, usage_page: Some(0xff42), request: &[0x02, 0x08, 0x02, 0x0f], reply_prefix: &[0x03], battery_offset: 4, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Corsair Virtuoso" },
    TableEntry { vendor_id: 0x1b1c, product_id: 0x0a6b, usage_page: Some(0xff42), request: &[0x02, 0x08, 0x02, 0x0f], reply_prefix: &[0x03], battery_offset: 4, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Corsair HS80 RGB Wireless" },
    TableEntry { vendor_id: 0x1b1c, product_id: 0x0a96, usage_page: Some(0xff42), request: &[0x02, 0x08, 0x02, 0x0f], reply_prefix: &[0x03], battery_offset: 4, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Corsair HS80 MAX" },
    TableEntry { vendor_id: 0x1b1c, product_id: 0x1bc5, usage_page: Some(0xff42), request: &[0x02, 0x08, 0x02, 0x0f], reply_prefix: &[0x03], battery_offset: 4, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Corsair Slipstream" },
    // JBL Quantum (0x0ecb)
    TableEntry { vendor_id: 0x0ecb, product_id: 0x2084, usage_page: Some(0xff00), request: &[0x00, 0x0a], reply_prefix: &[0x00], battery_offset: 3, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "JBL Quantum 350" },
    TableEntry { vendor_id: 0x0ecb, product_id: 0x2068, usage_page: Some(0xff00), request: &[0x00, 0x0a], reply_prefix: &[0x00], battery_offset: 3, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "JBL Quantum 810" },
    TableEntry { vendor_id: 0x0ecb, product_id: 0x205d, usage_page: Some(0xff00), request: &[0x00, 0x0a], reply_prefix: &[0x00], battery_offset: 3, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "JBL Quantum 910" },
    // Astro A50 (0x9886)
    TableEntry { vendor_id: 0x9886, product_id: 0x002c, usage_page: Some(0xff00), request: &[0x02, 0x01, 0x01], reply_prefix: &[0x02], battery_offset: 3, charging_offset: Some(4), charging_mask: 0x01, scale_max: 100, use_feature_report: false, name: "Astro A50 Gen 4" },
    TableEntry { vendor_id: 0x9886, product_id: 0x0045, usage_page: Some(0xff00), request: &[0x02, 0x01, 0x01], reply_prefix: &[0x02], battery_offset: 3, charging_offset: Some(4), charging_mask: 0x01, scale_max: 100, use_feature_report: false, name: "Astro A50 Gen 5" },
    // Jabra Link 380 / 390 (0x0b0e)
    TableEntry { vendor_id: 0x0b0e, product_id: 0x24c7, usage_page: Some(0xff00), request: &[0x05, 0x00, 0x00], reply_prefix: &[0x05], battery_offset: 3, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: true, name: "Jabra Link 380" },
    TableEntry { vendor_id: 0x0b0e, product_id: 0x24f3, usage_page: Some(0xff00), request: &[0x05, 0x00, 0x00], reply_prefix: &[0x05], battery_offset: 3, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: true, name: "Jabra Link 390" },
    // Poly / Plantronics BT600 (0x047f)
    TableEntry { vendor_id: 0x047f, product_id: 0x02f7, usage_page: Some(0xffa0), request: &[0x03, 0x01], reply_prefix: &[0x03], battery_offset: 2, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "Poly BT600" },
    // EPOS BTD 800 (0x1395)
    TableEntry { vendor_id: 0x1395, product_id: 0x0041, usage_page: Some(0xff00), request: &[0x06, 0x01], reply_prefix: &[0x06], battery_offset: 2, charging_offset: None, charging_mask: 0, scale_max: 100, use_feature_report: false, name: "EPOS BTD 800" },
];

pub fn lookup_table(vid: u16, pid: u16) -> Option<&'static TableEntry> {
    TABLE_ENTRIES.iter().find(|e| e.vendor_id == vid && e.product_id == pid)
}
