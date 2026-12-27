import SwiftUI

// MARK: - Feature 3: 20-Icon Picker Sheet
struct IconPickerSheet: View {
    let deviceName: String
    let currentIcon: String?
    let onSelect: (String) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Choose Icon — \(deviceName)")
                    .font(.headline)
                Spacer()
                Button("Done") { dismiss() }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(DeviceIconCatalog.all20) { opt in
                    let selected = currentIcon == opt.id || currentIcon == opt.symbol
                    Button {
                        onSelect(opt.id)
                        dismiss()
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: opt.symbol)
                                .font(.title3)
                                .frame(width: 34, height: 34)
                            Text(opt.label)
                                .font(.caption2)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(selected ? Color.accentColor.opacity(0.20) : Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 10))
                        .overlay(RoundedRectangle(cornerRadius: 10).stroke(selected ? Color.accentColor : Color.clear, lineWidth: 1.5))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(20)
        .frame(width: 460)
    }
}

// MARK: - Feature 7: Charge Heatmap Calendar (7 / 28 days)
struct ChargeHeatmapView: View {
    let history: [HistoryPoint]
    let tint: Color

    private var cells: [(dayLabel: String, avg: Int, charges: Int)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0..<28).reversed().map { offset in
            let day = cal.date(byAdding: .day, value: -offset, to: today) ?? today
            let next = cal.date(byAdding: .day, value: 1, to: day) ?? day
            let lo = Int64(day.timeIntervalSince1970 * 1000)
            let hi = Int64(next.timeIntervalSince1970 * 1000)
            let pts = history.filter { $0.t >= lo && $0.t < hi }
            let avg = pts.isEmpty ? -1 : pts.map { Int($0.c) }.reduce(0, +) / pts.count
            let chg = pts.filter { $0.ch != 0 }.count
            let df = DateFormatter()
            df.dateFormat = "d MMM"
            return (df.string(from: day), avg, chg)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Charge Heatmap (28d)", systemImage: "square.grid.3x3.fill")
                    .font(.headline)
                Spacer()
                Text("Less")
                    .font(.caption2).foregroundStyle(.secondary)
                ForEach([0.12, 0.35, 0.65, 0.95], id: \.self) { op in
                    RoundedRectangle(cornerRadius: 2).fill(tint.opacity(op)).frame(width: 10, height: 10)
                }
                Text("More")
                    .font(.caption2).foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 5), count: 7), spacing: 5) {
                ForEach(Array(cells.enumerated()), id: \.offset) { _, cell in
                    let color: Color = cell.avg < 0
                        ? Color.primary.opacity(0.06)
                        : (cell.charges > 0 ? Color.cyan.opacity(0.55) : tint.opacity(max(0.18, Double(cell.avg) / 100.0)))
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(color)
                        .frame(height: 22)
                        .help(cell.avg < 0 ? "\(cell.dayLabel): No data" : "\(cell.dayLabel): avg \(cell.avg)%, \(cell.charges) charge pts")
                }
            }
        }
        .padding(16)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(.primary.opacity(0.06), lineWidth: 1))
    }
}

// MARK: - Feature 1: AirPods Left / Right / Case Breakdown
struct AirPodsBreakdownView: View {
    let tri: AirPodsTriBattery

    var body: some View {
        HStack(spacing: 16) {
            if let l = tri.left { mini("L", l) }
            if let r = tri.right { mini("R", r) }
            if let c = tri.caseLevel { mini("Case", c) }
        }
    }

    private func mini(_ label: String, _ pct: Int) -> some View {
        VStack(spacing: 4) {
            ChargeRingView(capacity: pct, charging: false, offline: false, size: 36, lineWidth: 3.5, reduceMotion: true)
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

// MARK: - Feature 19: Global Timeline View
struct TimelineSheetView: View {
    let events: [TimelineEvent]
    let onClear: () -> Void
    @Environment(\.dismiss) private var dismiss

    private func fmtTime(_ ms: Int64) -> String {
        let df = DateFormatter()
        df.timeStyle = .short
        df.dateStyle = .short
        return df.string(from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label("Battery Timeline", systemImage: "clock.arrow.circlepath")
                    .font(.title2.bold())
                Spacer()
                if !events.isEmpty {
                    Button("Clear") { onClear() }
                }
                Button("Done") { dismiss() }
            }
            if events.isEmpty {
                ContentUnavailableView(
                    "No events yet",
                    systemImage: "clock",
                    description: Text("Charging, low-battery, overheat, and alert events appear here.")
                )
            } else {
                List(events.reversed()) { ev in
                    HStack(spacing: 12) {
                        Circle()
                            .fill(kindColor(ev.kind))
                            .frame(width: 9, height: 9)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(ev.deviceName).font(.callout.weight(.semibold))
                            Text(ev.message).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(fmtTime(ev.timestampMs))
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.tertiary)
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(20)
        .frame(width: 520, height: 440)
    }

    private func kindColor(_ kind: String) -> Color {
        switch kind {
        case "low", "heat": return .red
        case "charge": return .cyan
        case "full": return .green
        case "stale": return .orange
        default: return .secondary
        }
    }
}

// MARK: - Feature 13: Launch Loading Animation + 3-Step Interactive Onboarding
struct LaunchSplashView: View {
    var body: some View {
        ZStack {
            AmbientBackdrop()
            VStack(spacing: 16) {
                Image(systemName: "bolt.batteryblock.fill")
                    .font(.system(size: 52))
                    .foregroundStyle(LinearGradient(colors: [.green, .cyan], startPoint: .topLeading, endPoint: .bottomTrailing))
                Text("Battery Hub")
                    .font(.title.bold())
                ProgressView()
                    .controlSize(.small)
                Text("Scanning devices & battery health…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

struct OnboardingSheetView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 22) {
            HStack(spacing: 8) {
                ForEach(0..<3, id: \.self) { idx in
                    Capsule()
                        .fill(idx <= model.onboardingStep ? model.accentTheme.color : Color.primary.opacity(0.12))
                        .frame(width: idx == model.onboardingStep ? 32 : 12, height: 6)
                }
            }

            if model.onboardingStep == 0 {
                Image(systemName: "wave.3.right.circle.fill")
                    .font(.system(size: 52)).foregroundStyle(model.accentTheme.color)
                Text("Welcome to Battery Hub").font(.title2.bold())
                Text("Track your Mac, AirPods, wireless mice, keyboards, headsets, and controllers in one ultra-light native app.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 380)
            } else if model.onboardingStep == 1 {
                Image(systemName: "bell.badge.fill")
                    .font(.system(size: 52)).foregroundStyle(.cyan)
                Text("Smart Alerts & Charge Care").font(.title2.bold())
                Text("Get floating screen-edge alerts at low battery, overheat warnings above 40 °C, and an 80% charge-protection reminder.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 380)
                Button("Allow Notifications") {
                    NotificationManager.requestAuthorization()
                }
                .buttonStyle(.bordered)
            } else {
                Image(systemName: "checkmark.seal.fill")
                    .font(.system(size: 52)).foregroundStyle(.green)
                Text("All Set!").font(.title2.bold())
                Text("Closing the window keeps Battery Hub alive in your menu bar, and it launches automatically with macOS.")
                    .multilineTextAlignment(.center).foregroundStyle(.secondary).frame(maxWidth: 380)
            }

            HStack {
                if model.onboardingStep > 0 {
                    Button("Back") { model.onboardingStep -= 1 }
                }
                Spacer()
                Button(model.onboardingStep < 2 ? "Next" : "Get Started") {
                    if model.onboardingStep < 2 {
                        model.onboardingStep += 1
                    } else {
                        model.completeOnboarding()
                        dismiss()
                    }
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(28)
        .frame(width: 460, height: 320)
    }
}
