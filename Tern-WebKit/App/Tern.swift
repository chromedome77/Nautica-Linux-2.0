import PacificWeb
import SwiftUI
import Glibc

@main struct Tern {
    @MainActor static func main() {
        if let home = getenv("HOME") { setenv("CFFIXED_USER_HOME", home, 1) }
        setenv("PACIFIC_APP_NAME", "Tern WebKit", 1)
        setenv("PACIFIC_APP_ID", "local.app.TernWebKit", 1)
        // Do not inherit debugging or sandbox overrides intended for another PacificWeb client.
        unsetenv("PACIFICWEB_SWITCHES")
        if getenv("LIBGL_ALWAYS_SOFTWARE") != nil { setenv("PACIFICWEB_SWITCHES", "disable-gpu", 1) }
        guard Core.tabs(.state) != nil else {
            let alert = NSAlert()
            alert.messageText = "Tern needs its Rust library"
            alert.informativeText = "Reinstall the complete Tern app to browse."
            alert.runModal()
            return
        }
        let app = Browser()
        NSApp.delegate = app
        withExtendedLifetime(app) { NSApp.run() }
    }
}

@MainActor final class Tab {
    let id: UInt64
    init(_ id: UInt64) { self.id = id }
    let reader = Reader()
    var page: PacificWebView?
    var address: URL?
    var draft: String?
    var problem: String?
    var notice: String?
    var icon: NSImage?
    var name: String {
        if let title = reader.article?.title { return title }
        if problem == nil, let s = page?.title, !s.isEmpty, s != "about:blank" {
            return String(s.prefix(100)).components(separatedBy: .newlines).joined(separator: " ")
        }
        return address?.host ?? "New Tab"
    }
}

@MainActor final class Browser: NSObject, NSApplicationDelegate, NSTextFieldDelegate, PacificWebViewDelegate {
    let window: NSWindow = {
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1120, height: 770)
        let frame = NSRect(x: 0, y: 0, width: min(1080, max(520, screen.width - 40)),
                           height: min(720, max(390, screen.height - 48)))
        return NSWindow(contentRect: frame, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                        backing: .buffered, defer: false)
    }()
    lazy var chrome = NSHostingView(rootView: BrowserView(browser: self))
    let field = NSTextField(frame: .zero)
    private(set) var tabs = [Tab(1)]
    private(set) var index = 0
    var current: Tab { tabs[index] }
    var page: PacificWebView? { current.page }
    var menu = NSMenu()
    var start: Bool { current.address == nil }
    private let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())
        .appendingPathComponent(".local/share/local.app.TernWebKit")
    private(set) var library = Library()
    private(set) var collection: CollectionView?
    private(set) var filter = ""
    var reading: Bool { current.reader.active }
    var loading: Bool { current.reader.busy || page?.isLoading == true }
    var canBack: Bool { collection != nil || reading || page?.canGoBack == true }
    var canForward: Bool { collection == nil && !reading && page?.canGoForward == true }
    var canRead: Bool { !start && (reading || engineIssue != nil || (page != nil && !loading && current.problem == nil)) }
    private var readerItem: NSMenuItem?, bookmarkItem: NSMenuItem?, phoneItem: NSMenuItem?
    lazy var engineIssue: String? = {
        guard let symbol = dlsym(nil, "tern_restricted_v1"),
              unsafeBitCast(symbol, to: (@convention(c) () -> Int32).self)() == 1 else {
            return "Tern’s web library is missing. Reinstall Tern to browse."
        }
        let issue = "Enable Page sandbox for Tern WebKit in App Permissions, then reopen the app."
        if getenv("TERN_READER_ONLY") != nil { return issue }
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: "/usr/bin/unshare")
        probe.arguments = ["--user", "/usr/bin/true"]
        probe.standardError = FileHandle.nullDevice
        do { try probe.run(); probe.waitUntilExit() } catch { return issue }
        return probe.terminationStatus == 0 ? nil : issue
    }()

    @discardableResult func save(_ change: ((inout Library) -> Void)? = nil) -> Bool {
        do { library = try Library.access(in: folder, change: change) }
        catch {
            current.notice = "Couldn’t access local bookmarks and history."
            refresh()
            return false
        }
        refresh()
        return true
    }

    func panel(_ list: CollectionView?) {
        collection = collection == list ? nil : list
        filter = ""
        if collection != nil { page?.unfocus(); save(); locate() }
        else { show() }
    }

    func bookmark() {
        guard let url = current.address else { return }
        let entry = SavedPage(url, current.name)
        save { store in
            if store.saved(url) { store.remove(url, from: .bookmarks) }
            else { store.add(entry, to: .bookmarks) }
        }
    }

    func togglePhone() {
        guard let host = current.address?.host?.lowercased(), engineIssue == nil, !reading else { return }
        guard save({ store in
            if !store.mobile.insert(host).inserted { store.mobile.remove(host) }
        }) else { return }
        for tab in tabs where tab.address?.host?.lowercased() == host {
            tab.page?.identity = library.phone(tab.address) ? 1 : 0
        }
        if let url = current.address { visit(url) }
    }

    func toggleReader() {
        guard canRead else { return }
        collection = nil
        let tab = current
        if reading { tab.reader.stop(); show(); return }
        guard let url = tab.address else { return }
        page?.unfocus()
        tab.notice = nil
        tab.reader.load(url, page: page) { [weak self, weak tab] result in
            guard let self, let tab else { return }
            if result == nil || result?.blocks.isEmpty == true {
                tab.reader.stop()
                tab.notice = "No article text found for this page."
            }
            if tab === self.current { self.show() } else { self.redraw() }
        }
        refresh()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        field.isBezeled = false
        if engineIssue == nil {
            WebEngine.add(WebIdentity(number: 1, agent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_7 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/27.0.1 Mobile/15E148 Safari/604.1"))
        }
        field.delegate = self
        field.target = self
        field.action = Selector { [weak self] in self?.submit() }
        field.placeholderString = field.toolTip
        chrome.sizingOptions = []
        window.contentMinSize = NSSize(width: 520, height: 390)
        window.contentView = chrome
        window._keys = { [weak self] e in self?.key(e) ?? false }
        installMenu()
        save()
        if let symbol = dlsym(nil, "tern_bind_close") {
            typealias Bind = @convention(c) (@convention(c) () -> Void) -> Void
            let bindClose = unsafeBitCast(symbol, to: Bind.self)
            bindClose {
                MainActor.assumeIsolated {
                    if let app = NSApp.delegate as? Browser { app.close(app.index) }
                }
            }
        }
        window.makeKeyAndOrderFront(nil)
        show()
        // Launch arguments are never interpreted as searches or local files.
        // As the default browser it also gets http links from other apps. Tern asks those sites for HTTPS.
        for word in CommandLine.arguments.dropFirst() {
            let http = word.lowercased().hasPrefix("http://"), arg = http ? "https://" + word.dropFirst(7) : word
            guard arg.lowercased().hasPrefix("https://") else { continue }
            if let url = Address.parse(arg, typed: false) {
                if !start { newTab() }
                visit(url)
            }
        }
    }

    func applicationWillTerminate(_ n: Notification) { for tab in tabs { tab.reader.stop() } }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    private func redraw() { chrome.rootView = BrowserView(browser: self) }

    @discardableResult
    private func update(_ op: Core.Command, _ tab: Tab? = nil) -> Bool {
        guard let reply = Core.tabs(op, id: tab?.id ?? 0, last: tab?.address?.absoluteString ?? "") else {
            current.notice = op == .reopen ? "No recently closed pages." : "Close a tab to make room."
            refresh()
            return false
        }
        let old = current
        let existing = Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, $0) })
        tabs = reply.state.ids.map { existing[$0] ?? Tab($0) }
        index = reply.state.active
        if current !== old { collection = nil; old.page?.unfocus() }
        if let url = reply.restored { visit(url) }
        else if current !== old { show() }
        else { redraw() }
        return true
    }

    func newTab(_ url: URL? = nil, background: Bool = false) {
        guard update(background ? .background : .add) else { return }
        if let url { visit(url, in: tabs.last) }
    }

    func select(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        update(.select, tabs[i])
    }

    func close(_ i: Int) {
        guard tabs.indices.contains(i) else { return }
        if let view = tabs[i].page { view.close() } else { remove(i) }
    }

    private func remove(_ i: Int) {
        tabs[i].reader.stop()
        if tabs.count == 1 { window.performClose(nil); return }
        update(.close, tabs[i])
    }

    func tabList() {
        let list = NSMenu()
        for (i, tab) in tabs.enumerated() {
            list.item(String(tab.name.prefix(48))) { self.select(i) }
            if i == index { list.items.last?.state = .on }
        }
        pop(list, inset: 41)
    }

    func pop(_ list: NSMenu, inset: CGFloat = 8) {
        // Pacific dropdowns use 5 pt + a 1 pt border, then 9 pt per row edge.
        let titles = list.items.map { $0.title.size(withAttributes: [.font: NSFont.systemFont(ofSize: 13)]).width }
        let width = ceil(titles.max() ?? 0) + 30 + (list === menu ? 0 : 22)
        list.popUp(positioning: nil, at: CGPoint(x: max(8, chrome.bounds.width - inset - width), y: 40), in: chrome)
    }

    func controlTextDidChange(_ n: Notification) {
        if collection != nil { filter = field.stringValue; redraw(); return }
        current.draft = field.stringValue
        if current.notice != nil { current.notice = nil; refresh() }
    }

    func locate() {
        page?.unfocus()
        window._focus(field)
        _ = window._edit("select all")
    }

    private func show() {
        refresh()
        DispatchQueue.main.async { [weak self, weak tab = current] in
            guard let self, self.current === tab else { return }
            guard self.collection == nil, !self.reading else { return }
            if self.start || self.current.problem != nil || self.current.draft != nil { self.locate() }
            else { self.page?.focus() }
        }
    }

    func refresh() {
        readerItem?.title = reading ? "Exit Reader" : "Show Reader"
        readerItem?.isEnabled = canRead
        bookmarkItem?.title = library.saved(current.address) ? "Remove Bookmark" : "Add Bookmark"
        bookmarkItem?.isEnabled = !start
        phoneItem?.title = library.phone(current.address) ? "Use Desktop Site" : "Use iPhone Safari"
        phoneItem?.isEnabled = !start && !reading && engineIssue == nil
        let prompt = collection.map { "Search " + $0.rawValue } ?? "Search Google or enter an HTTPS address"
        if field.placeholderString != prompt { field.placeholderString = prompt; field.toolTip = prompt }
        let address = collection != nil ? filter : current.draft ?? current.address?.absoluteString ?? ""
        if field.stringValue != address { field.stringValue = address }
        let title = collection.map { $0.rawValue + " — Tern" } ?? (start ? "Tern" : current.name + (reading ? " — Reader — Tern" : " — Tern"))
        if window.title != title { window.title = title }
        redraw()
    }

    func submit() {
        if let collection {
            if let hit = library.entries(collection, matching: filter).first { visit(hit.url) }
            return
        }
        guard let url = Address.parse(field.stringValue) else {
            current.notice = "Enter an HTTPS address or search words. Start with ? to search literally."
            refresh()
            return
        }
        visit(url)
    }

    func visit(_ url: URL, in target: Tab? = nil) {
        let tab = target ?? current
        guard let url = Address.parse(url.absoluteString, typed: false) else {
            tab.notice = "Tern opens HTTPS links only."
            if tab === current { refresh() }
            return
        }
        if tab === current { collection = nil }
        tab.reader.stop()
        tab.notice = nil
        tab.draft = nil
        tab.address = url
        tab.problem = engineIssue
        if tab.problem == nil {
            var options = WebOptions()
            options.identity = library.phone(url) ? 1 : 0
            if let view = tab.page { view.identity = options.identity; view.load(url) }
            else {
                let view = PacificWebView(frame: NSRect(x: 0, y: 0, width: max(1, chrome.bounds.width), height: max(1, chrome.bounds.height - 90)), options: options, url: url)
                view.delegate = self
                tab.page = view
            }
        }
        if tab === current { show() }
    }

    func history(_ offset: Int) {
        if collection != nil { panel(nil) }
        else if reading { toggleReader() }
        else if offset < 0 { page?.goBack() } else { page?.goForward() }
    }

    func reload() {
        if collection != nil { save() }
        else if reading { toggleReader() }
        else if current.problem != nil, let url = current.address { visit(url) }
        else if page?.isLoading == true { page?.stopLoading() }
        else { current.draft = nil; current.notice = nil; refresh(); page?.reload() }
    }

    func step(_ by: Int) { select((index + by + tabs.count) % tabs.count) }

    func key(_ e: NSEvent) -> Bool {
        if e.characters == "\u{1b}" {
            if collection != nil { panel(nil); return true }
            if reading { toggleReader(); return true }
            current.draft = nil
            current.notice = nil
            refresh()
            if loading { reload() }
            page?.focus()
            return true
        }
        if e.modifierFlags.contains(.control), e.characters == "\t" { step(e.modifierFlags.contains(.shift) ? -1 : 1); return true }
        guard !e.modifierFlags.isDisjoint(with: [.control, .command]), !e.modifierFlags.contains(.option) else { return false }
        switch e.characters?.lowercased() {
        case "l": locate()
        case "t": if e.modifierFlags.contains(.shift) { update(.reopen) } else { newTab() }
        case "w": close(index)
        case "r": if e.modifierFlags.contains(.shift) { toggleReader() } else { reload() }
        case "d": bookmark()
        case "y": panel(.history)
        case "b": panel(.bookmarks)
        case "[": history(-1)
        case "]": history(1)
        case "=", "+": zoom(0.1)
        case "-": zoom(-0.1)
        case "0": zoom(0)
        default:
            guard let key = e.characters, let i = Int(key), (1...9).contains(i) else { return false }
            select(i == 9 ? tabs.count - 1 : i - 1)
        }
        return true
    }

    private func zoom(_ amount: CGFloat) {
        if reading { current.reader.scale = amount == 0 ? 1 : min(2, max(0.7, current.reader.scale + amount)); redraw() }
        else if let page { page.zoom = amount == 0 ? 1 : min(3, max(0.5, page.zoom + amount)) }
    }

    func installMenu() {
        let bar = NSMenu()
        func group(_ name: String) -> NSMenu {
            let m = NSMenu(title: name)
            bar.addItem(withTitle: name, action: nil, keyEquivalent: "").submenu = m
            return m
        }
        let app = group("Tern")
        app.item("About Tern") { self.about() }
        app.item("Quit Tern", "q") { NSApp.terminate(nil) }
        menu = group("Browse")
        menu.item("New Tab", "t") { self.newTab() }
        menu.item("Reopen Closed Tab", "T") { self.update(.reopen) }
        menu.item("Close Tab", "w") { self.close(self.index) }
        menu.item("Next Tab") { self.step(1) }
        menu.item("Previous Tab") { self.step(-1) }
        menu.addItem(.separator())
        menu.item("Search or Enter Address", "l") { self.locate() }
        menu.item("Back", "[") { self.history(-1) }
        menu.item("Forward", "]") { self.history(1) }
        menu.item("Reload or Stop", "r") { self.reload() }
        menu.addItem(.separator())
        menu.item("Show Reader", "R") { self.toggleReader() }
        readerItem = menu.items.last
        menu.item("Use iPhone Safari") { self.togglePhone() }
        phoneItem = menu.items.last
        menu.addItem(.separator())
        menu.item("Add Bookmark", "d") { self.bookmark() }
        bookmarkItem = menu.items.last
        menu.item("Bookmarks", "b") { self.panel(.bookmarks) }
        menu.item("History", "y") { self.panel(.history) }
        menu.addItem(.separator())
        menu.item("Zoom In", "=") { self.zoom(0.1) }
        menu.item("Zoom Out", "-") { self.zoom(-0.1) }
        menu.item("Actual Size", "0") { self.zoom(0) }
        menu.addItem(.separator())
        menu.item("About Tern") { self.about() }
        let edit = group("Edit")
        for (label, key, command) in [("Undo", "z", PacificWebView.Edit.undo), ("Redo", "Z", .redo),
            ("Cut", "x", .cut), ("Copy", "c", .copy), ("Paste", "v", .paste), ("Select All", "a", .selectAll)] {
            edit.item(label, key) {
                if !self.window._edit(command.rawValue) { self.page?.edit(command) }
            }
        }
        let google = group("Google")
        for (name, host) in Address.shortcuts { google.item(name) { self.visit(Address.parse(host)!) } }
        NSApp.mainMenu = bar
    }

    func about() {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "Tern WebKit", .applicationVersion: "1.1.0 (build 2)",
            .credits: NSAttributedString(string: "Rust · SwiftUI · PacificWeb · " + WebEngine.name),
            .init(rawValue: "Copyright"): "User 0101 + Codex / Claude"
        ])
    }

    private func owner(_ view: PacificWebView) -> Tab? { tabs.first { $0.page === view } }

    func webViewDidChange(_ view: PacificWebView) {
        guard let tab = owner(view) else { return }
        if tab.problem == nil, let url = view.url, url.scheme == "https" { tab.address = url }
        if tab === current { refresh() } else { redraw() }
    }

    func webView(_ view: PacificWebView, didStart url: URL?) {
        guard let tab = owner(view), let url, url.scheme == "https" else { return }
        tab.reader.stop()
        let identity = library.phone(url) ? 1 : 0
        if view.identity != identity { view.identity = identity }
        if url != tab.address { tab.draft = nil }
        let recovering = tab.problem != nil
        tab.problem = nil
        tab.address = url
        tab.icon = nil
        tab.notice = nil
        if tab === current { if recovering { show() } else { refresh() } }
    }

    func webView(_ view: PacificWebView, didFinish url: URL?) {
        guard let tab = owner(view), tab.problem == nil, let url,
              let valid = Address.parse(url.absoluteString, typed: false) else { return }
        tab.address = valid
        let entry = SavedPage(valid, tab.name)
        save { $0.add(entry, to: .history) }
    }

    func webView(_ view: PacificWebView, didFind icon: NSImage?, data: Data?) {
        owner(view)?.icon = icon
        redraw()
    }

    func webView(_ view: PacificWebView, didFail url: URL?, with error: WebError) {
        guard let tab = owner(view) else { return }
        if error.code == -20 {
            tab.notice = error.text == "HTTPS only" ? "Blocked a link that wasn’t HTTPS." : error.text
            if tab === current { refresh() }
            return
        }
        tab.reader.stop()
        if let url, url.scheme == "https" { tab.address = url }
        if error.isCertificate { tab.problem = "The site’s certificate couldn’t be verified." }
        else if error.isUnknownHost { tab.problem = "Check the spelling and your network connection." }
        else if error.isOffline { tab.problem = "Check your network connection and try again." }
        else { tab.problem = "The page couldn’t load (error \(error.code)). Try reloading." }
        if tab === current { show() }
    }

    func webViewDidCrash(_ view: PacificWebView, text: String) {
        owner(view)?.reader.stop()
        owner(view)?.problem = "The page stopped responding. Reload to try again."
        if page === view { show() }
    }

    func webView(_ view: PacificWebView, open url: URL, in place: WebPlace) {
        guard let tab = owner(view) else { return }
        if place == .here { visit(url, in: tab) }
        else if url.scheme == "https" { newTab(url, background: place == .tabBehind || tab !== current) }
    }

    func webView(_ view: PacificWebView, stoppedPopUp url: URL?) {
        owner(view)?.notice = "Tern blocked a pop-up."
        if page === view { refresh() }
    }

    func webViewDidClose(_ view: PacificWebView) {
        if let i = tabs.firstIndex(where: { $0.page === view }) { remove(i) }
    }

    func webView(_ view: PacificWebView, distrusts url: URL?, text: String, answer: @escaping (Bool) -> Void) { answer(false) }
    func webView(_ view: PacificWebView, mayUse what: WebPermission, site: String, answer: @escaping (Bool) -> Void) { answer(false) }
    func webView(_ view: PacificWebView, signInTo host: String, realm: String, answer: @escaping ((name: String, password: String)?) -> Void) { answer(nil) }

    func webView(_ view: PacificWebView, menuFor info: WebMenu) -> NSMenu? {
        let m = NSMenu()
        if let url = info.link, url.scheme == "https" {
            m.item("Open Link in New Tab") { self.newTab(url) }
            m.item("Copy Link") {
                let board = NSPasteboard.general
                board.clearContents()
                board.setString(url.absoluteString, forType: .string)
            }
        }
        if info.flags.contains(.canCut) { m.item("Cut") { view.edit(.cut) } }
        if info.flags.contains(.canCopy) || info.flags.contains(.selection) { m.item("Copy") { view.edit(.copy) } }
        if info.flags.contains(.canPaste) { m.item("Paste") { view.edit(.paste) } }
        if !info.selection.isEmpty, let query = Address.parse("? " + info.selection) {
            m.item("Search Google in New Tab") { self.newTab(query) }
        }
        if m.items.isEmpty { m.item("Reload") { view.reload() } }
        return m
    }
}

extension NSMenu {
    @MainActor func item(_ name: String, _ key: String = "", _ action: @escaping () -> Void) {
        addItem(withTitle: name, action: Selector { action() }, keyEquivalent: key)
    }
}
