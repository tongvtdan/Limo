import Cocoa
import Network
import ServiceManagement
import UserNotifications

let freshSeconds = 600

/// Runs the Blood engine. Returns nil if it cannot run or prints something unreadable.
func runEngine<T: Decodable>(_ type: T.Type, _ arguments: [String], input: Data? = nil) -> T? {
    let process = Process(), output = Pipe(), stdin = Pipe()
    process.executableURL = Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/quota")
    process.arguments = arguments
    process.standardOutput = output
    process.standardInput = stdin
    do { try process.run() } catch { return nil }
    let watchdog = DispatchWorkItem { if process.isRunning { process.terminate() } }
    DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: watchdog)
    if let input = input { try? stdin.fileHandleForWriting.write(contentsOf: input) }
    try? stdin.fileHandleForWriting.close()
    let data = output.fileHandleForReading.readDataToEndOfFile()
    process.waitUntilExit()
    watchdog.cancel()
    return try? JSONDecoder().decode(type, from: data)
}

final class Store: ObservableObject {
    let defaults: UserDefaults
    /// False for rendering fixtures: no processes, timers, alerts or preference writes.
    let live: Bool
    var changed: () -> Void = {}

    @Published var now = Int(Date().timeIntervalSince1970)
    @Published var current: [Provider: Snapshot] = [:]
    @Published var lastGood: [Provider: Snapshot] = [:]
    @Published var busy: Set<Provider> = []
    @Published var online = true
    @Published var verdict = Verdict(alerts: [], ledger: [], low: "", alternative: "")
    @Published var alertsDenied = false
    @Published var loginError = ""

    @Published var used: Bool { didSet { save(used, "used") } }
    @Published var focus: Bool { didSet { save(focus, "focus") } }
    @Published var exactTime: Bool { didSet { save(exactTime, "exactTime") } }
    /// "system", "light" or "dark". Applies to the panel; the menu bar item follows the menu bar.
    @Published var theme: String { didSet { save(theme, "theme") } }
    @Published var order: [String] { didSet { save(order, "order"); evaluate() } }
    @Published var disabled: Set<String> { didSet { save(Array(disabled), "disabled"); evaluate() } }
    @Published var unpinned: Set<String> { didSet { save(Array(unpinned), "unpinned"); evaluate() } }
    /// Empty shows every pinned provider in the menu bar.
    @Published var onlyInMenu: String { didSet { save(onlyInMenu, "onlyInMenu") } }
    @Published var aliases: [String: String] { didSet { save(aliases, "aliases") } }
    @Published var alerts: Bool { didSet { save(alerts, "alerts"); if alerts { requestAlerts() } } }
    /// Allows Grok's undocumented request while its documented command is unavailable.
    @Published var grokExperimental: Bool { didSet { save(grokExperimental, "grokExperimental"); grokSettingChanged() } }

    private var lastAttempt: [Provider: Int] = [:]
    private var failures: [Provider: Int] = [:]
    private var asleep = false
    private var permitted: Bool?
    private let monitor = NWPathMonitor()
    private var timer: Timer?

    init(defaults: UserDefaults, live: Bool) {
        self.defaults = defaults
        self.live = live
        used = defaults.bool(forKey: "used")
        focus = defaults.bool(forKey: "focus")
        exactTime = defaults.bool(forKey: "exactTime")
        let savedTheme = defaults.string(forKey: "theme") ?? ""
        theme = ["light", "dark"].contains(savedTheme) ? savedTheme : "system"
        let saved = defaults.stringArray(forKey: "order") ?? []
        let known = Provider.allCases.map(\.rawValue)
        order = saved.filter(known.contains) + known.filter { !saved.contains($0) }
        disabled = Set(defaults.stringArray(forKey: "disabled") ?? [])
        unpinned = Set(defaults.stringArray(forKey: "unpinned") ?? [])
        onlyInMenu = defaults.string(forKey: "onlyInMenu") ?? ""
        aliases = defaults.dictionary(forKey: "aliases") as? [String: String] ?? [:]
        alerts = defaults.object(forKey: "alerts") as? Bool ?? true
        grokExperimental = defaults.object(forKey: "grokExperimental") as? Bool ?? false
        if let data = defaults.data(forKey: "lastGood"), let cached = try? JSONDecoder().decode([Snapshot].self, from: data) {
            for s in cached {
                guard let p = Provider(rawValue: s.provider), !disabled.contains(p.rawValue),
                      p != .grok || s.experimental != true || grokExperimental else { continue }
                lastGood[p] = s
                current[p] = s
            }
        }
        for p in Provider.allCases where defaults.bool(forKey: p.rawValue + "Blocked") && !disabled.contains(p.rawValue) {
            current[p] = Snapshot(provider: p.rawValue, state: "blocked", plan: "", account: "", observed: 0, partial: false, windows: [])
        }
    }

    private func save(_ value: Any, _ key: String) {
        if live { defaults.set(value, forKey: key) }
        changed()
    }

    var providers: [Provider] { order.compactMap(Provider.init).filter { !disabled.contains($0.rawValue) } }
    var menuProviders: [Provider] {
        if let one = Provider(rawValue: onlyInMenu), providers.contains(one) { return [one] }
        return providers.filter { !unpinned.contains($0.rawValue) }
    }

    /// The state to show, which may differ from the last engine answer.
    func state(_ p: Provider) -> String {
        if !online { return "offline" }
        guard let s = current[p] else { return "loading" }
        if s.state == "ok" && now - s.observed > freshSeconds { return "stale" }
        return s.state
    }

    /// Current windows only: fresh, successful and not past their reset.
    func windows(_ p: Provider) -> [QuotaWindow] {
        guard state(p) == "ok", let s = current[p] else { return [] }
        return s.windows.filter { $0.reset == 0 || $0.reset > now }
    }

    func tightest(_ p: Provider) -> QuotaWindow? {
        windows(p).filter { $0.scope.isEmpty }.min { ($0.left, $0.reset) < ($1.left, $1.reset) }
    }

    func start() {
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in self?.asleep = true }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            // The network usually returns a few seconds after wake.
            DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                self?.asleep = false
                self?.lastAttempt = [:]
                self?.tick()
            }
        }
        monitor.pathUpdateHandler = { [weak self] path in
            DispatchQueue.main.async {
                guard let self = self else { return }
                let up = path.status == .satisfied
                if up && !self.online { self.lastAttempt = [:]; self.failures = [:] }
                self.online = up
                self.tick()
            }
        }
        monitor.start(queue: .global(qos: .utility))
        let timer = Timer(timeInterval: 15, repeats: true) { [weak self] _ in self?.tick() }
        timer.tolerance = 5
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        checkAlertPermission()
        if alerts { requestAlerts() }
        tick()
    }

    /// Every five minutes while in use, every fifteen when idle, doubling up to thirty on failure.
    private func interval(_ p: Provider) -> Int {
        let count = failures[p] ?? 0
        if count > 0 { return min(300 << min(count - 1, 3), 1800) }
        let idle = CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!)
        return idle > 600 ? 900 : 300
    }

    func tick() {
        now = Int(Date().timeIntervalSince1970)
        changed()
        if asleep || !online { return }
        for p in providers {
            if current[p]?.state == "blocked" { continue }
            let attempted = lastAttempt[p] ?? 0
            let passedReset = current[p]?.windows.contains { $0.reset > 0 && $0.reset <= now && $0.reset > attempted } ?? false
            if attempted == 0 || passedReset || now - attempted >= interval(p) { refresh(p) }
        }
    }

    /// Called when the popover opens: refresh anything not read in the last five minutes.
    func refreshIfOld() {
        for p in providers where current[p]?.state != "blocked" {
            if now - (lastAttempt[p] ?? 0) >= 300 { refresh(p) }
        }
    }

    /// Leaves a paused provider alone: only its own "Try once" button spends another check.
    func refreshAll() { providers.filter { current[$0]?.state != "blocked" }.forEach(refresh) }

    private func binary(_ p: Provider) -> String {
        if let custom = defaults.string(forKey: p.rawValue + "Path") { return custom }
        let home = NSHomeDirectory()
        return ["\(home)/.local/bin/", "/opt/homebrew/bin/", "/usr/local/bin/", "\(home)/.grok/bin/"]
            .map { $0 + p.cli }.first { FileManager.default.isExecutableFile(atPath: $0) } ?? p.cli
    }

    /// One request per provider at a time.
    func refresh(_ p: Provider) {
        if !live || busy.contains(p) || !online { return }
        busy.insert(p)
        lastAttempt[p] = Int(Date().timeIntervalSince1970)
        let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Limo/probe")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var arguments = [p.rawValue, binary(p), folder.path, String(lastAttempt[p]!)]
        let experimentalAllowed = grokExperimental
        if p == .grok && experimentalAllowed { arguments.append("experimental") }
        DispatchQueue.global(qos: .utility).async {
            let answer = runEngine(Snapshot.self, arguments)
            DispatchQueue.main.async {
                // A reading started under the old Grok setting is discarded and asked again.
                if p == .grok && experimentalAllowed != self.grokExperimental {
                    self.busy.remove(p)
                    self.refresh(p)
                    return
                }
                self.receive(p, answer)
            }
        }
    }

    private func receive(_ p: Provider, _ answer: Snapshot?) {
        busy.remove(p)
        now = Int(Date().timeIntervalSince1970)
        guard !disabled.contains(p.rawValue) else { return }
        let snapshot = answer ?? Snapshot(provider: p.rawValue, state: "error", plan: "", account: "", observed: now, partial: false, windows: [])
        current[p] = snapshot
        defaults.set(snapshot.state == "blocked", forKey: p.rawValue + "Blocked")
        if snapshot.state == "ok" {
            failures[p] = 0
            lastGood[p] = snapshot
            persistReadings()
        } else {
            failures[p, default: 0] += 1
        }
        evaluate()
        changed()
    }

    private func grokSettingChanged() {
        if !live { return }
        if !grokExperimental {
            if current[.grok]?.experimental == true { current[.grok] = nil }
            if lastGood[.grok]?.experimental == true { lastGood[.grok] = nil }
            persistReadings()
            evaluate()
        }
        lastAttempt[.grok] = nil
        tick()
    }

    private func persistReadings() {
        if live { defaults.set(try? JSONEncoder().encode(Array(lastGood.values)), forKey: "lastGood") }
    }

    /// Disconnecting removes everything stored for that provider.
    func setConnected(_ p: Provider, _ on: Bool) {
        if on {
            disabled.remove(p.rawValue)
            lastAttempt[p] = nil
            tick()
        } else {
            current[p] = nil
            lastGood[p] = nil
            failures[p] = nil
            aliases[p.rawValue] = nil
            if live { defaults.removeObject(forKey: p.rawValue + "Blocked") }
            if live { saveLedger(ledger().filter { !$0.key.hasPrefix(p.rawValue + "|") }) }
            disabled.insert(p.rawValue)
            persistReadings()
        }
    }

    private func ledger() -> [Mark] {
        defaults.data(forKey: "ledger").flatMap { try? JSONDecoder().decode([Mark].self, from: $0) } ?? []
    }

    private func saveLedger(_ marks: [Mark]) {
        defaults.set(try? JSONEncoder().encode(marks), forKey: "ledger")
    }

    /// Alert and suggestion rules live in the Blood engine.
    func evaluate() {
        if !live { return }
        // The engine needs every field, including ones older caches and placeholders leave out.
        let readings = providers.compactMap { current[$0] }.map { reading -> Snapshot in
            var complete = reading
            complete.experimental = reading.experimental ?? false
            return complete
        }
        let input = RulesInput(now: Int(Date().timeIntervalSince1970), order: providers.map(\.rawValue),
                               pinned: menuProviders.map(\.rawValue), snapshots: readings, ledger: ledger())
        guard let data = try? JSONEncoder().encode(input), let result = runEngine(Verdict.self, ["rules"], input: data) else { return }
        verdict = result
        // Until the permission prompt is answered, keep alerts pending.
        if alerts && permitted == nil { return }
        // Saved before posting and on the main thread, so the next evaluation cannot repeat them.
        saveLedger(result.ledger)
        if alerts && permitted == true { result.alerts.forEach(post) }
    }

    /// The user can change the permission in System Settings at any time.
    func checkAlertPermission() {
        if !live { return }
        UNUserNotificationCenter.current().getNotificationSettings { settings in
            DispatchQueue.main.async {
                if settings.authorizationStatus == .notDetermined { return }
                let allowed = settings.authorizationStatus != .denied
                let first = self.permitted == nil
                self.permitted = allowed
                self.alertsDenied = !allowed
                if first { self.evaluate() }
            }
        }
    }

    private func requestAlerts() {
        if !live { return }
        UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound]) { granted, _ in
            DispatchQueue.main.async { self.permitted = granted; self.alertsDenied = !granted; self.evaluate() }
        }
    }

    private func post(_ alert: Alert) {
        guard let p = Provider(rawValue: alert.provider) else { return }
        let content = UNMutableNotificationContent()
        let resets = alert.reset == 0 ? "" : " Resets in \(Format.countdown(alert.reset, now: now))."
        content.title = alert.level == 0 ? "\(p.name) capacity restored" : "\(p.name) · \(Format.percent(alert.left)) remaining"
        content.body = "\(alert.window) limit, \(Format.percent(alert.left)) remaining.\(resets)"
        if let other = Provider(rawValue: alert.alternative) { content.body += " \(other.name) has capacity." }
        let id = "\(alert.provider).\(alert.window).\(alert.level)"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }

    var launchesAtLogin: Bool { SMAppService.mainApp.status == .enabled }
    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = SMAppService.mainApp.status == .requiresApproval ? "Approve it in System Settings → Login Items." : ""
        } catch {
            loginError = "macOS refused: \(error.localizedDescription)"
        }
        objectWillChange.send()
    }
}