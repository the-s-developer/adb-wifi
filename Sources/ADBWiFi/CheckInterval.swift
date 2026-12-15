import Foundation

/// How often the connection is checked when no wake, network change or drop has prompted a check.
enum CheckInterval: Int, CaseIterable, Identifiable {
    case tenSeconds = 10
    case thirtySeconds = 30
    case oneMinute = 60
    case twoMinutes = 120
    case fiveMinutes = 300
    case fifteenMinutes = 900
    case thirtyMinutes = 1800
    case sixtyMinutes = 3600

    static let standard = CheckInterval.thirtySeconds

    var id: Int { rawValue }
    var seconds: TimeInterval { TimeInterval(rawValue) }

    var title: String {
        rawValue < 60
            ? String(localized: "\(rawValue) sec", comment: "Check interval, e.g. 30 sec")
            : String(localized: "\(rawValue / 60) min", comment: "Check interval, e.g. 5 min")
    }
}
