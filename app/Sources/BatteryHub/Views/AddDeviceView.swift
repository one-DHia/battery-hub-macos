import SwiftUI

struct AddDeviceView: View {
    @ObservedObject var model: AppModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let lang = model.state.settings.language
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L10n.tr("add_device", lang: lang))
                    .font(.title2.bold())
                Spacer()
                Button("Refresh") { model.refreshDiscovered() }
                Button("Close") {
                    model.stopScan()
                    dismiss()
                }
            }

            if let scanId = model.scanningDeviceId {
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        ProgressView().controlSize(.small)
                        Text("Scanning… Turn your device off and on.")
                            .font(.headline)
                        Spacer()
                        Button("Poll") { model.pollScan() }
                        Button("Stop") { model.stopScan() }
                    }
                    Stepper("Actual battery level: \(model.calibrationRealPercent)%", value: $model.calibrationRealPercent, in: 1...100)
                    List(model.scanCandidates, id: \.id) { cand in
                        HStack {
                            Text(cand.label)
                            Spacer()
                            Text("changes: \(cand.changeCount)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Button("Use") {
                                _ = model.engine.saveCalibration(
                                    deviceId: scanId,
                                    candidate: cand,
                                    realPercent: UInt8(model.calibrationRealPercent)
                                )
                                model.stopScan()
                                dismiss()
                            }
                            .buttonStyle(.borderedProminent)
                        }
                    }
                }
            } else {
                List(model.discoveredDevices, id: \.id) { dev in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dev.product).font(.body.weight(.medium))
                            Text(String(format: "%04X:%04X · %@", dev.vendorId, dev.productId, dev.driverId ?? "unknown"))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if dev.alreadyAdded {
                            Text("Added").font(.caption).foregroundStyle(.secondary)
                        } else if dev.supported {
                            Button(L10n.tr("add", lang: lang)) {
                                _ = model.engine.addSupportedDevice(deviceId: dev.id)
                                model.refreshDiscovered()
                            }
                            .buttonStyle(.borderedProminent)
                        } else {
                            Button(L10n.tr("setup", lang: lang)) {
                                model.startScan(deviceId: dev.id)
                            }
                        }
                    }
                }
            }
        }
        .padding(20)
        .frame(width: 560, height: 460)
        .onAppear { model.refreshDiscovered() }
        .onDisappear { model.stopScan() }
    }
}
