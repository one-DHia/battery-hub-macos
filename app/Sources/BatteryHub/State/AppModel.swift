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

    let bluetooth: BluetoothBatteries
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
        eng.setObserver(observer: self)
    }

    func bootstrap(openDashboard: @escaping () -> Void) {
        self.openDashboardHandler = openDashboard
        if menuBar == nil {
            menuBar = MenuBarManager(model: self, openDashboard: openDashboard)
        }
        NotificationManager.requestAuthorization()
        engine.start()
        usbWatcher.start()
        sleepWatcher.start()
        bluetooth.start()
        pollSystemSources()
        menuBar?.update(settings: state.settings, devices: state.devices)
        applyActivationPolicy(windowVisible: !state.settings.startMinimized)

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
        let readings = SystemBatteries.collect()
        if !readings.isEmpty {
            engine.ingestExternalReadings(readings: readings)
        }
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
        }
    }

    nonisolated func onAlert(alert: AlertEvent) {
        Task { @MainActor in
            NotificationManager.send(alert)
        }
    }
}
