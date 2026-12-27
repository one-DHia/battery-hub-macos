import SwiftUI

/// Juicy-style MacBook Health Dashboard + Live Power Flow + Top Energy-Draining Apps.
struct MacPowerHealthView: View {
    let health: MacBatteryHealth
    let energyApps: [AppEnergyEntry]

    private var healthColor: Color {
        if health.healthPercent >= 85 { return .green }
        if health.healthPercent >= 80 { return .orange }
        return .red
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Live Power Flow Diagram
            VStack(alignment: .leading, spacing: 10) {
                Label("Live Power Flow", systemImage: "bolt.horizontal.fill")
                    .font(.headline)

                HStack(spacing: 8) {
                    flowNode(
                        icon: "powerplug.fill",
                        label: "Adapter",
                        value: health.externalConnected ? "\(health.adapterWatts) W" : "Unplugged",
                        tint: health.externalConnected ? .cyan : .secondary
                    )
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(health.externalConnected ? .cyan : .secondary.opacity(0.4))
                    flowNode(
                        icon: health.isCharging ? "battery.100.bolt" : "battery.75",
                        label: health.isCharging ? "Charging" : "Battery",
                        value: String(format: "%+.1f W", health.batteryWatts),
                        tint: health.isCharging ? .green : .orange
                    )
                    Image(systemName: "arrow.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.green)
                    flowNode(
                        icon: "laptopcomputer",
                        label: "Mac",
                        value: String(format: "%.1f W", health.systemWatts),
                        tint: .blue
                    )
                }
            }
            .padding(14)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.primary.opacity(0.06), lineWidth: 1))

            // Health Diagnostics Grid
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                StatTileView(
                    icon: "heart.fill",
                    title: "Health (\(health.conditionLabel))",
                    value: "\(health.healthPercent)%",
                    tint: healthColor
                )
                StatTileView(
                    icon: "arrow.triangle.2.circlepath",
                    title: "Cycle count",
                    value: "\(health.cycleCount)",
                    tint: .blue
                )
                StatTileView(
                    icon: "thermometer.medium",
                    title: "Temperature",
                    value: String(format: "%.1f °C", health.temperatureC),
                    tint: health.temperatureC > 40 ? .red : .orange
                )
                StatTileView(
                    icon: "bolt.fill",
                    title: "Voltage",
                    value: String(format: "%.2f V", Double(health.voltageMv) / 1000.0),
                    tint: .cyan
                )
                StatTileView(
                    icon: "gauge.with.dots.needle.67percent",
                    title: "Max capacity",
                    value: "\(health.maxCapacityMah) mAh",
                    tint: .green
                )
                StatTileView(
                    icon: "slider.horizontal.3",
                    title: "Design cap",
                    value: "\(health.designCapacityMah) mAh",
                    tint: .secondary
                )
            }

            // Top Energy-Draining Apps
            if !energyApps.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Top Energy Apps (Live)", systemImage: "flame.fill")
                        .font(.headline)
                    let maxCpu = max(1.0, energyApps.map(\.cpuPercent).max() ?? 1.0)
                    ForEach(energyApps) { app in
                        HStack(spacing: 10) {
                            if let icon = app.icon {
                                Image(nsImage: icon)
                                    .resizable()
                                    .frame(width: 20, height: 20)
                                    .clipShape(RoundedRectangle(cornerRadius: 4))
                            } else {
                                Image(systemName: "app.fill")
                                    .frame(width: 20, height: 20)
                                    .foregroundStyle(.secondary)
                            }
                            Text(app.name)
                                .font(.callout)
                                .lineLimit(1)
                            Spacer()
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.orange.opacity(0.15))
                                    Capsule()
                                        .fill(LinearGradient(colors: [.orange, .red], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: max(6, geo.size.width * CGFloat(app.cpuPercent / maxCpu)))
                                }
                            }
                            .frame(width: 90, height: 6)
                            Text(String(format: "%.1f%%", app.cpuPercent))
                                .font(.caption.weight(.semibold).monospacedDigit())
                                .frame(width: 46, alignment: .trailing)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding(14)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.primary.opacity(0.06), lineWidth: 1))
            }
        }
    }

    private func flowNode(icon: String, label: String, value: String, tint: Color) -> some View {
        VStack(spacing: 4) {
            Image(systemName: icon)
                .font(.title3)
                .foregroundStyle(tint)
            Text(value)
                .font(.caption.weight(.bold).monospacedDigit())
                .lineLimit(1)
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(tint.opacity(0.09), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}
