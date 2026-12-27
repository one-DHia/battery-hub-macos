import Charts
import SwiftUI

enum BatteryPalette {
    static func color(for capacity: Int?, charging: Bool, offline: Bool) -> Color {
        if offline || capacity == nil { return .secondary }
        if charging { return Color(red: 0.19, green: 0.82, blue: 0.35) }
        let c = capacity ?? 0
        if c <= 20 { return Color(red: 1.0, green: 0.27, blue: 0.23) }
        if c <= 40 { return Color(red: 1.0, green: 0.62, blue: 0.04) }
        return Color(red: 0.19, green: 0.82, blue: 0.35)
    }

    static func gradient(for capacity: Int?, charging: Bool, offline: Bool) -> LinearGradient {
        if offline || capacity == nil {
            return LinearGradient(colors: [.secondary.opacity(0.6), .secondary.opacity(0.35)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        if charging {
            return LinearGradient(colors: [Color(red: 0.20, green: 0.90, blue: 0.55), Color(red: 0.04, green: 0.68, blue: 0.95)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        let c = capacity ?? 0
        if c <= 20 {
            return LinearGradient(colors: [Color(red: 1.0, green: 0.36, blue: 0.30), Color(red: 0.90, green: 0.15, blue: 0.25)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        if c <= 40 {
            return LinearGradient(colors: [Color(red: 1.0, green: 0.78, blue: 0.20), Color(red: 1.0, green: 0.45, blue: 0.08)], startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        return LinearGradient(colors: [Color(red: 0.28, green: 0.90, blue: 0.45), Color(red: 0.08, green: 0.72, blue: 0.52)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func symbolName(for type: String?) -> String {
        switch type {
        case "mouse": return "computermouse.fill"
        case "keyboard": return "keyboard.fill"
        case "headset": return "headphones"
        case "controller": return "gamecontroller.fill"
        case "laptop": return "laptopcomputer"
        case "tablet": return "pencil.and.outline"
        default: return "bolt.batteryblock.fill"
        }
    }
}

struct AmbientBackdrop: View {
    var body: some View {
        ZStack {
            Color(nsColor: .windowBackgroundColor)
            RadialGradient(
                colors: [Color(red: 0.16, green: 0.80, blue: 0.45).opacity(0.11), Color.clear],
                center: .topLeading,
                startRadius: 10,
                endRadius: 560
            )
            RadialGradient(
                colors: [Color(red: 0.10, green: 0.56, blue: 0.96).opacity(0.08), Color.clear],
                center: .bottomTrailing,
                startRadius: 10,
                endRadius: 560
            )
            RadialGradient(
                colors: [Color(red: 0.10, green: 0.82, blue: 0.82).opacity(0.04), Color.clear],
                center: .topTrailing,
                startRadius: 10,
                endRadius: 420
            )
        }
        .ignoresSafeArea()
    }
}

struct ChargeRingView: View {
    let capacity: Int?
    let charging: Bool
    let offline: Bool
    let size: CGFloat
    let lineWidth: CGFloat
    let reduceMotion: Bool

    private var accent: Color {
        BatteryPalette.color(for: capacity, charging: charging, offline: offline)
    }

    private var ringGradient: LinearGradient {
        BatteryPalette.gradient(for: capacity, charging: charging, offline: offline)
    }

    private var progress: Double {
        guard let capacity, !offline else { return 0 }
        return Double(max(0, min(100, capacity))) / 100.0
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(accent.opacity(0.16), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: progress)
                .stroke(ringGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: offline ? .clear : accent.opacity(0.35), radius: size >= 52 ? 5 : 2)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.4), value: progress)

            if charging && !offline {
                VStack(spacing: 0) {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: size * 0.24, weight: .bold))
                        .foregroundStyle(ringGradient)
                    if let capacity, size >= 48 {
                        Text("\(capacity)%")
                            .font(.system(size: size * 0.17, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                    }
                }
            } else if let capacity, !offline {
                HStack(alignment: .firstTextBaseline, spacing: 0.5) {
                    Text("\(capacity)")
                        .font(.system(size: size * 0.29, weight: .bold, design: .rounded))
                        .monospacedDigit()
                    if size >= 52 {
                        Text("%")
                            .font(.system(size: size * 0.15, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                Text("—")
                    .font(.system(size: size * 0.28, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

struct SparklineChartView: View {
    let history: [HistoryPoint]
    let tint: Color

    var body: some View {
        let recent = Array(history.suffix(28))
        if recent.count >= 2, let last = recent.last {
            Chart {
                ForEach(recent, id: \.t) { pt in
                    let date = Date(timeIntervalSince1970: Double(pt.t) / 1000.0)
                    AreaMark(x: .value("T", date), y: .value("B", Int(pt.c)))
                        .foregroundStyle(
                            LinearGradient(
                                colors: [tint.opacity(0.32), tint.opacity(0.02)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .interpolationMethod(.catmullRom)
                    LineMark(x: .value("T", date), y: .value("B", Int(pt.c)))
                        .foregroundStyle(pt.ch != 0 ? Color.cyan : tint)
                        .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round))
                        .interpolationMethod(.catmullRom)
                }
                PointMark(
                    x: .value("T", Date(timeIntervalSince1970: Double(last.t) / 1000.0)),
                    y: .value("B", Int(last.c))
                )
                .symbolSize(26)
                .foregroundStyle(last.ch != 0 ? Color.cyan : tint)
            }
            .chartXAxis(.hidden)
            .chartYAxis(.hidden)
            .chartYScale(domain: 0...100)
            .chartLegend(.hidden)
            .frame(height: 30)
        }
    }
}

struct SummaryPillView: View {
    let icon: String
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 26, height: 26)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Text(value)
                    .font(.system(.callout, design: .rounded).weight(.bold))
                    .monospacedDigit()
                Text(title)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.primary.opacity(0.06), lineWidth: 1)
        )
    }
}

struct StatTileView: View {
    let icon: String
    let title: String
    let value: String
    let tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text(value)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(.primary.opacity(0.06), lineWidth: 1)
        )
    }
}
