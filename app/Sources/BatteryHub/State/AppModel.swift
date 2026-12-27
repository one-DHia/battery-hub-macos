import AppKit
import Combine
import Foundation
import SwiftUI

@MainActor
final class AppModel: ObservableObject, EngineObserver {
    let engine: BatteryHubEngine
    @Published var state: EngineState
    @Published var selectedDeviceId: String?
    @Published var showingAddDevice = false
    @Published var showingSettings = false
    @Published var discoveredDevices: [DiscoveredDevice] = []
    @Published var scanCandidates: [ScanCandidate] = []
    @Published var scanningDeviceId: String?
    @Published var diagnostics: DiagnosticsReport?

    // View-level UI state (stored here to avoid SwiftUIMacros @State plugin requirement on CLT)
    @Published var showHidden = false
    @Published var detailRangeHours: Int = 24
    @Published var hoveredHistoryPoint: HistoryPoint?
    @Published var calibrationRealPercent: Int = 80
    @Published var renameTargetId: String?
    @Published var renameDraft: String = ""

    // Juicy-inspired MacBook Health, Power Flow, Energy Apps, Charge-Care Alert & Menu Bar Styles
    @Published var macHealth: MacBatteryHealth?
    @Published var energyApps: [AppEnergyEntry] = []
    @Published var highChargeAlertEnabled: Bool = UserDefaults.standard.object(forKey: "bh_highChargeAlertEnabled") as? Bool ?? true
    @Published var highChargeThreshold: Int = UserDefaults.standard.object(forKey: "bh_highChargeThreshold") as? Int ?? 80
    @Published var overlayAlertsEnabled: Bool = UserDefaults.standard.object(forKey: "bh_overlayAlertsEnabled") as? Bool ?? true
    @Published var persistentOverlay: Bool = UserDefaults.standard.bool(forKey: "bh_persistentOverlay")
    @Published var menuBarStyle: String = UserDefaults.standard.string(forKey: "bh_menuBarStyle") ?? "iconAndPercent"

    // 20-Feature Pack State
    @Published var airPodsTri: [String: AirPodsTriBattery] = [:]
    @Published var iconPickerDeviceId: String?
    @Published var accentTheme: AppAccentTheme = AppAccentTheme(rawValue: UserDefaults.standard.string(forKey: "bh_accent") ?? "emerald") ?? .emerald
    @Published var dynamicIslandEnabled: Bool = UserDefaults.standard.bool(forKey: "bh_dynamicIsland")
    @Published var dockBadgeEnabled: Bool = UserDefaults.standard.object(forKey: "bh_dockBadge") as? Bool ?? true
    @Published var listMode: Bool = UserDefaults.standard.bool(forKey: "bh_listMode")
    @Published var showingTimeline = false
    @Published var timelineEvents: [TimelineEvent] = []
    @Published var wearEstimate: MonthlyWearEstimate?
    @Published var showingSplash = true
    @Published var showingOnboarding: Bool = !UserDefaults.standard.bool(forKey: "bh_onboardingDone")
    @Published var onboardingStep = 0
    @Published var draggingDeviceId: String?

    let bluetooth: BluetoothBatteries
    private let overlay = AlertOverlayManager()
    private let dynamicIsland = DynamicIslandController()
    private var lastHighAlertFired = false
    private var lastHeatAlertFired = false
    private let usbWatcher: UsbWatcher
    private let sleepWatcher: SleepWatcher
    private var menuBar: MenuBarManager?
    private var systemTimer: Timer?
    private var usbDebounceWork: DispatchWorkItem?
    private var openDashboardHandler: (() -> Void)?

    init() {
        let eng = BatteryHubEngine()
        self.engine = eng
        self.state = eng.getState()

        var weakRef: AppModel?
        self.bluetooth = BluetoothBatteries { readings in
            Task { @MainActor in
                weakRef?.engine.ingestExternalReadings(readings: readings)
            }
        }
        self.usbWatcher = UsbWatcher {
            Task { @MainActor in
                weakRef?.scheduleUsbRefresh()
            }
        }
        self.sleepWatcher = SleepWatcher {
            Task { @MainActor in
                weakRef?.engine.onSystemWake()
                weakRef?.pollSystemSources()
                weakRef?.bluetooth.refreshActiveScan()
            }
        }
        weakRef = self
        self.bluetooth.onAirPodsTriBattery = { tri in
            Task { @MainActor in
                weakRef?.airPodsTri = tri
            }
        }
        eng.setObserver(observer: self)
    }

    func bootstrap(openDashboard: @escaping () -> Void) {
        self.openDashboardHandler = openDashboard
        if menuBar == nil {
            menuBar = MenuBarManager(model: self, openDashboard: openDashboard)
        }
        NotificationManager.requestAuthorization()
        LoginItemManager.setEnabled(state.settings.launchAtLogin)
        engine.start()
        usbWatcher.start()
        sleepWatcher.start()
        bluetooth.start()
        pollSystemSources()
        menuBar?.update(settings: state.settings, devices: state.devices)
        DockBadgeManager.update(enabled: dockBadgeEnabled, devices: state.devices)
        dynamicIsland.setVisible(dynamicIslandEnabled, model: self)
        applyActivationPolicy(windowVisible: !state.settings.startMinimized)

        // Launch loading animation on every app open
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.95) { [weak self] in
            self?.showingSplash = false
        }

        systemTimer?.invalidate()
        systemTimer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.pollSystemSources()
                self?.bluetooth.refreshActiveScan()
            }
        }
    }

    func applyActivationPolicy(windowVisible: Bool) {
        if windowVisible || !state.settings.trayEnabled {
            NSApp.setActivationPolicy(.regular)
        } else {
            NSApp.setActivationPolicy(.accessory)
        }
    }

    func pollSystemSources() {
        var readings = SystemBatteries.collect()
        readings.append(contentsOf: ShortcutsBridge.collect())
        if !readings.isEmpty {
            engine.ingestExternalReadings(readings: readings)
        }
        let h = MacBatteryHealth.read()
        macHealth = h
        if let h {
            wearEstimate = HealthHistoryTracker.recordAndEstimate(h)
            if h.temperatureC >= 40.0 && h.isCharging && !lastHeatAlertFired {
                lastHeatAlertFired = true
                appendTimeline("MacBook Battery", "Overheat warning (\(String(format: "%.1f°C", h.temperatureC))) while charging", kind: "heat")
                if overlayAlertsEnabled {
                    overlay.show(
                        title: "Overheat Warning (\(String(format: "%.1f°C", h.temperatureC)))",
                        subtitle: "MacBook battery is warm while charging.",
                        tint: .red,
                        persistent: persistentOverlay
                    )
                }
            } else if h.temperatureC < 38.0 {
                lastHeatAlertFired = false
            }
        }
        // Collect top energy apps off the main thread to keep UI snappy.
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let apps = EnergyInsights.topApps(limit: 6)
            DispatchQueue.main.async {
                self?.energyApps = apps
            }
        }
        checkHighChargeAlert(readings: readings)
    }

    func appendTimeline(_ deviceName: String, _ message: String, kind: String) {
        let ev = TimelineEvent(
            id: UUID().uuidString,
            timestampMs: Int64(Date().timeIntervalSince1970 * 1000),
            deviceName: deviceName,
            message: message,
            kind: kind
        )
        timelineEvents.append(ev)
        if timelineEvents.count > 200 {
            timelineEvents.removeFirst(timelineEvents.count - 200)
        }
    }

    func completeOnboarding() {
        UserDefaults.standard.set(true, forKey: "bh_onboardingDone")
        showingOnboarding = false
    }

    func toggleDynamicIsland() {
        dynamicIslandEnabled.toggle()
        saveJuicyPreferences()
    }

    func moveDevice(fromId: String, toId: String) {
        var ids = state.devices.map { $0.record.id }
        guard fromId != toId,
              let fromIdx = ids.firstIndex(of: fromId),
              let toIdx = ids.firstIndex(of: toId) else {
            return
        }
        let item = ids.remove(at: fromIdx)
        ids.insert(item, at: toIdx)
        var s = state.settings
        s.sortMode = .manual
        engine.updateSettings(settings: s)
        engine.setDeviceOrder(orderedIds: ids)
    }

    private func checkHighChargeAlert(readings: [ExternalReading]) {
        guard highChargeAlertEnabled,
              let mac = readings.first(where: { $0.deviceType == "laptop" }) else {
            return
        }
        let charging = mac.charging ?? false
        if charging && Int(mac.capacity) >= highChargeThreshold {
            if !lastHighAlertFired {
                lastHighAlertFired = true
                if overlayAlertsEnabled {
                    overlay.show(
                        title: "Charge Limit Reached (\(mac.capacity)%)",
                        subtitle: "Unplug to help preserve MacBook battery health (target \(highChargeThreshold)%).",
                        tint: .cyan,
                        persistent: persistentOverlay
                    )
                }
            }
        } else if Int(mac.capacity) < highChargeThreshold - 3 || !charging {
            lastHighAlertFired = false
        }
    }

    func saveJuicyPreferences() {
        UserDefaults.standard.set(highChargeAlertEnabled, forKey: "bh_highChargeAlertEnabled")
        UserDefaults.standard.set(highChargeThreshold, forKey: "bh_highChargeThreshold")
        UserDefaults.standard.set(overlayAlertsEnabled, forKey: "bh_overlayAlertsEnabled")
        UserDefaults.standard.set(persistentOverlay, forKey: "bh_persistentOverlay")
        UserDefaults.standard.set(menuBarStyle, forKey: "bh_menuBarStyle")
        UserDefaults.standard.set(accentTheme.rawValue, forKey: "bh_accent")
        UserDefaults.standard.set(dynamicIslandEnabled, forKey: "bh_dynamicIsland")
        UserDefaults.standard.set(dockBadgeEnabled, forKey: "bh_dockBadge")
        UserDefaults.standard.set(listMode, forKey: "bh_listMode")
        DockBadgeManager.update(enabled: dockBadgeEnabled, devices: state.devices)
        dynamicIsland.setVisible(dynamicIslandEnabled, model: self)
        menuBar?.update(settings: state.settings, devices: state.devices)
    }

    func testOverlayAlert() {
        overlay.show(
            title: "Battery Hub Alert Preview",
            subtitle: "Screen-edge glow overlay is active and ready.",
            tint: .green,
            persistent: persistentOverlay
        )
    }

    func refreshAll() {
        pollSystemSources()
        bluetooth.refreshActiveScan()
        engine.refreshNow()
    }

    func scheduleUsbRefresh() {
        usbDebounceWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.engine.onUsbChanged()
        }
        usbDebounceWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6, execute: work)
    }

    func handleDeepLink(_ url: URL) {
        guard url.scheme == "batteryhub" else { return }
        openDashboardHandler?()
        if url.host == "device", let id = url.pathComponents.dropFirst().first {
            selectedDeviceId = id
        }
    }

    func updateSettings(_ next: Settings) {
        let loginChanged = next.launchAtLogin != state.settings.launchAtLogin
        engine.updateSettings(settings: next)
        if loginChanged {
            LoginItemManager.setEnabled(next.launchAtLogin)
        }
        menuBar?.update(settings: next, devices: state.devices)
        applyActivationPolicy(windowVisible: NSApp.windows.contains { $0.isVisible && $0.title == "Battery Hub" })
    }

    func refreshDiscovered() {
        discoveredDevices = engine.listDiscoveredDevices()
    }

    func startScan(deviceId: String) {
        scanningDeviceId = deviceId
        scanCandidates = []
        _ = engine.startCalibrationScan(deviceId: deviceId)
    }

    func pollScan() {
        guard scanningDeviceId != nil else { return }
        scanCandidates = engine.pollCalibrationCandidates()
    }

    func stopScan() {
        engine.stopCalibrationScan()
        scanningDeviceId = nil
    }

    func runDiagnostics() {
        diagnostics = engine.runLocalDiagnostics(
            bluetoothStatus: bluetooth.authorizationStatus,
            inputMonitoringOk: true
        )
    }

    var locale: Locale {
        if state.settings.language == "system" { return .current }
        return Locale(identifier: state.settings.language)
    }

    var layoutDirection: LayoutDirection {
        state.settings.language == "he" ? .rightToLeft : .leftToRight
    }

    // MARK: - EngineObserver

    nonisolated func onStateChanged(state: EngineState) {
        Task { @MainActor in
            self.state = state
            self.menuBar?.update(settings: state.settings, devices: state.devices)
            DockBadgeManager.update(enabled: self.dockBadgeEnabled, devices: state.devices)
        }
    }

    nonisolated func onAlert(alert: AlertEvent) {
        Task { @MainActor in
            NotificationManager.send(alert)
            let kindStr: String = switch alert.kind {
            case .lowBattery: "low"
            case .chargingStarted: "charge"
            case .chargedFull: "full"
            case .staleReading: "stale"
            }
            self.appendTimeline(alert.deviceName, "Alert: \(alert.kind) (\(alert.capacity ?? 0)%)", kind: kindStr)
            if self.overlayAlertsEnabled {
                let (title, sub, tint): (String, String, Color) = switch alert.kind {
                case .lowBattery:
                    ("\(alert.deviceName) — Low (\(alert.capacity ?? 0)%)", "Below threshold (\(alert.threshold ?? 20)%). Time to charge.", .red)
                case .chargingStarted:
                    ("\(alert.deviceName) — Charging", "Connected at \(alert.capacity ?? 0)%.", .cyan)
                case .chargedFull:
                    ("\(alert.deviceName) — Fully Charged", "Battery reached 100%.", .green)
                case .staleReading:
                    ("\(alert.deviceName) — Old Reading", "No update for \(alert.staleDays ?? 2) day(s).", .orange)
                }
                self.overlay.show(title: title, subtitle: sub, tint: tint, persistent: self.persistentOverlay)
            }
        }
    }
}
