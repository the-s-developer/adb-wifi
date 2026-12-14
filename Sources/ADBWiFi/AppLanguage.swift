import AppKit
import SwiftUI

/// The UI language: follow macOS, or force English or Turkish for this app only.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system
    case english = "en"
    case turkish = "tr"

    var id: String { rawValue }

    var title: Text {
        switch self {
        case .system: return Text("System")
        case .english: return Text(verbatim: "English")
        case .turkish: return Text(verbatim: "Türkçe")
        }
    }

    /// The language forced through this app's own `AppleLanguages` default, if any.
    static var current: AppLanguage {
        guard let bundleID = Bundle.main.bundleIdentifier,
              let languages = UserDefaults.standard.persistentDomain(forName: bundleID)?["AppleLanguages"] as? [String],
              let first = languages.first else { return .system }
        if first.hasPrefix("tr") { return .turkish }
        if first.hasPrefix("en") { return .english }
        return .system
    }

    /// Strings are picked when the app launches, so switching relaunches it.
    static func select(_ language: AppLanguage) {
        guard language != current else { return }
        if language == .system {
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        } else {
            UserDefaults.standard.set([language.rawValue], forKey: "AppleLanguages")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { NSApplication.shared.terminate(nil) }
            }
        }
    }
}
