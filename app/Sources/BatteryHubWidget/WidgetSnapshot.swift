import Foundation

struct WidgetDeviceEntry: Codable, Identifiable {
    let id: String
    let name: String
    let device_type: String
    let capacity: Int?
    let charging: Bool
    let online: Bool
    let hours_left: Double?
    let last_reading_at: Int64?
}

struct WidgetSnapshot: Codable {
    let updated_at_ms: Int64
    let devices: [WidgetDeviceEntry]

    static func load() -> WidgetSnapshot {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        let url = base?.appendingPathComponent("Battery Hub/widget-snapshot.json")
        guard let url,
              let data = try? Data(contentsOf: url),
              let snap = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else {
            return WidgetSnapshot(updated_at_ms: 0, devices: [])
        }
        return snap
    }
}
