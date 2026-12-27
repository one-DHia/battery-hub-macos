import CoreBluetooth
import Foundation
import IOBluetooth

/// Combined passive (`IOBluetoothDevice`) + active (`CoreBluetooth` GATT 0x180F / custom)
/// Bluetooth battery reader for macOS.
final class BluetoothBatteries: NSObject, CBCentralManagerDelegate, CBPeripheralDelegate, @unchecked Sendable {
    private static let batteryServiceUUID = CBUUID(string: "180F")
    private static let batteryLevelUUID = CBUUID(string: "2A19")
    // Custom XP-Pen BLE service used by BleBatteries.cs
    private static let xppenServiceUUID = CBUUID(string: "FFE0")

    private var central: CBCentralManager?
    private var peripherals: [UUID: CBPeripheral] = [:]
    private let onReadings: ([ExternalReading]) -> Void
    var onAirPodsTriBattery: (([String: AirPodsTriBattery]) -> Void)?
    private(set) var authorizationStatus: String = "unknown"

    init(onReadings: @escaping ([ExternalReading]) -> Void) {
        self.onReadings = onReadings
        super.init()
    }

    func start() {
        if central == nil {
            central = CBCentralManager(delegate: self, queue: DispatchQueue(label: "com.batteryhub.ble"))
        }
        pollPassive()
    }

    func stop() {
        central?.stopScan()
        for p in peripherals.values {
            central?.cancelPeripheralConnection(p)
        }
        peripherals.removeAll()
    }

    /// Passive read of paired Classic Bluetooth devices via IOBluetooth.
    func pollPassive() {
        guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return }
        var readings: [ExternalReading] = []
        var triMap: [String: AirPodsTriBattery] = [:]
        for dev in devices where dev.isConnected() {
            let name = dev.name ?? "Bluetooth Device"
            let addr = dev.addressString
            // Guard KVC lookup with `responds(to:)` so macOS never throws NSUndefinedKeyException.
            let selSingle = NSSelectorFromString("batteryPercentSingle")
            let selLeft = NSSelectorFromString("batteryPercentLeft")
            let selRight = NSSelectorFromString("batteryPercentRight")
            let selCase = NSSelectorFromString("batteryPercentCase")
            let leftVal = dev.responds(to: selLeft) ? dev.value(forKey: "batteryPercentLeft") as? Int : nil
            let rightVal = dev.responds(to: selRight) ? dev.value(forKey: "batteryPercentRight") as? Int : nil
            let caseVal = dev.responds(to: selCase) ? dev.value(forKey: "batteryPercentCase") as? Int : nil
            if (leftVal ?? 0) > 0 || (rightVal ?? 0) > 0 || (caseVal ?? 0) > 0 {
                triMap[name.lowercased()] = AirPodsTriBattery(
                    left: leftVal.flatMap { (1...100).contains($0) ? $0 : nil },
                    right: rightVal.flatMap { (1...100).contains($0) ? $0 : nil },
                    caseLevel: caseVal.flatMap { (1...100).contains($0) ? $0 : nil }
                )
            }
            let rawLevel: Int? = (dev.responds(to: selSingle) ? dev.value(forKey: "batteryPercentSingle") as? Int : nil)
                ?? leftVal
                ?? rightVal
            if let level = rawLevel, (1...100).contains(level) {
                let id = "bt:\((addr ?? name).lowercased())"
                readings.append(ExternalReading(
                    id: id,
                    product: name,
                    manufacturer: nil,
                    transport: "bluetooth-native",
                    deviceType: SystemBatteries.guessType(name),
                    bluetoothUuid: nil,
                    macAddress: addr,
                    vendorId: nil,
                    productId: nil,
                    capacity: UInt8(level),
                    charging: nil,
                    voltageMv: nil
                ))
            }
        }
        if !triMap.isEmpty {
            onAirPodsTriBattery?(triMap)
        }
        if !readings.isEmpty {
            onReadings(readings)
        }
    }

    func refreshActiveScan() {
        pollPassive()
        guard let central, central.state == .poweredOn else { return }
        let connected = central.retrieveConnectedPeripherals(withServices: [Self.batteryServiceUUID, Self.xppenServiceUUID])
        for p in connected {
            peripherals[p.identifier] = p
            p.delegate = self
            central.connect(p, options: nil)
        }
        central.scanForPeripherals(
            withServices: [Self.batteryServiceUUID, Self.xppenServiceUUID],
            options: [CBCentralManagerScanOptionAllowDuplicatesKey: false]
        )
        DispatchQueue.global().asyncAfter(deadline: .now() + 8) { [weak self] in
            self?.central?.stopScan()
        }
    }

    // MARK: - CBCentralManagerDelegate

    func centralManagerDidUpdateState(_ central: CBCentralManager) {
        switch central.state {
        case .poweredOn:
            authorizationStatus = "poweredOn"
            refreshActiveScan()
        case .unauthorized:
            authorizationStatus = "unauthorized (grant in System Settings > Privacy & Security > Bluetooth)"
        case .poweredOff:
            authorizationStatus = "poweredOff"
        case .unsupported:
            authorizationStatus = "unsupported"
        default:
            authorizationStatus = "unknown"
        }
    }

    func centralManager(_ central: CBCentralManager, didDiscover peripheral: CBPeripheral, advertisementData: [String: Any], rssi RSSI: NSNumber) {
        peripherals[peripheral.identifier] = peripheral
        peripheral.delegate = self
        central.connect(peripheral, options: nil)
    }

    func centralManager(_ central: CBCentralManager, didConnect peripheral: CBPeripheral) {
        peripheral.discoverServices([Self.batteryServiceUUID, Self.xppenServiceUUID])
    }

    func centralManager(_ central: CBCentralManager, didDisconnectPeripheral peripheral: CBPeripheral, error: Error?) {
        peripherals.removeValue(forKey: peripheral.identifier)
    }

    func centralManager(_ central: CBCentralManager, didFailToConnect peripheral: CBPeripheral, error: Error?) {
        peripherals.removeValue(forKey: peripheral.identifier)
    }

    // MARK: - CBPeripheralDelegate

    func peripheral(_ peripheral: CBPeripheral, didDiscoverServices error: Error?) {
        guard error == nil, let services = peripheral.services else { return }
        for svc in services {
            peripheral.discoverCharacteristics([Self.batteryLevelUUID], for: svc)
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didDiscoverCharacteristicsFor service: CBService, error: Error?) {
        guard error == nil, let chars = service.characteristics else { return }
        for ch in chars where ch.uuid == Self.batteryLevelUUID {
            peripheral.readValue(for: ch)
            if ch.properties.contains(.notify) {
                peripheral.setNotifyValue(true, for: ch)
            }
        }
    }

    func peripheral(_ peripheral: CBPeripheral, didUpdateValueFor characteristic: CBCharacteristic, error: Error?) {
        guard error == nil,
              characteristic.uuid == Self.batteryLevelUUID,
              let data = characteristic.value,
              let level = data.first,
              level <= 100 else {
            return
        }
        let name = peripheral.name ?? "BLE Device"
        let uuidStr = peripheral.identifier.uuidString
        onReadings([ExternalReading(
            id: "ble:\(uuidStr.lowercased())",
            product: name,
            manufacturer: nil,
            transport: "ble-gatt",
            deviceType: SystemBatteries.guessType(name),
            bluetoothUuid: uuidStr,
            macAddress: nil,
            vendorId: nil,
            productId: nil,
            capacity: level,
            charging: nil,
            voltageMv: nil
        )])
    }
}
