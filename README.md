<div align="center">

<img src=".github/readme/banner.jpg" width="100%" alt="Battery Hub for macOS — Native Rust + SwiftUI · 478 KB DMG · 100% Offline" />

<br/>

[![Download DMG](https://img.shields.io/badge/Download-DMG%20(2.3%20MB)-0A84FF?style=for-the-badge&logo=apple&logoColor=white)](https://github.com/one-DHia/battery-hub-macos/releases/latest)
[![Release](https://img.shields.io/github/v/release/one-DHia/battery-hub-macos?style=for-the-badge&color=30D158)](https://github.com/one-DHia/battery-hub-macos/releases/latest)
[![Platform](https://img.shields.io/badge/macOS-14%2B%20Apple%20Silicon-black?style=for-the-badge&logo=apple)](https://github.com/one-DHia/battery-hub-macos)
[![Core](https://img.shields.io/badge/Rust-UniFFI%20Core-DEA584?style=for-the-badge&logo=rust&logoColor=black)](#part-2--for-developers-technical)
[![Privacy](https://img.shields.io/badge/100%25-Offline-30D158?style=for-the-badge)](#)

<p>
  <a href="#part-1--for-everyone-non-technical"><strong>For Everyone</strong></a> •
  <a href="#download--install-dmg"><strong>Download DMG</strong></a> •
  <a href="#part-2--for-developers-technical"><strong>For Developers</strong></a> •
  <a href="#build-from-source"><strong>Build from Source</strong></a>
</p>

</div>

**Battery Hub for macOS** is a native, ultra-lightweight, **100% offline** port of [battery-hub/battery-hub](https://github.com/battery-hub/battery-hub) (v2.1.4). It reads live battery levels from your wireless mice, keyboards, headsets, controllers, Bluetooth accessories, and Mac — all in a **600 KB** native app with a **Rust** hardware engine and a **SwiftUI** interface.

<div align="center">
  <img src=".github/readme/preview.jpg" width="92%" alt="Battery Hub for macOS dashboard and menu bar flyout preview" />
</div>

---

## Part 1 — For Everyone (Non-Technical)

### What does it do?
If you own a wireless mouse, mechanical keyboard, gaming headset, or controller, you usually have to install several heavy vendor apps just to check your battery. **Battery Hub** replaces them with one tiny, clean macOS app:

| Feature | What you get |
| --- | --- |
| **One dashboard** | Every device in a single grid with color-coded charge rings (green, orange, red), charging bolt, and estimated time left |
| **Menu bar ready** | Choose a **single icon + quick flyout** or **one live battery icon per device** right next to the clock |
| **Smart alerts** | Native macOS notifications when a battery gets low (default 20%), starts charging, or reaches 100% |
| **History charts** | **24-hour** and **7-day** battery charts to see how fast each device drains |
| **Works with many brands** | Auto-detects Logitech, Razer, SteelSeries, HyperX, Corsair, PlayStation, Nintendo, and more — plus a **Set up** scanner for unknown devices |
| **6 languages** | English, Español, 简体中文, עברית (RTL), Português, and Русский |
| **Tiny & private** | Only **2.3 MB** to download (including Retina icon), runs **100% offline**, no account, no ads, no tracking |

### Download & Install (DMG)
1. Download **`Battery-Hub-macOS-2.1.4-arm64.dmg`** from the [latest release](https://github.com/one-DHia/battery-hub-macos/releases/latest) *(2.3 MB · Apple Silicon `arm64` · macOS 14+)*.
2. Double-click the `.dmg` file to open it.
3. Drag **Battery Hub** into your **Applications** folder and launch it.

> **First launch (unsigned personal build)**  
> Because this is a free personal project, it isn't notarized with a paid Apple Developer certificate. If macOS shows a security warning, **right-click the app → Open**, or allow it under **System Settings → Privacy & Security**.

### Permissions explained
- **Bluetooth**: Only used to read battery levels from your wireless and BLE accessories.
- **Input Monitoring** *(optional)*: Occasionally required by macOS for certain USB HID keyboards or dongles.
- **Notifications**: So Battery Hub can warn you before a device runs flat.

### FAQ
- **Can it read my iPhone, iPad, or Apple Watch via iCloud / Find My?**  
  No. Apple provides no public API for third-party apps to sign in to iCloud/Find My or read remote device batteries. Locally connected Apple accessories (AirPods, Beats, Magic Keyboard/Mouse/Trackpad) *are* read automatically.
- **What happens when I close the window?**  
  It stays quietly in your **menu bar** and hides its Dock icon automatically (and keeps the Dock icon if you turn off menu bar icons).
- **How light is it compared to Electron?**

| App type | Typical download size | Runtime |
| --- | :---: | --- |
| Typical Electron app | ~120–180 MB | Chromium + Node.js |
| **Battery Hub for macOS** | **2.3 MB** (`.dmg`) / **2.5 MB** (`.app`, `697 KB` binary) | **Native Rust + SwiftUI** |

---

## Part 2 — For Developers (Technical)

### Architecture
The app splits hardware/domain logic and native macOS integration across two strictly separated layers bridged with **UniFFI**:

```mermaid
flowchart LR
    subgraph Rust["crates/battery-hub-core (Rust)"]
        D["41 HID/Serial Drivers + Generic"]
        H["History (600 pts / 7d / false-zero filter)"]
        E["Drain Estimator & Alert State Machine"]
        S["Atomic JSON Store + Corrupt Recovery"]
        C["30s Calibration Scanner"]
        W["WidgetKit Snapshot Writer"]
    end

    subgraph Swift["app/Sources/BatteryHub (SwiftUI)"]
        M["AppModel (ObservableObject)"]
        P["IOPowerSources + IOBluetooth + CoreBluetooth GATT"]
        U["Dashboard, Swift Charts, Flyout, Settings"]
        MB["NSStatusItem (List / Per-Device)"]
    end

    Rust <-->|"UniFFI (staticlib .a)"| M
    P --> M
    M --> U
    M --> MB
```

### Technical Highlights
- **Zero Electron, zero Node.js, zero `WKWebView`, zero Python subprocess** (replaces upstream `headset_reader.py` and Windows C#/PowerShell helpers natively).
- **Footprint**: `588 KB` stripped `Mach-O 64-bit arm64` executable (`600 KB` `.app` bundle, `478 KB` compressed `UDZO` `.dmg`).
- **Dual Bluetooth stack**:
  - Passive: `IOPowerSources`, `IOKit` (`AppleDeviceManagementHIDEventService`), and `IOBluetoothDevice`.
  - Active: `CoreBluetooth` (`CBCentralManager`) GATT polling for Battery Service (`0x180F`) and custom services (`FFE0`), with per-Mac `UUID` identity deduplication in `identity.rs`.
- **Dynamic hybrid lifecycle**: `NSApplication.ActivationPolicy.regular` when the dashboard window is open (or `trayEnabled == false`); `.accessory` when closed to the menu bar or launched minimized.
- **Crash-safe persistence**: Atomic temp-file + `sync_all` + `rename` at `~/Library/Application Support/Battery Hub/battery-hub.json` with automatic `.corrupt.bak` backup recovery.
- **Offline local diagnostics**: Health checks for store integrity, HID enumeration, Bluetooth authorization, Input Monitoring, and read errors with zero network calls.

### Supported Drivers (41 Auto-Detected Protocols)
Exact detection precedence preserved from upstream `src/main/hid/drivers/index.js`:

> `atk-serial` · `kraken-serial` · `compx` · `bytech-8k` · `kysona` · `mchose` · `mchose-mouse` · `sinowealth` · `beken` · `bitmouse` · `yjx` · `cherry` · `akko` · `rapoo` · `glorious-v2` · `rawm` · `gearhub` · `bytech` · `msi-gm41` · `bloody` · `darmoshark` · `cosmic-byte` · `zowie` · `turtle-beach` · `corsair-nxp` · `atk-holtek` · `rog-omni` · `hs6209` · `tabled` *(SteelSeries, HyperX, Corsair, Logitech headsets, JBL, Astro, Jabra, Poly, EPOS)* · `audeze` · `barracuda-x` · `logitech-f2` · `pulse3d` · `razer` *(**93 devices** generated directly from OpenRazer table)* · `inzone` · `inzone-serial` · `playstation` · `nintendo` · `controllers` · `elecom` · `hidpp` — plus `generic` calibrated driver.

### Build from Source
Requirements: macOS 14+ (Apple Silicon), **Rust `stable`**, and **Xcode Command Line Tools** (`swift`).

```bash
# 1. Run Rust unit & integration tests (25 tests)
cargo test --lib

# 2. Build Rust staticlib, generate UniFFI Swift bindings, compile SwiftUI app & ad-hoc sign
./scripts/build-app.sh

# 3. Package the distributable .dmg and generate SHA-256 checksum
./scripts/build-dmg.sh
```

> **Note on Command Line Tools & WidgetKit**  
> The main app builds cleanly **without full `Xcode.app`** (using `ObservableObject` / `@Published` / `@StateObject` to avoid the missing `SwiftUIMacros` plugin in CLT).  
> The **WidgetKit** extension source (`app/Sources/BatteryHubWidget`, Small / Medium / Large reading `widget-snapshot.json`) is included; compiling and registering the signed `.appex` extension with macOS Notification Center / Desktop requires **Xcode**.

### Verify DMG Checksum (`v2.1.4`)
```bash
shasum -a 256 Battery-Hub-macOS-2.1.4-arm64.dmg
```
```text
9e8b3150adc104d91fb7493a5d1ce529889bf52f73431106e4aae58dec7bd32b  Battery-Hub-macOS-2.1.4-arm64.dmg
```

### Repository Layout
```text
battery-hub-macos/
├── Cargo.toml
├── crates/battery-hub-core/   # Rust core + 41 HID/serial drivers + UniFFI
├── app/
│   ├── Package.swift          # SwiftPM build (no Xcode required)
│   ├── Info.plist
│   └── Sources/
│       ├── BatteryHub/        # SwiftUI app, Platform/, State/, Views/, L10n
│       └── BatteryHubWidget/  # WidgetKit extension (Small / Medium / Large)
├── scripts/
│   ├── build-app.sh           # Full release build + .app assembly + codesign
│   └── build-dmg.sh           # UDZO .dmg packager + SHA-256
├── .github/readme/            # Banner and UI preview assets
└── docs/superpowers/          # Design spec & implementation plan
```

### License & Credits
Based on the open-source [battery-hub/battery-hub](https://github.com/battery-hub/battery-hub) project (MIT License).
