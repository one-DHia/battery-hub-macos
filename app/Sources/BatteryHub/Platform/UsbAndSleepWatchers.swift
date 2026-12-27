import AppKit
import Foundation
import IOKit
import IOKit.usb

/// Watches USB attach/detach events via IOKit IONotificationPort.
final class UsbWatcher: @unchecked Sendable {
    private var port: IONotificationPortRef?
    private var addedIter: io_iterator_t = 0
    private var removedIter: io_iterator_t = 0
    fileprivate let onChange: () -> Void

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
    }

    func start() {
        guard port == nil else { return }
        port = IONotificationPortCreate(kIOMainPortDefault)
        guard let port else { return }
        let runLoopSource = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .defaultMode)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        if let matchAdd = IOServiceMatching(kIOUSBDeviceClassName) {
            IOServiceAddMatchingNotification(port, kIOFirstMatchNotification, matchAdd, usbCallback, ctx, &addedIter)
            drain(addedIter)
        }
        if let matchRem = IOServiceMatching(kIOUSBDeviceClassName) {
            IOServiceAddMatchingNotification(port, kIOTerminatedNotification, matchRem, usbCallback, ctx, &removedIter)
            drain(removedIter)
        }
    }

    func stop() {
        if addedIter != 0 { IOObjectRelease(addedIter); addedIter = 0 }
        if removedIter != 0 { IOObjectRelease(removedIter); removedIter = 0 }
        if let port { IONotificationPortDestroy(port); self.port = nil }
    }

    fileprivate func drain(_ iterator: io_iterator_t) {
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
    }
}

private func usbCallback(refcon: UnsafeMutableRawPointer?, iterator: io_iterator_t) {
    guard let refcon else { return }
    let watcher = Unmanaged<UsbWatcher>.fromOpaque(refcon).takeUnretainedValue()
    watcher.drain(iterator)
    watcher.onChange()
}

/// Observes macOS sleep/wake transitions via `NSWorkspace.shared.notificationCenter`.
final class SleepWatcher {
    private var token: NSObjectProtocol?
    private let onWake: () -> Void

    init(onWake: @escaping () -> Void) {
        self.onWake = onWake
    }

    func start() {
        guard token == nil else { return }
        token = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.onWake()
        }
    }

    func stop() {
        if let token {
            NSWorkspace.shared.notificationCenter.removeObserver(token)
            self.token = nil
        }
    }
}
