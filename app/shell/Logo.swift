import Cocoa

/// Limo artwork and system symbols for provider identification.
enum Logo {
    static let onDark = headerLogo("dark")
    static let onLight = headerLogo("light")
    private static func headerLogo(_ background: String) -> NSImage? {
        Bundle.main.url(forResource: "Limo-Logo-on-\(background)", withExtension: "png")
            .flatMap { NSImage(contentsOf: $0) }
    }
    static let menuIcon: NSImage? = {
        guard let url = Bundle.main.url(forResource: "LimoTemplate", withExtension: "svg"),
              let image = NSImage(contentsOf: url) else { return nil }
        image.size = NSSize(width: 18, height: 18)
        image.isTemplate = true
        return image
    }()

    private static var cache: [Provider: NSImage] = [:]

    static func image(_ p: Provider) -> NSImage {
        if let hit = cache[p] { return hit }
        let symbol = switch p {
        case .claude: "c.circle"
        case .codex: "x.circle"
        case .gemini: "g.circle"
        case .grok: "k.circle"
        }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: p.name)
            ?? NSImage(size: NSSize(width: 14, height: 14))
        image.size = NSSize(width: 14, height: 14)
        image.isTemplate = true
        cache[p] = image
        return image
    }

    /// The whole menu bar readout as one template image, so logos and numbers are tinted
    /// together for light, dark and highlighted menu bars.
    static func menuReadout(_ parts: [(provider: Provider, value: String)], suffix: String) -> NSImage {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: NSFont.systemFontSize, weight: .regular),
            .foregroundColor: NSColor.black,
        ]
        func width(_ text: String) -> CGFloat { ceil((text as NSString).size(withAttributes: attributes).width) }
        let icon: CGFloat = 14, height: CGFloat = 18, inner: CGFloat = 4, gap: CGFloat = 10
        let logos = parts.map { image($0.provider) }
        var total = parts.reduce(0) { $0 + icon + inner + width($1.value) } + gap * CGFloat(max(0, parts.count - 1))
        if !suffix.isEmpty { total += inner + width(suffix) }
        let readout = NSImage(size: NSSize(width: total, height: height), flipped: false) { _ in
            var x: CGFloat = 0
            func write(_ text: String) {
                let size = (text as NSString).size(withAttributes: attributes)
                (text as NSString).draw(at: NSPoint(x: x, y: (height - size.height) / 2), withAttributes: attributes)
                x += width(text)
            }
            for (index, part) in parts.enumerated() {
                if index > 0 { x += gap }
                logos[index].draw(in: NSRect(x: x, y: (height - icon) / 2, width: icon, height: icon))
                x += icon + inner
                write(part.value)
            }
            if !suffix.isEmpty { x += inner; write(suffix) }
            return true
        }
        readout.isTemplate = true
        return readout
    }
}