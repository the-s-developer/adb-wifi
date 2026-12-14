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
            log(autoReconnect ? "Otomatik yeniden bağlanma açıldı" : "Otomatik yeniden bağlanma kapatıldı")
            if autoReconnect {
                burstUntil = Date().addingTimeInterval(30)
                enqueue(.check(reconnect: true, manual: false))
            }
        }
    }

    private enum Keys {
        static let autoReconnect = "autoReconnect"
        static let phoneSerial = "phoneSerial"
    }

    private enum Job: Sendable {
        case check(reconnect: Bool, manual: Bool)
        case disconnect(address: String?)
    }

    private static let pollInterval: TimeInterval = 10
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
        phoneSerial = UserDefaults.standard.string(forKey: Keys.phoneSerial)
        refreshLoginItemState()
        // Without this, App Nap stretches the poll timer of a windowless app to minutes.
        activity = ProcessInfo.processInfo.beginActivity(
            options: .userInitiatedAllowingIdleSystemSleep,
            reason: "ADB kablosuz bağlantısını izleme")
        observeSleepAndWake()
        startNetworkMonitor()
        log("Uygulama başladı")
        enqueue(.check(reconnect: autoReconnect, manual: false))
    }

    // MARK: - Panel actions

    func connectNow() {
        log("Elle bağlanılıyor")
        burstUntil = Date().addingTimeInterval(30)
        enqueue(.check(reconnect: true, manual: true))
    }

    func disconnect() {
        // Switch auto mode off first, or the next poll would reconnect right away.
        autoReconnect = false
        enqueue(.disconnect(address: status.address))
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
        } catch {
            log("Giriş öğesi ayarlanamadı: \(error.localizedDescription)")
        }
        refreshLoginItemState()
        if SMAppService.mainApp.status == .requiresApproval {
            log("Sistem Ayarları › Genel › Giriş Öğeleri'nden izin ver")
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

        // While a phone stays unreachable, retries keep the failure icon instead of
        // flashing "connecting" every few seconds.
        let failing: Set<LinkStatus.Kind> = [.unreachable, .noNetwork, .portClosed, .unauthorized, .adbMissing]
        var isManual = false
        if case .check(_, true) = job { isManual = true }
        let showProgress = isManual || !failing.contains(settledKind)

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
        }
    }

    /// A pending disconnect wins; pending checks combine.
    private func merge(_ pending: Job?, _ new: Job) -> Job {
        switch (pending, new) {
        case (_, .disconnect), (nil, _):
            return new
        case (.disconnect(let address)?, _):
            return .disconnect(address: address)
        case let (.check(reconnectA, manualA)?, .check(reconnectB, manualB)):
            return .check(reconnect: reconnectA || reconnectB, manual: manualA || manualB)
        }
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
            log("Bağlantı koptu")
            if settledKind != .connected { burstUntil = Date().addingTimeInterval(60) }
        }
        for event in outcome.events { log(event) }
        if previous != settledKind, !outcome.didConnect {
            log(outcome.status.title)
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
        let hurry = !status.isConnected && Date() < burstUntil
        schedule(after: hurry ? Self.fastPollInterval : Self.pollInterval)
    }

    private func schedule(after interval: TimeInterval) {
        timer?.invalidate()
        let timer = Timer(timeInterval: interval, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.enqueue(.check(reconnect: self.autoReconnect, manual: false))
            }
        }
        timer.tolerance = 0.5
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
        log("Mac uyku moduna geçti")
    }

    private func handleWake() {
        isAsleep = false
        log("Mac uyandı")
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

    private func log(_ text: String) {
        appLog.notice("\(text, privacy: .public)")
        events.append(LogEntry(date: Date(), text: text))
        if events.count > 50 { events.removeFirst(events.count - 50) }
    }
}
