import SwiftUI
import WidgetKit

struct BatteryEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot
}

struct BatteryTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> BatteryEntry {
        BatteryEntry(date: .now, snapshot: WidgetSnapshot(updated_at_ms: 0, devices: [
            WidgetDeviceEntry(id: "demo", name: "Wireless Mouse", device_type: "mouse", capacity: 78, charging: false, online: true, hours_left: 48, last_reading_at: nil)
        ]))
    }

    func getSnapshot(in context: Context, completion: @escaping (BatteryEntry) -> Void) {
        completion(BatteryEntry(date: .now, snapshot: WidgetSnapshot.load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BatteryEntry>) -> Void) {
        let entry = BatteryEntry(date: .now, snapshot: WidgetSnapshot.load())
        let next = Calendar.current.date(byAdding: .minute, value: 15, to: .now) ?? .now.addingTimeInterval(900)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }
}

struct BatteryWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BatteryEntry

    private var limit: Int {
        switch family {
        case .systemSmall: return 1
        case .systemMedium: return 4
        case .systemLarge: return 8
        default: return 4
        }
    }

    var body: some View {
        let shown = Array(entry.snapshot.devices.prefix(limit))
        Group {
            if shown.isEmpty {
                VStack(spacing: 6) {
                    Image(systemName: "battery.100").font(.title2).foregroundStyle(.secondary)
                    Text("Battery Hub").font(.caption.weight(.semibold))
                    Text("No devices yet").font(.caption2).foregroundStyle(.secondary)
                }
            } else if family == .systemSmall, let dev = shown.first {
                VStack(spacing: 8) {
                    widgetRing(dev, size: 62)
                    Text(dev.name).font(.caption.weight(.semibold)).lineLimit(1)
                }
                .widgetURL(URL(string: "batteryhub://device/\(dev.id)"))
            } else {
                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    ForEach(shown) { dev in
                        Link(destination: URL(string: "batteryhub://device/\(dev.id)")!) {
                            HStack(spacing: 8) {
                                widgetRing(dev, size: 34)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(dev.name).font(.caption.weight(.medium)).lineLimit(1)
                                    Text(dev.charging ? "Charging" : (dev.online ? "\(dev.capacity ?? 0)%" : "Offline"))
                                        .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                            }
                        }
                    }
                }
            }
        }
        .containerBackground(.fill.tertiary, for: .widget)
    }

    private func widgetRing(_ dev: WidgetDeviceEntry, size: CGFloat) -> some View {
        let cap = dev.capacity ?? 0
        let color: Color = !dev.online ? .secondary : (dev.charging ? .green : (cap <= 20 ? .red : (cap <= 40 ? .orange : .green)))
        return ZStack {
            Circle().stroke(color.opacity(0.2), lineWidth: 4)
            Circle()
                .trim(from: 0, to: dev.online ? Double(cap) / 100.0 : 0)
                .stroke(color, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                .rotationEffect(.degrees(-90))
            if dev.charging {
                Image(systemName: "bolt.fill").font(.system(size: size * 0.28)).foregroundStyle(.green)
            } else {
                Text(dev.online ? "\(cap)" : "—").font(.system(size: size * 0.28, weight: .semibold, design: .rounded))
            }
        }
        .frame(width: size, height: size)
    }
}

@main
struct BatteryHubWidget: Widget {
    let kind: String = "BatteryHubWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: BatteryTimelineProvider()) { entry in
            BatteryWidgetView(entry: entry)
        }
        .configurationDisplayName("Battery Hub")
        .description("Live battery levels for your wireless mice, keyboards, headsets, and controllers.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}
