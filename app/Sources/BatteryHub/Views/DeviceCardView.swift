import SwiftUI

struct DeviceCardView: View {
    let device: DeviceView
    let compact: Bool
    let reduceMotion: Bool
    let lang: String
    let onTap: () -> Void
    let onRequestRename: () -> Void
    let onHide: () -> Void
    let onRemove: () -> Void

    private var offline: Bool { device.record.status != "ok" }
    private var capacity: Int? { device.record.lastReading.map { Int($0.capacity) } }
    private var charging: Bool { device.record.lastReading?.charging ?? false }
    private var tint: Color { BatteryPalette.color(for: capacity, charging: charging, offline: offline) }

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: compact ? 6 : 10) {
                HStack(spacing: compact ? 10 : 14) {
                    ChargeRingView(
                        capacity: capacity,
                        charging: charging,
                        offline: offline,
                        size: compact ? 44 : 58,
                        lineWidth: compact ? 4.5 : 5.5,
                        reduceMotion: reduceMotion
                    )

                    VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                        HStack(spacing: 6) {
                            Image(systemName: BatteryPalette.symbolName(for: device.record.customIcon ?? device.record.deviceType))
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(tint.opacity(0.9))
                            Text(device.displayName)
                                .font(compact ? .callout.weight(.semibold) : .headline)
                                .lineLimit(1)
                        }

                        if offline {
                            let msg = (device.record.lastError ?? "").lowercased().contains("not permitted")
                                ? "Needs Input Monitoring permission"
                                : (device.record.lastError ?? L10n.tr("offline", lang: lang))
                            Text(msg)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else if charging {
                            Label(L10n.tr("charging", lang: lang), systemImage: "bolt.fill")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(.green)
                        } else if let hours = device.estimate.hoursLeft {
                            Label("\(formatDuration(hours)) \(L10n.tr("time_left", lang: lang))", systemImage: "clock")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } else {
                            Text(device.record.transport.uppercased())
                                .font(.caption2.weight(.medium))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(.primary.opacity(0.06), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer(minLength: 0)
                }

                if !compact && device.record.history.count >= 2 && !offline {
                    SparklineChartView(history: device.record.history, tint: tint)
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
                                colors: [tint.opacity(offline ? 0.0 : 0.07), Color.clear],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                        )
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(offline ? Color.primary.opacity(0.06) : tint.opacity(0.18), lineWidth: 1)
            )
            .shadow(color: .black.opacity(0.08), radius: 8, y: 3)
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(L10n.tr("rename", lang: lang), action: onRequestRename)
            Button(device.record.hidden ? L10n.tr("unhide", lang: lang) : L10n.tr("hide", lang: lang), action: onHide)
            Divider()
            Button(L10n.tr("remove", lang: lang), role: .destructive, action: onRemove)
        }
    }
}
