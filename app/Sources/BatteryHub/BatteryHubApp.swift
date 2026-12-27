import AppKit
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    var shouldCloseToBackground: () -> Bool = { true }
    var onHiddenToBackground: () -> Void = {}

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func attach(to window: NSWindow) {
        if window.delegate !== self {
            window.delegate = self
        }
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if shouldCloseToBackground() {
            sender.orderOut(nil)
            onHiddenToBackground()
            return false
        }
        return true
    }
}

@main
struct BatteryHubApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var model = AppModel()
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        Window("Battery Hub", id: "dashboard") {
            ZStack {
                NavigationSplitView {
                    DashboardView(model: model)
                        .frame(minWidth: 460)
                } detail: {
                    if let id = model.selectedDeviceId,
                       let dev = model.state.devices.first(where: { $0.record.id == id }) {
                        DeviceDetailView(device: dev, model: model)
                    } else {
                        ContentUnavailableView(
                            "Select a device",
                            systemImage: "battery.100",
                            description: Text("Click a device card to inspect its 6h, 24h, and 7d battery history.")
                        )
                    }
                }
                .opacity(model.showingSplash ? 0 : 1)

                if model.showingSplash {
                    LaunchSplashView()
                        .transition(.opacity)
                }
            }
            .animation(.easeOut(duration: 0.35), value: model.showingSplash)
            .tint(model.accentTheme.color)
            .frame(minWidth: 820, minHeight: 540)
            .preferredColorScheme(colorScheme(model.state.settings.theme))
            .environment(\.locale, model.locale)
            .environment(\.layoutDirection, model.layoutDirection)
            .sheet(isPresented: $model.showingAddDevice) {
                AddDeviceView(model: model)
            }
            .sheet(isPresented: $model.showingSettings) {
                SettingsView(model: model)
            }
            .sheet(isPresented: $model.showingTimeline) {
                TimelineSheetView(events: model.timelineEvents) {
                    model.timelineEvents.removeAll()
                }
            }
            .sheet(isPresented: $model.showingOnboarding) {
                OnboardingSheetView(model: model)
            }
            .sheet(isPresented: Binding(
                get: { model.iconPickerDeviceId != nil },
                set: { if !$0 { model.iconPickerDeviceId = nil } }
            )) {
                if let id = model.iconPickerDeviceId,
                   let dev = model.state.devices.first(where: { $0.record.id == id }) {
                    IconPickerSheet(deviceName: dev.displayName, currentIcon: dev.record.customIcon) { chosen in
                        model.engine.setDeviceIcon(id: id, customIcon: chosen)
                    }
                }
            }
            .onAppear {
                let capturedModel = model
                appDelegate.shouldCloseToBackground = { [weak capturedModel] in
                    guard let m = capturedModel else { return true }
                    return m.state.settings.closeToTray && m.state.settings.trayEnabled
                }
                appDelegate.onHiddenToBackground = { [weak capturedModel] in
                    capturedModel?.applyActivationPolicy(windowVisible: false)
                }
                if let win = NSApp.windows.first(where: { $0.title == "Battery Hub" }) {
                    appDelegate.attach(to: win)
                }
                model.bootstrap {
                    NSApp.setActivationPolicy(.regular)
                    if let win = NSApp.windows.first(where: { $0.title == "Battery Hub" }) {
                        appDelegate.attach(to: win)
                        win.makeKeyAndOrderFront(nil)
                    } else {
                        openWindow(id: "dashboard")
                    }
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            .onOpenURL { url in
                model.handleDeepLink(url)
            }
        }
        .defaultSize(width: 980, height: 640)
        .commands {
            CommandMenu("Battery Hub") {
                Button("Refresh All") { model.refreshAll() }
                    .keyboardShortcut("r", modifiers: .command)
                Button("Add Device…") {
                    model.refreshDiscovered()
                    model.showingAddDevice = true
                }
                .keyboardShortcut("n", modifiers: .command)
                Button("Toggle Dynamic Island") { model.toggleDynamicIsland() }
                    .keyboardShortcut("d", modifiers: .command)
                Button("Open Timeline") { model.showingTimeline = true }
                    .keyboardShortcut("t", modifiers: .command)
                Button("Toggle Grid / List") {
                    model.listMode.toggle()
                    model.saveJuicyPreferences()
                }
                .keyboardShortcut("l", modifiers: .command)
                Divider()
                Button("Settings…") { model.showingSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
        }
    }

    private func colorScheme(_ theme: ThemeMode) -> ColorScheme? {
        switch theme {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}
