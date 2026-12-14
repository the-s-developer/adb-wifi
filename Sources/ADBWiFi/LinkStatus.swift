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
        case .starting: return "Başlatılıyor…"
        case .connecting: return "Bağlanıyor…"
        case .connected: return "Bağlı"
        case .disconnected: return "Bağlı değil"
        case .unreachable: return "Telefona ulaşılamıyor"
        case .noNetwork: return "Ağ bağlantısı yok"
        case .portClosed: return "5555 portu kapalı"
        case .unauthorized: return "Telefonda onay bekleniyor"
        case .adbMissing: return "adb bulunamadı"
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
            return autoReconnect ? nil : "Otomatik mod kapalı. “Şimdi bağlan” ile bağlanabilirsin."
        case .unreachable:
            return "Mac telefonun hotspot'una bağlı mı?"
        case .noNetwork:
            return "Mac'i telefonun hotspot'una bağla."
        case .portClosed:
            return autoReconnect
                ? "Telefon yeniden başlamış olabilir. USB kablosunu tak; kablosuz mod otomatik açılır."
                : "Telefon yeniden başlamış olabilir. USB kablosunu takıp “Şimdi bağlan”a bas."
        case .unauthorized:
            return "Telefondaki “USB hata ayıklamasına izin verilsin mi?” penceresini onayla."
        case .adbMissing:
            return "Android SDK platform-tools kurulu olmalı."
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
