import SwiftUI

@main
struct ADBWiFiApp: App {
    @StateObject private var manager = ConnectionManager()

    var body: some Scene {
        MenuBarExtra {
            StatusPanel(manager: manager)
        } label: {
            Image(systemName: manager.status.symbolName)
                .accessibilityLabel("ADB WiFi: \(manager.status.title)")
        }
        .menuBarExtraStyle(.window)
    }
}
