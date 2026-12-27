import AppKit
import SwiftUI

struct FlyoutView: View {
    @ObservedObject var model: AppModel
    let openDashboard: () -> Void

    private var visible: [DeviceView] {
        model.state.devices.filter { !$0.record.hidden }
    }

    var body: some View {
        let lang = model.state.settings.language
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "bolt.batteryblock.fill")
                    .foregroundStyle(.green)
                Text(L10n.tr("app_title", lang: lang))
                    .font(.headline)
                Spacer()
                Button {
                    model.refreshAll()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.callout)
                }
                .buttonStyle(.borderless)
            }

            Divider()

            if visible.isEmpty {
                Text(L10n.tr("no_devices", lang: lang))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                ScrollView {
                    VStack(spacing: 8) {
                        ForEach(visible, id: \.record.id) { dev in
                            let offline = dev.record.status != "ok"
                            let cap = dev.record.lastReading.map { Int($0.capacity) }
                            let charging = dev.record.lastReading?.charging ?? false
                            let tint = BatteryPalette.color(for: cap, charging: charging, offline: offline)

                            HStack(spacing: 10) {
                                ChargeRingView(
                                    capacity: cap,
                                    charging: charging,
                                    offline: offline,
                                    size: 34,
                                    lineWidth: 3.5,
                                    reduceMotion: true
                                )
                                VStack(alignment: .leading, spacing: 3) {
                                    HStack {
                                        Text(dev.displayName)
                                            .font(.callout.weight(.semibold))
                                            .lineLimit(1)
                                        Spacer()
                                        if let cap, !offline {
                                            Text("\(cap)%")
                                                .font(.caption.weight(.bold).monospacedDigit())
                                                .foregroundStyle(tint)
                                        }
                                    }
                                    GeometryReader { geo in
                                        ZStack(alignment: .leading) {
                                            Capsule().fill(tint.opacity(0.16))
                                            Capsule()
                                                .fill(BatteryPalette.gradient(for: cap, charging: charging, offline: offline))
                                                .frame(width: offline ? 0 : geo.size.width * CGFloat(cap ?? 0) / 100.0)
                                        }
                                    }
                                    .frame(height: 5)
                                    if let h = dev.estimate.hoursLeft, !offline, !charging {
                                        Text("\(formatDuration(h)) \(L10n.tr("time_left", lang: lang))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    } else if charging && !offline {
                                        Text(L10n.tr("charging", lang: lang))
                                            .font(.caption2)
                                            .foregroundStyle(.green)
                                    }
                                }
                            }
                            .padding(8)
                            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }
                .frame(maxHeight: 280)
            }

            Divider()

            HStack {
                Button(L10n.tr("open_dashboard", lang: lang), action: openDashboard)
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                Spacer()
                Button(L10n.tr("quit", lang: lang)) {
                    NSApp.terminate(nil)
                }
                .controlSize(.small)
            }
        }
        .padding(14)
        .frame(width: 320)
        .environment(\.layoutDirection, model.layoutDirection)
    }
}
