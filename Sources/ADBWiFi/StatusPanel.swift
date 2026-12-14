import SwiftUI

/// The window that opens from the menu bar icon.
struct StatusPanel: View {
    @ObservedObject var manager: ConnectionManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            VStack(spacing: 10) {
                SwitchRow(title: "Otomatik yeniden bağlan",
                          subtitle: "Bağlantı koparsa kendiliğinden bağlanır",
                          isOn: $manager.autoReconnect)
                SwitchRow(title: "Oturum açılışında başlat",
                          subtitle: nil,
                          isOn: Binding(get: { manager.launchAtLogin },
                                        set: { manager.setLaunchAtLogin($0) }))
            }
            actions
            Divider()
            recentEvents
            Divider()
            footer
        }
        .padding(14)
        .frame(width: 320)
        .onAppear { manager.refreshLoginItemState() }
    }

    private var header: some View {
        let status = manager.status
        return HStack(alignment: .top, spacing: 10) {
            Image(systemName: status.symbolName)
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(status.tint)
                .frame(width: 34, height: 34)
                .background(status.tint.opacity(0.15), in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(status.title)
                    .font(.headline)
                if let detail = status.detail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                if let hint = status.hint(autoReconnect: manager.autoReconnect) {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var actions: some View {
        HStack(spacing: 8) {
            Button {
                manager.connectNow()
            } label: {
                Label("Şimdi bağlan", systemImage: "arrow.clockwise")
            }
            .disabled(manager.status.isConnected || manager.status.kind == .connecting)

            Button {
                manager.disconnect()
            } label: {
                Label("Bağlantıyı kes", systemImage: "xmark")
            }
            .disabled(!manager.status.isConnected)

            Spacer(minLength: 0)
            if manager.status.kind == .connecting {
                ProgressView()
                    .controlSize(.small)
            }
        }
    }

    private var recentEvents: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Son olaylar")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(Array(manager.events.suffix(5).reversed())) { entry in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(entry.date, format: .dateTime.hour().minute().second())
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(entry.text)
                        .lineLimit(2)
                }
                .font(.caption)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var footer: some View {
        HStack {
            if let lastCheck = manager.lastCheck {
                Text("Son kontrol \(lastCheck, format: .dateTime.hour().minute().second())")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Çık") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

private struct SwitchRow: View {
    let title: String
    let subtitle: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.small)
        }
    }
}
