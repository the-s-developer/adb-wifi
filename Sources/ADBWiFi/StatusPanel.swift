import SwiftUI

/// The window that opens from the menu bar icon.
struct StatusPanel: View {
    @ObservedObject var manager: ConnectionManager

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            VStack(spacing: 10) {
                SwitchRow(title: "Auto-reconnect",
                          subtitle: "Reconnects by itself when the link drops",
                          isOn: $manager.autoReconnect)
                intervalRow
                SwitchRow(title: "Open at login",
                          subtitle: nil,
                          isOn: Binding(get: { manager.launchAtLogin },
                                        set: { manager.setLaunchAtLogin($0) }))
                languageRow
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

    private var intervalRow: some View {
        HStack {
            Text("Check interval")
            Spacer()
            Picker("Check interval", selection: $manager.checkInterval) {
                ForEach(CheckInterval.allCases) { interval in
                    Text(interval.title).tag(interval)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
    }

    private var languageRow: some View {
        HStack {
            Text("Language")
            Spacer()
            Picker("Language", selection: Binding(get: { AppLanguage.current },
                                                  set: { AppLanguage.select($0) })) {
                ForEach(AppLanguage.allCases) { language in
                    language.title.tag(language)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .fixedSize()
        }
    }

    private var isWorking: Bool { manager.status.kind == .connecting }

    private var actions: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Button {
                    manager.connectNow()
                } label: {
                    Label("Connect now", systemImage: "arrow.clockwise")
                }
                .disabled(isWorking || manager.status.isConnected)

                Button {
                    manager.disconnect()
                } label: {
                    Label("Disconnect", systemImage: "xmark")
                }
                .disabled(isWorking || !manager.status.isConnected)

                Spacer(minLength: 0)
                if isWorking {
                    ProgressView()
                        .controlSize(.small)
                }
            }
            HStack(spacing: 8) {
                Button {
                    manager.enableWirelessOverUSB()
                } label: {
                    Label("Enable 5555 via USB", systemImage: "cable.connector")
                }
                .help("Runs adb tcpip 5555 on the phone plugged in over USB, then connects over the hotspot.")

                Button {
                    manager.restartServer()
                } label: {
                    Label("Restart adb", systemImage: "arrow.counterclockwise")
                }
                .help("Restarts the adb server, then reconnects. Every adb connection drops, Android Studio's too.")
            }
            .controlSize(.small)
            .disabled(isWorking)
        }
    }

    private var recentEvents: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Recent events")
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
                Text("Last check \(lastCheck, format: .dateTime.hour().minute().second())")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Quit") { NSApplication.shared.terminate(nil) }
                .keyboardShortcut("q")
        }
    }
}

private struct SwitchRow: View {
    let title: LocalizedStringKey
    let subtitle: LocalizedStringKey?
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
