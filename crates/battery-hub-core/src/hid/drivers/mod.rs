pub mod audio_serial;
pub mod gaming_majors;
pub mod generic;
pub mod peripherals;
pub mod razer_devices;
pub mod table;

use crate::hid::{DriverResult, HidTransport, LogicalDevice};
use audio_serial::*;
use gaming_majors::*;
use generic::GenericDriver;
use peripherals::*;

pub trait HidDriver: Send + Sync {
    fn id(&self) -> &'static str;
    fn matches(&self, dev: &LogicalDevice) -> bool;
    fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult;
}

static ATK_SERIAL: AtkSerialDriver = AtkSerialDriver;
static KRAKEN_SERIAL: KrakenSerialDriver = KrakenSerialDriver;
static COMPX: CompxDriver = CompxDriver;
static BYTECH_8K: Bytech8kDriver = Bytech8kDriver;
static KYSONA: KysonaDriver = KysonaDriver;
static MCHOSE: MchoseDriver = MchoseDriver;
static MCHOSE_MOUSE: MchoseMouseDriver = MchoseMouseDriver;
static SINOWEALTH: SinowealthDriver = SinowealthDriver;
static BEKEN: BekenDriver = BekenDriver;
static BITMOUSE: BitmouseDriver = BitmouseDriver;
static YJX: YjxDriver = YjxDriver;
static CHERRY: CherryDriver = CherryDriver;
static AKKO: AkkoDriver = AkkoDriver;
static RAPOO: RapooDriver = RapooDriver;
static GLORIOUS_V2: GloriousV2Driver = GloriousV2Driver;
static RAWM: RawmDriver = RawmDriver;
static GEARHUB: GearhubDriver = GearhubDriver;
static BYTECH: BytechDriver = BytechDriver;
static MSI_GM41: MsiGm41Driver = MsiGm41Driver;
static BLOODY: BloodyDriver = BloodyDriver;
static DARMOSHARK: DarmosharkDriver = DarmosharkDriver;
static COSMIC_BYTE: CosmicByteDriver = CosmicByteDriver;
static ZOWIE: ZowieDriver = ZowieDriver;
static TURTLE_BEACH: TurtleBeachDriver = TurtleBeachDriver;
static CORSAIR_NXP: CorsairNxpDriver = CorsairNxpDriver;
static ATK_HOLTEK: AtkHoltekDriver = AtkHoltekDriver;
static ROG_OMNI: RogOmniDriver = RogOmniDriver;
static HS6209: Hs6209Driver = Hs6209Driver;
static TABLED: TabledDriver = TabledDriver;
static AUDEZE: AudezeDriver = AudezeDriver;
static BARRACUDA_X: BarracudaXDriver = BarracudaXDriver;
static LOGITECH_F2: LogitechF2Driver = LogitechF2Driver;
static PULSE3D: Pulse3dDriver = Pulse3dDriver;
static RAZER: RazerDriver = RazerDriver;
static INZONE: InzoneDriver = InzoneDriver;
static INZONE_SERIAL: InzoneSerialDriver = InzoneSerialDriver;
static PLAYSTATION: PlayStationDriver = PlayStationDriver;
static NINTENDO: NintendoDriver = NintendoDriver;
static CONTROLLERS: ControllersDriver = ControllersDriver;
static ELECOM: ElecomDriver = ElecomDriver;
static HIDPP: HidppDriver = HidppDriver;
static GENERIC: GenericDriver = GenericDriver;

/// Exact auto-detection order matching `battery-hub/src/main/hid/drivers/index.js`.
pub fn known_drivers() -> &'static [&'static dyn HidDriver] {
    static DRIVERS: [&'static dyn HidDriver; 41] = [
        &ATK_SERIAL,
        &KRAKEN_SERIAL,
        &COMPX,
        &BYTECH_8K,
        &KYSONA,
        &MCHOSE,
        &MCHOSE_MOUSE,
        &SINOWEALTH,
        &BEKEN,
        &BITMOUSE,
        &YJX,
        &CHERRY,
        &AKKO,
        &RAPOO,
        &GLORIOUS_V2,
        &RAWM,
        &GEARHUB,
        &BYTECH,
        &MSI_GM41,
        &BLOODY,
        &DARMOSHARK,
        &COSMIC_BYTE,
        &ZOWIE,
        &TURTLE_BEACH,
        &CORSAIR_NXP,
        &ATK_HOLTEK,
        &ROG_OMNI,
        &HS6209,
        &TABLED,
        &AUDEZE,
        &BARRACUDA_X,
        &LOGITECH_F2,
        &PULSE3D,
        &RAZER,
        &INZONE,
        &INZONE_SERIAL,
        &PLAYSTATION,
        &NINTENDO,
        &CONTROLLERS,
        &ELECOM,
        &HIDPP,
    ];
    &DRIVERS
}

pub fn detect_driver(dev: &LogicalDevice) -> Option<&'static dyn HidDriver> {
    known_drivers().iter().copied().find(|d| d.matches(dev))
}

pub fn driver_by_id(id: &str) -> &'static dyn HidDriver {
    known_drivers()
        .iter()
        .copied()
        .find(|d| d.id() == id)
        .unwrap_or(&GENERIC)
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::hid::HidInterface;

    fn mock_dev(vid: u16, pid: u16, usage_page: u16) -> LogicalDevice {
        LogicalDevice {
            id: format!("{vid:04x}:{pid:04x}:"),
            vendor_id: vid,
            product_id: pid,
            serial_number: None,
            manufacturer: None,
            product: None,
            is_bluetooth: false,
            interfaces: vec![HidInterface {
                path: "mock".into(),
                vendor_id: vid,
                product_id: pid,
                serial_number: None,
                manufacturer: None,
                product: None,
                interface_number: 0,
                usage_page,
                usage: 1,
                release_number: 1,
                is_bluetooth: false,
            }],
            receiver_slot: None,
        }
    }

    #[test]
    fn test_known_drivers_count_is_41() {
        assert_eq!(known_drivers().len(), 41);
    }

    #[test]
    fn test_detection_order_precedence() {
        // bytech-8k before kysona on 0x373b:1242
        assert_eq!(detect_driver(&mock_dev(0x373b, 0x1242, 0xff00)).unwrap().id(), "bytech-8k");
        // compx before kysona on 0x3554 with 0xff02
        assert_eq!(detect_driver(&mock_dev(0x3554, 0xf512, 0xff02)).unwrap().id(), "compx");
        // cherry before akko on 0x046a with 0xff1c
        assert_eq!(detect_driver(&mock_dev(0x046a, 0x0330, 0xff1c)).unwrap().id(), "cherry");
        // tabled (Logitech G PRO X 2) before hidpp
        assert_eq!(detect_driver(&mock_dev(0x046d, 0x0af7, 0xff43)).unwrap().id(), "tabled");
        // general Logitech mouse falls through to hidpp
        assert_eq!(detect_driver(&mock_dev(0x046d, 0xc548, 0xff00)).unwrap().id(), "hidpp");
        // Razer Basilisk V3 Pro wireless
        assert_eq!(detect_driver(&mock_dev(0x1532, 0x00ab, 0xff00)).unwrap().id(), "razer");
        // DualSense controller
        assert_eq!(detect_driver(&mock_dev(0x054c, 0x0ce6, 0x0001)).unwrap().id(), "playstation");
        // Switch Pro Controller
        assert_eq!(detect_driver(&mock_dev(0x057e, 0x2009, 0x0001)).unwrap().id(), "nintendo");
    }

    #[test]
    fn test_razer_report_and_decode() {
        let req = build_razer_report(0x1f, 0x07, 0x80, 0x02);
        assert_eq!(req.len(), 90);
        assert_eq!(req[1], 0x1f);
        assert_eq!(req[6], 0x07);
        assert_eq!(req[7], 0x80);
        assert_eq!(req[88], 0x02 ^ 0x07 ^ 0x80);

        let mut reply = [0u8; 90];
        reply[0] = 0x02;
        reply[9] = 128; // ~50%
        assert_eq!(decode_razer_battery(&reply), Some(50));
    }

    #[test]
    fn test_dualsense_and_nintendo_decoders() {
        let mut ds5 = [0u8; 64];
        ds5[0] = 0x01;
        ds5[53] = 0x15; // charging (1), level 5 -> 55%
        let r = decode_dualsense_battery(&ds5).unwrap();
        assert_eq!(r.capacity, 55);
        assert_eq!(r.charging, Some(true));

        let nsw = [0x30, 0x00, 0x90]; // level 4 (100%), charging=true
        let rn = decode_nintendo_battery(&nsw).unwrap();
        assert_eq!(rn.capacity, 100);
        assert_eq!(rn.charging, Some(true));
    }
}
