import AppKit
import SwiftUI

/// Manages macOS menu bar items in both **list mode** (single icon + SwiftUI popover)
/// and **per-device mode** (one crisp battery indicator NSStatusItem per visible device).
@MainActor
final class MenuBarManager: NSObject {
    private var listItem: NSStatusItem?
    private var deviceItems: [String: NSStatusItem] = [:]
    private let popover = NSPopover()
    private let model: AppModel
    private let openDashboard: () -> Void

    init(model: AppModel, openDashboard: @escaping () -> Void) {
        self.model = model
        self.openDashboard = openDashboard
        super.init()
        popover.behavior = .transient
        popover.contentSize = NSSize(width: 320, height: 380)
        popover.contentViewController = NSHostingController(
            rootView: FlyoutView(model: model, openDashboard: { [weak self] in
                self?.popover.performClose(nil)
                openDashboard()
            })
        )
    }

    func update(settings: Settings, devices: [DeviceView]) {
        guard settings.trayEnabled else {
            removeAll()
            return
        }
        let visible = devices.filter { !$0.record.hidden }

        switch settings.trayMode {
        case .list:
            clearDeviceItems()
            if listItem == nil {
                let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                item.button?.target = self
                item.button?.action = #selector(togglePopover(_:))
                listItem = item
            }
            if let lowest = visible.compactMap({ $0.record.lastReading?.capacity }).min() {
                switch model.menuBarStyle {
                case "iconOnly":
                    listItem?.button?.image = renderBatteryIcon(percent: Int(lowest), charging: false, showType: nil)
                    listItem?.button?.title = ""
                case "percentOnly":
                    listItem?.button?.image = nil
                    listItem?.button?.title = "\(lowest)%"
                case "timeLeft":
                    let timeStr = visible.compactMap({ $0.estimate.hoursLeft }).min().map { formatDuration($0) } ?? "\(lowest)%"
                    listItem?.button?.image = renderBatteryIcon(percent: Int(lowest), charging: false, showType: nil)
                    listItem?.button?.title = " \(timeStr)"
                default:
                    listItem?.button?.image = renderBatteryIcon(percent: Int(lowest), charging: false, showType: nil)
                    listItem?.button?.title = " \(lowest)%"
                }
            } else {
                listItem?.button?.image = NSImage(systemSymbolName: "battery.100", accessibilityDescription: "Battery Hub")
                listItem?.button?.title = ""
            }

        case .perDevice:
            if let item = listItem {
                NSStatusBar.system.statusItem(withLength: 0)
                NSStatusBar.system.removeStatusItem(item)
                listItem = nil
            }
            let activeIds = Set(visible.map { $0.record.id })
            for (id, item) in deviceItems where !activeIds.contains(id) {
                NSStatusBar.system.removeStatusItem(item)
                deviceItems.removeValue(forKey: id)
            }
            for dev in visible {
                let item = deviceItems[dev.record.id] ?? {
                    let created = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
                    created.button?.target = self
                    created.button?.action = #selector(togglePopover(_:))
                    deviceItems[dev.record.id] = created
                    return created
                }()
                let pct = Int(dev.record.lastReading?.capacity ?? 0)
                let charging = dev.record.lastReading?.charging ?? false
                let typeSymbol = settings.trayShowType ? sfSymbol(for: dev.record.deviceType) : nil
                item.button?.image = renderBatteryIcon(percent: pct, charging: charging, showType: typeSymbol)
                item.button?.title = dev.record.lastReading != nil ? " \(pct)%" : " —"
                item.button?.toolTip = dev.displayName
            }
        }
    }

    @objc private func togglePopover(_ sender: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(sender)
        } else {
            popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }

    private func clearDeviceItems() {
        for item in deviceItems.values {
            NSStatusBar.system.removeStatusItem(item)
        }
        deviceItems.removeAll()
    }

    private func removeAll() {
        if let item = listItem {
            NSStatusBar.system.removeStatusItem(item)
            listItem = nil
        }
        clearDeviceItems()
    }

    private func renderBatteryIcon(percent: Int, charging: Bool, showType: String?) -> NSImage {
        let symbolName: String
        if charging {
            symbolName = "battery.100.bolt"
        } else if percent >= 85 {
            symbolName = "battery.100"
        } else if percent >= 60 {
            symbolName = "battery.75"
        } else if percent >= 35 {
            symbolName = "battery.50"
        } else if percent >= 15 {
            symbolName = "battery.25"
        } else {
            symbolName = "battery.0"
        }
        let img = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Battery \(percent)%") ?? NSImage()
        img.isTemplate = true
        return img
    }

    func sfSymbol(for deviceType: String?) -> String {
        switch deviceType {
        case "mouse": return "computermouse.fill"
        case "keyboard": return "keyboard.fill"
        case "headset": return "headphones"
        case "controller": return "gamecontroller.fill"
        case "laptop": return "laptopcomputer"
        case "tablet": return "pencil.and.outline"
        default: return "bolt.batteryblock.fill"
        }
    }
}
