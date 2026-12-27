import AppKit
import Foundation
import IOKit

struct MacBatteryHealth: Equatable {
    let healthPercent: Int
    let cycleCount: Int
    let designCapacityMah: Int
    let maxCapacityMah: Int
    let currentCapacityMah: Int
    let temperatureC: Double
    let voltageMv: Int
    let amperageMa: Int
    let isCharging: Bool
    let externalConnected: Bool
    let adapterWatts: Int
    let batteryWatts: Double
    let systemWatts: Double
    let timeRemainingMin: Int?

    var conditionLabel: String {
        if healthPercent >= 85 { return "Excellent" }
        if healthPercent >= 80 { return "Good" }
        return "Service Recommended"
    }

    static func read() -> MacBatteryHealth? {
        let matching = IOServiceMatching("AppleSmartBattery")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, matching)
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        var propsRef: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &propsRef, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let props = propsRef?.takeRetainedValue() as? [String: Any] else {
            return nil
        }

        let cycleCount = (props["CycleCount"] as? Int) ?? 0
        let designCap = max(1, (props["DesignCapacity"] as? Int) ?? 1)
        let rawMaxCap = (props["NominalChargeCapacity"] as? Int) ?? (props["AppleRawMaxCapacity"] as? Int) ?? (props["MaxCapacity"] as? Int) ?? designCap
        // Normalize if MaxCapacity came back as a 0..100 percentage instead of mAh
        let maxCapMah = rawMaxCap <= 100 ? Int((Double(rawMaxCap) / 100.0) * Double(designCap)) : rawMaxCap
        let currentCap = (props["AppleRawCurrentCapacity"] as? Int) ?? (props["CurrentCapacity"] as? Int) ?? 0
        let healthPct = max(0, min(100, Int((Double(maxCapMah) / Double(designCap)) * 100.0)))

        let rawTemp = (props["Temperature"] as? Int) ?? 0
        let tempC = rawTemp > 100 ? Double(rawTemp) / 100.0 : Double(rawTemp)
        let voltageMv = (props["Voltage"] as? Int) ?? 0
        let amperageMa = (props["InstantAmperage"] as? Int) ?? (props["Amperage"] as? Int) ?? 0
        let isCharging = (props["IsCharging"] as? Bool) ?? false
        let extConnected = (props["ExternalConnected"] as? Bool) ?? false

        var adapterWatts = 0
        if let adapter = props["AdapterDetails"] as? [String: Any],
           let watts = adapter["Watts"] as? Int {
            adapterWatts = watts
        }

        let batteryWatts = (Double(voltageMv) * Double(amperageMa)) / 1_000_000.0
        let absBattW = abs(batteryWatts)
        let systemWatts: Double = extConnected ? max(0, Double(adapterWatts) - max(0, batteryWatts)) : absBattW
        let timeMin: Int? = {
            if let t = props["TimeRemaining"] as? Int, t > 0 && t < 6000 { return t }
            return nil
        }()

        return MacBatteryHealth(
            healthPercent: healthPct,
            cycleCount: cycleCount,
            designCapacityMah: designCap,
            maxCapacityMah: maxCapMah,
            currentCapacityMah: currentCap,
            temperatureC: tempC,
            voltageMv: voltageMv,
            amperageMa: amperageMa,
            isCharging: isCharging,
            externalConnected: extConnected,
            adapterWatts: adapterWatts,
            batteryWatts: batteryWatts,
            systemWatts: systemWatts,
            timeRemainingMin: timeMin
        )
    }
}

struct AppEnergyEntry: Identifiable, Equatable {
    let id: String
    let name: String
    let cpuPercent: Double
    let icon: NSImage?
}

enum EnergyInsights {
    /// Reads live top CPU/energy apps without root privileges using `ps`.
    static func topApps(limit: Int = 6) -> [AppEnergyEntry] {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/ps")
        proc.arguments = ["-axro", "pid,%cpu,comm"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = Pipe()
        do {
            try proc.run()
            proc.waitUntilExit()
        } catch {
            return []
        }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        guard let output = String(data: data, encoding: .utf8) else { return [] }

        let runningByPid = Dictionary(
            NSWorkspace.shared.runningApplications.map { ($0.processIdentifier, $0) },
            uniquingKeysWith: { a, _ in a }
        )

        var grouped: [String: (cpu: Double, icon: NSImage?)] = [:]
        for line in output.split(separator: "\n").dropFirst() {
            let parts = line.trimmingCharacters(in: .whitespaces).split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
            guard parts.count >= 3,
                  let pid = Int32(parts[0]),
                  let cpu = Double(parts[1]),
                  cpu >= 0.2 else {
                continue
            }
            let rawName = String(parts[2]).split(separator: "/").last.map(String.init) ?? String(parts[2])
            let app = runningByPid[pid]
            let displayName = app?.localizedName ?? rawName
            let existing = grouped[displayName]
            grouped[displayName] = (cpu: (existing?.cpu ?? 0) + cpu, icon: existing?.icon ?? app?.icon)
        }

        return grouped
            .map { AppEnergyEntry(id: $0.key, name: $0.key, cpuPercent: $0.value.cpu, icon: $0.value.icon) }
            .sorted { $0.cpuPercent > $1.cpuPercent }
            .prefix(limit)
            .map { $0 }
    }
}
