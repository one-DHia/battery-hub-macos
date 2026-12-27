import SwiftUI

struct ChargeRingView: View {
    let capacity: Int?
    let charging: Bool
    let offline: Bool
    let size: CGFloat
    let lineWidth: CGFloat
    let reduceMotion: Bool

    private var color: Color {
        if offline || capacity == nil { return .secondary }
        if charging { return .green }
        let c = capacity ?? 0
        if c <= 20 { return .red }
        if c <= 40 { return .orange }
        return .green
    }

    private var progress: Double {
        guard let capacity, !offline else { return 0 }
        return Double(max(0, min(100, capacity))) / 100.0
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.18), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(color, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.35), value: progress)
            if charging && !offline {
                Image(systemName: "bolt.fill")
                    .font(.system(size: size * 0.28, weight: .bold))
                    .foregroundStyle(.green)
            } else if let capacity, !offline {
                Text("\(capacity)")
                    .font(.system(size: size * 0.28, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            } else {
                Text("—")
                    .font(.system(size: size * 0.28, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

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

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: compact ? 10 : 14) {
                ChargeRingView(
                    capacity: capacity,
                    charging: charging,
                    offline: offline,
                    size: compact ? 42 : 56,
                    lineWidth: compact ? 4.5 : 5.5,
                    reduceMotion: reduceMotion
                )

                VStack(alignment: .leading, spacing: compact ? 2 : 4) {
                    HStack(spacing: 6) {
                        Image(systemName: symbolName(device.record.customIcon ?? device.record.deviceType))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(device.displayName)
                            .font(compact ? .callout.weight(.medium) : .headline)
                            .lineLimit(1)
                    }

                    if offline {
                        Text(device.record.lastError ?? L10n.tr("offline", lang: lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else if charging {
                        Text(L10n.tr("charging", lang: lang))
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else if let hours = device.estimate.hoursLeft {
                        Text("\(formatDuration(hours)) \(L10n.tr("time_left", lang: lang))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(device.record.transport.uppercased())
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(compact ? 10 : 14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .stroke(.primary.opacity(0.06), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button(L10n.tr("rename", lang: lang), action: onRequestRename)
            Button(device.record.hidden ? L10n.tr("unhide", lang: lang) : L10n.tr("hide", lang: lang), action: onHide)
            Divider()
            Button(L10n.tr("remove", lang: lang), role: .destructive, action: onRemove)
        }
    }

    private func symbolName(_ type: String?) -> String {
        switch type {
        case "mouse": return "computermouse.fill"
        case "keyboard": return "keyboard.fill"
        case "headset": return "headphones"
        case "controller": return "gamecontroller.fill"
        case "laptop": return "laptopcomputer"
        case "tablet": return "pencil.and.outline"
        default: return "battery.100"
        }
    }
}
