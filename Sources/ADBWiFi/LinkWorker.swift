import Foundation

struct CheckOutcome: Sendable {
    var status: LinkStatus
    var events: [String] = []
    var hardwareSerial: String? = nil
    /// True when this check made a new connection (as opposed to finding one alive).
    var didConnect = false
}

/// Runs all adb work on one serial queue, so checks never overlap.
final class LinkWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "local.ADBWiFi.worker", qos: .utility)

    func check(reconnect: Bool, deviceName: String?, phoneSerial: String?,
               progress: @escaping @Sendable (LinkStatus) -> Void,
               completion: @escaping @Sendable (CheckOutcome) -> Void) {
        queue.async {
            completion(Self.evaluate(reconnect: reconnect, deviceName: deviceName,
                                     phoneSerial: phoneSerial, progress: progress))
        }
    }

    func disconnect(address: String?, deviceName: String?,
                    completion: @escaping @Sendable (CheckOutcome) -> Void) {
        queue.async {
            var events: [String] = []
            if let path = ADBLocator.find(),
               let target = address ?? NetworkInfo.phoneAddress().map({ "\($0):\(ADB.port)" }) {
                ADB(path: path).disconnect(target)
                events.append(String(localized: "Disconnected: \(target)"))
            }
            var outcome = Self.evaluate(reconnect: false, deviceName: deviceName,
                                        phoneSerial: nil, progress: { _ in })
            outcome.events.insert(contentsOf: events, at: 0)
            completion(outcome)
        }
    }

    /// Runs `adb tcpip 5555` on the phone plugged in over USB, then connects over the hotspot.
    func enableWireless(deviceName: String?, phoneSerial: String?,
                        progress: @escaping @Sendable (LinkStatus) -> Void,
                        completion: @escaping @Sendable (CheckOutcome) -> Void) {
        queue.async {
            var events: [String] = []
            if let path = ADBLocator.find() {
                progress(LinkStatus(kind: .connecting, device: deviceName))
                let adb = ADB(path: path)
                let devices = adb.devices()
                let usb = devices.filter(\.isUSB)
                if let serial = Self.usbSerial(in: devices, preferring: phoneSerial) {
                    if adb.enableTCPIP(usbSerial: serial) {
                        events.append(String(localized: "Port 5555 enabled over USB"))
                        Thread.sleep(forTimeInterval: 2)  // adbd restarts on the phone
                    } else {
                        events.append(String(localized: "Couldn't enable port 5555 over USB"))
                    }
                } else if usb.isEmpty {
                    events.append(String(localized: "No phone connected over USB"))
                } else if usb.contains(where: { $0.state == "unauthorized" }) {
                    events.append(String(localized: "Accept the “Allow USB debugging?” prompt on the phone."))
                } else {
                    events.append(String(localized: "Several USB devices are connected; unplug the others"))
                }
            }
            var outcome = Self.evaluate(reconnect: true, deviceName: deviceName,
                                        phoneSerial: phoneSerial, progress: progress)
            outcome.events.insert(contentsOf: events, at: 0)
            completion(outcome)
        }
    }

    /// Restarts the adb server, then reconnects.
    func restartServer(deviceName: String?, phoneSerial: String?,
                       progress: @escaping @Sendable (LinkStatus) -> Void,
                       completion: @escaping @Sendable (CheckOutcome) -> Void) {
        queue.async {
            var events: [String] = []
            if let path = ADBLocator.find() {
                progress(LinkStatus(kind: .connecting, device: deviceName))
                events.append(ADB(path: path).restartServer()
                              ? String(localized: "adb server restarted")
                              : String(localized: "Couldn't restart the adb server"))
            }
            var outcome = Self.evaluate(reconnect: true, deviceName: deviceName,
                                        phoneSerial: phoneSerial, progress: progress)
            outcome.events.insert(contentsOf: events, at: 0)
            completion(outcome)
        }
    }

    private static func evaluate(reconnect: Bool, deviceName: String?, phoneSerial: String?,
                                 progress: (LinkStatus) -> Void) -> CheckOutcome {
        guard let path = ADBLocator.find() else {
            return CheckOutcome(status: LinkStatus(kind: .adbMissing))
        }
        guard let ip = NetworkInfo.phoneAddress() else {
            return CheckOutcome(status: LinkStatus(kind: .noHotspot, device: deviceName))
        }
        let adb = ADB(path: path)
        let target = "\(ip):\(ADB.port)"
        var outcome = CheckOutcome(status: LinkStatus(kind: .disconnected, address: target, device: deviceName))

        let devices = adb.devices()

        // The hotspot picks a new subnet each time it starts; drop dead entries for old addresses.
        for device in devices where device.isNetwork && device.serial.hasSuffix(":\(ADB.port)")
            && device.serial != target && device.state != "device" {
            adb.disconnect(device.serial)
            outcome.events.append(String(localized: "Removed stale entry: \(device.serial)"))
        }

        if let entry = devices.first(where: { $0.serial == target }) {
            switch entry.state {
            case "device":
                // Ask twice so one slow reply doesn't tear down a working session.
                if adb.isResponsive(target) || adb.isResponsive(target) {
                    outcome.status.kind = .connected
                    if deviceName == nil {
                        let info = adb.deviceInfo(target)
                        outcome.status.device = info.name ?? entry.model
                        outcome.hardwareSerial = info.hardwareSerial
                    }
                    return outcome
                }
                outcome.events.append(String(localized: "Connection not responding, reconnecting"))
            case "unauthorized":
                outcome.status.kind = .unauthorized
                return outcome
            default:
                break
            }
            adb.disconnect(target)
        }

        guard reconnect else { return outcome }

        progress(LinkStatus(kind: .connecting, address: target, device: deviceName))
        var result = adb.connect(target)

        if case .refused = result, let usb = usbSerial(in: adb.devices(), preferring: phoneSerial) {
            outcome.events.append(String(localized: "Port \(ADB.port) closed; turning it back on over USB"))
            if adb.enableTCPIP(usbSerial: usb) {
                Thread.sleep(forTimeInterval: 2)  // adbd restarts on the phone
                result = adb.connect(target)
            }
        }

        switch result {
        case .connected:
            let info = adb.deviceInfo(target)
            outcome.status.kind = .connected
            outcome.status.device = info.name ?? deviceName
            outcome.hardwareSerial = info.hardwareSerial
            outcome.didConnect = true
            outcome.events.append(String(localized: "Connected: \(target)"))
        case .refused:
            outcome.status.kind = .portClosed
        case .unauthorized:
            outcome.status.kind = .unauthorized
        case .failed(let reason):
            outcome.status.kind = .unreachable
            appLog.info("connect \(target, privacy: .public) failed: \(reason, privacy: .public)")
            // The gateway is always on-link, so this usually means macOS blocked local network access.
            if reason.lowercased().contains("no route to host") {
                outcome.status.note = String(localized: "macOS may be blocking local network access: System Settings › Privacy & Security › Local Network.")
            }
        }
        return outcome
    }

    /// The phone to switch back to TCP mode over USB: the one seen before, or the only one plugged in.
    private static func usbSerial(in devices: [ADBDevice], preferring known: String?) -> String? {
        let usb = devices.filter { $0.isUSB && $0.state == "device" }
        if let known, usb.contains(where: { $0.serial == known }) { return known }
        return usb.count == 1 ? usb[0].serial : nil
    }
}
