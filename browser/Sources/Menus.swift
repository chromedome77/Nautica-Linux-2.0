// The menus in the menu bar, and those for bookmarks.
import AppKit
import PacificWeb

@MainActor enum Menus {
	private static var signs: [String] = [], waits = false
	private static var w: BrowserWindow? { BrowserWindow.front }

	/// Says it again when something in it has changed. A menu that stays the same is not sent to the menu bar.
	static func refresh() {
		if waits { return }
		waits = true
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { waits = false; install() }
	}
	static func install() {
		let all = [("Pacific Browser", app), ("File", file), ("Edit", edit), ("View", view), ("History", history), ("Bookmarks", bookmarks)] + (Choice.showsDevelop ? [("Develop", develop)] : []) + [("Window", windows), ("Help", help)]
		let made = all.map { MenuMaker.make($0.1) }, new = made.map(sign)
		if new == signs { return }
		if NSApp.mainMenu == nil || signs.count != new.count {
			let bar = NSMenu()
			for (n, m) in made.enumerated() { let i = NSMenuItem(title: all[n].0, action: nil, keyEquivalent: ""); m.title = all[n].0; i.submenu = m; bar.addItem(i) }
			NSApp.mainMenu = bar
		} else { for (n, m) in made.enumerated() where new[n] != signs[n] { let old = NSApp.mainMenu!.items[n].submenu!; let items = m.items; m.items = []; old.items = items } }
		signs = new
	}
	private static func sign(_ m: NSMenu) -> String { m.items.map { "\($0.title)\($0.isEnabled)\($0.state.rawValue)" + ($0.submenu.map(sign) ?? "") }.joined(separator: "\n") }

	private static func app(_ m: MenuMaker) {
		m.add("About Pacific Browser") { App.about() }
		m.line()
		m.add("Settings…", ",") { SettingsWindow.show() }
		m.line()
		m.add("Clear History…") { clear() }
		m.line()
		m.add("Hide Pacific Browser", "h") { NSApp.hide(nil) }
		m.line()
		m.add("Quit Pacific Browser", "q") { NSApp.terminate(nil) }
	}
	private static func file(_ m: MenuMaker) {
		let t = w?.current, page = t?.view != nil && t?.problem == nil
		m.add("New Window", "n") { BrowserWindow().show() }
		m.add("New Private Window", "n", [.command, .shift]) { BrowserWindow(space: WebSpace.privately()).show() }
		m.add("New Tab", "t") { if let w, !w.isPopUp { w.newTab() } else { BrowserWindow().show() } }
		m.add("Open File…", "o") { App.openFile() }
		m.add("Open Location…", "l") { if let w { w.window.makeKeyAndOrderFront(nil); w.address.edit() } else { BrowserWindow().show() } }
		m.line()
		m.add("Close Window", "w", [.command, .shift], enabled: w != nil) { w?.window.performClose(nil) }
		m.add("Close Tab", "w") { closeTab() }
		m.line()
		m.add("Save Page As PDF…", "s", enabled: page) { w?.savePDF() }
		m.sub("Import") { s in
			for i in Importer.sources { s.add("From \(i.name)…") { Importer.bring(i, w) } }
			s.line(); s.add("Bookmarks HTML File…") { Importer.choose(w) }; s.add("Passwords CSV File…") { Importer.choosePasswords(w) }
		}
		m.add("Export Bookmarks…") { Importer.export(w) }
		m.line()
		m.add("Print…", "p", enabled: page) { w?.current?.view?.printPage() }
	}
	private static var closedAt = Date.distantPast
	/// From the menu, and from the desktop, which hears ⌘W as well. Once is meant.
	static func closeTab() {
		if Date().timeIntervalSince(closedAt) < 0.04 { return }
		closedAt = Date()
		if let k = NSApp.keyWindow, !BrowserWindow.all.contains(where: { $0.window === k }) { k.performClose(nil) } else { w?.current?.close() }
	}
	private static func edit(_ m: MenuMaker) {
		// What somebody types in goes first, then the page.
		func edit(_ own: String, _ page: PacificWebView.Edit) { if NSApp.keyWindow?._edit(own) != true { w?.current?.view?.edit(page) } }
		m.add("Undo", "z") { edit("undo", .undo) }
		m.add("Redo", "z", [.command, .shift]) { edit("redo", .redo) }
		m.line()
		m.add("Cut", "x") { edit("cut", .cut) }
		m.add("Copy", "c") { edit("copy", .copy) }
		m.add("Paste", "v") { edit("paste", .paste) }
		m.add("Paste and Match Style", "v", [.command, .option, .shift]) { edit("paste", .pastePlain) }
		m.add("Select All", "a") { edit("select all", .selectAll) }
		m.line()
		m.sub("Find") { s in
			s.add("Find…", "f") { w?.find() }
			s.add("Find Next", "g") { w?.findNext(true) }
			s.add("Find Previous", "g", [.command, .shift]) { w?.findNext(false) }
		}
	}
	private static func view(_ m: MenuMaker) {
		let t = w?.current, page = t?.view != nil && t?.problem == nil
		m.add(Choice.showsFavorites ? "Hide Favorites Bar" : "Show Favorites Bar", "b", [.command, .shift]) { w?.toggleFavorites() }
		m.add(w?.sideWidth ?? 0 > 0 ? "Hide Sidebar" : "Show Sidebar", "l", [.command, .shift]) { w?.toggleSidebar() }
		m.add(Choice.showsStatus ? "Hide Status Bar" : "Show Status Bar", "/") { w?.toggleStatus() }
		m.add("Show Tab Overview", "\\", [.command, .shift]) { w?.toggleOverview() }
		m.line()
		m.add("Stop", ".", enabled: t?.isLoading == true) { t?.stop() }
		m.add("Reload Page", "r", enabled: t?.url != nil) { w?.current?.reload() }
		m.add("Reload Page From Origin", "r", [.command, .option], enabled: page) { w?.current?.reload(everything: true) }
		m.line()
		m.add("Actual Size", "0", enabled: page) { w?.current?.zoom(0) }
		m.add("Zoom In", "+", enabled: page) { w?.current?.zoom(1) }
		m.add("Zoom Out", "-", enabled: page) { w?.current?.zoom(-1) }
		m.line()
		m.add(t?.reading == true ? "Hide Reader" : "Show Reader", "r", [.command, .shift], enabled: page && (t?.readable == true || t?.reading == true)) { w?.current?.toggleReader() }
		m.add("Summarize Page", enabled: page) { w?.summarize() }
		m.line()
		m.add("Enter Full Screen", "f", [.command, .control]) { w?.window.toggleFullScreen(nil) }
	}
	private static func history(_ m: MenuMaker) {
		let t = w?.current
		m.add("Show All History", "y") { w?.showSidebar(.history) }
		m.line()
		m.add("Back", "[", enabled: t?.canGoBack == true) { w?.current?.back() }
		m.add("Forward", "]", enabled: t?.canGoForward == true) { w?.current?.forward() }
		m.add("Home", "h", [.command, .shift]) { w?.goHome() }
		m.line()
		m.add("Reopen Last Closed Tab", "t", [.command, .shift], enabled: !BrowserWindow.closed.isEmpty) { BrowserWindow.reopen() }
		m.add("Reopen Last Closed Window", enabled: !Session.closed.isEmpty) { Session.reopenWindow() }
		m.add("Reopen All Windows From Last Session", enabled: App.before.count > 0) { let b = App.before; App.before = []; _ = Session.restore(b) }
		if !BrowserWindow.closed.isEmpty { m.sub("Recently Closed") { s in for c in BrowserWindow.closed.reversed().prefix(15) { s.add(cut(c.title)) { w?.open(c.url, from: nil, behind: false) } } } }
		m.line()
		var seen: Set<String> = []
		for p in Store.shared.visits("", limit: 40) where seen.count < 12 && seen.insert(p.url).inserted { m.add(cut(p.title.isEmpty ? p.url : p.title)) { visit(p.url) } }
		m.line()
		m.add("Clear History…") { clear() }
	}
	static func visit(_ u: String, _ behind: Bool = false) { if let w { w.visit(u, behind: behind) } else if let u = webURL(u) { BrowserWindow().show(u) } }
	static func marks(_ m: MenuMaker, _ all: [Mark], depth: Int = 0, _ open: @escaping (String, Bool) -> Void) {
		if all.isEmpty { m.add("Empty", enabled: false) {}; return }
		for k in all.prefix(80) {
			if k.isFolder { m.sub(cut(k.title)) { s in if depth < 4 { marks(s, Store.shared.marks(in: k.id), depth: depth + 1, open) } } } else { m.add(cut(k.title.isEmpty ? k.url : k.title)) { open(k.url, NSEvent.modifierFlags.contains(.command)) } }
		}
	}
	private static func bookmarks(_ m: MenuMaker) {
		let s = Store.shared, t = w?.current, there = t?.url != nil
		m.add("Show Bookmarks", "b", [.command, .option]) { w?.showSidebar(.marks(Store.other)) }
		m.add("Show Reading List") { w?.showSidebar(.reading) }
		m.line()
		m.add("Add Bookmark…", "d", enabled: there) { w?.bookmark() }
		m.add("Add Bookmarks for All Tabs…", enabled: (w?.tabs.count ?? 0) > 1) { w?.bookmarkAll() }
		m.add("Add Bookmark Folder…") { w?.newFolder(Store.other) }
		m.add("Add to Reading List", "d", [.command, .shift], enabled: there) { if let t = w?.current, let u = t.url { w?.readLater(u.absoluteString, t.title, t.about) } }
		m.line()
		m.sub("Favorites") { marks($0, s.marks(in: Store.favorites)) { visit($0, $1) } }
		let rest = s.marks(in: Store.other)
		if !rest.isEmpty { marks(m, rest) { visit($0, $1) } }
	}
	private static func develop(_ m: MenuMaker) {
		let t = w?.current, page = t?.view != nil && t?.problem == nil
		m.sub("Show Website As") { s in for (n, name) in Identities.names.enumerated() { s.add(name, on: t?.identity == n) { w?.current?.identity = n; refresh() } } }
		m.line()
		m.add("Show Web Inspector", "i", [.command, .option], enabled: page) { w?.current?.view?.inspect() }
		m.add("Show Page Source", "u", [.command, .option], enabled: page) { if let w, let t = w.current, let u = t.url, let s = webURL("view-source:" + u.absoluteString) { w.open(s, from: t, behind: false) } }
		m.line()
		m.add("Empty Caches", "e", [.command, .option]) { (w?.space ?? WebSpace.standard).clear(.cache) { w?.say("The caches are empty.", "Reload Page") { w?.current?.reload(everything: true) } } }
	}
	private static func windows(_ m: MenuMaker) {
		m.add("Minimize", "m") { NSApp.keyWindow?.miniaturize(nil) }
		m.add("Zoom") { NSApp.keyWindow?.zoom(nil) }
		m.line()
		m.add("Show Previous Tab", "\t", [.control, .shift]) { w?.step(-1) }
		m.add("Show Next Tab", "\t", .control) { w?.step(1) }
		m.add("Move Tab to New Window", enabled: (w?.tabs.count ?? 0) > 1) { if let w, let t = w.current { w.tearOff(t) } }
		m.add("Merge All Windows", enabled: BrowserWindow.all.filter { !$0.isPrivate && !$0.isPopUp }.count > 1) { BrowserWindow.merge() }
		m.add(w?.current?.isMuted == true ? "Unmute This Tab" : "Mute This Tab", enabled: w?.current?.view != nil) { if let t = w?.current { t.isMuted.toggle(); w?.refresh(t) } }
		m.line()
		m.add("Downloads", "l", [.command, .option]) { w?.openDownloads() }
		m.line()
		for (n, t) in (w?.tabs ?? []).prefix(9).enumerated() { m.add(cut(t.title), "\(n + 1)", on: t === w?.current) { w?.select(at: n) } }
	}
	private static func help(_ m: MenuMaker) { m.add("Pacific Browser Help") { App.help() } }

	// ---- a bookmark's own menu
	static func forMark(_ m: MenuMaker, _ k: Mark, _ w: BrowserWindow?) {
		let s = Store.shared
		if k.isFolder {
			m.add("Open in New Tabs") { for x in s.marks(in: k.id) where !x.isFolder { w?.visit(x.url, behind: true) } }
			if k.id > 3 { m.line(); m.add("Rename…") { if let w { Ask.name(over: w.window, "Rename Folder", k.title, "Rename") { s.rename(k.id, $0) } } }; m.add("Delete") { s.remove(k.id) } }
			m.line(); m.add("New Folder…") { w?.newFolder(k.id) }
			return
		}
		m.add("Open") { w?.visit(k.url) }
		m.add("Open in New Tab") { w?.visit(k.url, behind: true) }
		m.add("Open in New Window") { if let u = webURL(k.url) { BrowserWindow(space: w?.space).show(u) } }
		m.line()
		if k.parent == Store.reading { m.add(k.seen ? "Mark as Unread" : "Mark as Read") { s.mark(k.id, seen: !k.seen) } } else { m.add("Edit…") { if let w { MarkSheet(w, k.title, k.url, k).show() } } }
		m.add("Copy") { let p = NSPasteboard.general; p.clearContents(); p.setString(k.url, forType: .string) }
		m.add("Delete") { s.remove(k.id) }
	}
	static func clear() {
		guard let w = w?.window ?? NSApp.keyWindow else { return }
		let c = NSPopUpButton(frame: .zero)
		c.addItems(withTitles: ["the last hour", "today", "today and yesterday", "all history"]); c.selectItem(at: 3)
		Sheet.show(over: w, "Clear History", "This removes the pages you visited, cookies and other website data. You will be signed out of most websites.", [("Clear:", c)], ["Clear History", "Cancel"], careful: true) { n in
			if n != 0 { return }
			let cal = Calendar.current, today = cal.startOfDay(for: Date()), from = [Date().addingTimeInterval(-3600), today, cal.date(byAdding: .day, value: -1, to: today)!][safe: c.indexOfSelectedItem]
			Store.shared.forget(since: from?.timeIntervalSince1970)
			BrowserWindow.closed = []; Session.closed = []; if from == nil { Downloads.shared.clear() }
			WebSpace.standard.clear(.all)
			refresh()
		}
	}
}
extension Array { subscript(safe n: Int) -> Element? { indices.contains(n) ? self[n] : nil } }
