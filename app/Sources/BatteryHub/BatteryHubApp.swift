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
            .onAppear {
                appDelegate.shouldCloseToBackground = { [weak model] in
                    guard let model else { return true }
                    return model.state.settings.closeToTray && model.state.settings.trayEnabled
                }
                appDelegate.onHiddenToBackground = { [weak model] in
                    model?.applyActivationPolicy(windowVisible: false)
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
        .defaultSize(width: 960, height: 620)
    }

    private func colorScheme(_ theme: ThemeMode) -> ColorScheme? {
        switch theme {
        case .light: return .light
        case .dark: return .dark
        case .system: return nil
        }
    }
}
