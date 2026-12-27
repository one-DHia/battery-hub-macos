import SwiftUI

struct SettingsView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    private func binding<T>(_ keyPath: WritableKeyPath<Settings, T>) -> Binding<T> {
        Binding(
            get: { model.state.settings[keyPath: keyPath] },
            set: { value in
                var copy = model.state.settings
                copy[keyPath: keyPath] = value
                model.updateSettings(copy)
            }
        )
    }

    var body: some View {
        let lang = model.state.settings.language
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L10n.tr("settings", lang: lang))
                    .font(.title2.bold())
                Spacer()
                Button("Done") { dismiss() }
            }
            .padding(18)

            Divider()

            Form {
                Section("Appearance") {
                    Picker("Language", selection: binding(\.language)) {
                        Text("System").tag("system")
                        Text("English").tag("en")
                        Text("Español").tag("es")
                        Text("简体中文").tag("zh")
                        Text("עברית").tag("he")
                        Text("Português").tag("pt")
                        Text("Русский").tag("ru")
                    }
                    Picker("Theme", selection: binding(\.theme)) {
                        Text("System").tag(ThemeMode.system)
                        Text("Light").tag(ThemeMode.light)
                        Text("Dark").tag(ThemeMode.dark)
                    }
                    Picker("Card density", selection: binding(\.density)) {
                        Text("Detailed").tag(CardDensity.detailed)
                        Text("Compact").tag(CardDensity.compact)
                    }
                    Picker("Sort order", selection: binding(\.sortMode)) {
                        Text("Most urgent first").tag(SortMode.urgent)
                        Text("Manual").tag(SortMode.manual)
                    }
                    Toggle("Reduce motion", isOn: binding(\.reduceMotion))
                    Picker("Accent color", selection: Binding(
                        get: { model.accentTheme },
                        set: { model.accentTheme = $0; model.saveJuicyPreferences() }
                    )) {
                        ForEach(AppAccentTheme.allCases) { t in
                            Text(t.label).tag(t)
                        }
                    }
                    Toggle("Floating Dynamic Island pill (⌘D)", isOn: Binding(
                        get: { model.dynamicIslandEnabled },
                        set: { model.dynamicIslandEnabled = $0; model.saveJuicyPreferences() }
                    ))
                    Toggle("Dock badge (lowest %)", isOn: Binding(
                        get: { model.dockBadgeEnabled },
                        set: { model.dockBadgeEnabled = $0; model.saveJuicyPreferences() }
                    ))
                    Button("Replay Welcome Onboarding") {
                        model.onboardingStep = 0
                        model.showingOnboarding = true
                    }
                }

                Section("Notifications") {
                    Toggle("Enable alerts", isOn: binding(\.notifyEnabled))
                    Toggle("Floating screen-edge overlay alerts", isOn: Binding(
                        get: { model.overlayAlertsEnabled },
                        set: { model.overlayAlertsEnabled = $0; model.saveJuicyPreferences() }
                    ))
                    Toggle("Keep overlay until dismissed", isOn: Binding(
                        get: { model.persistentOverlay },
                        set: { model.persistentOverlay = $0; model.saveJuicyPreferences() }
                    ))
                    Toggle("Charge-care high-battery alert", isOn: Binding(
                        get: { model.highChargeAlertEnabled },
                        set: { model.highChargeAlertEnabled = $0; model.saveJuicyPreferences() }
                    ))
                    Stepper(
                        "High-battery alert target: \(model.highChargeThreshold)%",
                        value: Binding(
                            get: { model.highChargeThreshold },
                            set: { model.highChargeThreshold = max(60, min(100, $0)); model.saveJuicyPreferences() }
                        ),
                        in: 60...100,
                        step: 5
                    )
                    Button("Preview Overlay Alert") {
                        model.testOverlayAlert()
                    }
                    Stepper(
                        "Low-battery threshold: \(model.state.settings.notifyThreshold)%",
                        value: Binding(
                            get: { Int(model.state.settings.notifyThreshold) },
                            set: { v in
                                var copy = model.state.settings
                                copy.notifyThreshold = UInt8(max(5, min(50, v)))
                                model.updateSettings(copy)
                            }
                        ),
                        in: 5...50,
                        step: 5
                    )
                    Toggle("Notify when charging starts", isOn: binding(\.notifyCharging))
                    Toggle("Notify when fully charged", isOn: binding(\.notifyCharged))
                    Toggle("Stale-reading alert", isOn: binding(\.notifyStale))
                }

                Section("Menu Bar & Startup") {
                    Toggle("Show menu bar icons", isOn: binding(\.trayEnabled))
                    Picker("Menu bar mode", selection: binding(\.trayMode)) {
                        Text("Single icon + flyout").tag(TrayMode.list)
                        Text("One icon per device").tag(TrayMode.perDevice)
                    }
                    Picker("Icon style", selection: Binding(
                        get: { model.menuBarStyle },
                        set: { model.menuBarStyle = $0; model.saveJuicyPreferences() }
                    )) {
                        Text("Battery + %").tag("iconAndPercent")
                        Text("Minimalist icon only").tag("iconOnly")
                        Text("Percentage only").tag("percentOnly")
                        Text("Battery + Time left").tag("timeLeft")
                    }
                    Toggle("Show device type icon", isOn: binding(\.trayShowType))
                    Toggle("Close to menu bar", isOn: binding(\.closeToTray))
                    Toggle("Launch at login", isOn: binding(\.launchAtLogin))
                    Toggle("Start minimized", isOn: binding(\.startMinimized))
                    Stepper(
                        "Refresh every \(model.state.settings.pollIntervalSec)s",
                        value: Binding(
                            get: { Int(model.state.settings.pollIntervalSec) },
                            set: { v in
                                var copy = model.state.settings
                                copy.pollIntervalSec = UInt32(max(10, min(600, v)))
                                model.updateSettings(copy)
                            }
                        ),
                        in: 10...600,
                        step: 10
                    )
                }

                Section(L10n.tr("diagnostics", lang: lang)) {
                    Button(L10n.tr("run_diagnostics", lang: lang)) {
                        model.runDiagnostics()
                    }
                    if let diag = model.diagnostics {
                        ForEach(diag.items, id: \.key) { item in
                            HStack {
                                Image(systemName: item.ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                                    .foregroundStyle(item.ok ? .green : .orange)
                                VStack(alignment: .leading) {
                                    Text(item.label).font(.callout.weight(.medium))
                                    Text(item.detail).font(.caption).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .frame(width: 520, height: 580)
    }
}
