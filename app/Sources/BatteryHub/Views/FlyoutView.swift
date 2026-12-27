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
                Text(L10n.tr("app_title", lang: lang))
                    .font(.headline)
                Spacer()
                Button {
                    model.refreshAll()
                } label: {
                    Image(systemName: "arrow.clockwise")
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
                            HStack(spacing: 10) {
                                ChargeRingView(
                                    capacity: dev.record.lastReading.map { Int($0.capacity) },
                                    charging: dev.record.lastReading?.charging ?? false,
                                    offline: dev.record.status != "ok",
                                    size: 32,
                                    lineWidth: 3.5,
                                    reduceMotion: true
                                )
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(dev.displayName)
                                        .font(.callout.weight(.medium))
                                        .lineLimit(1)
                                    if let h = dev.estimate.hoursLeft, dev.record.status == "ok" {
                                        Text("\(formatDuration(h)) \(L10n.tr("time_left", lang: lang))")
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                .frame(maxHeight: 260)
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
        .frame(width: 300)
        .environment(\.layoutDirection, model.layoutDirection)
    }
}
