import SwiftUI

struct DashboardView: View {
    @ObservedObject var model: AppModel

    private var visibleDevices: [DeviceView] {
        model.state.devices.filter { !$0.record.hidden }
    }

    private var hiddenDevices: [DeviceView] {
        model.state.devices.filter { $0.record.hidden }
    }

    private var onlineDevices: [DeviceView] {
        visibleDevices.filter { $0.record.status == "ok" && $0.record.lastReading != nil }
    }

    private var averagePercent: String {
        let caps = onlineDevices.compactMap { $0.record.lastReading.map { Int($0.capacity) } }
        guard !caps.isEmpty else { return "—" }
        return "\(caps.reduce(0, +) / caps.count)%"
    }

    private var chargingCount: Int {
        onlineDevices.filter { $0.record.lastReading?.charging == true }.count
    }

    private var lowCount: Int {
        let thr = Int(model.state.settings.notifyThreshold)
        return onlineDevices.filter {
            ($0.record.lastReading?.charging != true) && Int($0.record.lastReading?.capacity ?? 100) <= thr
        }.count
    }

    private var columns: [GridItem] {
        let minWidth: CGFloat = model.state.settings.density == .compact ? 215 : 260
        return [GridItem(.adaptive(minimum: minWidth, maximum: 400), spacing: 14)]
    }

    var body: some View {
        let lang = model.state.settings.language
        let score = SetupHealthScore.compute(
            devices: model.state.devices,
            macHealth: model.macHealth,
            threshold: Int(model.state.settings.notifyThreshold)
        )
        ZStack {
            AmbientBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    // Feature 17: Visual Overheat Protection Banner
                    if let h = model.macHealth, h.temperatureC >= 40.0 && h.isCharging {
                        HStack(spacing: 10) {
                            Image(systemName: "thermometer.high")
                                .font(.title3)
                                .foregroundStyle(.red)
                            VStack(alignment: .leading, spacing: 1) {
                                Text("High Battery Temperature (\(String(format: "%.1f °C", h.temperatureC)))")
                                    .font(.callout.weight(.semibold))
                                Text("Consider pausing fast charging to protect battery health.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                        .padding(12)
                        .background(Color.red.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.red.opacity(0.45), lineWidth: 1))
                    }

                    // Feature 20: Intelligent Global Setup Health Score (0-100)
                    if !visibleDevices.isEmpty {
                        HStack(spacing: 14) {
                            ChargeRingView(
                                capacity: score.score,
                                charging: false,
                                offline: false,
                                size: 46,
                                lineWidth: 5,
                                reduceMotion: model.state.settings.reduceMotion
                            )
                            VStack(alignment: .leading, spacing: 2) {
                                Text("Setup Health · \(score.grade)")
                                    .font(.callout.weight(.semibold))
                                Text(score.summary)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button {
                                model.showingTimeline = true
                            } label: {
                                Label("Timeline", systemImage: "clock.arrow.circlepath")
                                    .font(.caption.weight(.medium))
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(score.color.opacity(0.22), lineWidth: 1))

                        // Summary KPI bar
                        HStack(spacing: 8) {
                            SummaryPillView(icon: "square.grid.2x2.fill", title: "Devices", value: "\(visibleDevices.count)", tint: model.accentTheme.color)
                            SummaryPillView(icon: "gauge.medium", title: "Avg", value: averagePercent, tint: .green)
                            SummaryPillView(icon: "bolt.fill", title: "Charge", value: "\(chargingCount)", tint: .cyan)
                            SummaryPillView(icon: "exclamationmark.triangle.fill", title: "Low", value: "\(lowCount)", tint: lowCount > 0 ? .red : .secondary)
                        }
                    }

                    if visibleDevices.isEmpty {
                        ContentUnavailableView {
                            Label(L10n.tr("no_devices", lang: lang), systemImage: "battery.100")
                        } description: {
                            Text(L10n.tr("no_devices_sub", lang: lang))
                        } actions: {
                            Button(L10n.tr("add_device", lang: lang)) {
                                model.refreshDiscovered()
                                model.showingAddDevice = true
                            }
                            .buttonStyle(.borderedProminent)
                        }
                        .padding(.top, 60)
                    } else if model.listMode {
                        // Feature 15: Dense List View Mode
                        VStack(spacing: 6) {
                            ForEach(visibleDevices, id: \.record.id) { dev in
                                let offline = dev.record.status != "ok"
                                let cap = dev.record.lastReading.map { Int($0.capacity) }
                                let chg = dev.record.lastReading?.charging ?? false
                                let fresh = ReadingFreshness.classify(device: dev)
                                Button { model.selectedDeviceId = dev.record.id } label: {
                                    HStack(spacing: 10) {
                                        Image(systemName: DeviceIconCatalog.symbol(for: dev.record.customIcon ?? dev.record.deviceType))
                                            .frame(width: 20)
                                            .foregroundStyle(BatteryPalette.color(for: cap, charging: chg, offline: offline))
                                        Text(dev.displayName).font(.callout.weight(.medium)).lineLimit(1)
                                        Spacer()
                                        Text(fresh.label).font(.caption2).foregroundStyle(fresh.color)
                                        Text(offline ? "—" : "\(cap ?? 0)%")
                                            .font(.callout.weight(.bold).monospacedDigit())
                                            .frame(width: 44, alignment: .trailing)
                                    }
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 8)
                                    .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    } else {
                        // Feature 4: Drag-and-Drop Reorderable Grid
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(visibleDevices, id: \.record.id) { dev in
                                DeviceCardView(
                                    device: dev,
                                    compact: model.state.settings.density == .compact,
                                    reduceMotion: model.state.settings.reduceMotion,
                                    lang: lang,
                                    airPodsTri: model.airPodsTri[dev.record.product.lowercased()],
                                    onTap: { model.selectedDeviceId = dev.record.id },
                                    onRequestRename: {
                                        model.renameDraft = dev.displayName
                                        model.renameTargetId = dev.record.id
                                    },
                                    onRequestIcon: {
                                        model.iconPickerDeviceId = dev.record.id
                                    },
                                    onHide: { model.engine.setDeviceHidden(id: dev.record.id, hidden: true) },
                                    onRemove: { model.engine.removeDevice(id: dev.record.id) }
                                )
                                .onDrag {
                                    model.draggingDeviceId = dev.record.id
                                    return NSItemProvider(object: dev.record.id as NSString)
                                }
                                .onDrop(of: [.plainText], isTargeted: nil) { _ in
                                    if let from = model.draggingDeviceId {
                                        model.moveDevice(fromId: from, toId: dev.record.id)
                                        model.draggingDeviceId = nil
                                        return true
                                    }
                                    return false
                                }
                            }
                        }
                    }

                    if !hiddenDevices.isEmpty {
                        DisclosureGroup("\(L10n.tr("hidden_devices", lang: lang)) (\(hiddenDevices.count))", isExpanded: $model.showHidden) {
                            LazyVGrid(columns: columns, spacing: 10) {
                                ForEach(hiddenDevices, id: \.record.id) { dev in
                                    DeviceCardView(
                                        device: dev,
                                        compact: true,
                                        reduceMotion: model.state.settings.reduceMotion,
                                        lang: lang,
                                        airPodsTri: nil,
                                        onTap: { model.selectedDeviceId = dev.record.id },
                                        onRequestRename: {
                                            model.renameDraft = dev.displayName
                                            model.renameTargetId = dev.record.id
                                        },
                                        onRequestIcon: {
                                            model.iconPickerDeviceId = dev.record.id
                                        },
                                        onHide: { model.engine.setDeviceHidden(id: dev.record.id, hidden: false) },
                                        onRemove: { model.engine.removeDevice(id: dev.record.id) }
                                    )
                                }
                            }
                            .padding(.top, 8)
                        }
                    }
                }
                .padding(20)
            }
        }
        .navigationTitle(L10n.tr("app_title", lang: lang))
        .alert(L10n.tr("rename", lang: lang), isPresented: Binding(
            get: { model.renameTargetId != nil },
            set: { if !$0 { model.renameTargetId = nil } }
        )) {
            TextField("Name", text: $model.renameDraft)
            Button("Save") {
                if let id = model.renameTargetId {
                    model.engine.renameDevice(id: id, customName: model.renameDraft)
                }
                model.renameTargetId = nil
            }
            Button("Cancel", role: .cancel) { model.renameTargetId = nil }
        }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    model.listMode.toggle()
                    model.saveJuicyPreferences()
                } label: {
                    Label(model.listMode ? "Grid" : "List", systemImage: model.listMode ? "square.grid.2x2" : "list.bullet")
                }
                .help("Toggle Grid / List view")

                Button {
                    model.toggleDynamicIsland()
                } label: {
                    Label("Island", systemImage: model.dynamicIslandEnabled ? "capsule.fill" : "capsule")
                }
                .help("Toggle floating Dynamic Island pill (⌘D)")

                Button {
                    model.refreshAll()
                } label: {
                    Label(L10n.tr("refresh", lang: lang), systemImage: "arrow.clockwise")
                }
                Button {
                    model.refreshDiscovered()
                    model.showingAddDevice = true
                } label: {
                    Label(L10n.tr("add_device", lang: lang), systemImage: "plus")
                }
                Button {
                    model.showingSettings = true
                } label: {
                    Label(L10n.tr("settings", lang: lang), systemImage: "gearshape")
                }
            }
        }
    }
}
