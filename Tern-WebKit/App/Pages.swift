import SwiftUI
import PacificWeb

/// A switch, a button or a choice at the right of what it does.
@MainActor struct Line<Control: View>: View {
    let title: String, detail: String, palette: Palette
    @ViewBuilder let control: () -> Control
    init(_ title: String, _ detail: String = "", _ palette: Palette, @ViewBuilder control: @escaping () -> Control) { self.title = title; self.detail = detail; self.palette = palette; self.control = control }
    var body: some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.system(size: 13, weight: .medium)).foregroundColor(palette.text)
                if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundColor(palette.faint).fixedSize(horizontal: false, vertical: true) }
            }.frame(maxWidth: .infinity, alignment: .leading)
            control()
        }.padding(.horizontal, 16).padding(.vertical, 11)
    }
}

/// In the color of the theme.
struct Switch: ToggleStyle {
    let palette: Palette
    func makeBody(configuration: Configuration) -> some View {
        Button(action: { configuration.isOn.toggle() }) {
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? palette.accent : palette.faint.opacity(0.45))
                Circle().fill(Color.white).frame(width: 18, height: 18).padding(2)
            }.frame(width: 38, height: 22)
        }.buttonStyle(.plain)
    }
}

@MainActor struct SettingsView: View {
    unowned let browser: Browser
    enum Part: String, CaseIterable { case privacy = "Privacy and Security", performance = "Performance", appearance = "Appearance", search = "Search Engine", startup = "On Startup", downloads = "Downloads", languages = "Languages", extensions = "Extensions", system = "System" }
    static let symbols: [Part: String] = [.privacy: "lock.fill", .performance: "speedometer", .appearance: "paintpalette", .search: "magnifyingglass", .startup: "power", .downloads: "arrow.down.circle", .languages: "globe", .extensions: "puzzlepiece.extension", .system: "gearshape"]
    var p: Palette { browser.palette }
    var s: Settings { browser.settings }

    func bind<T>(_ key: WritableKeyPath<Settings, T>) -> Binding<T> { Binding(get: { browser.settings[keyPath: key] }, set: { browser.settings[keyPath: key] = $0 }) }
    func toggle(_ title: String, _ detail: String, _ key: WritableKeyPath<Settings, Bool>) -> some View {
        Line(title, detail, p) { Toggle("", isOn: bind(key)).labelsHidden().toggleStyle(Switch(palette: p)) }
    }
    func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 12, weight: .medium)).foregroundColor(p.text).padding(.horizontal, 13).frame(height: 28).background(p.field).cornerRadius(7) }.buttonStyle(.plain)
    }
    func main(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 12, weight: .semibold)).foregroundColor(p.onAccent).padding(.horizontal, 14).frame(height: 28).background(p.accent).cornerRadius(7) }.buttonStyle(.plain)
    }
    func menu(_ now: String, _ list: [(String, String)], _ set: @escaping (String) -> Void) -> some View {
        Button(action: {
            let m = NSMenu()
            for (value, name) in list { m.item(name) { set(value) }; if value == now { m.items.last?.state = .on } }
            browser.pop(m)
        }) {
            HStack(spacing: 8) { Text(list.first { $0.0 == now }?.1 ?? now).font(.system(size: 12)).lineLimit(1); Image(systemName: "chevron.down").font(.system(size: 9)) }
                .foregroundColor(p.text).padding(.horizontal, 12).frame(height: 28).background(p.field).cornerRadius(7)
        }.buttonStyle(.plain)
    }
    func card<V: View>(_ title: String = "", @ViewBuilder _ inside: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if !title.isEmpty { Text(title).font(.system(size: 13, weight: .semibold)).foregroundColor(p.faint).padding(.leading, 4) }
            VStack(alignment: .leading, spacing: 0) { inside() }.background(p.toolbar).cornerRadius(12).overlay(RoundedRectangle(cornerRadius: 12).stroke(p.field, lineWidth: 1))
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Settings").font(.system(size: 20, weight: .semibold)).foregroundColor(p.text).padding(.leading, 12).padding(.bottom, 12)
                ForEach(Part.allCases, id: \.self) { part in
                    let on = browser.part == part
                        HStack(spacing: 11) {
                            Image(systemName: Self.symbols[part]!).font(.system(size: 14)).frame(width: 18)
                            Text(part.rawValue).font(.system(size: 13, weight: on ? .semibold : .regular)).lineLimit(1)
                            Spacer(minLength: 0)
                        }.foregroundColor(on ? p.accent : p.text).padding(.horizontal, 12).frame(height: 32).background(on ? p.field : Color.clear).cornerRadius(8)
                        .contentShape(Rectangle()).onTapGesture { browser.part = part }
                }
                Spacer()
            }.padding(.horizontal, 10).padding(.top, 20).frame(width: 214).background(p.page)
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text(browser.part.rawValue).font(.system(size: 20, weight: .semibold)).foregroundColor(p.text)
                    part
                }.padding(.horizontal, 24).padding(.vertical, 20).frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)
            }.id(browser.part.rawValue)
        }.background(p.page)
    }

    @ViewBuilder var part: some View {
        switch browser.part {
        case .privacy:
            card("Protection") {
                toggle("Block trackers and ads", "Requests from other sites to \(browser.trackers.count) known advertising and tracking addresses are never sent.", \.blocks)
                Divider()
                toggle("Stop sites from following you", "WebKit’s tracking prevention limits cookies and storage that recognize you across sites.", \.tracking)
                Divider()
                toggle("Allow third-party cookies", "Only used when tracking prevention is off. Some older sign-ins need them.", \.thirdParty)
                Divider()
                Line("Secure connections only", "Always on. Tern opens HTTPS pages and refuses broken certificates. Every page runs in its own sandbox.", p) { Image(systemName: "lock.fill").foregroundColor(p.accent) }
            }
            if !s.freeSites.isEmpty {
                card("Sites without blocking") { ForEach(s.freeSites, id: \.self) { site in Line(site, "", p) { button("Block Again") { browser.settings.freeSites.removeAll { $0 == site } } } } }
            }
            card("What sites may ask for") {
                toggle("Camera and microphone", "Sites ask each time you visit, until you choose. Off: always refused.", \.camera)
                Divider()
                toggle("Location", "Sites ask. Off: always refused.", \.location)
                Divider()
                toggle("Video calls (WebRTC)", "Calls can show a site your computer’s network address.", \.calls)
                Divider()
                toggle("JavaScript", "Most sites don’t work without it.", \.javascript)
                Divider()
                toggle("Pictures", "Off saves data on slow connections.", \.images)
                ForEach(s.permissions.keys.sorted(), id: \.self) { key in
                    Divider()
                    Line(key.replacingOccurrences(of: "|", with: " · "), s.permissions[key] == true ? "Allowed" : "Refused", p) { button("Forget") { browser.settings.permissions[key] = nil } }
                }
            }
            card("Your data") {
                Line("Clear browsing data", "Choose what to remove. Bookmarks, settings and downloaded files stay.", p) { button("Clear…") { browser.clearData() } }
            }
        case .performance:
            card {
                toggle("Large memory for heavy pages", "One page may use up to \(min(16, max(2, Int(ProcessInfo.processInfo.physicalMemory >> 33)))) GB before it has to clean up. Pages use all \(ProcessInfo.processInfo.processorCount) cores by themselves. Applies after Tern is opened again.", \.strong)
                Divider()
                toggle("Draw with the graphics card", Browser.boxed && !FileManager.default.fileExists(atPath: "/dev/dri") && !FileManager.default.fileExists(atPath: "/dev/nvidia0") ? "Not available now. Allow Direct GPU for Tern in App Permissions: pages were a quarter faster with it in our test." : "Turn off only if pages flicker or stay empty.", \.graphics)
                Divider()
                Line("Put unused tabs to sleep", "They load again when you return. Tabs that play sound or hold typed text stay awake.", p) { menu(s.memory, [("low", "When memory runs low"), ("60", "After an hour"), ("240", "After 4 hours"), ("never", "Never")]) { browser.settings.memory = $0 } }
                Divider()
                toggle("Play videos without a click", "", \.autoplay)
            }
        case .appearance: appearance
        case .search:
            card {
                Line("Search engine", "Used for words in the address bar.", p) { menu(s.search, SearchEngine.all.map { ($0.name, $0.name) } + [("Custom", "Custom")]) { browser.settings.search = $0 } }
                if s.search == "Custom" {
                    Divider()
                    Line("Address", Settings.good(search: s.ownSearch) ? "%s is replaced by your words." : "Starts with https:// and has %s where your words belong. Until then Google is used.", p) { TextField("https://example.com/?q=%s", text: bind(\.ownSearch)).textFieldStyle(.roundedBorder).frame(width: 270) }
                }
                Divider()
                toggle("Suggest from bookmarks and history", "Your typing stays on this computer until you press Return.", \.suggestions)
            }
        case .startup:
            card { Line("When Tern opens", "", p) { menu(s.startup, [("new", "New tab"), ("private", "Private tab"), ("last", "Tabs from last time"), ("page", "A page")]) { browser.settings.startup = $0 } }
                if s.startup == "private" { Divider(); Line("Private browsing", "New tabs and links open privately. Use Browse → New Regular Tab to leave private browsing.", p) { EmptyView() } }
                if s.startup == "page" { Divider(); Line("Page", "", p) { TextField("https://example.com", text: bind(\.startPage)).textFieldStyle(.roundedBorder).frame(width: 270) } }
            }
        case .downloads:
            card {
                Line("Location", browser.place, p) { button("Change…") { browser.chooseFolder() } }
                Divider()
                toggle("Ask where to save each file", "", \.asks)
                Divider()
                toggle("Show downloads when one starts", "", \.showsDownloads)
                Divider()
                Line("Safe by design", "A file never replaces another and never opens by itself.", p) { button("Show Downloads") { browser.panel(.downloads) } }
            }
        case .languages:
            card("Languages for websites, the first one that fits is used") {
                ForEach(browser.languages, id: \.self) { code in
                    Line(Browser.name(of: code), code, p) {
                        HStack(spacing: 8) {
                            if code != browser.languages.first { button("Move Up") { browser.raise(code) } }
                            if browser.languages.count > 1 { button("Remove") { browser.settings.languages = browser.languages.filter { $0 != code } } }
                        }
                    }
                    Divider()
                }
                Line("Add a language", "", p) { menu("", [("", "Choose…")] + Browser.known.filter { !browser.languages.contains($0) }.map { ($0, Browser.name(of: $0)) }) { if !$0.isEmpty { browser.settings.languages = browser.languages + [$0] } } }
            }
            card { toggle("Check spelling while you type", "With the dictionaries that are installed for these languages.", \.spelling) }
        case .extensions: extensions
        case .system:
            card {
                Line("Default browser", "To open links from other apps in Tern, choose it in System Settings.", p) { EmptyView() }
                Divider()
                Line("Proxy", Settings.good(proxy: s.proxy) ? "Empty: the computer’s settings. none: no proxy." : "Use http://, https:// or socks5:// with a host. Until then the computer’s settings are used.", p) { TextField("socks5://host:port", text: bind(\.proxy)).textFieldStyle(.roundedBorder).frame(width: 220) }
                Divider()
                toggle("Developer tools", "Adds Inspect to the menu of a page.", \.inspector)
                Divider()
                Line("Reset settings", "Bookmarks, history and extensions stay. The present settings are kept in a file.", p) { button("Reset…") { browser.resetSettings() } }
            }
            card { Line("Tern \(Browser.version)", "User 0101 + Codex / Claude · Swift and Rust · \(WebEngine.name)", p) { button("About") { browser.about() } } }
        }
    }

    @ViewBuilder var appearance: some View {
        card("Mode") { Line("Light or dark", "", p) { menu(s.mode, [("auto", "Like the desktop"), ("light", "Light"), ("dark", "Dark")]) { browser.settings.mode = $0 } } }
        card("Theme") {
            VStack(alignment: .leading, spacing: 12) {
                ForEach(0..<2, id: \.self) { row in
                    HStack(spacing: 10) {
                        ForEach(0..<6, id: \.self) { n in
                            let t = Palette.themes[row * 6 + n], on = s.theme == t.name
                            var q = s; let _ = q.theme = t.name; let c = Palette(q, browser.systemDark)
                            VStack(spacing: 6) {
                                    VStack(spacing: 0) { c.frame.frame(height: 18); c.toolbar.frame(height: 14); c.accent.frame(height: 12) }.cornerRadius(8)
                                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(on ? p.accent : p.field, lineWidth: on ? 3 : 1))
                                    Text(t.name).font(.system(size: 11, weight: on ? .semibold : .regular)).foregroundColor(p.text)
                                }.frame(maxWidth: .infinity).contentShape(Rectangle()).onTapGesture { browser.settings.theme = t.name }
                        }
                    }
                }
            }.padding(16)
            Divider()
            Line("Your own color", "Text and buttons are adjusted so that they stay readable.", p) {
                HStack(spacing: 8) {
                    Palette.colour(Palette.rgb(s.custom) ?? (0.5, 0.5, 0.5)).frame(width: 28, height: 28).cornerRadius(7)
                    TextField("3A6EA5", text: Binding(get: { browser.settings.custom }, set: { t in browser.settings.custom = t; if Palette.rgb(t) != nil { browser.settings.theme = "Custom" } })).textFieldStyle(.roundedBorder).frame(width: 86)
                    if s.theme != "Custom" { button("Use") { browser.settings.theme = "Custom" } }
                }
            }
        }
        card("Window") {
            toggle("Bookmarks bar", "", \.bookmarkBar)
            Divider()
            toggle("Home button", "", \.home)
            Divider()
            toggle("Compact toolbar", "", \.compact)
            Divider()
            toggle("Square tabs", "", \.squareTabs)
            Divider()
            Line("Roundness of fields and tabs", "", p) { Slider(value: bind(\.corners), in: 0...18).frame(width: 170) }
            Divider()
            Line("New tab background", "", p) { menu(s.backdrop, [("plain", "Plain"), ("gradient", "Gradient"), ("picture", "Picture")]) { browser.backdrop($0) } }
        }
        card("Pages") {
            Line("Page size", "", p) { menu("\(Int((s.zoom * 100).rounded()))", [75, 90, 100, 110, 125, 150, 175, 200].map { ("\($0)", "\($0) %") }) { browser.settings.zoom = (Double($0) ?? 100) / 100 } }
            Divider()
            Line("Text size", "", p) { menu("\(s.font)", [("13", "Small"), ("16", "Medium"), ("19", "Large"), ("23", "Very large")]) { browser.settings.font = Int($0) ?? 16 } }
        }
    }

    @ViewBuilder var extensions: some View {
        card {
            Line("Extension files", "Save all extensions and the Developer FAQ together in a new folder. Extensions stay off in private tabs.", p) {
                main("Save Folder…") { browser.saveExtensions() }
            }
        }
        card {
            ForEach(Array(browser.extensions.enumerated()), id: \.element.id) { n, x in
                if n > 0 { Divider() }
                Line(x.name + "  " + x.version, (x.summary.isEmpty ? "" : x.summary + "\n") + x.reach + " · " + x.developer, p) {
                    HStack(spacing: 10) {
                        if !x.builtIn { if !Browser.boxed { button("Show Files") { browser.show(x.folder.path) } }; button("Remove…") { browser.remove(x) } }
                        Toggle("", isOn: Binding(get: { browser.settings.extensions.contains(x.id) }, set: { browser.use(x, $0) })).labelsHidden().toggleStyle(Switch(palette: p))
                    }
                }
            }
        }
        HStack(spacing: 10) { button("New Extension…") { browser.newExtension() }; button("Add from Folder…") { browser.addExtension() }; button("Reload") { browser.loadExtensions() } }
    }
}

@MainActor struct DownloadsView: View {
    unowned let browser: Browser
    var p: Palette { browser.palette }
    static func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
    func line(_ d: Loaded) -> String {
        switch WebDownload.State(rawValue: d.state) ?? .failed {
        case .going, .paused: return d.total > 0 ? "\(Self.size(d.done)) of \(Self.size(d.total)) · \(Self.size(d.speed))/s" : "\(Self.size(d.done)) · \(Self.size(d.speed))/s"
        case .done: return FileManager.default.fileExists(atPath: d.path) ? Self.size(d.done) + " · " + (URL(string: d.address)?.host ?? "") : "Moved or deleted"
        case .stopped: return "Stopped"
        case .failed: return "Failed. Open the link again to retry."
        }
    }
    func button(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(title).font(.system(size: 12, weight: .medium)).foregroundColor(p.accent).padding(.horizontal, 6).frame(height: 26) }.buttonStyle(.plain)
    }
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Downloads").font(.system(size: 20, weight: .semibold)).foregroundColor(p.text)
                    Spacer()
                    if Browser.boxed { Text(browser.place).font(.system(size: 12)).foregroundColor(p.faint).lineLimit(2) }
                    button("Settings") { browser.part = .downloads; browser.panel(.settings) }
                    if browser.visibleLoads.contains(where: { $0.state != 0 }) { button("Clear List") { browser.clearLoads() } }
                }
                if browser.visibleLoads.isEmpty { Text("Files you download appear here.").foregroundColor(p.faint).frame(maxWidth: .infinity).padding(.top, 60) }
                ForEach(browser.visibleLoads) { d in
                    HStack(spacing: 14) {
                        Image(systemName: d.state == 1 ? "doc.text" : "arrow.down.circle").font(.system(size: 20)).foregroundColor(p.accent).frame(width: 30)
                        VStack(alignment: .leading, spacing: 5) {
                            Text(verbatim: d.name).font(.system(size: 13, weight: .medium)).foregroundColor(p.text).lineLimit(1).truncationMode(.middle)
                            if d.state == 0, d.total > 0 {
                                GeometryReader { g in ZStack(alignment: .leading) { p.field; p.accent.frame(width: g.size.width * min(1, CGFloat(d.done) / CGFloat(d.total))) } }.frame(height: 4).cornerRadius(2)
                            }
                            Text(line(d)).font(.system(size: 12)).foregroundColor(p.faint).lineLimit(1)
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        if d.state == 0 { button("Stop") { browser.stop(d) } }
                        else if d.state == 1, !Browser.boxed, FileManager.default.fileExists(atPath: d.path) { button("Open") { browser.open(d) }; button("Show in Finder") { browser.show(d.path) } }
                    }.padding(14).background(p.toolbar).cornerRadius(12)
                }
            }.padding(24).frame(maxWidth: 760).frame(maxWidth: .infinity)
        }.background(p.page)
    }
}
