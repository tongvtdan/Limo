import Cocoa
import SwiftUI

/// Draws the real panel with fixed sample readings, for visual review without provider access.
func render(into folder: URL) {
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let defaults = UserDefaults(suiteName: "local.dantino.Limo.render")!
    let store = Store(defaults: defaults, live: false)
    let now = store.now
    func window(_ id: String, _ label: String, _ left: Double, _ seconds: Int, scope: String = "") -> QuotaWindow {
        QuotaWindow(id: id, label: label, scope: scope, minutes: id == "session" ? 300 : 10080, used: 100 - left, left: left, reset: now + seconds)
    }
    func reading(_ p: Provider, _ state: String, _ windows: [QuotaWindow], experimental: Bool = false) -> Snapshot {
        let plan = [Provider.claude: "pro", .codex: "plus", .gemini: "", .grok: "Free"][p] ?? ""
        return Snapshot(provider: p.rawValue, state: state, plan: plan, account: "", observed: now - 120, partial: false, experimental: experimental, windows: windows)
    }
    let normal: [Provider: Snapshot] = [
        .claude: reading(.claude, "ok", [window("session", "5h", 88, 6_720), window("week", "Week", 40, 417_600), window("week.Fable", "Week · Fable", 12, 417_600, scope: "Fable")]),
        .codex: reading(.codex, "ok", [window("codex.primary", "Week", 35, 518_400)]),
        .gemini: reading(.gemini, "ok", [window("gemini-weekly", "Week", 73, 507_600)]),
        .grok: reading(.grok, "ok", [window("plan", "Week", 0, 79_980)], experimental: true),
    ]
    let trouble: [Provider: Snapshot] = [
        .claude: reading(.claude, "ok", [window("session", "5h", 8, 6_720), window("week", "Week", 40, 417_600)]),
        .codex: reading(.codex, "reconnect", []),
        .gemini: reading(.gemini, "not_installed", []),
        .grok: reading(.grok, "route", []),
    ]
    var spare = trouble
    spare[.codex] = normal[.codex]
    let shots: [(String, [Provider: Snapshot], Bool, Bool, NSAppearance.Name, Bool, Bool)] = [
        ("windows-remaining-dark", normal, false, false, .darkAqua, false, false),
        ("windows-used-light", normal, false, true, .aqua, false, false),
        ("focus-remaining-light", normal, true, false, .aqua, false, false),
        ("focus-used-dark", normal, true, true, .darkAqua, false, false),
        ("low-reconnect-dark", trouble, false, false, .darkAqua, false, false),
        ("low-suggestion-light", spare, false, false, .aqua, false, false),
        ("details-dark", normal, true, false, .darkAqua, false, true),
        ("settings-dark", normal, false, false, .darkAqua, true, false),
        ("settings-light", normal, false, false, .aqua, true, false),
    ]
    for (name, data, focus, used, appearance, settings, details) in shots {
        store.current = data
        store.focus = focus
        store.used = used
        store.verdict = Verdict(alerts: [], ledger: [], low: "", alternative: "")
        if name.hasPrefix("low") { store.verdict = Verdict(alerts: [], ledger: [], low: "claude", alternative: "codex") }
        let panel = Panel(store: store, settings: settings, expanded: details ? [.claude] : [])
        let host = NSHostingView(rootView: panel.background(Color(nsColor: .windowBackgroundColor)))
        let frame = NSRect(origin: .zero, size: host.fittingSize)
        let window = NSWindow(contentRect: frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: appearance)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { continue }
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent(name + ".png"))
        print("\(name) \(Int(frame.width))x\(Int(frame.height))")
    }
    renderMenuBar(into: folder)
}
/// The menu bar readout on a light and a dark bar, tinted the way macOS tints a template image.
private func renderMenuBar(into folder: URL) {
    let parts: [(provider: Provider, value: String)] = [(.claude, "39%"), (.codex, "33%"), (.gemini, "73%"), (.grok, "0%")]
    let readout = Logo.menuReadout(parts, suffix: "left")
    let size = NSSize(width: readout.size.width + 32, height: 60)
    let canvas = NSImage(size: size, flipped: false) { _ in
        for (row, colors) in [(NSColor(white: 0.93, alpha: 1), NSColor.black), (NSColor(white: 0.14, alpha: 1), NSColor.white)].enumerated() {
            let bar = NSRect(x: 0, y: CGFloat(1 - row) * 30, width: size.width, height: 30)
            colors.0.setFill()
            bar.fill()
            let tinted = NSImage(size: readout.size, flipped: false) { rect in
                readout.draw(in: rect)
                colors.1.setFill()
                rect.fill(using: .sourceAtop)
                return true
            }
            tinted.draw(in: NSRect(x: 16, y: bar.minY + 6, width: readout.size.width, height: readout.size.height))
        }
        return true
    }
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width) * 3, pixelsHigh: Int(size.height) * 3, bitsPerSample: 8,
                                  samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    bitmap.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    canvas.draw(in: NSRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    try? bitmap.representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("menubar.png"))
    print("menubar \(Int(readout.size.width))x\(Int(readout.size.height))")
}
