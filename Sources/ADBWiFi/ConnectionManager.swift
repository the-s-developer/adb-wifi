import AppKit
import Network
import ServiceManagement
import os

let appLog = Logger(subsystem: "local.ADBWiFi", category: "link")

struct LogEntry: Identifiable {
    let id = UUID()
    let date: Date
    let text: String
}

/// Owns the connection state: polls the phone, reacts to sleep/wake and network
/// changes, and reconnects while auto mode is on.
@MainActor
final class ConnectionManager: ObservableObject {
    @Published private(set) var status = LinkStatus(kind: .starting)
    @Published private(set) var events: [LogEntry] = []
    @Published private(set) var lastCheck: Date?
    @Published private(set) var launchAtLogin = false
    @Published var autoReconnect: Bool {
        didSet {
            guard autoReconnect != oldValue else { return }
            UserDefaults.standard.set(autoReconnect, forKey: Keys.autoReconnect)
            log(autoReconnect ? "Auto-reconnect turned on" : "Auto-reconnect turned off")
            if autoReconnect {
                burstUntil = Date().addingTimeInterval(30)
                enqueue(.check(reconnect: true, manual: false))
            }
        }
    }
    @Published var checkInterval: CheckInterval {
        didSet {
            guard checkInterval != oldValue else { return }
            UserDefaults.standard.set(checkInterval.rawValue, forKey: Keys.checkInterval)
            log("Check interval: \(checkInterval.title)")
            // Switch to the new pace now rather than after the old, possibly long, wait.
            if !isBusy { scheduleNextCheck() }
        }
    }

    private enum Keys {
        static let autoReconnect = "autoReconnect"
        static let checkInterval = "checkInterval"
        static let phoneSerial = "phoneSerial"
    }

    private enum Job: Sendable {
        case check(reconnect: Bool, manual: Bool)
        case disconnect(address: String?)
        case enableWireless
        case restartServer

        /// Everything except a routine poll was asked for by the user.
        var isUserAction: Bool {
            if case .check(_, let manual) = self { return manual }
            return true
        }
    }

    /// Retry pace for a short while after a wake, a network change or a drop.
    private static let fastPollInterval: TimeInterval = 3

    private let worker = LinkWorker()
    private var isBusy = false
    private var pendingJob: Job?
    private var settledKind = LinkStatus.Kind.starting
    private var deviceName: String?
    private var phoneSerial: String?
    private var timer: Timer?
    /// Until this moment a dropped link is retried every few seconds instead of every poll.
    private var burstUntil = Date.distantPast
    private var isAsleep = false
    private var pathMonitor: NWPathMonitor?
    private var sawInitialPath = false
    private var networkDebounce: DispatchWorkItem?
    private var observers: [NSObjectProtocol] = []
    private var activity: NSObjectProtocol?

    init() {
        autoReconnect = UserDefaults.standard.object(forKey: Keys.autoReconnect) as? Bool ?? true
        checkInterval = CheckInterval(rawValue: UserDefaults.standard.integer(forKey: Keys.checkInterval)) ?? .standard
        phoneSerial = UserDefaults.standard.string(forKey: Keys.phoneSerial)
        refreshLoginItemState()
        // Without this, App Nap stretches the poll timer of a windowless app to minutes.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "Watching the wireless adb connection")
        observeSleepAndWake()
        startNetworkMonitor()
        log("App started")
        enqueue(.check(reconnect: autoReconnect, manual: false))
    }

    // MARK: - Panel actions

    func connectNow() {
        log("Connecting manually")
        burstUntil = Date().addingTimeInterval(30)
        enqueue(.check(reconnect: true, manual: true))
    }

    func disconnect() {
        // Switch auto mode off first, or the next poll would reconnect right away.
        autoReconnect = false
        enqueue(.disconnect(address: status.address))
    }

    /// Runs `adb tcpip 5555` on the phone plugged in over USB, then connects over the hotspot.
    func enableWirelessOverUSB() {
        burstUntil = Date().addingTimeInterval(30)
        enqueue(.enableWireless)
    }

    /// Restarts the adb server (every adb connection drops), then reconnects.
    func restartServer() {
        burstUntil = Date().addingTimeInterval(30)
        enqueue(.restartServer)
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            log("Couldn't change the login item: \(error.localizedDescription)")
        }
        refreshLoginItemState()
        if SMAppService.mainApp.status == .requiresApproval {
            log("Allow it in System Settings › General › Login Items")
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    func refreshLoginItemState() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    // MARK: - Checks

    private func enqueue(_ job: Job) {
        guard !isBusy else {
            pendingJob = merge(pendingJob, job)
            return
        }
        isBusy = true
        timer?.invalidate()

        // While a phone stays unreachable, routine retries keep the failure icon instead of
        // flashing "connecting" every few seconds.
        let failing: Set<LinkStatus.Kind> = [.unreachable, .noHotspot, .portClosed, .unauthorized, .adbMissing]
        let showProgress = job.isUserAction || !failing.contains(settledKind)

        let progress: @Sendable (LinkStatus) -> Void = { [weak self] update in
            guard showProgress else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.status = update }
            }
        }
        let completion: @Sendable (CheckOutcome) -> Void = { [weak self] outcome in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.finish(outcome, after: job) }
            }
        }

        switch job {
        case .check(let reconnect, _):
            worker.check(reconnect: reconnect, deviceName: deviceName, phoneSerial: phoneSerial,
                         progress: progress, completion: completion)
        case .disconnect(let address):
            worker.disconnect(address: address, deviceName: deviceName, completion: completion)
        case .enableWireless:
            worker.enableWireless(deviceName: deviceName, phoneSerial: phoneSerial,
                                  progress: progress, completion: completion)
        case .restartServer:
            worker.restartServer(deviceName: deviceName, phoneSerial: phoneSerial,
                                 progress: progress, completion: completion)
        }
    }

    /// Pending checks combine; a pending user action outranks a check, and a newer
    /// user action replaces whatever was pending.
    private func merge(_ pending: Job?, _ new: Job) -> Job {
        guard let pending else { return new }
        if case let .check(reconnectA, manualA) = pending, case let .check(reconnectB, manualB) = new {
            return .check(reconnect: reconnectA || reconnectB, manual: manualA || manualB)
        }
        if case .check = new { return pending }
        return new
    }

    private func finish(_ outcome: CheckOutcome, after job: Job) {
        let previous = settledKind
        status = outcome.status
        settledKind = outcome.status.kind
        lastCheck = Date()
        if let name = outcome.status.device { deviceName = name }
        if let serial = outcome.hardwareSerial, serial != phoneSerial {
            phoneSerial = serial
            UserDefaults.standard.set(serial, forKey: Keys.phoneSerial)
        }

        // A drop counts even when the same check already reconnected.
        let dropped = previous == .connected && (settledKind != .connected || outcome.didConnect)
        if dropped, case .check = job {
            log("Connection lost")
            if settledKind != .connected { burstUntil = Date().addingTimeInterval(60) }
        }
        for event in outcome.events { record(event) }
        if previous != settledKind, !outcome.didConnect {
            record(outcome.status.title)
        }

        isBusy = false
        if let next = pendingJob {
            pendingJob = nil
            enqueue(next)
        } else {
            scheduleNextCheck()
        }
    }

    private func scheduleNextCheck() {
        guard !isAsleep else { return }
        // Fast retries only make sense when a failed check is followed by a reconnect.
        let hurry = autoReconnect && !status.isConnected && Date() < burstUntil
        schedule(after: hurry ? Self.fastPollInterval : checkInterval.seconds)
    }

    private func schedule(after interval: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.enqueue(.check(reconnect: self.autoReconnect, manual: false))
            }
        }
        // Slack lets macOS batch wake-ups: a tenth of the wait, at most 30 s.
        timer.tolerance = min(interval / 10, 30)
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    // MARK: - Sleep, wake and network changes

    private func observeSleepAndWake() {
        let center = NSWorkspace.shared.notificationCenter
        observers.append(center.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleSleep() }
        })
        observers.append(center.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleWake() }
        })
    }

    private func handleSleep() {
        isAsleep = true
        timer?.invalidate()
        log("Mac went to sleep")
    }

    private func handleWake() {
        isAsleep = false
        log("Mac woke up")
        burstUntil = Date().addingTimeInterval(90)
        // Give Wi-Fi a few seconds to rejoin the hotspot before the first try.
        schedule(after: 3)
    }

    private func startNetworkMonitor() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated { self?.networkChanged() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "local.ADBWiFi.network"))
        pathMonitor = monitor
    }

    private func networkChanged() {
        // The first callback only reports the path as it was at launch.
        guard sawInitialPath else {
            sawInitialPath = true
            return
        }
        guard !isAsleep else { return }
        burstUntil = Date().addingTimeInterval(60)
        networkDebounce?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.enqueue(.check(reconnect: self.autoReconnect, manual: false))
            }
        }
        networkDebounce = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 2, execute: work)
    }

    // MARK: - Event list

    private func log(_ message: String.LocalizationValue) {
        record(String(localized: message))
    }

    /// Adds an already localized line to the panel's event list and the system log.
    private func record(_ text: String) {
        appLog.notice("\(text, privacy: .public)")
        events.append(LogEntry(date: Date(), text: text))
        if events.count > 50 { events.removeFirst(events.count - 50) }
    }
}
