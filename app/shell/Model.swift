import Foundation

struct QuotaWindow: Codable, Equatable {
    let id, label, scope: String
    let minutes: Int
    let used, left: Double
    let reset: Int
}

struct Snapshot: Codable, Equatable {
    var provider, state, plan, account: String
    var observed: Int
    var partial: Bool
    /// Set when the figures came from an interface the vendor does not document.
    var experimental: Bool?
    var windows: [QuotaWindow]
}

struct Mark: Codable { let key: String; let reset, level: Int }
struct Alert: Codable { let provider, window: String; let left: Double; let reset, level: Int; let alternative: String }
struct RulesInput: Codable { let now: Int; let order, pinned: [String]; let snapshots: [Snapshot]; let ledger: [Mark] }
struct Verdict: Codable { let alerts: [Alert]; let ledger: [Mark]; let low, alternative: String }

enum Provider: String, CaseIterable, Identifiable {
    case claude, codex, gemini, grok
    var id: String { rawValue }
    var name: String { rawValue.capitalized }
    /// The command line tool that holds the sign-in. Gemini's is Google's Antigravity CLI.
    var cli: String { self == .gemini ? "agy" : rawValue }
    var loginCommand: String {
        switch self {
        case .claude: return "claude auth login"
        case .codex: return "codex login"
        case .gemini: return "agy"
        case .grok: return "grok login"
        }
    }
}

/// Display rules shared by the popover, the menu bar and notifications.
enum Format {
    static func percent(_ value: Double) -> String {
        if value > 0 && value < 1 { return "<1%" }
        if value > 99 && value < 100 { return ">99%" }
        return String(format: "%.0f%%", value)
    }
    static func countdown(_ reset: Int, now: Int) -> String {
        if reset == 0 { return "—" }
        let mins = max(1, (reset - now + 59) / 60)
        if mins >= 1440 { return "\(mins / 1440)d \(mins % 1440 / 60)h" }
        return mins >= 60 ? "\(mins / 60)h \(mins % 60)m" : "\(mins)m"
    }
    static func clock(_ reset: Int) -> String {
        if reset == 0 { return "—" }
        let date = Date(timeIntervalSince1970: Double(reset))
        let f = DateFormatter()
        f.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "EEE HH:mm"
        return f.string(from: date)
    }
    static func age(_ observed: Int, now: Int) -> String {
        let seconds = max(0, now - observed)
        if seconds < 60 { return "just now" }
        if seconds < 3600 { return "\(seconds / 60) min ago" }
        return "\(seconds / 3600) h ago"
    }
}