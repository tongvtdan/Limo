import SwiftUI

func health(_ left: Double) -> Color {
    left > 50 ? .green : left > 25 ? .blue : left > 10 ? .orange : .red
}

extension Provider {
    var brand: Color {
        switch self {
        case .claude: return Color(red: 0.90, green: 0.52, blue: 0.36)
        case .codex: return Color(red: 0.14, green: 0.70, blue: 0.58)
        case .gemini: return Color(red: 0.45, green: 0.55, blue: 1.0)
        case .grok: return Color(red: 0.58, green: 0.61, blue: 0.67)
        }
    }
}

struct ProviderLogo: View {
    let provider: Provider
    let size: CGFloat
    var body: some View {
        Image(nsImage: Logo.image(provider)).renderingMode(.template).resizable().scaledToFit()
            .frame(width: size, height: size).foregroundStyle(provider.brand).accessibilityHidden(true)
    }
}

struct Bar: View {
    let value: Double
    let color: Color
    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.10))
                Capsule().fill(color).frame(width: value <= 0 ? 0 : max(6, geo.size.width * min(value, 100) / 100))
            }
        }.frame(height: 6)
    }
}

struct Ring: View {
    let value: Double
    let color: Color
    var body: some View {
        ZStack {
            Circle().stroke(Color.primary.opacity(0.22), lineWidth: 5)
            Circle().trim(from: 0, to: min(value, 100) / 100).stroke(color, style: StrokeStyle(lineWidth: 5, lineCap: .round)).rotationEffect(.degrees(-90))
        }.frame(width: 28, height: 28).accessibilityHidden(true)
    }
}

struct Panel: View {
    @Environment(\.colorScheme) private var colorScheme
    @ObservedObject var store: Store
    @State var settings = false
    @State var expanded: Set<Provider> = []

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            if settings {
                SettingsPane(store: store).padding(.top, 12)
            } else {
                Picker("Usage mode", selection: $store.used) {
                    Text("Remaining").tag(false)
                    Text("Used").tag(true)
                }.labelsHidden().pickerStyle(.segmented).padding(.top, 12)
                suggestion
                if store.providers.isEmpty {
                    Text("No providers connected. Open settings to connect one.").foregroundStyle(.secondary).padding(.vertical, 18)
                }
                ForEach(store.providers) { p in
                    section(p).padding(.vertical, 12)
                    Divider()
                }
                HStack {
                    Text(updated).foregroundStyle(.secondary)
                    Spacer()
                    Button(store.exactTime ? "Local time ↔" : "Reset in ↔") { store.exactTime.toggle() }.buttonStyle(.plain).foregroundStyle(.secondary)
                }.font(.system(size: 11)).padding(.top, 9)
            }
            Divider().padding(.top, 10)
            HStack {
                Picker("Design", selection: $store.focus) {
                    Text("Windows").tag(false)
                    Text("Focus").tag(true)
                }.fixedSize()
                Spacer()
                Button("Quit") { NSApp.terminate(nil) }.buttonStyle(.plain).foregroundStyle(.secondary)
            }.padding(.top, 9)
        }
        .font(.system(size: 12))
        .monospacedDigit()
        .padding(.horizontal, 16).padding(.vertical, 14)
        .frame(width: 372)
        .fixedSize(horizontal: false, vertical: true)
    }

    var header: some View {
        HStack(spacing: 10) {
            if let logo = colorScheme == .dark ? Logo.onDark : Logo.onLight {
                Image(nsImage: logo).renderingMode(.original).resizable().interpolation(.high)
                    .scaledToFit().frame(width: 94, height: 28).accessibilityLabel("Limo")
            } else {
                Text("Limo").font(.system(size: 15, weight: .semibold))
            }
            Spacer()
            if !store.busy.isEmpty { ProgressView().controlSize(.small) }
            Button { store.refreshAll() } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(.borderless).help("Refresh").accessibilityLabel("Refresh")
            Button { settings.toggle() } label: { Image(systemName: settings ? "xmark" : "gearshape") }
                .buttonStyle(.borderless).help(settings ? "Close settings" : "Settings").accessibilityLabel(settings ? "Close settings" : "Settings")
        }
    }

    var updated: String {
        let times = store.providers.filter { store.state($0) == "ok" }.compactMap { store.current[$0]?.observed }
        guard let oldest = times.min() else { return "No current reading" }
        return "Updated " + Format.age(oldest, now: store.now)
    }

    @ViewBuilder var suggestion: some View {
        if let low = Provider(rawValue: store.verdict.low), let other = Provider(rawValue: store.verdict.alternative),
           let window = store.tightest(low), let spare = store.tightest(other) {
            Text("\(low.name) has \(Format.percent(window.left)) left (\(window.label)). \(other.name) has \(Format.percent(spare.left)) left.")
                .fixedSize(horizontal: false, vertical: true)
                .padding(9).frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
                .padding(.top, 10)
        }
    }

    @ViewBuilder func section(_ p: Provider) -> some View {
        let list = store.windows(p)
        let open = expanded.contains(p)
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if open { expanded.remove(p) } else { expanded.insert(p) }
            } label: {
                HStack(spacing: 8) {
                    ProviderLogo(provider: p, size: 15).frame(width: 18)
                    Text(p.name).font(.system(size: 13, weight: .semibold)).fixedSize()
                    badge(p).fixedSize()
                    if store.current[p]?.experimental == true {
                        // Focus has no room for the word beside the badge and reading.
                        Group {
                            if store.focus { Image(systemName: "flask") } else { Text("Experimental") }
                        }
                        .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize()
                        .help("Experimental: read through an interface \(p.name) does not document. It may stop working after an update.")
                        .accessibilityLabel("Experimental reading")
                    }
                    Spacer()
                    if store.focus, let w = store.tightest(p) {
                        VStack(alignment: .trailing, spacing: 0) {
                            Text(w.label)
                            Text(time(w))
                        }.font(.system(size: 10)).foregroundStyle(.secondary).fixedSize()
                        Text(Format.percent(store.used ? w.used : w.left)).font(.system(size: 13, weight: .semibold))
                        Ring(value: store.used ? w.used : w.left, color: health(w.left))
                    }
                    Image(systemName: open ? "chevron.up" : "chevron.down").font(.system(size: 9)).foregroundStyle(.secondary)
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).accessibilityHint(open ? "Hide details" : "Show details")

            if list.isEmpty {
                problem(p)
            } else if !store.focus || open {
                ForEach(list, id: \.id) { row(p, $0) }
            }
            if open { details(p) }
        }
    }

    @ViewBuilder func badge(_ p: Provider) -> some View {
        if let w = store.tightest(p), w.left <= 25 {
            Text(w.left <= 0 ? "Exhausted" : w.left <= 10 ? "Critical" : "Low").foregroundStyle(health(w.left))
        } else if let plan = store.current[p]?.plan, !plan.isEmpty {
            Text(plan.capitalized).font(.system(size: 11)).foregroundStyle(.secondary)
        }
    }

    /// One width for every row so the bars line up.
    var labelWidth: CGFloat {
        store.providers.contains { store.windows($0).contains { !$0.scope.isEmpty } } ? 84 : 36
    }

    func time(_ w: QuotaWindow) -> String {
        store.exactTime ? Format.clock(w.reset) : Format.countdown(w.reset, now: store.now)
    }

    func row(_ p: Provider, _ w: QuotaWindow) -> some View {
        let value = store.used ? w.used : w.left
        return HStack(spacing: 8) {
            Text(w.label).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.7).frame(width: labelWidth, alignment: .leading)
            Bar(value: value, color: health(w.left))
            Text(Format.percent(value)).fontWeight(.semibold).frame(width: 38, alignment: .trailing)
            Button(time(w)) { store.exactTime.toggle() }.buttonStyle(.plain).foregroundStyle(.secondary).frame(width: 74, alignment: .trailing)
        }
        .help("\(Format.percent(w.left)) remaining · \(Format.percent(w.used)) used · resets \(Format.clock(w.reset))")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(p.name) \(w.label): \(Format.percent(value)) \(store.used ? "used" : "remaining"), resets \(Format.clock(w.reset))")
    }

    @ViewBuilder func problem(_ p: Provider) -> some View {
        let state = store.state(p)
        let messages = [
            "loading": "Checking…", "offline": "Offline · waiting for network", "stale": "Reading is out of date",
            "reconnect": "Sign in again to read limits", "not_installed": "\(p.name) CLI not found on this Mac",
            "unsupported": "This sign-in has no personal subscription limit", "route": "No documented reading for this account yet", "blocked": "Paused: the usage check was not free",
            "format": "\(p.name) changed its report format", "timeout": "Timed out · will retry", "no_data": "No quota reported yet",
            "ok": "Window reset · confirming new limit",
        ]
        HStack(spacing: 8) {
            Text("—  " + (messages[state] ?? "Couldn't read limits · will retry")).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer()
            if state == "reconnect" {
                Button("Copy command") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(p.loginCommand, forType: .string)
                }.controlSize(.small).help("Copies “\(p.loginCommand)” to run in Terminal")
            } else if state != "loading" && state != "offline" {
                Button(state == "blocked" ? "Try once" : "Retry") { store.refresh(p) }.controlSize(.small)
            }
        }
    }

    @ViewBuilder func details(_ p: Provider) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(store.aliases[p.rawValue].flatMap { $0.isEmpty ? nil : $0 } ?? "Default account").fontWeight(.medium)
            if let w = store.tightest(p) {
                Text("\(w.label): \(Format.percent(w.left)) remaining · \(Format.percent(w.used)) used")
                Text("Resets \(Format.clock(w.reset)) local time")
                if let s = store.current[p] { Text("Read " + Format.age(s.observed, now: store.now)) }
            } else if let s = store.lastGood[p], let w = s.windows.first {
                Text("Last known, not current: \(Format.percent(w.left)) remaining (\(w.label))")
                Text("Read " + Format.age(s.observed, now: store.now))
            } else {
                Text("No earlier reading")
            }
        }
        .foregroundStyle(.secondary).font(.system(size: 11))
        .padding(9).frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8))
    }
}

struct SettingsPane: View {
    @ObservedObject var store: Store

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Settings").font(.headline)
                Spacer()
                if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                    Text("v\(version)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .accessibilityLabel("Version \(version)")
                }
            }
            ForEach(store.order.compactMap(Provider.init)) { p in
                let connected = !store.disabled.contains(p.rawValue)
                VStack(alignment: .leading, spacing: 6) {
                    Toggle(isOn: Binding(get: { connected }, set: { store.setConnected(p, $0) })) {
                        HStack(spacing: 6) {
                            ProviderLogo(provider: p, size: 13)
                            Text(p.name).fontWeight(.semibold)
                        }
                    }
                    if connected {
                        HStack {
                            TextField("Account label", text: Binding(get: { store.aliases[p.rawValue] ?? "" }, set: { store.aliases[p.rawValue] = $0 })).textFieldStyle(.roundedBorder)
                            Toggle("In menu bar", isOn: Binding(get: { !store.unpinned.contains(p.rawValue) },
                                set: { if $0 { store.unpinned.remove(p.rawValue) } else { store.unpinned.insert(p.rawValue) } }))
                                .disabled(!store.onlyInMenu.isEmpty)
                        }
                    }
                }
                Divider()
            }
            Picker("Theme", selection: $store.theme) {
                Text("System").tag("system")
                Text("Light").tag("light")
                Text("Dark").tag("dark")
            }.pickerStyle(.segmented)
            Picker("Menu bar shows", selection: $store.onlyInMenu) {
                Text("Pinned providers").tag("")
                ForEach(Provider.allCases) { Text("Only \($0.name)").tag($0.rawValue) }
            }
            Picker("Listed first", selection: Binding(get: { store.order.first ?? "claude" }, set: { first in
                store.order = [first] + store.order.filter { $0 != first }
            })) {
                ForEach(Provider.allCases) { Text($0.name).tag($0.rawValue) }
            }
            Toggle("Experimental Grok reading", isOn: $store.grokExperimental)
            Text("Opt in to an undocumented Grok CLI request if `grok usage` is unavailable for your account.")
                .foregroundStyle(.secondary).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
            Toggle("Alerts at 20%, 10% and 0% remaining", isOn: $store.alerts)
            if store.alerts && store.alertsDenied {
                Text("Notifications are off for Limo in System Settings.").foregroundStyle(.orange).font(.system(size: 11))
            }
            Toggle("Open at login", isOn: Binding(get: { store.launchesAtLogin }, set: { store.setLaunchAtLogin($0) }))
            if !store.loginError.isEmpty {
                Text(store.loginError).foregroundStyle(.orange).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
            }
            Text("Reads limits through your signed-in Claude Code, Codex, Antigravity (Gemini) and Grok CLIs. The app sends nothing anywhere else.")
                .foregroundStyle(.secondary).font(.system(size: 11)).fixedSize(horizontal: false, vertical: true)
        }
    }
}