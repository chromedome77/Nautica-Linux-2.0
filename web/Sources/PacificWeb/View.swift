// A web page in a view. It draws itself on the graphics card, scrolls by itself and takes keys, drags and input methods.
import AppKit
import CPacific
import CPacificWeb

/// A script that runs in every page that the view shows.
public struct WebScript: Sendable {
	public let source: String, atEnd: Bool, inFrames: Bool
	/// atEnd: after the page is there, not before its own scripts. inFrames: also in pages within the page.
	public init(_ source: String, atEnd: Bool = false, inFrames: Bool = false) { self.source = source; self.atEnd = atEnd; self.inFrames = inFrames }
}
public struct WebOptions {
	/// nil: the program's usual one.
	public var space: WebSpace?
	public var scripts: [WebScript] = []
	/// Names that a page itself may send to, through window.pacific.post(name, value).
	public var messages: [String] = []
	/// The number of a WebIdentity. 0: what the engine was started as.
	public var identity = 0
	public var zoom: CGFloat = 1
	/// nil: the desktop's folder for downloads.
	public var downloads: URL?
	public var asksForEachDownload = false
	public init() {}
}

/// Answers a question of the engine once. If nobody does, the answer is no.
private final class Giver {
	private var question: OpaquePointer?
	init(_ q: OpaquePointer?) { question = q }
	func give(_ yes: Bool, _ text: String? = nil, _ more: String? = nil) { if let q = question { question = nil; pw_answer_give(q, yes, text, more) } }
	deinit { give(false) }
}

@MainActor open class PacificWebView: NSView {
	open weak var delegate: PacificWebViewDelegate?
	public let space: WebSpace?
	private var page: OpaquePointer!
	private final class Usual: PacificWebViewDelegate {}
	private static let usual = Usual()
	private var to: PacificWebViewDelegate { delegate ?? PacificWebView.usual }

	public override convenience init(frame: NSRect) { self.init(frame: frame, options: WebOptions()) }
	public init(frame: NSRect = .zero, options o: WebOptions, url: URL? = nil) {
		space = o.space
		super.init(frame: frame)
		WebEngine.start()
		var p = pw_page_options()
		p.size = MemoryLayout<pw_page_options>.size
		var held: [UnsafeMutablePointer<CChar>] = []
		func keep(_ s: String?) -> UnsafePointer<CChar>? { guard let s else { return nil }; let c = strdup(s)!; held.append(c); return UnsafePointer(c) }
		defer { for c in held { free(c) } }
		p.address = keep(url?.absoluteString); p.space = o.space?.handle; p.identity = Int32(o.identity); p.zoom = Double(o.zoom)
		p.messages = keep(o.messages.isEmpty ? nil : o.messages.joined(separator: "\n")); p.downloads = keep(o.downloads?.path); p.ask_downloads = o.asksForEachDownload
		let scripts = o.scripts.map { keep(($0.atEnd ? "E" : "S") + ($0.inFrames ? "A" : "M") + $0.source) }
		scripts.withUnsafeBufferPointer { list in
			p.scripts = list.baseAddress; p.script_count = Int64(list.count)
			var e = PacificWebView.events
			page = pw_page_new(&p, &e, Unmanaged.passUnretained(self).toOpaque())
		}
		show()
	}
	/// A page that another page has opened.
	init(taking h: OpaquePointer, from parent: PacificWebView) {
		space = parent.space
		super.init(frame: .zero)
		page = h
		var e = PacificWebView.events
		pw_page_take(h, &e, Unmanaged.passUnretained(self).toOpaque())
		show()
	}
	public required init?(coder: NSCoder) { return nil }
	deinit { MainActor.assumeIsolated { if let page { pw_page_free(page) } } }
	private func show() { var c = _NativeControl(key: 1, kind: Int32(PK_FOREIGN), frame: bounds); c.widget = pw_page_widget(page); _controls = [c] }
	open override func setFrameSize(_ s: NSSize) { super.setFrameSize(s) }
	open override var frame: NSRect { didSet { if page != nil { if frame.size != oldValue.size { show() }; if frame != oldValue { needsLayout = true } } } }
	open override var isFlipped: Bool { true }
	open override var acceptsFirstResponder: Bool { true }
	open override func becomeFirstResponder() -> Bool { pw_page_do(page, "focus"); return true }
	open override func _appearanceChanged() { super._appearanceChanged(); WebEngine.look() }

	// ---- going somewhere
	open func load(_ url: URL) { pw_page_load(page, url.absoluteString) }
	open func load(html: String, base: URL? = nil) { pw_page_html(page, html, base?.absoluteString) }
	open func reload(everything: Bool = false) { pw_page_do(page, everything ? "reload all" : "reload") }
	open func stopLoading() { pw_page_do(page, "stop") }
	open func goBack() { pw_page_do(page, "back") }
	open func goForward() { pw_page_do(page, "forward") }
	/// So many pages back, or forward.
	open func go(_ steps: Int) { pw_page_go(page, Int32(steps)) }
	/// Asks the page, which may ask the person. The delegate hears webViewDidClose.
	open func close() { pw_page_close(page) }

	// ---- what it shows
	private func string(_ what: String) -> String { guard let c = pw_page_text(page, what) else { return "" }; defer { pw_free(c) }; return String(cString: c) }
	private func number(_ what: String) -> Double { pw_page_number(page, what) }
	open var url: URL? { webURL(string("address")) }
	open var title: String { string("title") }
	open var isLoading: Bool { number("loading") != 0 }
	open var progress: Double { number("progress") }
	open var canGoBack: Bool { number("back") != 0 }
	open var canGoForward: Bool { number("forward") != 0 }
	public enum Connection: Int, Sendable { case broken = -1, open, checked }
	open var connection: Connection { Connection(rawValue: Int(number("secure"))) ?? .open }
	public struct Visit: Sendable { public let steps: Int, title: String, url: URL? }
	/// The pages before and after this one.
	open var visits: [Visit] {
		string("history").split(separator: "\n").compactMap { l in
			let a = l.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
			return a.count == 3 ? Int(a[0]).map { Visit(steps: $0, title: a[1], url: webURL(a[2])) } : nil
		}
	}
	/// Hosts that were kept away from this page, and how many requests that were.
	open var blockedHosts: [String] { string("blocked").split(separator: "\n").map(String.init) }
	open var blockedRequests: Int { Int(number("blocked")) }
	/// Pictures that it has drawn so far. For measurements.
	public var _pictures: Int { Int(number("pictures")) }

	open var zoom: CGFloat { get { CGFloat(number("zoom")) } set { pw_page_set(page, "zoom", Double(newValue)) } }
	open var isMuted: Bool { get { number("muted") != 0 } set { pw_page_set(page, "muted", newValue ? 1 : 0) } }
	/// Who sites take it for from the next page on. It keeps its size.
	open var identity: Int { get { Int(number("identity")) } set { pw_page_set(page, "identity", Double(newValue)) } }
	/// Where the page reaches the lower corners of its window, it is as round as the window.
	private var corners: [CGFloat] = [0, 0]
	private func round() {
		guard let w = window, let h = w._handle else { return }
		let low = convert(NSPoint(x: 0, y: frame.height), to: nil), flat = pk_window_state(h) & UInt32(PK_FULL | PK_ZOOMED) != 0 || abs(low.y) > 1, r: CGFloat = 16
		let now = [flat || abs(low.x) > 1 ? 0 : r, flat || abs(low.x + frame.width - (w.contentView?.frame.width ?? 0)) > 1 ? 0 : r]
		if now != corners { corners = now; pw_page_set(page, "left corner", Double(now[0])); pw_page_set(page, "right corner", Double(now[1])) }
	}
	open override func layout() { super.layout(); round() }
	open override func _stateChanged() { super._stateChanged(); round() }

	// ---- working with it
	/// Runs JavaScript in the page. The result is what JSON makes of it.
	open func run(_ code: String, done: ((Any?, WebError?) -> Void)? = nil) {
		let box = Held<(Any?, WebError?) -> Void>(done ?? { _, _ in })
		pw_page_run(page, code, { d, json, problem in
			let call = Unmanaged<Held<(Any?, WebError?) -> Void>>.fromOpaque(d!).takeRetainedValue().it
			if let problem { call(nil, WebError(code: 0, text: text(problem))) } else { let v = PacificWebView.value(json); call(v is NSNull ? nil : v, nil) }
		}, Unmanaged.passRetained(box).toOpaque())
	}
	open func run(_ code: String) async throws -> Any? {
		try await withCheckedThrowingContinuation { c in run(code) { v, e in nonisolated(unsafe) let v = v; if let e { c.resume(throwing: e) } else { c.resume(returning: v) } } }
	}
	static func value(_ json: UnsafePointer<CChar>?) -> Any { (try? JSONSerialization.jsonObject(with: Data(text(json).utf8), options: [.fragmentsAllowed])) ?? NSNull() }
	/// again: the next place with the same words. The delegate hears how many there are.
	open func find(_ words: String, forward: Bool = true, again: Bool = false, matchCase: Bool = false) { pw_page_find(page, words, forward, again, matchCase) }
	open func endFinding() { pw_page_find(page, nil, true, false, false) }
	/// What can be seen of the page, at most so many pixels wide.
	open func picture(width: Int, done: @escaping (CGImage?) -> Void) {
		pw_page_picture(page, Int32(width), { d, pixels, w, h in
			let call = Unmanaged<Held<(CGImage?) -> Void>>.fromOpaque(d!).takeRetainedValue().it
			call(pixels.flatMap { CGImage(_handle: pk_image_pixels($0, w, h, Int64(w) * 4, false)) })
		}, Unmanaged.passRetained(Held(done)).toOpaque())
	}
	open func savePDF(to file: URL, done: @escaping (Bool) -> Void = { _ in }) {
		pw_page_pdf(page, file.path, { d, ok in Unmanaged<Held<(Bool) -> Void>>.fromOpaque(d!).takeRetainedValue().it(ok) }, Unmanaged.passRetained(Held(done)).toOpaque())
	}
	open func download(_ url: URL) { pw_page_save(page, url.absoluteString) }
	open func printPage() { pw_page_do(page, "print") }
	/// Opens the web inspector in a window of its own.
	open func inspect(at p: CGPoint? = nil) { pw_page_inspect(page, Double(p?.x ?? -1), Double(p?.y ?? -1)) }
	open func leaveFullScreen() { pw_page_do(page, "leave full screen") }
	public enum Edit: String, Sendable { case undo, redo, cut, copy, paste, pastePlain = "paste plain", selectAll = "select all", delete }
	open func edit(_ e: Edit) { pw_page_do(page, e.rawValue) }
	open func replaceMisspelled(with word: String) { pw_page_spelling(page, word, false) }
	open func learnSpelling(of word: String) { pw_page_spelling(page, word, true) }
	open func focus() { if let w = window { w.makeFirstResponder(self) } else { pw_page_do(page, "focus") } }
	open func unfocus() { pw_page_do(page, "unfocus") }

	// ---- the usual menu
	/// The menu for what is under the pointer, as a browser has it. open puts an address somewhere.
	open func usualMenu(for m: WebMenu, extra: (NSMenu) -> Void = { _ in }) -> NSMenu {
		let menu = NSMenu()
		func add(_ title: String, _ on: Bool = true, _ act: @escaping () -> Void) { let i = NSMenuItem(title: title, action: Selector { act() }, keyEquivalent: ""); i.isEnabled = on; menu.addItem(i) }
		func line() { if let l = menu.items.last, !l.isSeparatorItem { menu.addItem(.separator()) } }
		func copy(_ u: URL) { let p = NSPasteboard.general; p.clearContents(); p.setString(u.absoluteString, forType: .string) }
		if let u = m.link {
			add("Open Link in New Tab") { [weak self] in if let self { self.to.webView(self, open: u, in: .tabBehind) } }
			add("Open Link in New Window") { [weak self] in if let self { self.to.webView(self, open: u, in: .window) } }
			line()
			add("Download Linked File") { [weak self] in self?.download(u) }
			add("Copy Link") { copy(u) }
			line()
		}
		if m.flags.contains(.image), let u = m.source {
			add("Open Image in New Tab") { [weak self] in if let self { self.to.webView(self, open: u, in: .tabBehind) } }
			add("Save Image to “Downloads”") { [weak self] in self?.download(u) }
			add("Copy Image Address") { copy(u) }
			line()
		} else if m.flags.contains(.media), let u = m.source { add("Copy Video Address") { copy(u) }; add("Download Video") { [weak self] in self?.download(u) }; line() }
		if m.flags.contains(.editable) {
			if !m.misspelled.isEmpty {
				for g in m.guesses.prefix(5) { add(g) { [weak self] in self?.replaceMisspelled(with: g) } }
				if m.guesses.isEmpty { add("No Guesses Found", false) {} }
				line(); add("Learn Spelling") { [weak self] in self?.learnSpelling(of: m.misspelled) }; line()
			}
			add("Undo", m.flags.contains(.canUndo)) { [weak self] in self?.edit(.undo) }
			add("Redo", m.flags.contains(.canRedo)) { [weak self] in self?.edit(.redo) }
			line()
			add("Cut", m.flags.contains(.canCut)) { [weak self] in self?.edit(.cut) }
			add("Copy", m.flags.contains(.canCopy)) { [weak self] in self?.edit(.copy) }
			add("Paste", m.flags.contains(.canPaste)) { [weak self] in self?.edit(.paste) }
			add("Select All") { [weak self] in self?.edit(.selectAll) }
			line()
		} else if m.flags.contains(.selection) { add("Copy") { [weak self] in self?.edit(.copy) }; line() }
		if menu.items.isEmpty {
			add("Back", canGoBack) { [weak self] in self?.goBack() }
			add("Forward", canGoForward) { [weak self] in self?.goForward() }
			add("Reload Page") { [weak self] in self?.reload() }
			line()
		}
		extra(menu)
		if menu.items.last?.isSeparatorItem == true { menu.removeItem(at: menu.items.count - 1) }
		return menu
	}

	// ---- what the engine tells
	private static func of(_ p: UnsafeMutableRawPointer?) -> PacificWebView { Unmanaged<PacificWebView>.fromOpaque(p!).takeUnretainedValue() }
	private static let events: pw_events = {
		var e = pw_events()
		e.size = MemoryLayout<pw_events>.size
		e.changed = { let v = of($0); v.to.webViewDidChange(v) }
		e.loading = { p, phase, address in
			let v = of(p), u = webURL(text(address))
			if phase == 0 { v.to.webView(v, didStart: u) } else if phase == 1 { v.to.webView(v, didShow: u) } else { v.to.webView(v, didFinish: u) }
		}
		e.failed = { p, address, code, why in let v = of(p); v.to.webView(v, didFail: webURL(text(address)), with: WebError(code: Int(code), text: text(why))) }
		e.crashed = { p, why in let v = of(p); v.to.webViewDidCrash(v, text: text(why)) }
		e.icon = { p, png, n in let v = of(p), d = png.map { Data(bytes: $0, count: Int(n)) }; v.to.webView(v, didFind: d.flatMap { NSImage(data: $0) }, data: d) }
		e.hover = { p, address in let v = of(p); v.to.webView(v, isOver: webURL(text(address))) }
		e.edge = { p, c in let v = of(p); v.to.webView(v, hasEdge: c < 0 ? nil : NSColor(srgbRed: CGFloat(c >> 16 & 255) / 255, green: CGFloat(c >> 8 & 255) / 255, blue: CGFloat(c & 255) / 255, alpha: 1)) }
		e.open = { p, address, place in let v = of(p); if let u = webURL(text(address)) { v.to.webView(v, open: u, in: WebPlace(rawValue: place) ?? .tab) } }
		e.opened = { p, page, place, w, h in
			let v = of(p), n = PacificWebView(taking: page!, from: v)
			_ = v.to.webView(v, opened: n, in: WebPlace(rawValue: place) ?? .tab, size: w > 0 && h > 0 ? NSSize(width: w, height: h) : nil)
		}
		e.popup = { p, address in let v = of(p); v.to.webView(v, stoppedPopUp: webURL(text(address))) }
		e.external = { p, address in let v = of(p); if let u = webURL(text(address)) { v.to.webView(v, openOutside: u) } }
		e.closed = { p in let v = of(p); withExtendedLifetime(v) { v.to.webViewDidClose(v) } }
		e.menu = { p, m in
			let v = of(p), m = m!.pointee
			let w = WebMenu(flags: .init(rawValue: m.flags), point: CGPoint(x: m.x, y: m.y), link: webURL(text(m.link)), source: webURL(text(m.source)), selection: text(m.text), misspelled: text(m.misspelled), guesses: lines(m.guesses))
			(v.to.webView(v, menuFor: w) ?? v.usualMenu(for: w))._popUp(under: NSRect(x: w.point.x, y: w.point.y, width: 1, height: 1), of: v)
		}
		e.dialog = { p, kind, site, what, start, a in let v = of(p); v.to.webView(v, dialog: WebDialog(rawValue: kind) ?? .alert, text: text(what), start: text(start), site: text(site)) { [g = Giver(a)] yes, t in g.give(yes, t) } }
		e.files = { p, kind, title, name, types, a in of(p).choose(Int(kind), text(title), text(name), lines(types), a!) }
		e.permission = { p, what, site, a in let v = of(p); v.to.webView(v, mayUse: WebPermission(rawValue: what), site: text(site)) { [g = Giver(a)] in g.give($0) } }
		e.sign_in = { p, host, realm, proxy, a in let v = of(p); v.to.webView(v, signInTo: text(host), realm: text(realm)) { [g = Giver(a)] r in g.give(r != nil, r?.name, r?.password) } }
		e.certificate = { p, address, why, a in let v = of(p); v.to.webView(v, distrusts: webURL(text(address)), text: text(why)) { [g = Giver(a)] in g.give($0) } }
		e.download = { p, d in
			let v = of(p), d = d!.pointee
			v.to.webView(v, download: WebDownload(number: d.number, state: .init(rawValue: d.state) ?? .failed, address: text(d.address), path: text(d.path), name: text(d.name), type: text(d.type), done: d.done, total: d.total, speed: d.speed))
		}
		e.full = { p, on in let v = of(p); v.to.webView(v, fillsScreen: on) }
		e.found = { p, count, current, _ in let v = of(p); v.to.webView(v, found: Int(count), current: Int(current)) }
		e.message = { p, name, json, site in let v = of(p); v.to.webView(v, received: text(name), value: value(json), from: text(site)) }
		e.hangs = { p, a in let v = of(p); v.to.webViewHangs(v) { [g = Giver(a)] in g.give($0) } }
		return e
	}()
	private func choose(_ kind: Int, _ title: String, _ name: String, _ types: [String], _ a: OpaquePointer) {
		let ends = types.compactMap { t -> String? in
			if t.hasPrefix("."), t.count > 1 { return String(t.dropFirst()) }
			return t.contains("/") ? t : nil
		}
		let urls: [URL]
		if kind == 3 {
			let p = NSSavePanel(); p.title = title; p.nameFieldStringValue = name; p.allowsOtherFileTypes = true
			urls = p.runModal() == .OK ? [p.url].compactMap { $0 } : []
		} else {
			let p = NSOpenPanel(); p.title = title; p.allowsMultipleSelection = kind == 1; p.canChooseDirectories = kind == 2; p.canChooseFiles = kind != 2
			if !ends.isEmpty { p.allowedFileTypes = ends }
			urls = p.runModal() == .OK ? p.urls : []
		}
		pw_answer_give(a, !urls.isEmpty, urls.map(\.path).joined(separator: "\n"), nil)
	}
}
