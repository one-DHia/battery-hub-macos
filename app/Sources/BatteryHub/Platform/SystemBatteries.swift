import Foundation
import IOKit
import IOKit.ps

/// Passive macOS power-source reader: MacBook internal battery, UPS, and Apple/Bluetooth
/// accessories reported through `IOPowerSources` and `AppleDeviceManagementHIDEventService`.
enum SystemBatteries {
    static func collect() -> [ExternalReading] {
        var readings: [ExternalReading] = []

        // 1. IOPowerSources (MacBook battery, UPS, some Bluetooth peripherals)
        if let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] {
            for ps in list {
                guard let desc = IOPSGetPowerSourceDescription(blob, ps)?.takeUnretainedValue() as? [String: Any] else {
                    continue
                }
                guard let current = desc[kIOPSCurrentCapacityKey as String] as? Int,
                      let maxCap = desc[kIOPSMaxCapacityKey as String] as? Int,
                      maxCap > 0 else {
                    continue
                }
                let pct = max(0, min(100, Int((Double(current) / Double(maxCap)) * 100.0)))
                let rawName = (desc[kIOPSNameKey as String] as? String) ?? "System Battery"
                let name = rawName.hasPrefix("InternalBattery") ? "MacBook Battery" : rawName
                let typeStr = (desc[kIOPSTypeKey as String] as? String) ?? ""
                let charging = (desc[kIOPSIsChargingKey as String] as? Bool) ?? false
                let serial = desc[kIOPSHardwareSerialNumberKey as String] as? String
                let id = "sys:\(serial ?? name.lowercased().replacingOccurrences(of: " ", with: "-"))"
                let devType: String
                if typeStr == kIOPSInternalBatteryType {
                    devType = "laptop"
                } else if typeStr == kIOPSUPSType {
                    devType = "other"
                } else {
                    devType = guessType(name)
                }

                readings.append(ExternalReading(
                    id: id,
                    product: name,
                    manufacturer: "Apple",
                    transport: "system",
                    deviceType: devType,
                    bluetoothUuid: nil,
                    macAddress: nil,
                    vendorId: nil,
                    productId: nil,
                    capacity: UInt8(pct),
                    charging: charging,
                    voltageMv: nil
                ))
            }
        }

        // 2. IOKit AppleDeviceManagementHIDEventService (Magic Keyboard/Mouse/Trackpad & BT HID)
        let matching = IOServiceMatching("AppleDeviceManagementHIDEventService")
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS {
            defer { IOObjectRelease(iterator) }
            var service = IOIteratorNext(iterator)
            while service != 0 {
                defer {
                    IOObjectRelease(service)
                    service = IOIteratorNext(iterator)
                }
                guard let battNum = IORegistryEntryCreateCFProperty(service, "BatteryPercent" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int else {
                    continue
                }
                let name = (IORegistryEntryCreateCFProperty(service, "Product" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String) ?? "Bluetooth Device"
                let addr = IORegistryEntryCreateCFProperty(service, "DeviceAddress" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? String
                let vid = (IORegistryEntryCreateCFProperty(service, "VendorID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int).map { UInt16(clamping: $0) }
                let pid = (IORegistryEntryCreateCFProperty(service, "ProductID" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? Int).map { UInt16(clamping: $0) }
                let id = "iokit:\(addr ?? name.lowercased().replacingOccurrences(of: " ", with: "-"))"
                readings.append(ExternalReading(
                    id: id,
                    product: name,
                    manufacturer: nil,
                    transport: "bluetooth-native",
                    deviceType: guessType(name),
                    bluetoothUuid: nil,
                    macAddress: addr,
                    vendorId: vid,
                    productId: pid,
                    capacity: UInt8(max(0, min(100, battNum))),
                    charging: nil,
                    voltageMv: nil
                ))
            }
        }

        return readings
    }

    static func guessType(_ name: String) -> String {
        let lower = name.lowercased()
        if lower.contains("airpod") || lower.contains("beat") || lower.contains("headphone") || lower.contains("headset") {
            return "headset"
        }
        if lower.contains("keyboard") { return "keyboard" }
        if lower.contains("mouse") || lower.contains("trackpad") { return "mouse" }
        if lower.contains("controller") || lower.contains("dualsense") || lower.contains("xbox") { return "controller" }
        return "other"
    }
}
