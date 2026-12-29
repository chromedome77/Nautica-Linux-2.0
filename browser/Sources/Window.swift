// A browser window: the bar, the rows below it, the sidebar, and the page.
import AppKit
import CBrowser
import CPacific
import PacificWeb

@MainActor final class Root: Flipped {
	unowned let owner: BrowserWindow
	init(_ w: BrowserWindow) { owner = w; super.init(frame: .zero) }
	required init?(coder: NSCoder) { return nil }
	override func layout() { owner.arrange() }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext, !owner.isFilled else { return }
		let x = owner.sideWidth, h = owner.top
		c._fill(NSRect(x: x, y: 0, width: frame.width - x, height: h), owner.look.bar)
		if !owner.blends { c._fill(NSRect(x: x, y: h - 0.5, width: frame.width - x, height: 0.5), owner.look.line) }
		if owner.statusShown {
			let y = frame.height - BrowserWindow.status
			c._fill(NSRect(x: x, y: y, width: frame.width - x, height: BrowserWindow.status), .controlBackgroundColor); c._fill(NSRect(x: x, y: y, width: frame.width - x, height: 0.5), .separatorColor)
			c.line(owner.statusText, .systemFont(ofSize: 11), .secondaryLabelColor, x: x + 12, middle: y + BrowserWindow.status / 2, width: frame.width - x - 24)
		}
	}
	override func _appearanceChanged() { super._appearanceChanged(); owner.refreshLook() }
	override func _stateChanged() { super._stateChanged(); needsDisplay = true }
}
/// The bar moves the window, and a double click zooms it.
@MainActor final class BarSpace: Flipped {
	private var start = CGPoint.zero
	override func mouseDown(with e: NSEvent) { start = e.locationInWindow; if e.clickCount == 2 { window?.zoom(nil) } }
	override func mouseDragged(with e: NSEvent) { if abs(e.locationInWindow.x - start.x) + abs(e.locationInWindow.y - start.y) > 3 { window?._move() } }
}

@MainActor final class BrowserWindow: NSObject, NSWindowDelegate {
	private(set) static var all: [BrowserWindow] = []
	static var front: BrowserWindow? { all.first { $0.window.isKeyWindow } ?? recent ?? all.last }
	private static weak var recent: BrowserWindow?
	/// What was closed lately, newest last. Nothing of private windows.
	static var closed: [(url: URL, title: String)] = []
	static let status: CGFloat = 22, bar: CGFloat = 52

	let window: NSWindow, space: WebSpace?, isPopUp: Bool
	var isPrivate: Bool { space?.isPrivate == true }
	private(set) var tabs: [Tab] = [], current: Tab?
	private var root: Root!, ground = BarSpace(frame: .zero), stage = Flipped(frame: .zero)
	private let sideButtons = Capsule(frame: .zero), way = Capsule(frame: .zero), shield = Capsule(frame: .zero), tools = Capsule(frame: .zero)
	private(set) var address: AddressView!
	private let favorites = FavoritesBar(frame: .zero), row = TabRow(frame: .zero), banner = Banner(frame: .zero)
	private lazy var finder = FindBar(self)
	private(set) lazy var side = Sidebar(self)
	private var grip = Grip(frame: .zero)
	private(set) var look = Look(edge: nil), isFilled = false, statusText = ""
	private var finding = false, sideShown: Bool, overview: Overview?, start: StartPage?, problem: ProblemView?, dirty = false, logins: Logins?

	init(space: WebSpace? = nil, popUp size: NSSize? = nil) {
		self.space = space; isPopUp = size != nil
		sideShown = size == nil && Choice.showsSidebar
		let saved = UserDefaults.standard.string(forKey: "Window")?.split(separator: " ").compactMap { Double($0) } ?? []
		let usual = saved.count == 2 ? NSSize(width: max(600, saved[0]), height: max(400, saved[1])) : NSSize(width: 1180, height: 780)
		window = NSWindow(contentRect: NSRect(origin: .zero, size: size.map { NSSize(width: max(320, $0.width), height: max(200, $0.height + BrowserWindow.bar)) } ?? usual), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
		super.init()
		window.contentMinSize = NSSize(width: size == nil ? 560 : 320, height: 240)
		root = Root(self); address = AddressView(self)
		for v in [favorites, row] as [NSView] { v.isHidden = true }
		favorites.owner = self; row.owner = self; way.divided = true; grip.owner = self
		for v in [ground, sideButtons, way, shield, address, tools, favorites, row, banner, stage] as [NSView] { root.addSubview(v) }
		window.contentView = root; window.delegate = self
		window._keys = { [weak self] e in self?.key(e) ?? false }
		let c = NotificationCenter.default
		watches = [c.addObserver(forName: Store.marksChanged, object: nil, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.favorites.fill(); self?.side.fill(); self?.start?.fill() } },
		           c.addObserver(forName: Store.historyChanged, object: nil, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.side.historyChanged() } },
		           c.addObserver(forName: Downloads.changed, object: nil, queue: nil) { [weak self] _ in MainActor.assumeIsolated { self?.buttons() } }]
		BrowserWindow.all.append(self)
		favorites.fill()
		refreshLook()
	}
	private var watches: [Any] = []
	private static let lights = CGPoint(x: 18, y: 17)
	func appear() { window.makeKeyAndOrderFront(nil); if !isFilled { window._lights(BrowserWindow.lights) } }
	/// Opens with this page, or with an empty tab.
	@discardableResult func show(_ u: URL? = nil) -> Self {
		let t = Tab(self, space: space)
		add(t)
		appear()
		if let u { t.load(u) } else { home(t) }
		return self
	}
	private func home(_ t: Tab) { if !isPrivate, !Choice.homepage.isEmpty { t.go(Typed.read(Choice.homepage), typed: false) } else { address.edit("") } }

	// ---- tabs
	func add(_ t: Tab, after: Tab? = nil, behind: Bool = false) {
		t.owner = self
		// New tabs of a page stand beside it, one after another.
		var at = tabs.count
		if let after, let n = tabs.firstIndex(where: { $0 === after }) { at = n + 1; while at < tabs.count, tabs[at].opener === after, t.opener === after { at += 1 } }
		tabs.insert(t, at: max(at, tabs.filter(\.isPinned).count))
		if !behind || current == nil { select(t) }
		row.arrange(tabs.count > 2)
		changed()
	}
	func newTab(after: Tab? = nil) { endOverview(); let t = Tab(self, space: space); add(t, after: after); home(t) }
	func open(_ u: URL, from t: Tab?, behind: Bool) { let n = Tab(self, space: space); n.opener = t; add(n, after: t, behind: behind); n.load(u) }
	/// What was typed in the field, or chosen in a list.
	func go(_ t: Typed, behind: Bool = false) { if behind { let n = Tab(self, space: space); n.opener = current; add(n, after: current, behind: true); n.go(t) } else { endOverview(); (current ?? { let n = Tab(self, space: space); add(n); return n }()).go(t); focusPage() } }
	func visit(_ address: String, behind: Bool = false) { if let u = webURL(address) { if behind { open(u, from: current, behind: true) } else { endOverview(); current?.load(u); if current == nil { open(u, from: nil, behind: false) }; focusPage() } } }
	func select(_ t: Tab) {
		if t.owner !== self { t.owner?.select(t); t.owner?.window.makeKeyAndOrderFront(nil); return }
		if t === current { endOverview(); return }
		address.end(keyboard: false); hideLogins(); if finding { endFind() }
		current?.seen(); current = t
		t.wake()
		endOverview()
		statusText = ""
		refresh(t, now: true)
		if t.isEmpty { } else { focusPage() }
		changed()
	}
	func select(at n: Int) { if n == 8, let l = tabs.last { select(l) } else if tabs.indices.contains(n) { select(tabs[n]) } }
	func step(_ by: Int) { if let c = current, let n = tabs.firstIndex(where: { $0 === c }), tabs.count > 1 { select(tabs[(n + by + tabs.count) % tabs.count]) } }
	/// The tab has ended. Beside it, the one that opened it is next, or its neighbour.
	func removed(_ t: Tab) {
		guard let n = tabs.firstIndex(where: { $0 === t }) else { return }
		if !isPrivate, !isPopUp, let u = t.url { BrowserWindow.closed.append((u, t.title)); if BrowserWindow.closed.count > 30 { BrowserWindow.closed.removeFirst() } }
		tabs.remove(at: n)
		let wasCurrent = t === current
		if wasCurrent { current = nil }
		t.let_go(); t.owner = nil
		if tabs.isEmpty { closing = true; window.close(); return }
		if wasCurrent { select(t.opener.flatMap { o in tabs.first { $0 === o } } ?? tabs[min(n, tabs.count - 1)]) }
		row.arrange(true); changed()
	}
	func closeOthers(_ t: Tab) { select(t); for o in tabs where o !== t && !o.isPinned { o.close() } }
	func move(_ t: Tab, to n: Int) { guard let old = tabs.firstIndex(where: { $0 === t }) else { return }; tabs.remove(at: old); tabs.insert(t, at: min(n, tabs.count)); changed() }
	func pin(_ t: Tab, _ on: Bool) { t.isPinned = on; let pins = tabs.filter { $0.isPinned && $0 !== t }.count; move(t, to: pins); row.arrange(true) }
	func sort(_ by: (Tab, Tab) -> Bool) { let pins = tabs.filter(\.isPinned); tabs = pins + tabs.filter { !$0.isPinned }.sorted(by: by); row.arrange(true); changed() }
	/// Into a window of its own, with its page as it is.
	func tearOff(_ t: Tab) {
		guard tabs.count > 1, let n = tabs.firstIndex(where: { $0 === t }) else { return }
		tabs.remove(at: n)
		if t === current { current = nil; t.view?.removeFromSuperview(); select(tabs[min(n, tabs.count - 1)]) }
		let w = BrowserWindow(space: space)
		w.add(t); w.appear()
		row.arrange(true); changed()
	}
	static func reopen() { guard let last = closed.popLast() else { return }; let w = front.flatMap { $0.isPrivate ? nil : $0 } ?? BrowserWindow(); let t = Tab(w, space: w.space); w.add(t); w.appear(); t.load(last.url) }
	/// All tabs into the window in front.
	static func merge() {
		guard let w = front, !w.isPrivate, !w.isPopUp else { return }
		for o in all where o !== w && !o.isPrivate && !o.isPopUp { let t = o.tabs; o.tabs = []; o.current = nil; for x in t { x.view?.removeFromSuperview(); w.add(x, behind: true) }; o.closing = true; o.window.close() }
	}
	func goHome() { if let t = current { if Choice.homepage.isEmpty { newTab() } else { t.go(Typed.read(Choice.homepage), typed: false) } } }
	private func changed() { Menus.refresh(); side.fill(); root.needsLayout = true; Session.later() }

	// ---- what is seen
	/// Many things change while a page loads. They are shown together, once for each picture.
	func refresh(_ t: Tab, now: Bool = false) {
		row.needsDisplay = true
		if t === current || now { if now { show() } else if !dirty { dirty = true; DispatchQueue.main.async { [weak self] in self?.dirty = false; self?.show() } } } else { side.fill() }
	}
	private func show() {
		guard let t = current else { return }
		window.title = t.title
		refreshLook(); buttons(); address.needsDisplay = true
		// A page that isn't there yet shows the window's colour, not the last tab.
		if let p = t.problem { set(problemView(p, t)) } else if let v = t.view, !t.isEmpty { set(v) } else { set(startPage()) }
		side.fill(); Menus.refresh()
		Session.later()
	}
	private func set(_ v: NSView) {
		if let overview { if stage.subviews.first !== overview { for o in stage.subviews { o.removeFromSuperview() }; stage.addSubview(overview) }; root.needsLayout = true; return }
		if stage.subviews.first === v { return }
		for o in stage.subviews { o.removeFromSuperview() }
		v.frame = stage.bounds; stage.addSubview(v)
		root.needsLayout = true
		if v is PacificWebView, !address.editing { focusPage() }
	}
	private func startPage() -> StartPage { if start == nil { start = StartPage(self) }; if start!.superview == nil { start!.fill() }; return start! }
	private func problemView(_ p: Problem, _ t: Tab) -> ProblemView { if problem == nil { problem = ProblemView(frame: .zero) }; problem!.show(p, t); return problem! }
	func showStart() { if let t = current, t.isEmpty { return }; newTab() }
	func focusPage() { if let v = current?.view, v.superview != nil { v.focus() } }
	/// Whether the page goes on into the bar, so that no line is needed.
	var blends: Bool { overview == nil && Choice.tints && current?.edge != nil && current?.problem == nil }
	func refreshLook() {
		let t = current, n = Look(edge: overview == nil && Choice.tints && t?.problem == nil && t?.view != nil ? t?.edge : nil)
		if n != look || address.look != n {
			look = n
			for c in [sideButtons, way, shield, tools] { c.look = n }
			if sideShown { sideButtons.look = Look(edge: nil) }
			address.look = n; favorites.look = n; row.look = n; banner.look = n; if finding { finder.look = n }
		}
		root.needsDisplay = true
	}
	private func buttons() {
		let t = current
		var s = Capsule.Item("sidebar.left", sideShown ? "Hide sidebar" : "Show sidebar", width: 38) { [weak self] _, _ in self?.toggleSidebar() }
		s.more = { [weak self] c, r in if let self { c.open(self.tabsMenu(), r) } }
		var items = [s]
		if isPrivate, !sideShown { items[0].say("Private") } else if sideShown { items.insert(Capsule.Item("plus.square.on.square", "New tab", width: 38) { [weak self] _, _ in self?.newTab() }, at: 0) } else {
			items.append(Capsule.Item("chevron.down", "Show tabs", width: 24, size: 11) { [weak self] c, r in if let self { c.open(self.tabsMenu(), r) } })
		}
		sideButtons.items = isPopUp ? [] : items
		var b = Capsule.Item("chevron.left", "Show the previous page") { [weak self] _, _ in self?.current?.back() }, f = Capsule.Item("chevron.right", "Show the next page") { [weak self] _, _ in self?.current?.forward() }
		b.enabled = t?.canGoBack == true; f.enabled = t?.canGoForward == true
		b.more = { [weak self] c, r in self?.visits(c, r, -1) }; f.more = { [weak self] c, r in self?.visits(c, r, 1) }
		way.items = [b, f]
		// As in Safari, only private windows have the shield. The others say it in the menu of the page.
		var guards: [Capsule.Item] = []
		var h = Capsule.Item("shield.lefthalf.filled", "Show the privacy report") { [weak self] c, r in self?.showPrivacy(c, r) }
		h.say("\(t?.view?.blockedRequests ?? 0)"); if isPrivate, t?.view != nil { guards.append(h) }
		if t?.identity == 1 { var i = Capsule.Item("iphone", "Sites take this tab for an iPhone. Click to change it back.") { [weak self] _, _ in self?.current?.identity = 0 }; i.on = true; guards.append(i) }
		shield.items = isPopUp ? [] : guards
		var all: [Capsule.Item] = []
		if Downloads.shared.isWorthShowing { var d = Capsule.Item("arrow.down.circle", "Show downloads") { [weak self] c, r in self?.showDownloads(c, r) }; d.ring = Downloads.shared.progress; all.append(d) }
		var share = Capsule.Item("square.and.arrow.up", "Share") { [weak self] c, r in if let self { c.open(self.shareMenu(), r) } }
		share.enabled = t?.url != nil
		all.append(share)
		all.append(Capsule.Item("plus", "Create a new tab", size: 18) { [weak self] _, _ in self?.newTab() })
		var o = Capsule.Item("square.on.square", "Show tab overview") { [weak self] _, _ in self?.toggleOverview() }
		o.on = overview != nil; all.append(o)
		tools.items = isPopUp ? [] : all
		root.needsLayout = true
	}

	// ---- where everything lies
	var sideWidth: CGFloat { sideShown && !isFilled ? CGFloat(Choice.sidebarWidth) : 0 }
	var statusShown: Bool { Choice.showsStatus && !isFilled && !isPopUp }
	private(set) var top: CGFloat = 52
	func arrange() {
		let W = root.frame.width, H = root.frame.height, x = sideWidth
		let parts: [NSView] = [ground, sideButtons, way, shield, address, tools]
		for v in parts { v.isHidden = isFilled }
		if sideShown, !isFilled { if side.superview == nil { root.addSubview(side); root.addSubview(grip) }; side.frame = NSRect(x: 0, y: 0, width: x, height: H); grip.frame = NSRect(x: x - 4, y: BrowserWindow.bar, width: 8, height: H - BrowserWindow.bar) } else if side.superview != nil { side.removeFromSuperview(); grip.removeFromSuperview() }
		if isFilled { top = 0; favorites.isHidden = true; row.isHidden = true; banner.isHidden = true; finder.isHidden = true; stage.frame = root.bounds; fit(); return }
		ground.frame = NSRect(x: x, y: 0, width: W - x, height: BrowserWindow.bar)
		let y: CGFloat = 8, h: CGFloat = 36, gap: CGFloat = 7
		// The sidebar's own buttons lie on it, beside the lights.
		var left: CGFloat
		if sideShown { sideButtons.frame = NSRect(x: x - sideButtons.wanted - 8, y: y, width: sideButtons.wanted, height: h); left = x + 8 } else { left = 93; sideButtons.frame = NSRect(x: left, y: y, width: sideButtons.wanted, height: h); if !sideButtons.items.isEmpty { left += sideButtons.wanted + gap } }
		way.frame = NSRect(x: left, y: y, width: way.wanted, height: h); left += way.wanted + gap
		var right = W - 8
		if !tools.items.isEmpty { right -= tools.wanted; tools.frame = NSRect(x: right, y: y, width: tools.wanted, height: h); right -= gap }
		// The field is in the middle of what the sidebar leaves, as long as there is room.
		let after = shield.items.isEmpty ? 0 : shield.wanted + gap, room = right - left - after, w = min(max(min(room, 260), (W - x) * 0.42), 680, room), middle = x + (W - x) / 2
		address.frame = NSRect(x: max(left, min(middle - w / 2, right - after - w)).rounded(), y: y, width: max(80, w).rounded(), height: h)
		if after > 0 { shield.frame = NSRect(x: address.frame.maxX + gap, y: y, width: shield.wanted, height: h) }
		var at = BrowserWindow.bar
		favorites.isHidden = !Choice.showsFavorites || isPopUp
		if !favorites.isHidden { favorites.frame = NSRect(x: x, y: at - 1, width: W - x, height: FavoritesBar.height); at += FavoritesBar.height }
		row.isHidden = tabs.count < 2
		if !row.isHidden { let f = NSRect(x: x, y: at, width: W - x, height: TabRow.height); if row.frame != f { row.frame = f }; at += TabRow.height + 6 }
		if finding { if finder.superview == nil { root.addSubview(finder) }; finder.isHidden = false; finder.frame = NSRect(x: x, y: at, width: W - x, height: FindBar.height); at += FindBar.height } else if finder.superview != nil { finder.removeFromSuperview() }
		banner.isHidden = banner.text.isEmpty
		if !banner.isHidden { banner.frame = NSRect(x: x, y: at, width: W - x, height: Banner.height); at += Banner.height }
		if top != at { top = at; root.needsDisplay = true }
		stage.frame = NSRect(x: x, y: at, width: max(1, W - x), height: max(1, H - at - (statusShown ? BrowserWindow.status : 0)))
		fit()
	}
	private func fit() { if let v = stage.subviews.first, v.frame != stage.bounds { v.frame = stage.bounds } }
	private func again() { root.needsLayout = true; root.needsDisplay = true }

	// ---- parts that come and go
	func toggleSidebar() { sideShown.toggle(); if !isPrivate { Choice.showsSidebar = sideShown }; look = Look(edge: NSColor(0x123456)); refreshLook(); buttons(); side.fill(); again() }
	func showSidebar(_ p: Sidebar.Place) { if !sideShown { toggleSidebar() }; side.go(p) }
	func toggleFavorites() { Choice.showsFavorites.toggle(); for w in BrowserWindow.all { w.favorites.fill(); w.again() } }
	func toggleStatus() { Choice.showsStatus.toggle(); for w in BrowserWindow.all { w.again() } }
	func toggleOverview() { if overview != nil { endOverview() } else { address.end(keyboard: false); hideLogins(); overview = Overview(self); set(overview!); refreshLook(); buttons() } }
	func endOverview() { guard let o = overview else { return }; overview = nil; o.removeFromSuperview(); show() }
	func find() { guard current?.view != nil, current?.problem == nil else { return }; finding = true; finder.look = look; again(); finder.start() }
	func findNext(_ forward: Bool) { if finding { finder.next(forward) } else { find() } }
	func endFind() { finding = false; current?.view?.endFinding(); again(); focusPage() }
	func found(_ n: Int, _ at: Int) { finder.found(n, at) }
	func say(_ t: String, _ b: String, stays: Bool = false, _ act: @escaping () -> Void) { banner.look = look; banner.say(t, b, stays: stays, gone: { [weak self] in self?.again() }, act); again() }
	func hovers(_ u: URL?, _ t: Tab) { if t === current, Choice.showsStatus { statusText = u.map { "Open “\($0.absoluteString.removingPercentEncoding ?? $0.absoluteString)”" } ?? ""; root.needsDisplay = true } }
	func fillScreen(_ on: Bool) { if isFilled == on { return }; isFilled = on; address.end(keyboard: false); hideLogins(); window._lights(on ? CGPoint(x: -200, y: -200) : BrowserWindow.lights); if window._isFull != on { window.toggleFullScreen(nil) }; again(); focusPage() }
	func showLogins(_ all: [Account], under r: NSRect, _ t: Tab) { hideLogins(); if t === current, let v = t.view, window.isKeyWindow { logins = Logins(all, under: r, of: v) { [weak self] a in self?.hideLogins(); t.fill(a) } } }
	func hideLogins() { logins?.close(); logins = nil }

	// ---- bookmarks and the reading list
	func readLater(_ u: String, _ title: String, _ about: String) {
		if Store.shared.marks(in: Store.reading).contains(where: { $0.url == u }) { say("This page is already in your Reading List.", "Show") { [weak self] in self?.showSidebar(.reading) }; return }
		Store.shared.add(title, u, to: Store.reading, preview: about)
		say("Added to your Reading List.", "Show") { [weak self] in self?.showSidebar(.reading) }
	}
	func bookmark(_ u: String? = nil, _ title: String? = nil) {
		guard let u = u ?? current?.url?.absoluteString else { return }
		MarkSheet(self, title ?? current?.title ?? u, u).show()
	}
	func bookmarkAll() { Ask.name(over: window, "Add Bookmarks for All Tabs", "Saved Tabs", "Add") { [weak self] n in guard let self else { return }; let s = Store.shared, f = s.add(n, "", to: Store.other, isFolder: true, quietly: true); for t in self.tabs { if let u = t.url { s.add(t.title, u.absoluteString, to: f, quietly: true) } }; s.told() } }
	func newFolder(_ parent: Int) { Ask.name(over: window, "New Folder", "", "Create") { n in Store.shared.add(n, "", to: parent, isFolder: true) } }

	// ---- menus
	private func tabsMenu() -> NSMenu {
		MenuMaker.make { m in
			m.add("New Tab") { [weak self] in self?.newTab() }
			m.add("New Window") { BrowserWindow().show() }
			m.add("New Private Window") { BrowserWindow(space: WebSpace.privately()).show() }
			m.line()
			for t in tabs { m.add(cut(t.title), on: t === current) { [weak self] in self?.select(t) } }
			if !BrowserWindow.closed.isEmpty { m.line(); m.sub("Recently Closed") { s in for c in BrowserWindow.closed.reversed().prefix(12) { s.add(cut(c.title)) { [weak self] in self?.open(c.url, from: nil, behind: false) } } } }
		}
	}
	private func visits(_ c: Capsule, _ r: NSRect, _ way: Int) {
		let all = (current?.view?.visits ?? []).filter { $0.steps * way > 0 }.sorted { abs($0.steps) < abs($1.steps) }.prefix(20)
		if all.isEmpty { return }
		c.open(MenuMaker.make { m in for v in all { m.add(cut(v.title.isEmpty ? v.url?.absoluteString ?? "" : v.title)) { [weak self] in self?.current?.view?.go(v.steps) } } }, r)
	}
	func pageMenu() -> NSMenu {
		MenuMaker.make { m in
			let t = current, there = t?.view != nil && t?.problem == nil, host = t?.url?.host ?? ""
			m.add(t?.reading == true ? "Hide Reader" : "Show Reader", enabled: there && (t?.readable == true || t?.reading == true)) { t?.toggleReader() }
			m.add("Summarize Page", enabled: there) { [weak self] in self?.summarize() }
			m.line()
			m.add("Zoom In", enabled: there) { t?.zoom(1) }; m.add("Zoom Out", enabled: there) { t?.zoom(-1) }; m.add("Actual Size (\(Int(((t?.zoom ?? 1) * 100).rounded())) %)", enabled: there) { t?.zoom(0) }
			m.line()
			m.add("Find on Page…", enabled: there) { [weak self] in self?.find() }
			m.add("Add Bookmark…", enabled: t?.url != nil) { [weak self] in self?.bookmark() }
			m.line()
			m.sub("Show Website As") { s in for (n, name) in Identities.names.enumerated() { s.add(name, on: t?.identity == n) { t?.identity = n } } }
			if !host.isEmpty {
				let n = t?.view?.blockedRequests ?? 0
				m.add(n == 0 ? "No Trackers on This Page" : n == 1 ? "1 Tracker Blocked" : "\(n) Trackers Blocked") { [weak self] in if let self { self.showPrivacy(self.address, NSRect(x: 8, y: 0, width: 24, height: self.address.frame.height)) } }
				m.add("Settings for “\(short(host))”…") { [weak self] in if let self { SiteSheet(self, host).show() } }
				m.add("Show Connection Details") { [weak self] in self?.showConnection() }
			}
		}
	}
	private func shareMenu() -> NSMenu {
		let t = current, u = t?.url?.absoluteString ?? ""
		return MenuMaker.make { m in
			m.add("Copy Link") { let p = NSPasteboard.general; p.clearContents(); p.setString(u, forType: .string) }
			m.add("Email This Page…") { var c = URLComponents(); c.scheme = "mailto"; c.queryItems = [URLQueryItem(name: "subject", value: t?.title ?? ""), URLQueryItem(name: "body", value: u)]; if let a = c.url { NSWorkspace.shared.open(a) } }
			m.line()
			m.add("Add to Reading List") { [weak self] in self?.readLater(u, t?.title ?? u, t?.about ?? "") }
			m.add("Add Bookmark…") { [weak self] in self?.bookmark() }
			m.line()
			m.add("Export as PDF…", enabled: t?.view != nil) { [weak self] in self?.savePDF() }
			m.add("Print…", enabled: t?.view != nil) { t?.view?.printPage() }
		}
	}
	func savePDF() {
		guard let t = current, let v = t.view else { return }
		let p = NSSavePanel(); p.title = "Export as PDF"; p.nameFieldStringValue = cut(t.title, 80).replacingOccurrences(of: "/", with: "-") + ".pdf"
		if p.runModal() == .OK, let f = p.url { v.savePDF(to: f) { [weak self] ok in self?.say(ok ? "Saved “\(f.lastPathComponent)”." : "The PDF couldn’t be saved.", ok ? "Show in Finder" : "OK") { if ok { NSWorkspace.shared.activateFileViewerSelecting([f]) } } } }
	}
	private var popover: NSPopover?
	private func pop(_ v: NSView, _ c: NSView, _ r: NSRect) { popover?.close(); let p = NSPopover(); p.behavior = .transient; let o = NSViewController(); o.view = v; p.contentViewController = o; p.contentSize = v.frame.size; popover = p; p.show(relativeTo: r, of: c, preferredEdge: .maxY) }
	private func showPrivacy(_ c: NSView, _ r: NSRect) { pop(PrivacyView(current), c, r) }
	private func showDownloads(_ c: Capsule, _ r: NSRect) { pop(DownloadsView(), c, r) }
	func openDownloads() { if let n = tools.items.firstIndex(where: { $0.symbol == "arrow.down.circle" }) { showDownloads(tools, tools.place(n)) } else { say("There are no downloads yet.", "OK") {} } }
	private func showConnection() {
		guard let t = current, let h = t.url?.host else { return }
		let words = t.connection == .checked ? "The connection to “\(h)” is encrypted, and its certificate is valid." : t.connection == .broken ? "The certificate of “\(h)” couldn’t be checked." : "The connection to “\(h)” is not encrypted. Others on the network can read it."
		t.view?.ask(t.connection == .checked ? "Safe connection" : "Not secure", words, ["OK"]) { _, _ in }
	}
	private var summary: Summary?
	func summarize() { if let t = current { summary?.close(); summary = Summary(t, over: address) } }

	// ---- keys and the window
	private func key(_ e: NSEvent) -> Bool {
		if address.key(e) { return true }
		if e.characters == "\u{1b}" {
			if overview != nil { endOverview(); return true }
			if finding { endFind(); return true }
			if current?.isLoading == true { current?.stop(); return true }
		}
		return false
	}
	private(set) var used = Date()
	var leaves = Date.distantPast
	func windowDidBecomeKey(_ n: Notification) { BrowserWindow.recent = self; used = Date(); Menus.refresh() }
	func windowDidResignKey(_ n: Notification) { hideLogins(); address.end(keyboard: false) }
	func windowDidResize(_ n: Notification) { if !isPopUp, !window.isZoomed, !window._isFull { UserDefaults.standard.set("\(Int(root.frame.width)) \(Int(root.frame.height))", forKey: "Window") }; hideLogins(); address.end(keyboard: false); if isFilled, !window._isFull { current?.view?.leaveFullScreen() } }
	private var closing = false, ends = false
	/// Pages with something unsaved ask for themselves. The window goes with its last tab.
	func windowShouldClose(_ sender: NSWindow) -> Bool {
		if !closing, !ends, BrowserWindow.all.count == 1, Downloads.shared.progress != nil {
			Sheet.show(over: window, "Files are still downloading", "If you close the last window now, they stop.", [], ["Stop Downloads", "Don’t Close"], careful: true) { [weak self] n in if n == 0 { self?.ends = true; self?.window.performClose(nil) } }
			return false
		}
		if closing || tabs.allSatisfy({ $0.view == nil || $0.problem != nil }) { return true }
		Session.windowCloses(self)
		for t in tabs { t.close() }
		return false
	}
	func windowWillClose(_ n: Notification) {
		hideLogins(); address.end(keyboard: false); popover?.close(); summary?.close()
		for w in watches { NotificationCenter.default.removeObserver(w) }
		for t in tabs { t.let_go() }
		tabs = []; current = nil
		BrowserWindow.all.removeAll { $0 === self }
		Session.later()
	}
	func front(_ token: String = "") { appear(); if let h = window._handle { pb_present(pk_window_native(h), token) } }
	/// Opens as it was last time.
	func restore(_ list: [[String: Any]], _ at: Int) {
		for d in list { guard let u = d["url"] as? String else { continue }; let t = Tab(self, later: u, d["title"] as? String ?? ""); t.isPinned = d["pinned"] as? Bool ?? false; t.owner = self; tabs.append(t) }
		if tabs.isEmpty { show(); return }
		appear()
		select(tabs[min(max(0, at), tabs.count - 1)]); row.arrange(false)
	}
}
/// The edge of the sidebar, to make it wider.
@MainActor final class Grip: Flipped {
	weak var owner: BrowserWindow?
	private var from: CGFloat = 0, was = 0.0
	override func mouseEntered(with e: NSEvent) { NSCursor.resizeLeftRight.set() }
	override func mouseExited(with e: NSEvent) { NSCursor.arrow.set() }
	override func mouseDown(with e: NSEvent) { from = e.locationInWindow.x; was = Choice.sidebarWidth }
	override func mouseDragged(with e: NSEvent) { Choice.sidebarWidth = max(200, min(420, was + Double(e.locationInWindow.x - from))); superview?.needsLayout = true; superview?.needsDisplay = true }
}

extension BrowserWindow {
	/// For the tests.
	var news: [String: Any] {
		func at(_ v: NSView) -> [Double] { let p = v.convert(NSPoint.zero, to: root); return [p.x, p.y, v.frame.width, v.frame.height].map { Double($0) } }
		return ["title": window.title, "private": isPrivate, "popup": isPopUp, "key": window.isKeyWindow, "current": tabs.firstIndex { $0 === current } ?? -1, "sidebar": sideShown, "overview": overview != nil, "finding": finding, "banner": banner.text,
			"editing": address.editing, "typed": address.text, "rest": address.rest, "suggested": address.suggested, "logins": logins != nil, "top": Double(top),
			"address": at(address), "tools": at(tools), "row": at(row), "stage": at(stage), "shield": shield.items.map(\.word),
			"tabs": tabs.map { t in ["title": t.title, "url": t.url?.absoluteString ?? "", "loading": t.isLoading, "problem": t.problem?.title ?? "", "pinned": t.isPinned, "icon": t.icon != nil, "blocked": t.view?.blockedRequests ?? 0, "reading": t.reading, "readable": t.readable, "identity": t.identity, "back": t.canGoBack, "forward": t.canGoForward, "asleep": t.view == nil, "zoom": Double(t.zoom)] as [String: Any] }]
	}
}
