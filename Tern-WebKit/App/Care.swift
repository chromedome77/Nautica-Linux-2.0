import SwiftUI
import PacificWeb
import Glibc

/// Settings, downloads, extensions and everything that removes something: always asked first, and set aside where that is possible.
extension Browser {
    static let version = (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "2.1.0") + " (" + (Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "5") + ")"
    static let known = ["en-US", "en-GB", "de-DE", "de-AT", "de-CH", "fr-FR", "es-ES", "es-MX", "it-IT", "pt-BR", "pt-PT", "nl-NL", "sv-SE", "da-DK", "nb-NO", "fi-FI", "pl-PL", "cs-CZ", "hu-HU", "ro-RO", "el-GR", "tr-TR", "uk-UA", "ru-RU", "ar", "he-IL", "hi-IN", "bn-BD", "id-ID", "vi-VN", "th-TH", "ko-KR", "ja-JP", "zh-CN", "zh-TW"]
    static func name(of code: String) -> String { let t = Locale(identifier: "en_US").localizedString(forIdentifier: code) ?? code; return t.isEmpty ? code : t }
    var languages: [String] {
        if !settings.languages.isEmpty { return settings.languages }
        let e = ProcessInfo.processInfo.environment, raw = e["LC_ALL"] ?? e["LC_MESSAGES"] ?? e["LANG"] ?? "en_US"
        let code = String(raw.split(separator: ".")[safe: 0] ?? "en_US").replacingOccurrences(of: "_", with: "-")
        return [code == "C" || code == "POSIX" || code.isEmpty ? "en-US" : code]
    }
    func raise(_ code: String) { var l = languages; guard let i = l.firstIndex(of: code), i > 0 else { return }; l.swapAt(i, i - 1); settings.languages = l }

    /// Shown in the window itself. Return and Escape mean Cancel; what removes something is red.
    func sure(_ title: String, _ text: String, _ verb: String, then: @escaping () -> Void) { page?.unfocus(); question = Question(title: title, text: text, verb: verb, then: then); redraw() }
    func answer(_ yes: Bool) { let q = question; question = nil; if yes { q?.then() }; refresh(); if collection == nil, !start { page?.focus() } }
    func tell(_ title: String, _ text: String) { let a = NSAlert(); a.messageText = title; a.informativeText = text; a.runModal() }

    func clearData() {
        let m = NSMenu()
        m.item("Cookies and sign-ins…") { self.sure("Remove all cookies?", "You will be signed out of websites. This can’t be undone.", "Remove Cookies") { WebSpace.standard.clear(.cookies) { self.say("Cookies were removed.") } } }
        m.item("Stored pages and pictures (cache)") { WebSpace.standard.clear(.cache) { self.say("The cache was emptied. Pages load once more from the internet.") } }
        m.item("What sites saved here…") { self.sure("Remove what sites saved on this computer?", "Such as drafts and offline files of websites. This can’t be undone.", "Remove Site Data") { WebSpace.standard.clear(.storage) { self.say("Site data was removed.") } } }
        m.item("History…") { self.sure("Clear the whole history?", "Bookmarks stay. This can’t be undone.", "Clear History") { self.save { $0.history.removeAll() }; self.say("History was cleared.") } }
        pop(m)
    }
    func say(_ text: String) { current.notice = text; refresh() }
    func resetSettings() {
        sure("Reset all settings?", "Your present settings are kept as “Settings before reset.plist” in Tern’s folder. Bookmarks and history stay.", "Reset Settings") {
            let old = self.free(self.folder, "Settings before reset", "plist")
            guard (try? self.settings.write(old)) != nil else { return self.tell("Nothing was reset", "The present settings couldn’t be kept.") }
            self.settings = Settings()
        }
    }
    /// Nautica keeps apps in a home of their own. Then only the folder that it lends is seen from outside.
    static let boxed = NSHomeDirectory() == "/home/app"
    static let lent = ProcessInfo.processInfo.environment["PACIFIC_SAVES"]
    /// Where the person finds the downloads.
    var place: String {
        let f = settings.folder
        guard Self.boxed, f == "/home/app/Downloads" || f.hasPrefix("/home/app/Downloads/") else { return Self.boxed ? "Inside Tern’s own home, not visible in Finder" : f }
        guard let lent = Self.lent else { return "Inside Tern’s own home, not visible in Finder. Choose App Permissions → Tern → Files → “Own folder in Downloads” to change that." }
        return "In Finder: " + (lent + f.dropFirst("/home/app/Downloads".count)).replacingOccurrences(of: "/", with: " › ")
    }
    func chooseFolder() {
        pick("Folder for Downloads", .folder, from: settings.folder) { [self] in
            guard let u = $0.first else { return }
            guard access(u.path, W_OK) == 0 else { return tell("Tern can’t save there", "Allow the folder in App Permissions, or choose another one.") }
            settings.downloads = u.path; refresh()
        }
    }
    var backdropPicture: NSImage? { if picture == nil { picture = NSImage(contentsOfFile: folder.appendingPathComponent("Backdrop").path) }; return picture }
    func backdrop(_ kind: String) {
        if kind == "picture" {
            return pick("Picture for New Tabs", .file, ends: ["png", "jpg", "jpeg", "webp"]) { [self] in
            guard let u = $0.first, let data = try? Data(contentsOf: u), data.count < 40 << 20, NSImage(data: data) != nil else { return }
            guard (try? data.write(to: folder.appendingPathComponent("Backdrop"), options: .atomic)) != nil else { return tell("The picture couldn’t be kept", "Your disk may be full.") }
            picture = nil; settings.backdrop = kind; refresh()
            }
        }
        settings.backdrop = kind
    }

    // ---- downloads
    var visibleLoads: [Loaded] { current.space == nil ? loads : privateLoads }
    func webView(_ view: PacificWebView, download d: WebDownload) {
        let hidden = view.space != nil
        if hidden && !tabs.contains(where: { $0.space === view.space }) { return }
        let visible = hidden == (current.space != nil)
        // The address was a file, so the page that is there stays; a tab made for the file alone is empty again.
        if let t = owner(view), (t.space != nil) == hidden {
            if let u = view.url, u.scheme == "https" { if t.icon == nil || t.address != u { t.address = u; if let k = t.kept, k.host == u.host { t.icon = k.icon } } }
            else if t.address != nil { view.removeFromSuperview(); t.page = nil; t.address = nil; t.draft = nil }
        }
        let fresh = Loaded(id: d.number, name: d.name, path: d.path, address: d.address, state: d.state.rawValue, done: d.done, total: d.total, speed: d.speed, date: Date())
        func record(_ list: inout [Loaded]) -> Bool {
            if let i = list.firstIndex(where: { $0.id == d.number && $0.state == 0 }) { list[i] = fresh; return false }
            list.insert(fresh, at: 0)
            if list.count > 200 { list.removeLast() }
            return true
        }
        let started = hidden ? record(&privateLoads) : record(&loads)
        if d.state != .going {
            if visible { current.notice = d.state == .done ? "“\(d.name)” was downloaded." : "“\(d.name)” was not downloaded." }
            if !hidden { keepLoads() }
            refresh()
        } else {
            if started && visible && settings.showsDownloads { current.notice = "Downloading “\(d.name)”" }
            redraw()
        }
    }
    func keepLoads() {
        let e = PropertyListEncoder(); e.outputFormat = .xml
        let list = loads.filter { $0.state != 0 }
        try? e.encode(list).write(to: folder.appendingPathComponent("Downloads.plist"), options: .atomic)
    }
    func readLoads() {
        guard let d = try? Data(contentsOf: folder.appendingPathComponent("Downloads.plist")), var l = try? PropertyListDecoder().decode([Loaded].self, from: d) else { return }
        for i in l.indices { l[i].id = UInt32.max - UInt32(i) } // numbers of this run begin at 1
        loads = l
    }
    func clearLoads() {
        if current.space == nil { loads.removeAll { $0.state != 0 }; keepLoads() }
        else { privateLoads.removeAll { $0.state != 0 } }
        redraw()
    }
    func stop(_ d: Loaded) { Engine.stop(d.id) }
    func show(_ path: String) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)]) }
    func open(_ d: Loaded) {
        let u = URL(fileURLWithPath: d.path), risky = ["sh", "bash", "desktop", "run", "appimage", "py", "pl", "rb", "js", "jar", "exe", "msi", "bat", "deb", "rpm", "pkg", "zst", "command", "app"].contains(u.pathExtension.lowercased())
        if risky { sure("Open “\(d.name)”?", "It comes from \(URL(string: d.address)?.host ?? "the internet") and may run a program. Open it only if you trust where it is from.", "Open") { _ = NSWorkspace.shared.open(u) } }
        else { _ = NSWorkspace.shared.open(u) }
    }

    // ---- extensions
    var ownExtensions: URL { folder.appendingPathComponent("Extensions") }
    func loadExtensions() { extensions = Extension.all(own: ownExtensions); applySettings(); redraw() }
    func use(_ x: Extension, _ on: Bool) {
        if on, x.sites.contains("*"), !x.script.isEmpty, !x.builtIn {
            sure("Let “\(x.name)” work on every website?", "It can read and change everything you see and type there, also on your bank’s page.", "Allow") { self.settings.extensions.append(x.id) }
        } else if on { settings.extensions.append(x.id) } else { settings.extensions.removeAll { $0 == x.id } }
        say("Loaded pages take the change when you reload them.")
    }
    func addExtension() {
        pick("Open a folder that ends in .ternextension", .folder) { [self] in if let u = $0.first { addExtension(u) } }
    }
    private func addExtension(_ u: URL) {
        do {
            let x = try Extension(u)
            guard !extensions.contains(where: { $0.id == x.id }) else { return tell("“\(x.name)” is already there", "Remove the present one first. Nothing was replaced.") }
            try FileManager.default.createDirectory(at: ownExtensions, withIntermediateDirectories: true)
            let to = free(ownExtensions, x.id, "ternextension")
            try x.write(to: to)
            loadExtensions(); say("“\(x.name)” was added. Switch it on when you have read what it may do.")
        } catch { tell("This extension can’t be added", (error as? Extension.Problem)?.text ?? error.localizedDescription) }
    }
    func newExtension() {
        let host = current.space == nil ? current.address?.host?.lowercased() ?? "" : ""
        let base = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let site = Extension.host(base) ? base : "example.com"
        do {
            try FileManager.default.createDirectory(at: ownExtensions, withIntermediateDirectories: true)
            let to = free(ownExtensions, "My Extension", "ternextension"), name = to.deletingPathExtension().lastPathComponent
            try FileManager.default.createDirectory(at: to, withIntermediateDirectories: false)
            let info: [String: Any] = ["Name": name, "Identifier": "my." + name.lowercased().map { $0.isLetter || $0.isNumber ? String($0) : "-" }.joined(), "Version": "1.0", "Developer": "Me", "Summary": "Made in Tern.", "Sites": [site], "Script": "Script.js", "Style": "Style.css", "Block": [String](), "RunAt": "end"]
            try PropertyListSerialization.data(fromPropertyList: info, format: .xml, options: 0).write(to: to.appendingPathComponent("Extension.plist"))
            try "// Runs on the sites in Extension.plist once a page is there.\ndocument.documentElement.dataset.tern = 'on';\n".write(to: to.appendingPathComponent("Script.js"), atomically: true, encoding: .utf8)
            try "/* Changes how those sites look. */\n".write(to: to.appendingPathComponent("Style.css"), atomically: true, encoding: .utf8)
            loadExtensions(); if Self.boxed { say("“\(name)” is in Tern’s home at .local/share/local.app.TernWebKit/Extensions. Change its files, then press Reload.") } else { show(to.path) }
        } catch { tell("The extension couldn’t be made", error.localizedDescription) }
    }
    func remove(_ x: Extension) {
        guard !x.builtIn else { return }
        sure("Remove “\(x.name)”?", "Its folder is moved to “Removed Extensions” in Tern’s folder, so that you can add it again.", "Remove") {
            let aside = self.folder.appendingPathComponent("Removed Extensions")
            do {
                try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
                try FileManager.default.moveItem(at: x.folder, to: self.free(aside, x.folder.deletingPathExtension().lastPathComponent, "ternextension"))
                self.settings.extensions.removeAll { $0 == x.id }; self.loadExtensions()
            } catch { self.tell("It wasn’t removed", error.localizedDescription) }
        }
    }
    func free(_ folder: URL, _ name: String, _ end: String) -> URL {
        var n = 1, u = folder.appendingPathComponent(name + "." + end)
        while FileManager.default.fileExists(atPath: u.path) { n += 1; u = folder.appendingPathComponent("\(name) \(n).\(end)") }
        return u
    }

    // ---- what this site may do
    func siteMenu() {
        guard let host = current.address?.host?.lowercased() else { return locate() }
        let m = NSMenu(), free = settings.freeSites.contains(host)
        m.item("Secure connection to " + host) {}; m.items.last?.isEnabled = false
        m.addItem(.separator())
        if current.space == nil && settings.blocks {
            m.item("Block trackers and ads here") { if free { self.settings.freeSites.removeAll { $0 == host } } else { self.settings.freeSites.append(host) }; DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { self.page?.reload() } }
            m.items.last?.state = free ? .off : .on
        }
        m.item(windowsTitle) { self.toggleWindows() }
        m.items.last?.isEnabled = !checkingWine && !reading
        if current.space == nil && !current.windows { m.item("Ask for the iPhone page") { self.togglePhone() }; m.items.last?.state = library.phone(current.address) ? .on : .off }
        for key in settings.permissions.keys.sorted() where current.space == nil && key.hasPrefix(host + "|") { m.item((settings.permissions[key] == true ? "Allowed: " : "Refused: ") + key.dropFirst(host.count + 1) + " — forget") { self.settings.permissions[key] = nil } }
        m.addItem(.separator())
        m.item("Remove what this site saved…") { self.sure("Remove the cookies and data of \(host)?", "You will be signed out there. This can’t be undone.", "Remove") { (self.current.space ?? .standard).clear(.all, site: host) { self.say("The data of \(host) was removed."); self.page?.reload() } } }
        m.item("Privacy Settings") { self.part = .privacy; self.panel(.settings) }
        m.popUp(positioning: nil, at: CGPoint(x: 120, y: settings.compact ? 72 : 82), in: chrome)
    }
    func webView(_ view: PacificWebView, mayUse what: WebPermission, site: String, answer: @escaping (Bool) -> Void) {
        let av = what.contains(.camera) || what.contains(.microphone) || what.contains(.screen)
        if (av && !(settings.camera && settings.calls)) || (what.contains(.location) && !settings.location) { return answer(false) }
        let kind = av ? (what.contains(.screen) ? "Screen" : "Camera and microphone") : what.contains(.location) ? "Location" : what.contains(.notifications) ? "Notifications" : "Other"
        let hidden = view.space != nil, key = site.lowercased() + "|" + kind
        if !hidden, let known = settings.permissions[key], kind != "Screen" { return answer(known) }
        view.ask("Allow “\(site)” to \(what.sentence)?", hidden || kind == "Screen" ? "" : "Tern remembers it. Change it with the lock in the address bar.", ["Allow", "Don’t Allow"], careful: true) { [weak self] n, _ in
            if !hidden, kind != "Screen" { self?.settings.permissions[key] = n == 0 }
            answer(n == 0)
        }
    }

    // ---- tabs that sleep
    func rest() {
        let limit: TimeInterval
        switch settings.memory {
        case "never": return
        case "low":
            guard let t = try? String(contentsOfFile: "/proc/meminfo", encoding: .utf8) else { return }
            func kb(_ k: String) -> Double { t.split(separator: "\n").first { $0.hasPrefix(k + ":") }.flatMap { Double($0.split(separator: " ")[1]) } ?? 0 }
            guard kb("MemTotal") > 0, kb("MemAvailable") / kb("MemTotal") < 0.1 else { return }
            limit = 300
        default: limit = (Double(settings.memory) ?? 240) * 60
        }
        guard let tab = tabs.filter({ $0 !== current && $0.page != nil && $0.space == nil && $0.problem == nil && !$0.child && Date().timeIntervalSince($0.used) > limit }).min(by: { $0.used < $1.used }), let page = tab.page, !page.isLoading, !Engine.playing(page.url) else { return }
        // Typed text would be lost, so such a tab stays awake.
        page.run("(() => [...document.querySelectorAll('input,textarea,select,[contenteditable]')].some(e => e.isContentEditable ? e.textContent.trim() : e.type==='checkbox'||e.type==='radio' ? e.checked!==e.defaultChecked : e.type==='hidden' ? false : e.tagName==='SELECT' ? [...e.options].some(o=>o.selected!==o.defaultSelected)&&e.selectedIndex>0 : e.value!==e.defaultValue))()") { [weak self, weak tab] value, problem in
            guard let self, let tab, tab !== self.current, problem == nil, value as? Bool == false else { return }
            tab.sleepName = tab.name; tab.page?.removeFromSuperview(); tab.page = nil; self.redraw()
        }
    }
}
struct Question { let title: String, text: String, verb: String, then: () -> Void }
extension Collection { subscript(safe i: Index) -> Element? { indices.contains(i) ? self[i] : nil } }
