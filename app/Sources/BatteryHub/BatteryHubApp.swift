import AppKit
import SwiftUI

@main
struct BatteryHubApp: App {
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
                        description: Text("Click a device card to inspect its 24h and 7d battery history.")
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
                model.bootstrap {
                    NSApp.setActivationPolicy(.regular)
                    openWindow(id: "dashboard")
                    NSApp.activate(ignoringOtherApps: true)
                }
            }
            .onDisappear {
                model.applyActivationPolicy(windowVisible: false)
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
