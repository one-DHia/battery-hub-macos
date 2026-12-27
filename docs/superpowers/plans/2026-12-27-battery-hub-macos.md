# Battery Hub for macOS (Rust + SwiftUI) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Build a complete, lightweight, native macOS port of Battery Hub v2.1.4 with a 100% Rust hardware/logic core bridged via UniFFI to a native SwiftUI app, menu bar integration, and WidgetKit extension.

**Architecture:** Cargo workspace (`crates/battery-hub-core`) owns all 41 HID/serial drivers, calibration scanner, rolling history, drain estimator, alert engine, local diagnostics, widget snapshot writer, and atomic JSON store. A SwiftPM macOS app (`app/`) links `libbattery_hub_core.a` through UniFFI-generated Swift bindings and adds native macOS integration (`IOPowerSources`, `IOBluetooth` + active `CoreBluetooth` GATT, `IOKit` USB watch, `NSWorkspace` sleep/wake, `UNUserNotificationCenter`, `SMAppService`, `NSStatusItem` list/per-device modes, SwiftUI + Swift Charts, and `WidgetKit`).

**Tech Stack:** Rust (`stable`, `hidapi`, `serialport`, `uniffi`, `serde`, `serde_json`, `thiserror`), Apple Swift 6.4 (`SwiftPM`, `SwiftUI`, `Charts`, `CoreBluetooth`, `IOBluetooth`, `IOKit`, `UserNotifications`, `ServiceManagement`, `WidgetKit`).

**Spec:** `/Users/dhia/.gemini/antigravity/brain/214aa47d-b51d-4a14-a24f-d450fb14c2d5/scratch/battery-hub-macos/docs/superpowers/specs/2026-12-27-battery-hub-macos-rust-design.md`

## Global Constraints
- Target platform: Apple Silicon (`arm64`), macOS 27.0 (`arm64-apple-macosx27.0.0`).
- Build system: **Swift Package Manager (`swift build`)** + `scripts/build-app.sh` (full `Xcode.app` is not installed).
- Reference source: `/Users/dhia/.gemini/antigravity/brain/214aa47d-b51d-4a14-a24f-d450fb14c2d5/scratch/battery-hub`.
- 100% offline: no relay server, no GitHub issue reporting, no remote polling, no Find My / iCloud login.
- Zero Electron, zero Node.js, zero WKWebView, zero Python subprocess (`headset_reader.py` replaced natively by Rust `hid/listen.rs`).
- Languages: `system`, `en`, `es`, `zh-Hans`, `he` (RTL), `pt`, `ru`.
- Lifecycle: Dynamic hybrid (`NSApplication.ActivationPolicy.regular` when dashboard open or `trayEnabled == false`, `.accessory` when closed to menu bar or started minimized).
- Bluetooth: Passive (`IOPowerSources` / `IOKit` / `IOBluetoothDevice`) + active `CoreBluetooth` GATT (`0x180F` and custom services like XP-Pen `FFE0`).
- Persistence: Atomic temp-file + rename at `~/Library/Application Support/Battery Hub/battery-hub.json`.

## Review Focus
1. **Corrupted or truncated `battery-hub.json` on startup**: Store must recover cleanly to defaults (backing up the bad file) rather than crashing the engine.
2. **HID device unplugged mid-read or sleeping device returning `0%`**: Handle drops cleanly without hanging/panicking; false-zero rule (`capacity == 0 && !charging && last.c > 35`) drops spurious zeros and marks next valid reading `off: true`.
3. **BLE device without MAC address (macOS per-Mac `UUID`)**: `identity.rs` must deduplicate by `uuid` or `(vid, pid, serial/name)` without falsely merging two identical mice.
4. **Menu bar unreachable trap**: If `trayEnabled == false` while closing the dashboard window, app must remain in `.regular` Dock mode so the user can reopen it.
5. **Input Monitoring / Bluetooth permission denied on macOS**: App must never crash; `diagnostics.rs` and device status surface a clear permission hint instead of an empty silent failure.

---

### Task 1: Workspace Scaffold, Shared Types & Rolling History

**Files:**
- Create: `battery-hub-macos/Cargo.toml`
- Create: `battery-hub-macos/crates/battery-hub-core/Cargo.toml`
- Create: `battery-hub-macos/crates/battery-hub-core/src/lib.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/types.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/history.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/uniffi-bindgen.rs`

**Interfaces:**
- Produces:
  - `types::{Reading, HistoryPoint, DeviceRecord, Settings, DeviceView, AlertEvent, DiagnosticsReport, ScanCandidate, EngineState}` (all `Serialize, Deserialize, Clone, Debug, PartialEq`, UniFFI-compatible).
  - `history::{HISTORY_MAX_POINTS, HISTORY_MAX_AGE_MS, HISTORY_MIN_GAP_MS, FALSE_ZERO_ABOVE, is_false_zero, without_false_zeros, push_history}`.

- [ ] **Step 1: Verify/install Rust `stable` toolchain via `/opt/homebrew/bin/rustup`**
  Run: `/opt/homebrew/bin/rustup default stable && ~/.cargo/bin/rustc --version`
  Expected: `rustc 1.x.x` printed.
- [ ] **Step 2: Create Cargo workspace and `battery-hub-core` crate** with `hidapi`, `serialport`, `uniffi`, `serde`, `serde_json`, `thiserror`.
- [ ] **Step 3: Write unit tests for `history.rs`** covering:
  - `test_push_history_heartbeat_20min`
  - `test_push_history_skips_1pct_oscillation_without_charge_change`
  - `test_push_history_drops_false_zero_above_35_and_marks_next_off`
  - `test_push_history_keeps_real_zero_when_charging_or_low`
  - `test_push_history_prunes_age_and_max_600_points`
- [ ] **Step 4: Implement `types.rs` and `history.rs`** matching `src/main/history.js` verbatim.
- [ ] **Step 5: Run `cargo test -p battery-hub-core history`**
  Expected: All history tests PASS.

### Task 2: Store, Estimator, Scale, Identity & Alerts

**Files:**
- Create: `battery-hub-macos/crates/battery-hub-core/src/store.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/estimate.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/scale.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/identity.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/alerts.rs`

**Interfaces:**
- Consumes: `types::*`, `history::*`.
- Produces:
  - `Store::{open, load_or_default, get_devices, upsert_device, remove_device, merge_devices, get_settings, update_settings, save_if_dirty}`.
  - `estimate::{Estimate, compute_estimate(history: &[HistoryPoint], charging: bool, now_ms: i64) -> Estimate}`.
  - `scale::{ScaleConfig, apply_scale(raw: u16, cfg: &ScaleConfig) -> u8}`.
  - `identity::{compute_identity_key(info: &DeviceIdentityInput) -> String, can_merge(a: &DeviceRecord, b: &DeviceRecord) -> bool}`.
  - `alerts::{AlertTracker, evaluate_alerts(device: &DeviceRecord, settings: &Settings, now_ms: i64) -> Vec<AlertEvent>}`.

- [ ] **Step 1: Write unit tests** covering:
  - Corrupted JSON recovery (backs up corrupt file, initializes defaults).
  - Atomic write & dirty-check skipping redundant writes.
  - `merge_devices` preserving customName, customIcon, alertThreshold, combined sorted history, and links.
  - `estimate` ignoring `off: true` gaps and returning drain rate / time-left / last-charged.
  - `scale` clamping and linear scaling from calibrated raw readings.
  - `identity` deduplicating by BLE `uuid` without merging distinct identical devices.
  - `alerts` firing low-battery, charging, charged, and stale-reading alerts once per transition.
- [ ] **Step 2: Implement all five modules** ported from `src/main/store.js`, `src/renderer/estimate.js`, `src/main/hid/scale.js`, `src/main/identity.js`, `src/main/notifier.js`.
- [ ] **Step 3: Run `cargo test -p battery-hub-core`**
  Expected: All unit tests PASS.

### Task 3: HID Transport, Serial Transport & Calibration Scanner

**Files:**
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/mod.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/session.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/catalog.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/cable.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/exchange.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/listen.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/serial/mod.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/scanner.rs`

**Interfaces:**
- Produces:
  - `HidTransport` trait (allows mock transports in unit tests for every driver).
  - `SessionPool` wrapping `hidapi::HidApi` with per-path serialization and safe drop-on-error.
  - `LogicalDevice` grouping multiple HID interfaces per physical device.
  - `scanner::{ScanSession, start_scan, collect_candidates}` implementing the 30-second unknown-device calibration scan.

- [ ] **Step 1: Write unit tests** for `LogicalDevice` grouping, `exchange` request/response matching, and `scanner` candidate diffing/ranking.
- [ ] **Step 2: Implement `hid/*`, `serial/mod.rs`, and `scanner.rs`** using `hidapi` and `serialport`.
- [ ] **Step 3: Run `cargo test -p battery-hub-core hid serial scanner`**
  Expected: PASS.

### Task 4: Port All 41 Auto-Detected Drivers + Tables + Generic Driver

**Files:**
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/drivers/mod.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/drivers/table.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/drivers/razer_devices.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/hid/drivers/generic.rs`
- Create: individual modules under `drivers/` for all 41 protocols in `src/main/hid/drivers/index.js`:
  `atk_serial`, `kraken_serial`, `compx`, `bytech_8k`, `kysona`, `mchose`, `mchose_mouse`, `sinowealth`, `beken`, `bitmouse`, `yjx`, `cherry`, `akko`, `rapoo`, `glorious_v2`, `rawm`, `gearhub`, `bytech`, `msi_gm41`, `bloody`, `darmoshark`, `cosmic_byte`, `zowie`, `turtle_beach`, `corsair_nxp`, `atk_holtek`, `rog_omni`, `hs6209`, `tabled`, `audeze`, `barracuda_x`, `logitech_f2`, `pulse3d`, `razer`, `inzone`, `inzone_serial`, `playstation`, `nintendo`, `controllers`, `elecom`, `hidpp`.

**Interfaces:**
- Produces:
  - `HidDriver` trait (`fn id(&self) -> &'static str; fn matches(&self, dev: &LogicalDevice) -> bool; fn read(&self, dev: &LogicalDevice, transport: &dyn HidTransport) -> DriverResult;`).
  - `detect_driver(dev: &LogicalDevice) -> Option<&'static dyn HidDriver>` checking drivers in the **exact** order from `src/main/hid/drivers/index.js`.
  - `driver_by_id(id: &str) -> &'static dyn HidDriver` (falling back to `generic`).

- [ ] **Step 1: Port `table.rs`, `razer_devices.rs`, and `generic.rs`** with const lookup arrays derived directly from the JS source files.
- [ ] **Step 2: Port all 41 drivers** in batches (HID++/Razer/Controllers/PlayStation/Nintendo/Audio; Mice & Keyboards protocols; Serial headsets) preserving every VID/PID, usage page, report ID, CRC/checksum, voltage curve, and charging flag.
- [ ] **Step 3: Write packet-parsing & detection-order unit tests** (e.g., `bytech_8k` before `kysona`, `compx` before `kysona`, `cherry` before `akko`, `tabled` before `hidpp`, plus representative frame-decode tests across major families).
- [ ] **Step 4: Run `cargo test -p battery-hub-core drivers`**
  Expected: All driver tests PASS.

### Task 5: Poller, Local Diagnostics, Widget Snapshot & UniFFI Engine API

**Files:**
- Create: `battery-hub-macos/crates/battery-hub-core/src/poller.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/diagnostics.rs`
- Create: `battery-hub-macos/crates/battery-hub-core/src/widget_snapshot.rs`
- Modify: `battery-hub-macos/crates/battery-hub-core/src/lib.rs`

**Interfaces:**
- Produces UniFFI-exported `BatteryHubEngine` object and `EngineObserver` callback interface:
  - `start()`, `stop()`, `refresh_now()`, `on_usb_changed()`, `on_system_wake()`
  - `ingest_external_readings(readings: Vec<ExternalReading>)`
  - `get_state() -> EngineState`, `update_settings(settings: Settings)`
  - `rename_device(id, name)`, `set_device_icon(id, icon)`, `set_device_hidden(id, hidden)`, `set_device_order(ids)`, `set_device_alert_override(id, threshold, stale_override)`, `remove_device(id)`
  - `list_discovered_devices() -> Vec<DiscoveredDevice>`, `start_calibration_scan(device_id)`, `stop_calibration_scan()`, `save_calibration(device_id, candidate, real_percent)`
  - `run_local_diagnostics(bt_status: String, input_monitoring_ok: bool) -> DiagnosticsReport`

- [ ] **Step 1: Implement `poller.rs`, `diagnostics.rs`, `widget_snapshot.rs`, and wire `BatteryHubEngine` in `lib.rs`**.
- [ ] **Step 2: Write integration test** exercising full lifecycle (ingest reading → history updated → alert fired → widget snapshot JSON written).
- [ ] **Step 3: Build release staticlib + generate Swift bindings**
  Run: `cargo build --release --manifest-path battery-hub-macos/Cargo.toml && cargo run --bin uniffi-bindgen -- generate --library battery-hub-macos/target/release/libbattery_hub_core.dylib --language swift --out-dir battery-hub-macos/app/Sources/BatteryHub/Generated`
  Expected: `libbattery_hub_core.a` and generated Swift bindings created cleanly.

### Task 6: SwiftPM App Shell & macOS Platform Layer

**Files:**
- Create: `battery-hub-macos/app/Package.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/BatteryHubApp.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/State/AppModel.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Platform/SystemBatteries.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Platform/BluetoothBatteries.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Platform/UsbWatcher.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Platform/SleepWatcher.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Platform/NotificationManager.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Platform/LoginItemManager.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Platform/MenuBarManager.swift`

- [ ] **Step 1: Create `Package.swift`** linking `libbattery_hub_core.a` and system frameworks (`IOKit`, `CoreBluetooth`, `IOBluetooth`, `UserNotifications`, `ServiceManagement`, `AppKit`, `SwiftUI`, `Charts`).
- [ ] **Step 2: Implement all Platform modules** including:
  - Passive `IOPowerSources` + `IOKit` (`AppleDeviceManagementHIDEventService`) + `IOBluetoothDevice` reader.
  - Active `CoreBluetooth` `CBCentralManager` GATT scanner/reader (`0x180F` + custom XP-Pen `FFE0`).
  - Dynamic hybrid lifecycle (`ActivationPolicy.regular` vs `.accessory`, keeping `.regular` when `trayEnabled == false`).
  - Dual menu bar modes (`list` popover + `perDevice` crisp `NSImage` status items).
- [ ] **Step 3: Implement `AppModel` conforming to `EngineObserver`** bridging Rust state updates onto `@MainActor`.

### Task 7: SwiftUI Views & 6-Language Localization

**Files:**
- Create: `battery-hub-macos/app/Sources/BatteryHub/Views/DashboardView.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Views/DeviceCardView.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Views/DeviceDetailView.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Views/FlyoutView.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Views/AddDeviceView.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Views/SettingsView.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHub/Resources/Localizable.swift` (or `Localizable.xcstrings`)

- [ ] **Step 1: Implement all 6 views** with clean native macOS styling, charge rings, Swift Charts sparklines & 24h/7d history charts, drag-and-drop card reordering, context menus, 30s calibration wizard, and offline local diagnostics panel.
- [ ] **Step 2: Populate localization strings** extracted from `battery-hub/src/renderer/i18n-strings.js` for `en`, `es`, `zh-Hans`, `he` (with `.environment(\.layoutDirection, .rightToLeft)`), `pt`, `ru`.
- [ ] **Step 3: Build app in release mode**
  Run: `swift build -c release --package-path battery-hub-macos/app`
  Expected: Build succeeds with 0 errors.

### Task 8: WidgetKit Extension & `.app` Bundle Packager

**Files:**
- Create: `battery-hub-macos/app/Sources/BatteryHubWidget/WidgetSnapshot.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHubWidget/BatteryHubWidget.swift`
- Create: `battery-hub-macos/app/Sources/BatteryHubWidget/Info.plist`
- Create: `battery-hub-macos/app/Info.plist`
- Create: `battery-hub-macos/scripts/build-app.sh`

- [ ] **Step 1: Implement `BatteryHubWidget`** reading `widget-snapshot.json` and rendering **Small** (1 device), **Medium** (up to 4), and **Large** (up to 8) widgets with `batteryhub://device/<id>` deep links.
- [ ] **Step 2: Implement `scripts/build-app.sh`** to compile Rust release staticlib, generate UniFFI bindings, build Swift release binaries, assemble `Battery Hub.app` (with `Info.plist` incl. `NSBluetoothAlwaysUsageDescription`, `AppIcon.icns`, embedded `Contents/PlugIns/BatteryHubWidget.appex` when supported by toolchain), and run ad-hoc `codesign --deep --force --sign -`.
- [ ] **Step 3: Run full build & verify artifact**
  Run: `./battery-hub-macos/scripts/build-app.sh`
  Expected: Produces `dist/Battery Hub.app`; report total bundle size, binary size, and any Xcode requirement note for WidgetKit registration.
