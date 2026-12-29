// The settings, in a window with a row of symbols as in Safari.
import AppKit
import PacificWeb

@MainActor final class SettingsWindow: NSObject, NSWindowDelegate {
	private static var open: SettingsWindow?
	static func show(_ page: String? = nil) {
		if open == nil { open = SettingsWindow() }
		if let page, let n = open!.pages.firstIndex(where: { $0.0 == page }) { open!.select(n) }
		open!.window.makeKeyAndOrderFront(nil)
	}
	private let window: NSWindow, root = Flipped(frame: .zero), bar = Icons(frame: .zero)
	private lazy var pages: [(String, String, (Form) -> Void)] = [("General", "gearshape", general), ("Tabs", "square.on.square", tabs), ("Search", "magnifyingglass", search), ("Passwords", "key", passwords), ("Websites", "globe", websites), ("Privacy", "hand.raised", privacy), ("Advanced", "wrench", advanced)]
	private var at = 0
	private static let wide: CGFloat = 640
	private override init() {
		window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: SettingsWindow.wide, height: 400), styleMask: [.titled, .closable], backing: .buffered, defer: false)
		super.init()
		window.delegate = self; window.contentView = root; root.addSubview(bar)
		bar.items = pages.map { ($0.0, $0.1) }; bar.pick = { [weak self] n in self?.select(n) }
		select(0)
	}
	func windowWillClose(_ n: Notification) { SettingsWindow.open = nil }
	private func select(_ n: Int) {
		at = n; bar.on = n
		for v in root.subviews where v !== bar { v.removeFromSuperview() }
		let f = Form(SettingsWindow.wide)
		pages[n].2(f)
		let high = f.end
		bar.frame = NSRect(x: 0, y: 0, width: SettingsWindow.wide, height: Icons.height); f.frame = NSRect(x: 0, y: Icons.height, width: SettingsWindow.wide, height: high)
		root.addSubview(f)
		window.title = pages[n].0; window.setContentSize(NSSize(width: SettingsWindow.wide, height: Icons.height + high))
		root.needsLayout = true; root.needsDisplay = true
	}
	private func again() { let n = at; DispatchQueue.main.async { [weak self] in self?.select(n) } }

	private func general(_ f: Form) {
		f.popup("Pacific Browser opens with:", ["All windows from last session", "A new window"], Choice.restores ? 0 : 1) { Choice.restores = $0 == 0 }
		f.field("Homepage:", Choice.homepage, "Start page") { Choice.homepage = $0.trimmingCharacters(in: .whitespaces) }
		f.button("", "Set to Current Page") { [weak self] in if let u = BrowserWindow.front?.current?.url { Choice.homepage = u.absoluteString; self?.again() } }
		f.gap()
		let days = [1, 7, 14, 31, 365, 0]
		f.popup("Remove history items:", ["After one day", "After one week", "After two weeks", "After one month", "After one year", "Manually"], days.firstIndex(of: Choice.historyDays) ?? 4) { Choice.historyDays = days[$0] }
		f.gap()
		let own = Choice.downloads.isEmpty ? "Downloads" : URL(fileURLWithPath: Choice.downloads).lastPathComponent
		f.popup("File download location:", [own, "Ask for each download", "Other…"], Choice.asksDownloads ? 1 : 0) { [weak self] n in
			Choice.asksDownloads = n == 1
			if n == 2 { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; if p.runModal() == .OK, let u = p.url { Choice.downloads = u.path }; self?.again() }
		}
		f.note("Open tabs use a new location after the next start.")
		f.gap()
		let d = App.isDefault
		f.button("Default web browser:", d ? "Pacific Browser is the default" : "Set Default…", enabled: !d) { [weak self] in App.becomeDefault(); self?.again() }
	}
	private func tabs(_ f: Form) {
		f.tick("Website tinting:", "Show the color of a page in the toolbar", Choice.tints) { Choice.tints = $0; for w in BrowserWindow.all { w.refreshLook() } }
		f.tick("Favorites:", "Show the favorites bar", Choice.showsFavorites) { if $0 != Choice.showsFavorites { (BrowserWindow.front ?? BrowserWindow.all.first)?.toggleFavorites() } }
		f.gap()
		f.note("⌘-click opens a link in a new tab behind this one. ⌘1 to ⌘9 select a tab, and ⌃Tab goes to the next one. A tab that is pulled out of the row becomes a window of its own.")
	}
	private func search(_ f: Form) {
		f.popup("Search engine:", Search.all.map(\.name), Choice.search) { Choice.search = $0 }
		f.tick("", "Include search engine suggestions", Choice.suggests) { Choice.suggests = $0 }
		f.note("What you type in the address field is sent to the search engine then, to get its suggestions. In private windows, and for addresses, nothing is sent.")
	}
	private func passwords(_ f: Form) {
		f.tick("AutoFill:", "Offer to save passwords and fill them in", Choice.fills) { Choice.fills = $0 }
		f.note("Passwords are kept in your keychain, not in the browser’s files.")
		let list = Table(["Website", "User Name"], [0.5, 0.5])
		f.view(list, 220)
		Passwords.list { all in list.rows = all.map { [short($0.site), $0.name] }; list.keys = all.map { [$0.site, $0.name] } }
		f.buttons([("Remove", { [weak list] in if let k = list?.chosen { Passwords.drop(k[0], k[1]) { _ in list?.drop() } } }), ("Import…", { [weak self] in Importer.choosePasswords(BrowserWindow.front); self?.again() })])
	}
	private func websites(_ f: Form) {
		f.note("Websites with settings of their own. Choose “Settings for…” in the page menu of the address field to add one.")
		let list = Table(["Website", "Zoom", "Camera", "Microphone", "Pop-ups"], [0.4, 0.13, 0.15, 0.17, 0.15])
		func say(_ n: Int) -> String { n == 0 ? "Ask" : n > 0 ? "Allow" : "Deny" }
		func fill() { let all = Store.shared.sites; list.rows = all.map { [short($0.0), "\(Int(($0.1.zoom * 100).rounded())) %", say($0.1.camera), say($0.1.microphone), $0.1.popups == 0 ? "Notify" : $0.1.popups > 0 ? "Allow" : "Block"] }; list.keys = all.map { [$0.0] } }
		fill()
		f.view(list, 240)
		f.buttons([("Edit…", { [weak self, weak list] in if let self, let k = list?.chosen { SiteSheet(over: self.window, k[0]).show(fill) } }), ("Remove", { [weak list] in if let k = list?.chosen { Store.shared.keep(Site(), k[0]); fill() } })])
	}
	private func privacy(_ f: Form) {
		f.tick("Website tracking:", "Prevent known trackers from following you", Choice.blocks) { Choice.blocks = $0; App.block() }
		f.note("The list has \(App.trackers.count) companies that follow people from site to site. Their requests are never sent.")
		f.tick("Connections:", "Warn before connecting without encryption", Choice.warnsOpen) { Choice.warnsOpen = $0 }
		f.note("Every page is asked for with https first.")
		f.gap()
		f.button("Cookies and website data:", "Remove All…") { [weak self] in
			guard let w = self?.window else { return }
			Sheet.show(over: w, "Remove all website data?", "You will be signed out of websites. Your history and bookmarks stay.", [], ["Remove", "Cancel"], careful: true) { n in if n == 0 { WebSpace.standard.clear(.all) } }
		}
		f.button("", "Clear History…") { Menus.clear() }
	}
	private func advanced(_ f: Form) {
		f.popup("Websites take new tabs for:", Identities.names, Choice.identity) { Choice.identity = $0 }
		f.note("Some sites only work with browsers they know. The window keeps its size with every choice.")
		f.gap()
		f.popup("Summaries are written by:", ["Looking for models…"], 0) { _ in }
		let p = f.last as? NSPopUpButton
		Summary.models { all in
			guard let p else { return }
			p.removeAllItems(); p.addItems(withTitles: all.isEmpty ? ["No model on this computer"] : all); p.isEnabled = !all.isEmpty; p.selectItem(at: all.firstIndex(of: Choice.model) ?? 0)
			p.target = p; p.action = Selector { [weak p] in if let t = p?.titleOfSelectedItem { Choice.model = t } }
		}
		f.note("Models run on this computer with Ollama. Pages are not sent anywhere.")
		f.gap()
		f.tick("Web developers:", "Show features for web developers", Choice.showsDevelop) { Choice.showsDevelop = $0; Menus.refresh() }
		f.tick("Status bar:", "Show where links lead", Choice.showsStatus) { if $0 != Choice.showsStatus { (BrowserWindow.front ?? BrowserWindow.all.first)?.toggleStatus() } }
		f.gap()
		f.note("\(WebEngine.name). It comes with the system’s updates.")
	}
}

/// Labels on the left, controls on the right.
@MainActor final class Form: Flipped {
	private var y: CGFloat = 20
	private let wide: CGFloat, split: CGFloat = 230
	private(set) var last: NSView?
	init(_ w: CGFloat) { wide = w; super.init(frame: .zero) }
	required init?(coder: NSCoder) { return nil }
	var end: CGFloat { y + 20 }
	private func put(_ name: String, _ v: NSView, _ w: CGFloat, _ h: CGFloat = 28) {
		if !name.isEmpty { let l = NSTextField(labelWithString: name); l.alignment = .right; l.frame = NSRect(x: 16, y: y + (h - 18) / 2, width: split - 26, height: 18); addSubview(l) }
		v.frame = NSRect(x: split, y: y, width: w, height: h); addSubview(v); last = v; y += h + 8
	}
	func gap() { y += 10 }
	func popup(_ name: String, _ all: [String], _ n: Int, _ act: @escaping (Int) -> Void) { let p = NSPopUpButton(frame: .zero); p.addItems(withTitles: all); p.selectItem(at: n); p.target = p; p.action = Selector { [weak p] in if let p { act(p.indexOfSelectedItem) } }; put(name, p, 270) }
	func tick(_ name: String, _ t: String, _ on: Bool, _ act: @escaping (Bool) -> Void) { let b = NSButton(checkboxWithTitle: t, target: nil, action: nil); b.state = on ? .on : .off; b.target = b; b.action = Selector { [weak b] in if let b { act(b.state == .on) } }; put(name, b, wide - split - 20, 22) }
	func field(_ name: String, _ t: String, _ hint: String, _ act: @escaping (String) -> Void) { let f = Watched(frame: .zero); f.stringValue = t; f.placeholderString = hint; f.changed = act; f.delegate = f; put(name, f, 300) }
	func button(_ name: String, _ t: String, enabled: Bool = true, _ act: @escaping () -> Void) { let b = NSButton(title: t, target: nil, action: nil); b.target = b; b.isEnabled = enabled; b.action = Selector { act() }; put(name, b, max(90, NSFont.systemFont(ofSize: 13)._width(t) + 30)) }
	func buttons(_ all: [(String, () -> Void)]) { var x: CGFloat = 20; for (t, act) in all { let b = NSButton(title: t, target: nil, action: nil), w = max(80, NSFont.systemFont(ofSize: 13)._width(t) + 28); b.target = b; b.action = Selector { act() }; b.frame = NSRect(x: x, y: y, width: w, height: 28); addSubview(b); x += w + 8 }; y += 34 }
	func view(_ v: NSView, _ h: CGFloat) { v.frame = NSRect(x: 20, y: y, width: wide - 40, height: h); addSubview(v); y += h + 10 }
	func note(_ t: String) {
		let full = last == nil, x = full ? 20 : split, w = wide - x - 20, f = NSFont.systemFont(ofSize: 11), l = NSTextField(wrappingLabelWithString: t)
		let h = ceil(NSAttributedString(string: t, attributes: [.font: f]).boundingRect(with: NSSize(width: w, height: 1000), options: .usesLineFragmentOrigin).height) + 2
		l.font = f; l.textColor = .secondaryLabelColor; l.frame = NSRect(x: x, y: y - 2, width: w, height: h); addSubview(l); y += h + 10
	}
	final class Watched: NSTextField, NSTextFieldDelegate { var changed: ((String) -> Void)?; func controlTextDidChange(_ n: Notification) { changed?(stringValue) }; func controlTextDidEndEditing(_ n: Notification) {} }
}
@MainActor private final class Icons: Flipped {
	static let height: CGFloat = 62
	var items: [(String, String)] = [], pick: (Int) -> Void = { _ in }
	var on = 0 { didSet { needsDisplay = true } }
	private var over = -1
	private func place(_ n: Int) -> NSRect { let w: CGFloat = 78; return NSRect(x: (frame.width - w * CGFloat(items.count)) / 2 + CGFloat(n) * w, y: 4, width: w, height: 52) }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		for (n, i) in items.enumerated() {
			let p = place(n), ink = n == on ? NSColor.controlAccentColor : .secondaryLabelColor
			if n == on || n == over { c._fill(p.insetBy(dx: 3, dy: 0), NSColor.labelColor.withAlphaComponent(n == on ? 0.08 : 0.04), radius: 10) }
			c.symbol(i.1, in: NSRect(x: p.minX, y: p.minY + 6, width: p.width, height: 24), size: 21, ink); c.line(i.0, .systemFont(ofSize: 11, weight: n == on ? .medium : .regular), ink, x: p.midX, middle: p.maxY - 12, align: .center)
		}
		c._fill(NSRect(x: 0, y: frame.height - 0.5, width: frame.width, height: 0.5), .separatorColor)
	}
	private func at(_ e: NSEvent) -> Int { let p = convert(e.locationInWindow, from: nil); return items.indices.first { place($0).contains(p) } ?? -1 }
	override func mouseMoved(with e: NSEvent) { let n = at(e); if n != over { over = n; needsDisplay = true } }
	override func mouseExited(with e: NSEvent) { over = -1; needsDisplay = true; window?._help(nil) }
	override func mouseDown(with e: NSEvent) { let n = at(e); if n >= 0, n != on { pick(n) } }
}
/// A small table. One row can be chosen.
@MainActor final class Table: Flipped {
	private let names: [String], parts: [CGFloat], scroll = NSScrollView(frame: .zero), body = Body(frame: .zero)
	var rows: [[String]] = [] { didSet { body.on = -1; needsLayout = true; body.needsDisplay = true } }
	var keys: [[String]] = []
	var chosen: [String]? { keys[safe: body.on] }
	func drop() { let n = body.on; if rows.indices.contains(n) { keys.remove(at: n); rows.remove(at: n) } }
	init(_ n: [String], _ p: [CGFloat]) { names = n; parts = p; super.init(frame: .zero); body.table = self; scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.documentView = body; addSubview(scroll) }
	required init?(coder: NSCoder) { return nil }
	override func layout() { scroll.frame = NSRect(x: 1, y: 25, width: frame.width - 2, height: frame.height - 26); body.frame.size = NSSize(width: scroll.contentSize.width, height: max(scroll.contentSize.height, CGFloat(rows.count) * 24)) }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		c._fill(bounds, .separatorColor, radius: 8); c._fill(bounds.insetBy(dx: 0.5, dy: 0.5), .controlBackgroundColor, radius: 7.5)
		row(c, names, 0, frame.width, .systemFont(ofSize: 11, weight: .medium), .secondaryLabelColor, 24); c._fill(NSRect(x: 0, y: 24, width: frame.width, height: 0.5), .separatorColor)
		if rows.isEmpty { c.line("None", .systemFont(ofSize: 12), .tertiaryLabelColor, x: frame.width / 2, middle: frame.height / 2 + 10, align: .center) }
	}
	fileprivate func row(_ c: CGContext, _ t: [String], _ y: CGFloat, _ w: CGFloat, _ f: NSFont, _ ink: NSColor, _ h: CGFloat) { var x: CGFloat = 0; for (n, s) in t.enumerated() { let k = parts[n] * w; c.line(s, f, ink, x: x + 10, middle: y + h / 2, width: k - 14); x += k } }
	@MainActor final class Body: Flipped {
		weak var table: Table?
		var on = -1 { didSet { needsDisplay = true } }
		override func draw(_ r: NSRect) {
			guard let c = NSGraphicsContext.current?.cgContext, let t = table else { return }
			for (n, row) in t.rows.enumerated() { let y = CGFloat(n) * 24; if n == on { c._fill(NSRect(x: 4, y: y + 1, width: frame.width - 8, height: 22), .controlAccentColor, radius: 6) }; t.row(c, row, y, frame.width, .systemFont(ofSize: 12.5), n == on ? NSColor(0xffffff) : .labelColor, 24) }
		}
		override func mouseDown(with e: NSEvent) { let n = Int(convert(e.locationInWindow, from: nil).y / 24); on = table?.rows.indices.contains(n) == true ? n : -1 }
	}
}
