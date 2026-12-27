import Charts
import SwiftUI

struct DeviceDetailView: View {
    let device: DeviceView
    @ObservedObject var model: AppModel

    private var offline: Bool { device.record.status != "ok" }
    private var capacity: Int? { device.record.lastReading.map { Int($0.capacity) } }
    private var charging: Bool { device.record.lastReading?.charging ?? false }
    private var tint: Color { BatteryPalette.color(for: capacity, charging: charging, offline: offline) }
    private var threshold: Int { Int(device.record.alertThreshold ?? model.state.settings.notifyThreshold) }

    private var filteredHistory: [HistoryPoint] {
        let cutoff = Int64((Date().timeIntervalSince1970 - Double(model.detailRangeHours) * 3600) * 1000)
        return device.record.history.filter { $0.t >= cutoff }
    }

    private var minCap: Int? { filteredHistory.map { Int($0.c) }.min() }
    private var maxCap: Int? { filteredHistory.map { Int($0.c) }.max() }
    private var avgCap: Int? {
        guard !filteredHistory.isEmpty else { return nil }
        return filteredHistory.map { Int($0.c) }.reduce(0, +) / filteredHistory.count
    }

    private func relativeTime(_ ms: Int64?) -> String {
        guard let ms else { return "—" }
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let fmt = RelativeDateTimeFormatter()
        fmt.unitsStyle = .abbreviated
        return fmt.localizedString(for: date, relativeTo: Date())
    }

    private func exactTime(_ ms: Int64) -> String {
        let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
        let fmt = DateFormatter()
        fmt.dateStyle = .none
        fmt.timeStyle = .short
        return fmt.string(from: date)
    }

    var body: some View {
        ZStack {
            AmbientBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    // Hero header card
                    HStack(spacing: 20) {
                        ChargeRingView(
                            capacity: capacity,
                            charging: charging,
                            offline: offline,
                            size: 96,
                            lineWidth: 9,
                            reduceMotion: model.state.settings.reduceMotion
                        )
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 8) {
                                Image(systemName: BatteryPalette.symbolName(for: device.record.customIcon ?? device.record.deviceType))
                                    .foregroundStyle(tint)
                                Text(device.displayName)
                                    .font(.title.bold())
                                    .lineLimit(1)
                            }
                            HStack(spacing: 8) {
                                Text(offline ? "Offline" : (charging ? "Charging" : "On battery"))
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(tint.opacity(0.15), in: Capsule())
                                    .foregroundStyle(tint)
                                Text("\(device.record.driverId) · \(device.record.transport)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text("Updated \(relativeTime(device.record.lastReadingAt))")
                                .font(.caption)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                    }
                    .padding(18)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(tint.opacity(0.18), lineWidth: 1)
                    )

                    // Stats grid
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        StatTileView(
                            icon: "flame.fill",
                            title: "Drain rate",
                            value: device.estimate.drainPerHour.map { String(format: "%.1f%%/h", $0) } ?? "—",
                            tint: .orange
                        )
                        StatTileView(
                            icon: "clock.fill",
                            title: "Time left",
                            value: device.estimate.hoursLeft.map { formatDuration($0) } ?? (charging ? "Charging" : "—"),
                            tint: .green
                        )
                        StatTileView(
                            icon: "bolt.circle.fill",
                            title: "Last charged",
                            value: relativeTime(device.estimate.lastChargedAt),
                            tint: .cyan
                        )
                    }

                    // Rich interactive Swift Charts history card
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Label("Battery History", systemImage: "chart.xyaxis.line")
                                .font(.headline)
                            Spacer()
                            if let hovered = model.hoveredHistoryPoint {
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(hovered.ch != 0 ? Color.cyan : tint)
                                        .frame(width: 7, height: 7)
                                    Text("\(hovered.c)% · \(exactTime(hovered.t))")
                                        .font(.caption.weight(.semibold).monospacedDigit())
                                        .foregroundStyle(.primary)
                                }
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .background(.primary.opacity(0.08), in: Capsule())
                            }
                            Picker("Range", selection: $model.detailRangeHours) {
                                Text("6h").tag(6)
                                Text("24h").tag(24)
                                Text("7d").tag(168)
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 150)
                        }

                        // Min / Avg / Max summary badges
                        if let minC = minCap, let avgC = avgCap, let maxC = maxCap {
                            HStack(spacing: 10) {
                                Label("Min \(minC)%", systemImage: "arrow.down.right")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Label("Avg \(avgC)%", systemImage: "equal")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Label("Max \(maxC)%", systemImage: "arrow.up.right")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Text("\(filteredHistory.count) pts")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                            }
                        }

                        if filteredHistory.isEmpty {
                            ContentUnavailableView(
                                "Waiting for first reading…",
                                systemImage: "chart.xyaxis.line",
                                description: Text("Battery readings appear automatically as your device reports.")
                            )
                            .frame(height: 230)
                        } else if filteredHistory.count == 1, let only = filteredHistory.first {
                            // Live baseline preview so a brand-new device already looks rich and informative.
                            let tEnd = Date(timeIntervalSince1970: Double(only.t) / 1000.0)
                            let tStart = tEnd.addingTimeInterval(-3600)
                            Chart {
                                AreaMark(x: .value("Time", tStart), y: .value("Battery", Int(only.c)))
                                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                                AreaMark(x: .value("Time", tEnd), y: .value("Battery", Int(only.c)))
                                    .foregroundStyle(LinearGradient(colors: [tint.opacity(0.24), tint.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                                LineMark(x: .value("Time", tStart), y: .value("Battery", Int(only.c)))
                                    .foregroundStyle(tint.opacity(0.45))
                                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                                LineMark(x: .value("Time", tEnd), y: .value("Battery", Int(only.c)))
                                    .foregroundStyle(tint.opacity(0.45))
                                    .lineStyle(StrokeStyle(lineWidth: 2, dash: [4, 4]))
                                PointMark(x: .value("Time", tEnd), y: .value("Battery", Int(only.c)))
                                    .symbolSize(60)
                                    .foregroundStyle(tint)
                                    .annotation(position: .top) {
                                        Text("\(only.c)% · Live")
                                            .font(.caption2.weight(.semibold))
                                            .foregroundStyle(tint)
                                    }
                                RuleMark(y: .value("Threshold", threshold))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                                    .foregroundStyle(Color.red.opacity(0.5))
                            }
                            .chartYScale(domain: 0...100)
                            .chartYAxis {
                                AxisMarks(values: [0, 25, 50, 75, 100]) { val in
                                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                    AxisValueLabel {
                                        if let v = val.as(Int.self) {
                                            Text("\(v)%").font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .frame(height: 230)
                        } else {
                            Chart {
                                ForEach(filteredHistory, id: \.t) { pt in
                                    let date = Date(timeIntervalSince1970: Double(pt.t) / 1000.0)
                                    AreaMark(
                                        x: .value("Time", date),
                                        y: .value("Battery", Int(pt.c))
                                    )
                                    .foregroundStyle(
                                        LinearGradient(
                                            colors: [tint.opacity(0.34), tint.opacity(0.02)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        )
                                    )
                                    .interpolationMethod(.catmullRom)

                                    LineMark(
                                        x: .value("Time", date),
                                        y: .value("Battery", Int(pt.c))
                                    )
                                    .foregroundStyle(pt.ch != 0 ? Color.cyan : tint)
                                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                    .interpolationMethod(.catmullRom)

                                    if filteredHistory.count <= 32 {
                                        PointMark(
                                            x: .value("Time", date),
                                            y: .value("Battery", Int(pt.c))
                                        )
                                        .symbolSize(26)
                                        .foregroundStyle(pt.ch != 0 ? Color.cyan : tint)
                                    }
                                }

                                if let hovered = model.hoveredHistoryPoint {
                                    let hDate = Date(timeIntervalSince1970: Double(hovered.t) / 1000.0)
                                    RuleMark(x: .value("Hover", hDate))
                                        .foregroundStyle(.primary.opacity(0.25))
                                        .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                                    PointMark(x: .value("Hover", hDate), y: .value("Battery", Int(hovered.c)))
                                        .symbolSize(70)
                                        .foregroundStyle(hovered.ch != 0 ? Color.cyan : tint)
                                }

                                RuleMark(y: .value("Threshold", threshold))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [5, 5]))
                                    .foregroundStyle(Color.red.opacity(0.55))
                                    .annotation(position: .top, alignment: .trailing) {
                                        Text("Alert \(threshold)%")
                                            .font(.caption2.weight(.medium))
                                            .foregroundStyle(.red.opacity(0.85))
                                    }
                            }
                            .chartYScale(domain: 0...100)
                            .chartYAxis {
                                AxisMarks(values: [0, 25, 50, 75, 100]) { val in
                                    AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                                    AxisValueLabel {
                                        if let v = val.as(Int.self) {
                                            Text("\(v)%").font(.caption2).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            }
                            .chartOverlay { proxy in
                                GeometryReader { _ in
                                    Rectangle()
                                        .fill(.clear)
                                        .contentShape(Rectangle())
                                        .onContinuousHover { phase in
                                            switch phase {
                                            case .active(let loc):
                                                if let date: Date = proxy.value(atX: loc.x) {
                                                    let targetMs = Int64(date.timeIntervalSince1970 * 1000)
                                                    model.hoveredHistoryPoint = filteredHistory.min(by: {
                                                        abs($0.t - targetMs) < abs($1.t - targetMs)
                                                    })
                                                }
                                            case .ended:
                                                model.hoveredHistoryPoint = nil
                                            }
                                        }
                                }
                            }
                            .frame(height: 230)
                        }
                    }
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(.primary.opacity(0.06), lineWidth: 1)
                    )

                    // MacBook Health Dashboard + Live Power Flow + Top Energy Apps (Juicy-style)
                    if device.record.deviceType == "laptop", let health = model.macHealth {
                        if let cap = capacity, health.isCharging {
                            let eta80 = ChargeEta.compute(health: health, currentCap: cap, target: 80)
                            let eta100 = ChargeEta.compute(health: health, currentCap: cap, target: 100)
                            if eta80 != nil || eta100 != nil {
                                HStack(spacing: 12) {
                                    if let e80 = eta80 {
                                        StatTileView(icon: "battery.75", title: "80% target", value: "\(e80.minutesLeft)m (~\(e80.wallClockText))", tint: .cyan)
                                    }
                                    if let e100 = eta100 {
                                        StatTileView(icon: "battery.100.bolt", title: "100% full", value: "\(e100.minutesLeft)m (~\(e100.wallClockText))", tint: .green)
                                    }
                                }
                            }
                        }
                        if let wear = model.wearEstimate {
                            HStack(spacing: 12) {
                                StatTileView(icon: "calendar", title: "Monthly wear", value: String(format: "%.1f cyc/mo", wear.cyclesPerMonth), tint: .orange)
                                StatTileView(icon: "chart.line.downtrend.xyaxis", title: "Est. mAh loss", value: "\(wear.mahPerMonth) mAh/mo", tint: .red)
                            }
                        }
                        MacPowerHealthView(health: health, energyApps: model.energyApps)
                    }

                    // Feature 1: AirPods L/R/Case detail
                    if let tri = model.airPodsTri[device.record.product.lowercased()] {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("AirPods Breakdown", systemImage: "airpodspro").font(.headline)
                            AirPodsBreakdownView(tri: tri)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }

                    // Feature 5: Fast Local AI Battery Forecast
                    if let forecast = SmartForecast.compute(history: device.record.history, currentCap: capacity, charging: charging) {
                        HStack(spacing: 14) {
                            Image(systemName: forecast.isAnomaly ? "exclamationmark.triangle.fill" : "sparkles")
                                .font(.title2)
                                .foregroundStyle(forecast.isAnomaly ? .red : model.accentTheme.color)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(forecast.isAnomaly ? "Unusual Drain Detected" : "Smart Forecast (\(forecast.confidenceLabel))")
                                    .font(.callout.weight(.semibold))
                                Text(forecast.holdsAllDay
                                     ? "Holds all day · Est. empty around \(forecast.emptyAtText) (\(String(format: "%.1f%%/h", forecast.drainPerHour)))"
                                     : "Est. empty around \(forecast.emptyAtText) · \(String(format: "%.1f%%/h", forecast.drainPerHour))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(14)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke((forecast.isAnomaly ? Color.red : model.accentTheme.color).opacity(0.28), lineWidth: 1))
                    }

                    // Feature 7: 28-Day Charge Heatmap
                    ChargeHeatmapView(history: device.record.history, tint: model.accentTheme.color)

                    // Per-device alert override
                    VStack(alignment: .leading, spacing: 12) {
                        Label("Alert Settings", systemImage: "bell.badge.fill")
                            .font(.headline)
                        Stepper("Low-battery threshold: \(threshold)%", value: Binding(
                            get: { threshold },
                            set: { newVal in
                                model.engine.setDeviceAlertOverride(
                                    id: device.record.id,
                                    threshold: UInt8(max(5, min(50, newVal))),
                                    staleOverride: device.record.staleAlertOverride
                                )
                            }
                        ), in: 5...50, step: 5)
                    }
                    .padding(16)
                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(.primary.opacity(0.06), lineWidth: 1)
                    )
                }
                .padding(20)
            }
        }
        .navigationTitle(device.displayName)
        .onDisappear { model.hoveredHistoryPoint = nil }
    }
}
