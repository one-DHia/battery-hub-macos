import Foundation
import ServiceManagement
import UserNotifications

enum NotificationManager {
    static func requestAuthorization() {
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    static func send(_ alert: AlertEvent) {
        let content = UNMutableNotificationContent()
        switch alert.kind {
        case .lowBattery:
            content.title = "\(alert.deviceName) — Low Battery"
            content.body = "Battery is at \(alert.capacity ?? 0)% (threshold \(alert.threshold ?? 20)%)."
        case .chargingStarted:
            content.title = "\(alert.deviceName) — Charging"
            content.body = "Charging started at \(alert.capacity ?? 0)%."
        case .chargedFull:
            content.title = "\(alert.deviceName) — Fully Charged"
            content.body = "Battery reached 100%."
        case .staleReading:
            content.title = "\(alert.deviceName) — Old Reading"
            content.body = "No update for \(alert.staleDays ?? 2) day(s)."
        }
        content.sound = .default
        let req = UNNotificationRequest(
            identifier: "bh-\(alert.deviceId)-\(alert.kind)",
            content: content,
            trigger: nil
        )
        UNUserNotificationCenter.current().add(req, withCompletionHandler: nil)
    }
}

enum LoginItemManager {
    static var isRegistered: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func setEnabled(_ enabled: Bool) {
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            // Non-fatal in ad-hoc builds; user can also manage under System Settings > General > Login Items.
        }
    }
}
