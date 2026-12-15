import Foundation
import SystemConfiguration

enum NetworkInfo {
    /// Android tethering sends this in DHCP option 43 when it shares mobile data.
    private static let androidMarker = "ANDROID_METERED"
    private static let verdicts = VerdictCache()

    /// The phone's address while the Mac is on an Android hotspot: that network's router.
    /// nil on any other network, so no adb command is run there.
    static func phoneAddress() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "ADBWiFi" as CFString, nil, nil) else { return nil }
        let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any]
        let primary = global?["PrimaryService"] as? String
        // Only a service that got its address over DHCP can be on a hotspot.
        let leaseKeys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/[^/]+/DHCP" as CFString) as? [String] ?? []
        let services = leaseKeys.compactMap { $0.split(separator: "/").dropLast().last.map(String.init) }
        // Primary service first; a VPN can be primary while Wi-Fi is on the hotspot.
        for service in services.filter({ $0 == primary }) + services.filter({ $0 != primary }) {
            let key = "State:/Network/Service/\(service)/IPv4" as CFString
            guard let ipv4 = SCDynamicStoreCopyValue(store, key) as? [String: Any],
                  let router = ipv4["Router"] as? String, isIPv4(router),
                  let interface = ipv4["InterfaceName"] as? String else { continue }
            // Names the router by IP and hardware address, so it changes with every new hotspot.
            let signature = ipv4["NetworkSignature"] as? String ?? "\(interface)/\(router)"
            if isAndroidHotspot(signature: signature, interface: interface) { return router }
        }
        return nil
    }

    /// macOS leaves option 43 out of its dynamic store, so the lease is read once per network.
    private static func isAndroidHotspot(signature: String, interface: String) -> Bool {
        if let known = verdicts.value(for: signature) { return known }
        guard let verdict = leaseCameFromAndroidHotspot(interface: interface) else { return false }
        verdicts.set(verdict, for: signature)
        return verdict
    }

    /// nil when the lease couldn't be read; the next check tries again.
    static func leaseCameFromAndroidHotspot(interface: String) -> Bool? {
        let packet = Shell.run("/usr/sbin/ipconfig", ["getpacket", interface], timeout: 3)
        guard !packet.timedOut, packet.exitCode == 0, !packet.output.isEmpty else { return nil }
        return packet.output.contains(androidMarker)
    }

    static func isIPv4(_ text: String) -> Bool {
        let octets = text.split(separator: ".", omittingEmptySubsequences: false)
        return octets.count == 4 && octets.allSatisfy { UInt8($0) != nil }
    }
}

private final class VerdictCache: @unchecked Sendable {
    private let lock = NSLock()
    private var verdicts: [String: Bool] = [:]

    func value(for signature: String) -> Bool? {
        lock.lock()
        defer { lock.unlock() }
        return verdicts[signature]
    }

    func set(_ verdict: Bool, for signature: String) {
        lock.lock()
        defer { lock.unlock() }
        if verdicts.count >= 32 { verdicts.removeAll() }
        verdicts[signature] = verdict
    }
}
