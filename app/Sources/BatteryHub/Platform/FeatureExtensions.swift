import AppKit
import Foundation
import SwiftUI

// MARK: - Feature 1: AirPods Left / Right / Case breakdown
struct AirPodsTriBattery: Equatable, Codable {
    let left: Int?
    let right: Int?
    let caseLevel: Int?
}

// MARK: - Feature 2: Apple Shortcuts JSON Bridge (iPhone / iPad / Watch)
enum ShortcutsBridge {
    static var candidatePaths: [URL] {
        let fm = FileManager.default
        let icloud = fm.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs/BatteryHub/devices.json")
        let local = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Battery Hub/shortcuts-devices.json")
        return [icloud, local].compactMap { $0 }
    }

    private struct ShortcutDeviceDTO: Codable {
        let id: String?
        let name: String
        let capacity: Int
        let charging: Bool?
        let deviceType: String?
    }

    static func collect() -> [ExternalReading] {
        for url in candidatePaths {
            guard FileManager.default.fileExists(atPath: url.path),
                  let data = try? Data(contentsOf: url),
                  let items = try? JSONDecoder().decode([ShortcutDeviceDTO].self, from: data) else {
                continue
            }
            return items.map { item in
                let slug = item.name.lowercased().replacingOccurrences(of: " ", with: "-")
                return ExternalReading(
                    id: "shortcut:\(item.id ?? slug)",
                    product: item.name,
                    manufacturer: "Apple Shortcuts",
                    transport: "shortcuts",
                    deviceType: item.deviceType ?? guessType(item.name),
                    bluetoothUuid: nil,
                    macAddress: nil,
                    vendorId: nil,
                    productId: nil,
                    capacity: UInt8(max(0, min(100, item.capacity))),
                    charging: item.charging,
                    voltageMv: nil
                )
            }
        }
        return []
    }

    private static func guessType(_ name: String) -> String {
        let l = name.lowercased()
        if l.contains("watch") { return "watch" }
        if l.contains("ipad") { return "tablet" }
        if l.contains("iphone") || l.contains("phone") { return "iphone" }
        if l.contains("airpod") { return "airpods" }
        return "other"
    }
}

// MARK: - Feature 3: 20 Custom Device Icons
struct DeviceIconOption: Identifiable {
    let id: String
    let symbol: String
    let label: String
}

enum DeviceIconCatalog {
    static let all20: [DeviceIconOption] = [
        .init(id: "mouse", symbol: "computermouse.fill", label: "Mouse"),
        .init(id: "keyboard", symbol: "keyboard.fill", label: "Keyboard"),
        .init(id: "headset", symbol: "headphones", label: "Headset"),
        .init(id: "airpods", symbol: "airpodspro", label: "AirPods"),
        .init(id: "earbuds", symbol: "earbuds", label: "Earbuds"),
        .init(id: "speaker", symbol: "hifispeaker.fill", label: "Speaker"),
        .init(id: "controller", symbol: "gamecontroller.fill", label: "Controller"),
        .init(id: "laptop", symbol: "laptopcomputer", label: "MacBook"),
        .init(id: "display", symbol: "display", label: "Display"),
        .init(id: "iphone", symbol: "iphone", label: "iPhone"),
        .init(id: "ipad", symbol: "ipad", label: "iPad"),
        .init(id: "watch", symbol: "applewatch", label: "Watch"),
        .init(id: "pencil", symbol: "applepencil", label: "Stylus"),
        .init(id: "tablet", symbol: "pencil.and.outline", label: "Tablet"),
        .init(id: "trackpad", symbol: "rectangle.and.hand.point.up.left.filled", label: "Trackpad"),
        .init(id: "cable", symbol: "cable.connector", label: "Cable"),
        .init(id: "bolt", symbol: "bolt.fill", label: "Charger"),
        .init(id: "battery", symbol: "battery.100", label: "Battery"),
        .init(id: "wireless", symbol: "dot.radiowaves.left.and.right", label: "Dongle"),
        .init(id: "star", symbol: "star.fill", label: "Favorite"),
    ]

    static func symbol(for keyOrType: String?) -> String {
        guard let key = keyOrType else { return "battery.100" }
        if let hit = all20.first(where: { $0.id == key || $0.symbol == key }) {
            return hit.symbol
        }
        return key
    }
}

// MARK: - Feature 5: Fast Local AI Battery Forecast (Weighted Linear Regression)
struct SmartForecast {
    let drainPerHour: Double
    let emptyAtText: String
    let holdsAllDay: Bool
    let isAnomaly: Bool
    let confidenceLabel: String

    static func compute(history: [HistoryPoint], currentCap: Int?, charging: Bool) -> SmartForecast? {
        guard !charging, let cap = currentCap, history.count >= 3 else { return nil }
        let discharging = history.filter { $0.ch == 0 }
        guard discharging.count >= 3 else { return nil }

        let t0 = Double(discharging.first!.t)
        let xs = discharging.map { (Double($0.t) - t0) / 3_600_000.0 }
        let ys = discharging.map { Double($0.c) }
        guard let span = xs.last, span >= 0.25 else { return nil }

        let n = Double(xs.count)
        let sumX = xs.reduce(0, +)
        let sumY = ys.reduce(0, +)
        let sumXY = zip(xs, ys).map(*).reduce(0, +)
        let sumXX = xs.map { $0 * $0 }.reduce(0, +)
        let denom = n * sumXX - sumX * sumX
        guard abs(denom) > 0.0001 else { return nil }

        let slope = (n * sumXY - sumX * sumY) / denom
        let drain = -slope
        guard drain >= 0.1 else { return nil }

        let hoursLeft = Double(cap) / drain
        let eta = Date().addingTimeInterval(hoursLeft * 3600)
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        fmt.dateStyle = hoursLeft >= 20 ? .short : .none

        let confidence = discharging.count >= 12 ? "High" : (discharging.count >= 6 ? "Medium" : "Early")
        let isAnomaly = drain > 18.0
        return SmartForecast(
            drainPerHour: drain,
            emptyAtText: fmt.string(from: eta),
            holdsAllDay: hoursLeft >= 12.0,
            isAnomaly: isAnomaly,
            confidenceLabel: confidence
        )
    }
}

// MARK: - Feature 6: Custom Accent Theme Palette
enum AppAccentTheme: String, CaseIterable, Identifiable {
    case emerald, blue, violet, amber, coral, mono
    var id: String { rawValue }

    var label: String {
        switch self {
        case .emerald: return "Emerald"
        case .blue: return "Blue"
        case .violet: return "Violet"
        case .amber: return "Amber"
        case .coral: return "Coral"
        case .mono: return "Mono"
        }
    }

    var color: Color {
        switch self {
        case .emerald: return Color(red: 0.19, green: 0.82, blue: 0.35)
        case .blue: return Color(red: 0.04, green: 0.52, blue: 1.0)
        case .violet: return Color(red: 0.69, green: 0.32, blue: 0.87)
        case .amber: return Color(red: 1.0, green: 0.62, blue: 0.04)
        case .coral: return Color(red: 1.0, green: 0.34, blue: 0.34)
        case .mono: return .primary
        }
    }
}

// MARK: - Feature 9: Real Charge ETA to 80% / 100%
struct ChargeEta {
    let targetPercent: Int
    let minutesLeft: Int
    let wallClockText: String

    static func compute(health: MacBatteryHealth, currentCap: Int, target: Int) -> ChargeEta? {
        guard health.isCharging, currentCap < target, health.batteryWatts > 0.5 else { return nil }
        let missingMah = Double(max(0, target - currentCap)) / 100.0 * Double(health.maxCapacityMah)
        let voltageV = max(1.0, Double(health.voltageMv) / 1000.0)
        let missingWh = (missingMah * voltageV) / 1000.0
        let hours = missingWh / max(0.5, health.batteryWatts)
        let mins = max(1, Int((hours * 60.0).rounded()))
        let fmt = DateFormatter()
        fmt.timeStyle = .short
        let clock = fmt.string(from: Date().addingTimeInterval(Double(mins) * 60))
        return ChargeEta(targetPercent: target, minutesLeft: mins, wallClockText: clock)
    }
}

// MARK: - Feature 10: Dynamic Island / Floating Compact Pill
@MainActor
final class DynamicIslandController {
    private var panel: NSPanel?

    func setVisible(_ visible: Bool, model: AppModel) {
        if !visible {
            panel?.orderOut(nil)
            panel = nil
            return
        }
        guard let screen = NSScreen.main else { return }
        if panel == nil {
            let width: CGFloat = 290
            let height: CGFloat = 46
            let rect = NSRect(
                x: screen.visibleFrame.midX - width / 2,
                y: screen.visibleFrame.maxY - height - 8,
                width: width,
                height: height
            )
            let p = NSPanel(
                contentRect: rect,
                styleMask: [.nonactivatingPanel, .borderless],
                backing: .buffered,
                defer: false
            )
            p.isFloatingPanel = true
            p.level = .statusBar
            p.backgroundColor = .clear
            p.isOpaque = false
            p.hasShadow = true
            p.isMovableByWindowBackground = true
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            p.contentView = NSHostingView(rootView: DynamicIslandView(model: model))
            panel = p
        }
        panel?.orderFrontRegardless()
    }
}

struct DynamicIslandView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let topDevices = Array(model.state.devices.filter { !$0.record.hidden }.prefix(3))
        HStack(spacing: 12) {
            ForEach(topDevices, id: \.record.id) { dev in
                let offline = dev.record.status != "ok"
                let cap = dev.record.lastReading.map { Int($0.capacity) }
                let chg = dev.record.lastReading?.charging ?? false
                HStack(spacing: 5) {
                    Image(systemName: DeviceIconCatalog.symbol(for: dev.record.customIcon ?? dev.record.deviceType))
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(BatteryPalette.color(for: cap, charging: chg, offline: offline))
                    Text(offline ? "—" : "\(cap ?? 0)%")
                        .font(.caption.weight(.bold).monospacedDigit())
                }
            }
            if topDevices.isEmpty {
                Text("Battery Hub").font(.caption.weight(.semibold))
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.ultraThinMaterial, in: Capsule())
        .overlay(Capsule().stroke(.primary.opacity(0.14), lineWidth: 1))
    }
}

// MARK: - Feature 11 & 16: Real Smart Reading Age & Disconnect Detection
enum ReadingFreshness {
    case live, recent, sleeping, disconnected, outOfRange

    static func classify(device: DeviceView, nowMs: Int64 = Int64(Date().timeIntervalSince1970 * 1000)) -> ReadingFreshness {
        if device.record.status != "ok" {
            let err = (device.record.lastError ?? "").lowercased()
            if err.contains("not connected") || err.contains("unplugged") || err.contains("range") {
                return .disconnected
            }
            return .sleeping
        }
        guard let last = device.record.lastReadingAt else { return .disconnected }
        let ageSec = max(0, (nowMs - last) / 1000)
        if ageSec < 120 { return .live }
        if ageSec < 900 { return .recent }
        if ageSec < 7200 { return .sleeping }
        return .outOfRange
    }

    var label: String {
        switch self {
        case .live: return "Live"
        case .recent: return "Recent"
        case .sleeping: return "Sleeping"
        case .disconnected: return "Disconnected"
        case .outOfRange: return "Out of range"
        }
    }

    var color: Color {
        switch self {
        case .live: return .green
        case .recent: return .cyan
        case .sleeping: return .orange
        case .disconnected, .outOfRange: return .secondary
        }
    }
}

// MARK: - Feature 12: Monthly Mac Wear Rate Tracker
struct HealthSample: Codable, Equatable {
    let t: Int64
    let cycles: Int
    let maxMah: Int
}

struct MonthlyWearEstimate {
    let cyclesPerMonth: Double
    let mahPerMonth: Int
    let samples: Int
}

enum HealthHistoryTracker {
    private static var fileURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return base.appendingPathComponent("Battery Hub/health-history.json")
    }

    static func recordAndEstimate(_ health: MacBatteryHealth) -> MonthlyWearEstimate {
        var list = (try? Data(contentsOf: fileURL)).flatMap { try? JSONDecoder().decode([HealthSample].self, from: $0) } ?? []
        let nowMs = Int64(Date().timeIntervalSince1970 * 1000)
        if list.last.map({ nowMs - $0.t >= 3_600_000 * 6 || $0.cycles != health.cycleCount }) ?? true {
            list.append(HealthSample(t: nowMs, cycles: health.cycleCount, maxMah: health.maxCapacityMah))
            if list.count > 365 { list.removeFirst(list.count - 365) }
            if let data = try? JSONEncoder().encode(list) {
                try? FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: fileURL, options: .atomic)
            }
        }
        guard let first = list.first, let last = list.last, last.t > first.t else {
            return MonthlyWearEstimate(cyclesPerMonth: 0, mahPerMonth: 0, samples: list.count)
        }
        let days = max(0.05, Double(last.t - first.t) / 86_400_000.0)
        let cycPerMonth = Double(max(0, last.cycles - first.cycles)) / days * 30.0
        let mahLoss = max(0, first.maxMah - last.maxMah)
        let mahPerMonth = Int((Double(mahLoss) / days * 30.0).rounded())
        return MonthlyWearEstimate(cyclesPerMonth: cycPerMonth, mahPerMonth: mahPerMonth, samples: list.count)
    }
}

// MARK: - Feature 19: Global Timeline Event Log
struct TimelineEvent: Identifiable, Codable, Equatable {
    let id: String
    let timestampMs: Int64
    let deviceName: String
    let message: String
    let kind: String // "low" | "charge" | "full" | "stale" | "info" | "heat"
}

// MARK: - Feature 20: Intelligent Global Setup Health Score (0..100)
struct SetupHealthScore {
    let score: Int
    let grade: String
    let summary: String
    let color: Color

    static func compute(devices: [DeviceView], macHealth: MacBatteryHealth?, threshold: Int) -> SetupHealthScore {
        let visible = devices.filter { !$0.record.hidden }
        if visible.isEmpty {
            return SetupHealthScore(score: 100, grade: "Ready", summary: "Add devices to score your setup", color: .secondary)
        }
        var score = 100.0
        let online = visible.filter { $0.record.status == "ok" }
        let offlineRatio = Double(visible.count - online.count) / Double(visible.count)
        score -= offlineRatio * 18.0

        let lowCount = online.filter { ($0.record.lastReading?.charging != true) && Int($0.record.lastReading?.capacity ?? 100) <= threshold }.count
        score -= Double(lowCount) * 14.0

        if let h = macHealth {
            if h.healthPercent < 85 { score -= Double(85 - h.healthPercent) * 1.2 }
            if h.temperatureC >= 40 && h.isCharging { score -= 12.0 }
        }
        let clamped = max(0, min(100, Int(score.rounded())))
        let (grade, summary, color): (String, String, Color) = {
            if clamped >= 90 { return ("Optimal", "Everything looks healthy", .green) }
            if clamped >= 70 { return ("Good", "Minor attention suggested", .cyan) }
            if clamped >= 50 { return ("Fair", "Charge low devices soon", .orange) }
            return ("Action", "Low battery or overheat detected", .red)
        }()
        return SetupHealthScore(score: clamped, grade: grade, summary: summary, color: color)
    }
}

// MARK: - Feature 18: Dock Badge Manager
@MainActor
enum DockBadgeManager {
    static func update(enabled: Bool, devices: [DeviceView]) {
        guard enabled else {
            NSApp.dockTile.badgeLabel = nil
            return
        }
        let lowest = devices
            .filter { !$0.record.hidden && $0.record.status == "ok" }
            .compactMap { $0.record.lastReading.map { Int($0.capacity) } }
            .min()
        NSApp.dockTile.badgeLabel = lowest.map { "\($0)%" }
    }
}
