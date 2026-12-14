import SwiftUI

/// What the menu bar icon and the panel show.
struct LinkStatus: Equatable, Sendable {
    enum Kind: Sendable {
        case starting, connecting, connected, disconnected
        case unreachable, noNetwork, portClosed, unauthorized, adbMissing
    }

    var kind: Kind
    var address: String? = nil
    var device: String? = nil
    /// Advice for this particular failure; replaces the default hint.
    var note: String? = nil

    var isConnected: Bool { kind == .connected }

    var title: String {
        switch kind {
        case .starting: return String(localized: "Starting…")
        case .connecting: return String(localized: "Connecting…")
        case .connected: return String(localized: "Connected")
        case .disconnected: return String(localized: "Not connected")
        case .unreachable: return String(localized: "Phone unreachable")
        case .noNetwork: return String(localized: "No network")
        case .portClosed: return String(localized: "Port 5555 is closed")
        case .unauthorized: return String(localized: "Waiting for approval on the phone")
        case .adbMissing: return String(localized: "adb not found")
        }
    }

    var detail: String? {
        let parts = [device, address].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    func hint(autoReconnect: Bool) -> String? {
        if let note { return note }
        switch kind {
        case .disconnected:
            return autoReconnect ? nil : String(localized: "Auto-reconnect is off. Use “Connect now” to connect.")
        case .unreachable:
            return String(localized: "Is the Mac connected to the phone's hotspot?")
        case .noNetwork:
            return String(localized: "Connect the Mac to the phone's hotspot.")
        case .portClosed:
            return autoReconnect
                ? String(localized: "The phone may have restarted. Plug in the USB cable and wireless mode is turned back on automatically.")
                : String(localized: "The phone may have restarted. Plug in the USB cable and click “Connect now”.")
        case .unauthorized:
            return String(localized: "Accept the “Allow USB debugging?” prompt on the phone.")
        case .adbMissing:
            return String(localized: "Android SDK platform-tools must be installed.")
        case .starting, .connecting, .connected:
            return nil
        }
    }

    var symbolName: String {
        switch kind {
        case .connected: return "iphone.gen3.radiowaves.left.and.right"
        case .starting, .connecting: return "arrow.triangle.2.circlepath"
        case .disconnected, .unreachable, .noNetwork: return "iphone.gen3.slash"
        case .portClosed, .unauthorized, .adbMissing: return "iphone.gen3.badge.exclamationmark"
        }
    }

    var tint: Color {
        switch kind {
        case .connected: return .green
        case .starting, .connecting: return .orange
        case .disconnected, .unreachable, .noNetwork: return .secondary
        case .portClosed, .unauthorized, .adbMissing: return .red
        }
    }
}
