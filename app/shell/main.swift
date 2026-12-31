import Cocoa
import SwiftUI

final class App: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    let popover = NSPopover()
    let store: Store
    var keys: Any?
    var menuText = ""
    var systemTheme: NSKeyValueObservation?

    init(store: Store) { self.store = store }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item.button?.target = self
        item.button?.action = #selector(clicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseUp])
        item.button?.font = .monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
        let host = NSHostingController(rootView: Panel(store: store))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        // Lay out once now so the first click does not pay for it.
        _ = host.view.fittingSize
        store.changed = { [weak self] in DispatchQueue.main.async { self?.redraw() } }
        systemTheme = NSApp.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.applyTheme() }
        }
        redraw()
        store.start()
        if CommandLine.arguments.contains("--selftest") { selfTest() }
    }

    func redraw() {
        applyTheme()
        let shown = store.menuProviders
        let parts = shown.map { p -> (provider: Provider, value: String) in
            (p, store.tightest(p).map { Format.percent(store.used ? $0.used : $0.left) } ?? "—")
        }
        let suffix = shown.contains { store.tightest($0) != nil } ? (store.used ? "used" : "left") : ""
        let text = (parts.map { "\($0.provider.name) \($0.value)" }.joined(separator: " · ") + " " + suffix).trimmingCharacters(in: .whitespaces)
        if parts.isEmpty {
            item.button?.image = Logo.menuIcon
            item.button?.imagePosition = Logo.menuIcon == nil ? .noImage : .imageOnly
            item.button?.title = Logo.menuIcon == nil ? "Limo" : ""
            menuText = ""
        } else if text != menuText {
            item.button?.title = ""
            item.button?.image = Logo.menuReadout(parts, suffix: suffix)
            item.button?.imagePosition = .imageOnly
            menuText = text
        }
        item.button?.setAccessibilityLabel("Limo: " + shown.map { p in
            guard let w = store.tightest(p) else { return "\(p.name) no current reading" }
            return "\(p.name) \(Format.percent(store.used ? w.used : w.left)) \(store.used ? "used" : "remaining")"
        }.joined(separator: ", "))
        item.button?.toolTip = (["Limo"] + shown.map { p in
            guard let w = store.tightest(p) else { return "\(p.name): no current reading" }
            return "\(p.name): \(w.label) · \(Format.percent(w.left)) remaining · \(Format.percent(w.used)) used · resets in \(Format.countdown(w.reset, now: store.now))"
        }).joined(separator: "\n")
    }

    /// Without an explicit appearance a popover copies the menu bar's, which can differ from
    /// the system theme, so "system" is applied explicitly too.
    func applyTheme() {
        let name: NSAppearance.Name? = store.theme == "light" ? .aqua : store.theme == "dark" ? .darkAqua : nil
        let appearance = name.flatMap { NSAppearance(named: $0) } ?? NSApp.effectiveAppearance
        if popover.appearance?.name != appearance.name { popover.appearance = appearance }
    }

    @objc func clicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            let menu = NSMenu()
            menu.addItem(withTitle: "Refresh", action: #selector(refresh), keyEquivalent: "").target = self
            menu.addItem(withTitle: "Quit Limo", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
            item.menu = menu
            item.button?.performClick(nil)
            item.menu = nil
            return
        }
        toggle()
    }

    @objc func refresh() { store.refreshAll() }

    func toggle() {
        if popover.isShown { popover.performClose(nil); return }
        guard let button = item.button else { return }
        store.tick()
        applyTheme()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        NSApp.activate(ignoringOtherApps: true)
        popover.contentViewController?.view.window?.makeKey()
        keys = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 { self?.popover.performClose(nil); return nil }
            return event
        }
        store.checkAlertPermission()
        store.refreshIfOld()
    }

    func popoverDidClose(_ notification: Notification) {
        if let keys = keys { NSEvent.removeMonitor(keys) }
        keys = nil
    }

    /// Waits for live readings, then exercises the real status item and popover.
    func selfTest() {
        var waited = 0
        Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [self] timer in
            waited += 1
            if waited < 60 && (!store.busy.isEmpty || store.providers.contains { store.current[$0] == nil }) { return }
            timer.invalidate()
            redraw()
            print("title=\(menuText)")
            print("openAtLogin=\(store.launchesAtLogin) width=\(Int(item.button?.window?.frame.width ?? 0))")
            for p in store.providers {
                print("\(p.rawValue) state=\(store.state(p)) experimental=\(store.current[p]?.experimental == true) windows=\(store.windows(p).map { "\($0.label):\($0.left)" })")
            }
            for round in ["first", "repeat"] {
                let start = DispatchTime.now().uptimeNanoseconds
                toggle()
                print("\(round) open=\(popover.isShown) ms=\((DispatchTime.now().uptimeNanoseconds - start) / 1_000_000) size=\(popover.contentSize)")
                toggle()
            }
            let mode = store.used
            store.used.toggle()
            redraw()
            print("switched=\(menuText)")
            store.used = mode
            let theme = store.theme
            toggle()
            for choice in ["light", "dark", "system"] {
                store.theme = choice
                applyTheme()
                RunLoop.main.run(until: Date().addingTimeInterval(0.2))
                let showing = popover.contentViewController?.view.effectiveAppearance.name.rawValue ?? "none"
                print("theme=\(choice) panel=\(showing) system=\(NSApp.effectiveAppearance.name.rawValue)")
            }
            store.theme = theme
            toggle()
            print("closed=\(!popover.isShown)")
            fflush(stdout)
            exit(0)
        }
    }
}

// A helper that exits early must not take the app down with it.
signal(SIGPIPE, SIG_IGN)

let arguments = CommandLine.arguments
let application = NSApplication.shared
application.setActivationPolicy(.accessory)

// Tests point this at a throwaway preference domain.
let suite = ProcessInfo.processInfo.environment["LIMO_SUITE"]
let preferences = suite.flatMap { UserDefaults(suiteName: $0) } ?? .standard

if let index = arguments.firstIndex(of: "--render"), arguments.count > index + 1 {
    render(into: URL(fileURLWithPath: arguments[index + 1]))
} else {
    let others = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
    if others.contains(where: { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }) && !arguments.contains("--selftest") {
        exit(0)
    }
    let delegate = App(store: Store(defaults: preferences, live: true))
    application.delegate = delegate
    application.run()
}