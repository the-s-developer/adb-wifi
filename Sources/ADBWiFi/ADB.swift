import Foundation

/// Output of a finished (or killed) command; stdout and stderr are merged.
struct CommandResult {
    var exitCode: Int32
    var output: String
    var timedOut: Bool
}

enum Shell {
    /// Runs a program synchronously and kills it if it is still running after `timeout` seconds.
    static func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        do {
            try process.run()
        } catch {
            return CommandResult(exitCode: -1, output: error.localizedDescription, timedOut: false)
        }

        let buffer = OutputBuffer()
        let finishedReading = DispatchSemaphore(value: 0)
        let reader = pipe.fileHandleForReading
        DispatchQueue.global(qos: .utility).async {
            buffer.store(reader.readDataToEndOfFile())
            finishedReading.signal()
        }

        var timedOut = false
        if finishedReading.wait(timeout: .now() + timeout) == .timedOut {
            timedOut = true
            if process.isRunning { process.terminate() }
            if finishedReading.wait(timeout: .now() + 1) == .timedOut, process.isRunning {
                kill(process.processIdentifier, SIGKILL)
            }
        }
        process.waitUntilExit()

        let text = String(decoding: buffer.data, as: UTF8.self)
        return CommandResult(exitCode: process.terminationStatus,
                             output: text.trimmingCharacters(in: .whitespacesAndNewlines),
                             timedOut: timedOut)
    }
}

private final class OutputBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var stored = Data()

    func store(_ data: Data) {
        lock.lock()
        stored = data
        lock.unlock()
    }

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }
}

enum ADBLocator {
    /// Apps started from Finder don't get the shell PATH, so look in the usual install locations.
    static func find() -> String? {
        let env = ProcessInfo.processInfo.environment
        var candidates = ["ANDROID_HOME", "ANDROID_SDK_ROOT"].compactMap { env[$0] }.map { $0 + "/platform-tools/adb" }
        candidates.append(NSHomeDirectory() + "/Library/Android/sdk/platform-tools/adb")
        candidates += ["/opt/homebrew/bin/adb", "/usr/local/bin/adb"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}

enum NetworkInfo {
    /// When the Mac is on the phone's hotspot, the phone is the Mac's default gateway.
    static func phoneAddress() -> String? {
        let route = Shell.run("/sbin/route", ["-n", "get", "default"], timeout: 3)
        for line in route.output.split(separator: "\n") {
            let pair = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if pair.count == 2, pair[0] == "gateway", isIPv4(pair[1]) { return pair[1] }
        }
        // A VPN can own the default route; the Wi-Fi interface still knows its router.
        let dhcp = Shell.run("/usr/sbin/ipconfig", ["getoption", "en0", "router"], timeout: 3)
        return isIPv4(dhcp.output) ? dhcp.output : nil
    }

    static func isIPv4(_ text: String) -> Bool {
        let octets = text.split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy { UInt8($0) != nil }
    }
}

struct ADBDevice {
    let serial: String
    let state: String
    let model: String?

    var isNetwork: Bool { serial.contains(":") || serial.contains("._adb-tls-") }
    var isUSB: Bool { !isNetwork && !serial.hasPrefix("emulator-") }
}

enum ConnectResult {
    case connected
    case refused
    case unauthorized
    case failed(String)
}

struct ADB {
    static let port = 5555
    let path: String

    private static let knownStates: Set<String> = [
        "device", "offline", "unauthorized", "authorizing", "connecting",
        "bootloader", "recovery", "rescue", "sideload", "host", "unknown",
    ]

    func devices() -> [ADBDevice] {
        let result = Shell.run(path, ["devices", "-l"], timeout: 8)
        return result.output.split(separator: "\n").compactMap { line in
            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard fields.count >= 2, Self.knownStates.contains(fields[1]) else { return nil }
            let model = fields.first { $0.hasPrefix("model:") }.map { String($0.dropFirst("model:".count)) }
            return ADBDevice(serial: fields[0], state: fields[1], model: model)
        }
    }

    /// A real round trip to the phone: after the Mac sleeps, `adb devices` can keep
    /// listing a socket that is already dead.
    func isResponsive(_ serial: String) -> Bool {
        let result = Shell.run(path, ["-s", serial, "shell", "echo", "adbwifi-ok"], timeout: 5)
        return !result.timedOut && result.output.contains("adbwifi-ok")
    }

    func connect(_ target: String) -> ConnectResult {
        let result = Shell.run(path, ["connect", target], timeout: 10)
        let text = result.output.lowercased()
        if result.timedOut { return .failed("timed out") }
        if text.contains("refused") { return .refused }
        if text.contains("authenticate") || text.contains("unauthorized") { return .unauthorized }
        guard text.contains("connected to") else {
            return .failed(result.output.isEmpty ? "unknown error" : result.output)
        }
        // "connected to" only means the socket is open; wait for the adb handshake.
        for _ in 0..<8 {
            let state = devices().first(where: { $0.serial == target })?.state ?? ""
            switch state {
            case "device":
                return isResponsive(target) ? .connected : .failed("phone did not respond")
            case "unauthorized":
                return .unauthorized
            default:
                Thread.sleep(forTimeInterval: 0.5)
            }
        }
        return .failed("handshake did not finish")
    }

    func disconnect(_ serial: String) {
        _ = Shell.run(path, ["disconnect", serial], timeout: 5)
    }

    /// Every adb connection drops, including Android Studio's.
    func restartServer() -> Bool {
        _ = Shell.run(path, ["kill-server"], timeout: 10)
        let result = Shell.run(path, ["start-server"], timeout: 15)
        return !result.timedOut && result.exitCode == 0
    }

    /// Puts a USB-attached phone back into TCP mode, which every phone reboot turns off.
    func enableTCPIP(usbSerial: String) -> Bool {
        let result = Shell.run(path, ["-s", usbSerial, "tcpip", String(Self.port)], timeout: 10)
        return !result.timedOut && result.output.lowercased().contains("restarting in tcp mode")
    }

    /// Marketing name (ro.product.marketname, falling back to the model) and hardware serial of a connected phone.
    func deviceInfo(_ serial: String) -> (name: String?, hardwareSerial: String?) {
        let script = "echo m=$(getprop ro.product.marketname); echo d=$(getprop ro.product.model); echo s=$(getprop ro.serialno)"
        let result = Shell.run(path, ["-s", serial, "shell", script], timeout: 5)
        var values: [String: String] = [:]
        for line in result.output.split(separator: "\n") {
            let pair = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            if pair.count == 2, !pair[1].isEmpty { values[pair[0]] = pair[1] }
        }
        return (values["m"] ?? values["d"], values["s"])
    }
}
