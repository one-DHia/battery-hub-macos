import SwiftUI

struct DeviceCardView: View {
    let device: DeviceView
    let compact: Bool
    let reduceMotion: Bool
    let lang: String
    let airPodsTri: AirPodsTriBattery?
    let onTap: () -> Void
    let onRequestRename: () -> Void
    let onRequestIcon: () -> Void
    let onHide: () -> Void
    let onRemove: () -> Void

    private var offline: Bool { device.record.status != "ok" }
    private var capacity: Int? { device.record.lastReading.map { Int($0.capacity) } }
    private var charging: Bool { device.record.lastReading?.charging ?? false }
    private var tint: Color { BatteryPalette.color(for: capacity, charging: charging, offline: offline) }
    private var fillFraction: CGFloat {
        guard let capacity, !offline else { return 0 }
        return CGFloat(max(0, min(100, capacity))) / 100.0
    }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: compact ? 7 : 11) {
                HStack(spacing: compact ? 10 : 14) {
                    ChargeRingView(
                        capacity: capacity,
                        charging: charging,
                        offline: offline,
                        size: compact ? 44 : 58,
                        lineWidth: compact ? 4.5 : 5.5,
                        reduceMotion: reduceMotion
                    )

                    VStack(alignment: .leading, spacing: compact ? 2 : 5) {
                        HStack(spacing: 6) {
                            Image(systemName: DeviceIconCatalog.symbol(for: device.record.customIcon ?? device.record.deviceType))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint)
                            Text(device.displayName)
                                .font(compact ? .callout.weight(.semibold) : .headline)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                            let fresh = ReadingFreshness.classify(device: device)
                            Circle()
                                .fill(fresh.color)
                                .frame(width: 6, height: 6)
                                .help(fresh.label)
                        }

                        if offline {
                            let msg = (device.record.lastError ?? "").lowercased().contains("not permitted")
                                ? "Needs Input Monitoring"
                                : (device.record.lastError ?? L10n.tr("offline", lang: lang))
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        } else if charging {
                            Label(L10n.tr("charging", lang: lang), systemImage: "bolt.fill")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 2)
                                .background(Color.green.opacity(0.14), in: Capsule())
                                .foregroundStyle(.green)
                        } else if let hours = device.estimate.hoursLeft {
                            Label("\(formatDuration(hours)) \(L10n.tr("time_left", lang: lang))", systemImage: "clock")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(device.record.transport.uppercased())
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(tint.opacity(0.12), in: Capsule())
                                .foregroundStyle(tint.opacity(0.95))
                        }
                    }
                    Spacer(minLength: 0)
                }

                if !compact && !offline {
                    if let tri = airPodsTri {
                        AirPodsBreakdownView(tri: tri)
                    } else if device.record.history.count >= 2 {
                        SparklineChartView(history: device.record.history, tint: tint)
                    } else if capacity != nil {
                        GeometryReader { geo in
                            ZStack(alignment: .leading) {
                                Capsule().fill(tint.opacity(0.14))
                                Capsule()
                                    .fill(BatteryPalette.gradient(for: capacity, charging: charging, offline: offline))
                                    .frame(width: max(8, geo.size.width * fillFraction))
                            }
                        }
                        .frame(height: 5)
                    }
                }
            }
            .padding(compact ? 11 : 14)
            .background(
                ZStack {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(.regularMaterial)
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [tint.opacity(offline ? 0.0 : 0.10), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(
                        LinearGradient(
                            colors: [
                                offline ? Color.primary.opacity(0.08) : tint.opacity(0.32),
                                Color.primary.opacity(0.05)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
            )
            .shadow(color: offline ? .black.opacity(0.06) : tint.opacity(0.10), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(L10n.tr("rename", lang: lang), action: onRequestRename)
            Button("Choose Icon (20)…", action: onRequestIcon)
            Button(device.record.hidden ? L10n.tr("unhide", lang: lang) : L10n.tr("hide", lang: lang), action: onHide)
            Divider()
            Button(L10n.tr("remove", lang: lang), role: .destructive, action: onRemove)
        }
    }
}
