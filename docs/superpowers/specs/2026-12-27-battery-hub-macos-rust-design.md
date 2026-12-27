# Battery Hub for macOS (Rust + SwiftUI) — Design Document

Date: 2026-12-27
Status: Draft — pending user approval

## 1. Intent & Why

Port **Battery Hub** (v2.1.4, currently a Windows-only Electron app) to a **native, ultra-lightweight, compact macOS application** as a personal project. The first version targets **complete feature parity** with Battery Hub rather than a stripped-down MVP.

## 2. Goals, Non-Goals & Anti-Goals

### Goals
- **Complete feature parity with Battery Hub v2.1.4**:
  - Live dashboard with device cards, color-coded charge rings, charging state, sparkline, time left, reading age, drag-and-drop reordering, rename/icon/hide/unhide, and device merge.
  - Device detail view with 24-hour and 7-day history charts, drain rate, time left, last charged time, per-device alert threshold, and stale-reading alert override.
  - Menu bar integration supporting both **list mode** (single menu bar icon + rich flyout) and **per-device mode** (live battery icon per device next to the clock, optionally showing device type icon).
  - Native macOS low-battery, charging-started, charging-finished, and stale-reading notifications.
  - **"Add device" & 30-second "Set up" calibration scanner** for unknown HID devices (power-cycle detection, candidate value picking, custom scale mapping).
  - **All 41 auto-detected HID/serial drivers** from Battery Hub's `knownDrivers` list plus the `generic` calibrated driver, `table.js`, `razer-devices.js`, and `cable.js` logic.
  - **macOS native battery sources**:
    - Passive: MacBook/UPS internal batteries (`IOPowerSources`), IOKit (`AppleDeviceManagementHIDEventService`), and `IOBluetoothDevice` (Apple peripherals, AirPods/Beats, game controllers, BT HID).
    - Active: `CoreBluetooth` (`CBCentralManager`) GATT polling for Battery Service (`0x180F`) and custom services (e.g., XP-Pen `FFE0`), replacing Windows C# helpers (`BleBatteries.cs`, `SystemBatteries.cs`).
  - **Local self-diagnostics**: Offline-only "Check for problems" panel in Settings (HID/Bluetooth permissions, readable devices count, store health, poll errors).
  - **macOS Widgets (`WidgetKit`)**: Small, medium, and large Notification Center / Desktop widgets showing tracked devices' battery rings, percentages, and charging status via a shared snapshot file (App Group / shared container).
  - **Settings**: language (`system`, `en`, `es`, `zh`, `he`, `pt`, `ru` with RTL support for Hebrew), theme (`system`, `light`, `dark`), card density (`detailed`, `compact`), sort mode (`urgent`, `manual`), reduce motion, poll interval, low-battery threshold, charging/charged/stale alerts, menu bar mode, launch at login, start minimized, close to menu bar.
  - **Reliability**: sleep/wake awareness, USB attach/detach watch, false-zero filtering, atomic JSON persistence, crash-safe HID handle lifecycle.
- **Minimal footprint**: Single native `.app` bundle, zero Electron, zero Node.js, zero WKWebView/Chromium process, minimal RAM and CPU usage.
- **Clean architecture**: All hardware protocol logic, state, history, estimation, calibration, and persistence live in a testable Rust core crate (`battery-hub-core`), cleanly bridged to a thin native SwiftUI app via **UniFFI**.

### Non-Goals
- Windows or Linux support (this port is macOS-only).
- Upstream cloud telemetry, remote relay server (`relay/`), GitHub issue submission, "Your reports" inbox, 3-hour reply polling, or "It works / Wrong" cloud confirmation banners (kept 100% offline).
- **Direct iCloud / Find My integration**: Apple provides no public API for third-party apps to sign in to iCloud/Find My or read remote iCloud device batteries (iPhone, iPad, Apple Watch, AirTag, other Macs). Unofficial scraping (`fmip` Web) or reading protected Find My system caches is fragile, breaks across macOS updates, and requires sensitive credentials or bypassing OS protections, so it is explicitly excluded.
  - *Legitimate alternative (future-friendly hook)*: Battery Hub can optionally watch a local/iCloud Drive JSON file written by the user's own Apple **Shortcuts** automation (e.g., iPhone/iPad/Watch publishing their battery level when charging or on schedule) and display them as external devices.
- Automatic code signing with a paid Apple Developer certificate (local ad-hoc `codesign` for personal use).
- Auto-updater against Battery Hub's Windows releases (may be revisited later if published).

### Anti-Goals
- Shipping an Electron or WKWebView wrapper disguised as "Rust".
- Re-shelling out to Python (`headset_reader.py`) or external CLI scripts for devices that Rust (`hidapi` / `serialport`) can read natively.
- Dropping drivers silently without tracking their exact port status.

## 3. Environment & Constraints

- **Hardware/OS**: Apple Silicon (`arm64`), macOS 27.0 (`26A428`).
- **Installed tools**:
  - `rustup` available at `/opt/homebrew/bin/rustup` (default `stable` toolchain must be installed before building).
  - Apple **Swift 6.4** (`arm64-apple-macosx27.0.0`) via Command Line Tools (`/Library/Developer/CommandLineTools`).
  - **Xcode.app is NOT installed** (`xcodebuild` unavailable). Therefore, the SwiftUI app will be built with **Swift Package Manager (`swift build`)** and packaged into a standard `Battery Hub.app` bundle (with `Info.plist`, app icon, and ad-hoc `codesign`) via a build script.
- **Source reference**: Cloned Battery Hub v2.1.4 repository at `/Users/dhia/.gemini/antigravity/brain/214aa47d-b51d-4a14-a24f-d450fb14c2d5/scratch/battery-hub`.
- **macOS permissions**:
  - Some HID keyboards/devices on macOS may require Input Monitoring permission (`IOHIDManager` handles standard vendor-defined usages cleanly; the app surfaces a clear status hint in Settings / local diagnostics if a device cannot be opened).
  - Active `CoreBluetooth` GATT scanning requires `NSBluetoothAlwaysUsageDescription` in `Info.plist`.
  - **WidgetKit extension note**: A macOS `WidgetKit` `.appex` embedded in `Battery Hub.app/Contents/PlugIns/` uses an App Group / shared snapshot JSON file and typically requires proper signing/registration (macOS registers widgets via `pluginkit` / `chronod`, and full `Xcode.app` — currently not installed — may be needed for full provisioning/debugging of widgets on some macOS versions).

## 4. Approaches Considered

| Approach | Description | Trade-offs | Decision |
| --- | --- | --- | --- |
| **1. Tauri v2** | Rust backend + existing HTML/CSS/JS UI in `WKWebView`. | Faster UI reuse, single backend language, but carries a WebView process and web UI feel rather than a true native macOS app. | Rejected (heavier than native). |
| **2. Pure Rust GUI (`egui`/`iced`)** | Everything in Rust, custom immediate/retained UI. | Single language, compact binary, but much more effort to match macOS polish, menu bar flyouts, native charts, and RTL Hebrew layout. | Rejected (worse macOS UX & polish). |
| **3. Rust Core + UniFFI + Native SwiftUI** | All protocol drivers, engine, history, estimator, scanner, and persistence in Rust; thin native SwiftUI app for UI, `MenuBarExtra`/`NSStatusItem`, `Swift Charts`, notifications, login item, and native Bluetooth/Power APIs. | Two languages (Rust + Swift) + UniFFI build step; UI views rewritten in SwiftUI. Delivers the **lightest memory footprint, smallest bundle, and best native macOS experience**. | **Selected** |

## 5. Architecture

### Lifecycle & Menu Bar Model (Builder Call / Confirmed Default)
- **Dynamic Hybrid (`NSApplication.ActivationPolicy`)**:
  - Starts in `.regular` (visible in Dock and Cmd+Tab) when the dashboard window is open.
  - Switches to `.accessory` (hidden from Dock) when the dashboard is closed to the menu bar or when launched with `startMinimized = true`.
  - If the user toggles `trayEnabled = false`, the app stays in `.regular` mode so it never becomes unreachable.

### WidgetKit Extension (`BatteryHubWidget`)
- Reads a lightweight, read-only `widget-snapshot.json` written atomically by the Rust core (or synced via App Group container).
- Provides **Small** (1 featured/lowest battery device), **Medium** (up to 4 devices with rings + %), and **Large** (up to 8 devices with rings, %, charging badge, and time left) widgets.
- Clicking a widget opens the main app (`batteryhub://device/<id>` URL scheme).

### Repository Layout
New standalone project directory: `/Users/dhia/.gemini/antigravity/brain/214aa47d-b51d-4a14-a24f-d450fb14c2d5/scratch/battery-hub-macos/` (or user-specified destination; builder default is alongside the cloned repo until moved).

```
battery-hub-macos/
├── Cargo.toml                      # Workspace root
├── crates/
│   └── battery-hub-core/           # Core library + UniFFI bindings
│       ├── Cargo.toml
│       ├── uniffi-bindgen.rs       # Swift binding generator binary
│       └── src/
│           ├── lib.rs              # UniFFI API surface & engine orchestrator
│           ├── types.rs            # Shared DTOs (Device, Reading, Settings, HistoryPoint, etc.)
│           ├── store.rs            # Atomic JSON persistence & merge logic
│           ├── history.rs          # Rolling 600-point / 7-day history + false-zero filter
│           ├── estimate.rs         # Drain rate, time-left, last-charged calculator
│           ├── alerts.rs           # Notification decision engine (low, charging, charged, stale)
│           ├── identity.rs         # Device identity & deduplication across transports
│           ├── scale.rs            # Custom calibration value scaling
│           ├── scanner.rs          # 30-second unknown-device calibration scanner
│           ├── poller.rs           # Background poll loop + per-device serialization
│           ├── hid/
│           │   ├── mod.rs
│           │   ├── session.rs      # Safe long-lived hidapi handle pool & serialized I/O
│           │   ├── catalog.rs      # USB HID device enumeration & logical grouping
│           │   ├── cable.rs        # Wired/charging detection rules
│           │   ├── exchange.rs     # Feature/output/input request-response helpers
│           │   ├── listen.rs       # Event-driven frame listening (replaces Python reader)
│           │   └── drivers/        # All 41 drivers + generic + lookup tables
│           │       ├── mod.rs      # Exact knownDrivers detection order
│           │       ├── table.rs
│           │       ├── razer_devices.rs
│           │       └── ...         # 41 driver modules + generic.rs
│           └── serial/
│               └── mod.rs          # Serial port transport (atk-serial, kraken-serial, inzone-serial)
├── app/
│   ├── Package.swift               # SwiftPM executable linking libbattery_hub_core.a
│   ├── Sources/
│   │   └── BatteryHub/
│   │       ├── BatteryHubApp.swift # @main, WindowGroup, MenuBarExtra / NSStatusItem controller
│   │       ├── Generated/          # UniFFI-generated Swift bindings (gitignored or generated)
│   │       ├── Platform/
│   │       │   ├── SystemBatteries.swift   # IOPowerSources (Mac battery, UPS, HID/BT system levels)
│   │       │   ├── BluetoothBatteries.swift# IOBluetooth + CoreBluetooth GATT Battery Service (0x180F)
│   │       │   ├── UsbWatcher.swift        # IOKit IONotificationPort USB attach/detach watcher
│   │       │   ├── SleepWatcher.swift      # NSWorkspace sleep/wake notifications
│   │       │   ├── NotificationManager.swift # UNUserNotificationCenter alerts
│   │       │   ├── LoginItemManager.swift  # SMAppService launch-at-login
│   │       │   └── MenuBarManager.swift    # List mode (flyout) + per-device NSStatusItem rendering
│   │       ├── State/
│   │       │   └── AppModel.swift          # @Observable bridge between Rust Core & SwiftUI views
│   │       ├── Views/
│   │       │   ├── DashboardView.swift     # Grid of cards, reorder drag-and-drop, empty/hidden states
│   │       │   ├── DeviceCardView.swift    # Charge ring, sparkline, status, context menu (⋯)
│   │       │   ├── DeviceDetailView.swift  # 24h / 7d Swift Charts, stats, per-device overrides
│   │       │   ├── FlyoutView.swift        # Compact menu bar popover
│   │       │   ├── AddDeviceView.swift     # Supported list + 30s calibration wizard
│   │       │   └── SettingsView.swift      # Full settings panel + local offline diagnostics
│   │       └── Resources/
│   │           └── Localizable.xcstrings   # 6 languages (en, es, zh-Hans, he, pt, ru)
│   │   └── BatteryHubWidget/               # WidgetKit extension (Small / Medium / Large)
│   │       ├── BatteryHubWidget.swift
│   │       ├── WidgetSnapshot.swift
│   │       └── Info.plist
└── scripts/
    └── build-app.sh                # cargo build --release -> uniffi-bindgen -> swift build -c release -> .app bundle + codesign
```

### Data Flow
1. **Rust Core (`BatteryHubEngine`)** owns the persistent store (`~/Library/Application Support/Battery Hub/battery-hub.json`), device registry, polling scheduler, HID/serial I/O, history ring buffer, drain estimator, calibration scanner, and alert state machine.
2. **Swift Platform Layer** feeds macOS-native readings (`IOPowerSources`, `IOBluetooth`/`CoreBluetooth`) and lifecycle events (USB attach/detach, system wake) into the Rust Core via UniFFI methods (`ingestExternalReadings(...)`, `onUsbChanged()`, `onSystemWake()`).
3. **Rust → Swift Callbacks**: Rust notifies Swift via a UniFFI callback interface (`EngineObserver`) on state snapshots and alert events so SwiftUI updates reactively and `NotificationManager` / `MenuBarManager` stay in sync with zero polling overhead in Swift.
4. **Menu Bar**:
   - **List mode**: Single `NSStatusItem` with a sleek battery/hub icon opening a SwiftUI popover (`FlyoutView`).
   - **Per-device mode**: One `NSStatusItem` per visible tracked device rendered with `NSImage` (compact crisp battery bar + percentage + optional SF Symbol device type icon).

### Key Technical Details (Ported Faithfully from Reference)
- **Driver detection order**: Exact same order as `src/main/hid/drivers/index.js` (e.g., `atkSerial`, `krakenSerial`, `compx`, `bytech8k` before `kysona`, `cherry` before `akko`, `tabled` before `hidpp`, etc.).
- **History rules** (`history.js`):
  - `HISTORY_MAX_POINTS = 600`
  - `HISTORY_MAX_AGE_MS = 7 days`
  - `HISTORY_MIN_GAP_MS = 20 minutes`
  - False-zero filter: drop `0%` when not charging and previous level `> 35%`, marking the next valid point `off: true`.
  - Delta dedup: skip 1% oscillation unless charging state changed or heartbeat elapsed.
- **Event-driven headsets** (e.g., MCHOSE replacing `headset_reader.py`): Implemented natively inside `hid/listen.rs` on a dedicated Rust thread with reconnect-safe re-enumeration.
- **Persistence**: Atomic write-via-temp-file + rename in `~/Library/Application Support/Battery Hub/battery-hub.json`, kept in memory and written only when deeply changed.
- **Identity & deduplication (`identity.rs`)**: Handles cross-transport deduplication including macOS per-Mac `CoreBluetooth` `UUID`s (since macOS hides raw BLE MAC addresses).
- **Local diagnostics**: Purely local health checks (store integrity, HID open errors, Bluetooth authorization status, poll error summary) with zero network calls.
- **Localization**: All strings extracted from `src/renderer/i18n-strings.js` into macOS string catalogs / dictionary supporting `en`, `es`, `zh-Hans`, `he` (RTL), `pt`, `ru`.

## 6. Verification Strategy
- **Rust unit tests (`cargo test`)**:
  - History push, heartbeat, pruning, and false-zero filtering (port of existing JS tests).
  - Drain estimator, scale calibration, identity merging, alert state machine, atomic store.
  - Packet parsing tests for every driver family using fixtures/vectors derived from Battery Hub's `test/*.test.js`.
- **Swift build check**: `swift build -c release` succeeds cleanly with UniFFI-generated bindings.
- **Bundle verification**: `scripts/build-app.sh` produces a runnable, ad-hoc signed `Battery Hub.app` with small footprint (report binary size and idle RSS).

## 7. What's Left to the Builder
- Exact Rust crate versions (`hidapi`, `serialport`, `uniffi`, `serde`, `serde_json`, `tokio` or std threads, `tracing`).
- Exact SwiftUI visual styling details (spacing, ring stroke width, exact SF Symbol mapping per device type).
- Packaging details for the app icon (convert `assets/` PNG/ICNS to `AppIcon.icns`).
- Whether to organize the 41 drivers with declarative data tables for `table.js`/`razer-devices.js` or compiled const arrays (const arrays are preferred for smallest binary and zero runtime parsing).
