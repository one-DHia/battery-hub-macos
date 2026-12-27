import Charts
import SwiftUI

struct DeviceDetailView: View {
    let device: DeviceView
    @ObservedObject var model: AppModel

    private var filteredHistory: [HistoryPoint] {
        let cutoff = Int64((Date().timeIntervalSince1970 - Double(model.detailRangeHours) * 3600) * 1000)
        return device.record.history.filter { $0.t >= cutoff }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(spacing: 18) {
                    ChargeRingView(
                        capacity: device.record.lastReading.map { Int($0.capacity) },
                        charging: device.record.lastReading?.charging ?? false,
                        offline: device.record.status != "ok",
                        size: 84,
                        lineWidth: 8,
                        reduceMotion: model.state.settings.reduceMotion
                    )
                    VStack(alignment: .leading, spacing: 6) {
                        Text(device.displayName)
                            .font(.title.bold())
                        Text("\(device.record.driverId) · \(device.record.transport)")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                        if let rate = device.estimate.drainPerHour {
                            Text(String(format: "%.1f%% / h", rate))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("History")
                            .font(.headline)
                        Spacer()
                        Picker("Range", selection: $model.detailRangeHours) {
                            Text("24h").tag(24)
                            Text("7d").tag(168)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 120)
                    }

                    if filteredHistory.count < 2 {
                        ContentUnavailableView(
                            "Not enough history yet",
                            systemImage: "chart.xyaxis.line",
                            description: Text("History builds up automatically as readings arrive.")
                        )
                        .frame(height: 180)
                    } else {
                        Chart(filteredHistory, id: \.t) { pt in
                            let date = Date(timeIntervalSince1970: Double(pt.t) / 1000.0)
                            AreaMark(x: .value("Time", date), y: .value("Battery", Int(pt.c)))
                                .foregroundStyle(Color.green.opacity(0.18))
                            LineMark(x: .value("Time", date), y: .value("Battery", Int(pt.c)))
                                .foregroundStyle(pt.ch != 0 ? .blue : .green)
                                .lineStyle(StrokeStyle(lineWidth: 2))
                        }
                        .chartYScale(domain: 0...100)
                        .frame(height: 200)
                    }
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                VStack(alignment: .leading, spacing: 12) {
                    Text("Alerts Override")
                        .font(.headline)
                    let currentThreshold = Int(device.record.alertThreshold ?? model.state.settings.notifyThreshold)
                    Stepper("Low-battery threshold: \(currentThreshold)%", value: Binding(
                        get: { currentThreshold },
                        set: { newVal in
                            model.engine.setDeviceAlertOverride(
                                id: device.record.id,
                                threshold: UInt8(max(5, min(50, newVal))),
                                staleOverride: device.record.staleAlertOverride
                            )
                        }
                    ), in: 5...50, step: 5)
                }
                .padding()
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .padding(20)
        }
        .navigationTitle(device.displayName)
    }
}
