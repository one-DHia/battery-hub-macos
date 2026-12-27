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
        ZStack {
            AmbientBackdrop()
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if !visibleDevices.isEmpty {
                        HStack(spacing: 10) {
                            SummaryPillView(
                                icon: "square.grid.2x2.fill",
                                title: "Devices",
                                value: "\(visibleDevices.count)",
                                tint: .blue
                            )
                            SummaryPillView(
                                icon: "gauge.medium",
                                title: "Average",
                                value: averagePercent,
                                tint: .green
                            )
                            SummaryPillView(
                                icon: "bolt.fill",
                                title: L10n.tr("charging", lang: lang),
                                value: "\(chargingCount)",
                                tint: .cyan
                            )
                            SummaryPillView(
                                icon: "exclamationmark.triangle.fill",
                                title: "Low",
                                value: "\(lowCount)",
                                tint: lowCount > 0 ? .red : .secondary
                            )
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
                    } else {
                        LazyVGrid(columns: columns, spacing: 14) {
                            ForEach(visibleDevices, id: \.record.id) { dev in
                                DeviceCardView(
                                    device: dev,
                                    compact: model.state.settings.density == .compact,
                                    reduceMotion: model.state.settings.reduceMotion,
                                    lang: lang,
                                    onTap: { model.selectedDeviceId = dev.record.id },
                                    onRequestRename: {
                                        model.renameDraft = dev.displayName
                                        model.renameTargetId = dev.record.id
                                    },
                                    onHide: { model.engine.setDeviceHidden(id: dev.record.id, hidden: true) },
                                    onRemove: { model.engine.removeDevice(id: dev.record.id) }
                                )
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
                                        onTap: { model.selectedDeviceId = dev.record.id },
                                        onRequestRename: {
                                            model.renameDraft = dev.displayName
                                            model.renameTargetId = dev.record.id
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
