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
    static let isolated = "Reader mode"
    var reading: Bool { engineIssue == Browser.isolated }
    var loading: Bool { current.reader.busy || page?.isLoading == true }
    var canBack: Bool { reading ? current.reader.back : page?.canGoBack == true }
    var canForward: Bool { reading ? current.reader.forward : page?.canGoForward == true }
    lazy var engineIssue: String? = {
        if getenv("TERN_READER_ONLY") != nil { return Browser.isolated }
        guard dlsym(nil, "tern_restricted_v1") != nil else {
            return "Tern’s web library is missing. Reinstall Tern to browse."
        }
        // Chromium aborts the whole app if the outer desktop sandbox forbids its renderer sandbox.
        let probe = Process()
        probe.executableURL = URL(fileURLWithPath: "/usr/bin/unshare")
        probe.arguments = ["--user", "/usr/bin/true"]
        probe.standardError = FileHandle.nullDevice
        do { try probe.run(); probe.waitUntilExit() } catch { return "Couldn’t check Chromium’s sandbox." }
        return probe.terminationStatus == 0 ? nil : Browser.isolated
    }()

    func applicationDidFinishLaunching(_ n: Notification) {
        field.isBezeled = false
        field.toolTip = reading ? "Search DuckDuckGo or enter an HTTPS address" : "Search Google or enter an HTTPS address"
        field.delegate = self
        field.target = self
        field.action = Selector { [weak self] in self?.submit() }
        field.placeholderString = field.toolTip
        chrome.sizingOptions = []
        window.contentMinSize = NSSize(width: 520, height: 390)
        window.contentView = chrome
        window._keys = { [weak self] e in self?.key(e) ?? false }
        installMenu()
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
        if current !== old { old.page?.unfocus() }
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
        list.popUp(positioning: nil, at: CGPoint(x: chrome.bounds.width - 106, y: 38), in: chrome)
    }

    func controlTextDidChange(_ n: Notification) {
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
            if self.start || self.current.problem != nil || self.current.draft != nil { self.locate() }
            else { self.page?.focus() }
        }
    }

    func refresh() {
        let address = current.draft ?? current.address?.absoluteString ?? ""
        if field.stringValue != address { field.stringValue = address }
        let title = start ? "Tern" : current.name + " — Tern"
        if window.title != title { window.title = title }
        redraw()
    }

    func submit() {
        guard let url = Address.parse(field.stringValue, reader: reading) else {
            current.notice = "Enter an HTTPS address or search words. Start with ? to search literally."
            refresh()
            return
        }
        visit(url)
    }

    func visit(_ url: URL, in target: Tab? = nil, record: Bool = true) {
        let tab = target ?? current
        guard let url = Address.parse(url.absoluteString, typed: false) else {
            tab.notice = "Tern opens HTTPS links only."
            if tab === current { refresh() }
            return
        }
        tab.notice = nil
        tab.draft = nil
        tab.address = url
        tab.problem = reading ? nil : engineIssue
        if reading {
            tab.reader.load(url, record: record) { [weak self, weak tab] result in
                guard let self, let tab else { return }
                if let result { tab.address = result.url }
                else { tab.problem = "Reader couldn’t open the page. Check Network access or try another HTTPS site." }
                if tab === self.current { self.refresh() } else { self.redraw() }
            }
        } else if tab.problem == nil {
            if let view = tab.page { view.load(url) }
            else {
                let view = PacificWebView(frame: NSRect(x: 0, y: 0, width: max(1, chrome.bounds.width), height: max(1, chrome.bounds.height - 90)), options: WebOptions(), url: url)
                view.delegate = self
                tab.page = view
            }
        }
        if tab === current { show() }
    }

    func history(_ offset: Int) {
        if reading {
            if let target = current.reader.move(offset) { visit(target, record: false) }
        } else if offset < 0 { page?.goBack() } else { page?.goForward() }
    }

    func reload() {
        if current.reader.busy {
            current.reader.stop()
            current.problem = "Loading stopped."
            refresh()
        } else if reading || current.problem != nil, let url = current.address { visit(url, record: false) }
        else if page?.isLoading == true { page?.stopLoading() }
        else { current.draft = nil; current.notice = nil; refresh(); page?.reload() }
    }

    func step(_ by: Int) { select((index + by + tabs.count) % tabs.count) }

    func key(_ e: NSEvent) -> Bool {
        if e.characters == "\u{1b}" {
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
        case "r": reload()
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
        if let page { page.zoom = amount == 0 ? 1 : min(3, max(0.5, page.zoom + amount)) }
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
            .applicationName: "Tern WebKit", .applicationVersion: "1.0.0 (build 1)",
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
        if url != tab.address { tab.draft = nil }
        let recovering = tab.problem != nil
        tab.problem = nil
        tab.address = url
        tab.icon = nil
        tab.notice = nil
        if tab === current { if recovering { show() } else { refresh() } }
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
        if let url, url.scheme == "https" { tab.address = url }
        if error.isCertificate { tab.problem = "The site’s certificate couldn’t be verified." }
        else if error.isUnknownHost { tab.problem = "Check the spelling and your network connection." }
        else if error.isOffline { tab.problem = "Check your network connection and try again." }
        else { tab.problem = "The page couldn’t load (error \(error.code)). Try reloading." }
        if tab === current { show() }
    }

    func webViewDidCrash(_ view: PacificWebView, text: String) {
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
