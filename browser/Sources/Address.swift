// The field for addresses and searches, and what it suggests while somebody types.
import AppKit
import FoundationNetworking

@MainActor final class AddressView: Flipped, NSTextFieldDelegate {
	weak var owner: BrowserWindow?
	private let field = NSTextField(frame: .zero)
	private(set) var editing = false
	private var over = "", pressed = ""
	var look = Look(edge: nil) { didSet { if look != oldValue { needsDisplay = true } } }
	private var tab: Tab? { owner?.current }
	private lazy var list = Suggestions(self)
	var suggested: [String] { list.isShown ? list.names : [] }
	private(set) var rest = "" // what would complete the address, in grey behind the letters

	init(_ w: BrowserWindow) {
		owner = w
		super.init(frame: .zero)
		field.isBezeled = false; field.drawsBackground = false; field.font = .systemFont(ofSize: 13); field.placeholderString = "Search or enter website name"
		field.target = self; field.action = Selector { [weak self] in self?.go() }; field.delegate = self
		field.isHidden = true
		addSubview(field)
	}
	required init?(coder: NSCoder) { return nil }
	override func layout() { field.frame = NSRect(x: 34, y: (frame.height - 20) / 2, width: max(40, frame.width - 70), height: 20) }

	// ---- drawing
	private var left: NSRect { NSRect(x: 5, y: 4, width: 28, height: frame.height - 8) }
	private var plus: NSRect { NSRect(x: 32, y: 4, width: 26, height: frame.height - 8) }
	private var right: NSRect { NSRect(x: frame.width - 34, y: 4, width: 28, height: frame.height - 8) }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		let front = window?.isKeyWindow ?? true, h = frame.height, t = tab, secret = owner?.isPrivate == true
		let shape = bounds.insetBy(dx: 0, dy: 0)
		if editing { c._fill(shape.insetBy(dx: -3, dy: -3), NSColor.controlAccentColor.withAlphaComponent(0.55), radius: h / 2 + 3); c._fill(shape, NSApp._isDark ? NSColor(0x2c2c2e) : NSColor(0xffffff), radius: h / 2) } else if secret { c.pane(shape, h / 2, NSColor(0x3a3a3c), NSColor(0xffffff, 0.14), shadow: false) } else { c.pane(shape, h / 2, look.capsule, look.rim, shadow: !look.isDark) }
		let ink = secret ? NSColor(0xffffff, 0.92) : look.ink, dim = secret ? NSColor(0xffffff, 0.6) : look.dim
		if let t, t.isLoading, !editing { // along the lower edge, inside the round ends
			c.saveGState(); c.addPath(CGPath(roundedRect: shape, cornerWidth: h / 2, cornerHeight: h / 2, transform: nil)); c.clip()
			c._fill(NSRect(x: 0, y: h - 2.5, width: frame.width * max(0.06, t.progress), height: 2.5), .controlAccentColor); c.restoreGState()
		}
		if editing {
			c.symbol("magnifyingglass", in: left.offsetBy(dx: 3, dy: 0), size: 14, .secondaryLabelColor)
			if !rest.isEmpty { let f = field.font!, x = field.frame.minX + 1 + f._width(field.stringValue); if x < field.frame.maxX - 20 { c.line(rest, f, .secondaryLabelColor, x: x, middle: h / 2, width: field.frame.maxX - x) } }
			return
		}
		for (what, place) in [("page", left), ("reload", right)] where over == what { c._fill(place, look.over, radius: place.height / 2) }
		guard let t, !t.isEmpty else {
			c.symbol("magnifyingglass", in: left.offsetBy(dx: 3, dy: 0), size: 14, dim)
			c.line("Search or enter website name", .systemFont(ofSize: 13), dim, x: frame.width / 2, middle: h / 2, width: frame.width - 80, align: .center)
			return
		}
		c.symbol(t.reading ? "text.page.fill" : t.readable ? "text.page" : "text.alignleft", in: left, size: 15, t.reading ? .controlAccentColor : dim)
		if over == "plus" || over == "page", t.problem == nil { if over == "plus" { c._fill(plus, look.over, radius: plus.height / 2) }; c.symbol("plus.circle", in: plus, size: 14, dim) }
		c.symbol(t.isLoading ? "xmark" : "arrow.clockwise", in: right, size: t.isLoading ? 12 : 14, dim)
		let f = NSFont.systemFont(ofSize: 13), mark = t.isOpenConnection ? "Not Secure — " : t.url?.scheme == "file" ? "File — " : "", room = frame.width - 130, name = over == "plus" ? "Add page to Reading List" : t.label
		let w = min(room, f._width((over == "plus" ? "" : mark) + name)), x = (frame.width - w) / 2
		if over != "plus", !mark.isEmpty { c.line(mark, f, dim, x: x, middle: h / 2) }
		let lead = over == "plus" ? 0 : f._width(mark)
		c.line(name, f, front ? ink : dim, x: x + lead, middle: h / 2, width: max(20, room - lead))
	}

	// ---- the pointer
	private func part(_ e: NSEvent) -> String {
		let p = convert(e.locationInWindow, from: nil)
		guard let t = tab, !t.isEmpty, bounds.contains(p) else { return "" }
		return left.contains(p) ? "page" : right.contains(p) ? "reload" : plus.contains(p) && t.problem == nil ? "plus" : ""
	}
	override func mouseMoved(with e: NSEvent) {
		let n = part(e); if n == over { return }
		over = n; needsDisplay = true
		window?._help(["page": "Show page menu", "reload": tab?.isLoading == true ? "Stop loading this page" : "Reload this page", "plus": "Add page to Reading List"][n])
	}
	override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
	override func mouseExited(with e: NSEvent) { over = ""; needsDisplay = true; window?._help(nil) }
	override func mouseDown(with e: NSEvent) { window?._help(nil); pressed = part(e); if pressed.isEmpty { edit() } else if pressed == "page" { owner?.pageMenu()._popUp(under: left, of: self) } }
	override func mouseUp(with e: NSEvent) {
		defer { pressed = "" }
		if pressed != part(e) { return }
		if pressed == "reload", let t = tab { if t.isLoading { t.stop() } else { t.reload(everything: e.modifierFlags.contains(.option)) } }
		if pressed == "plus", let t = tab, let u = t.url { owner?.readLater(u.absoluteString, t.title, t.about) }
	}

	// ---- typing
	func edit(_ text: String? = nil) {
		window?._help(nil)
		guard let w = window else { return }
		if !editing {
			editing = true
			field.isHidden = false
			let u = tab?.url?.absoluteString ?? ""
			field.stringValue = text ?? (u.removingPercentEncoding.flatMap { $0.contains(" ") || $0.contains("\u{FFFD}") ? nil : $0 } ?? u)
			layout(); needsDisplay = true
			tab?.view?.unfocus()
		}
		// The field is there after the window has put its controls in place.
		DispatchQueue.main.async { [weak self] in
			guard let self, self.editing else { return }
			w._focus(self.field)
			DispatchQueue.main.async { if text == nil { _ = w._edit("select all") }; if self.field.stringValue.isEmpty { self.list.show(for: "") } }
		}
	}
	func end(keyboard toPage: Bool = true) {
		list.hide()
		if !editing { return }
		editing = false; rest = ""; field.isHidden = true; field.stringValue = ""; needsDisplay = true
		if toPage { owner?.focusPage() }
	}
	func controlTextDidChange(_ n: Notification) { if editing { rest = ""; list.show(for: field.stringValue); needsDisplay = true } }
	func controlTextDidEndEditing(_ n: Notification) {}
	var text: String { field.stringValue }
	func complete(_ with: String) { rest = with; needsDisplay = true }
	/// Keys that the field doesn't use itself. True if it was one of ours.
	func key(_ e: NSEvent) -> Bool {
		guard editing else { return false }
		switch e.characters {
		case "\u{1b}": if list.isShown, !list.chosenByHand { list.hide(); end() } else { end() }; return true
		case "\u{F700}": list.move(-1); return true
		case "\u{F701}": list.move(1); return true
		case "\t": if !rest.isEmpty, let s = list.top?.address { field.stringValue = s; rest = ""; needsDisplay = true; return true }; end(); return true
		default: return false
		}
	}
	private func go() {
		guard editing else { return }
		let t = field.stringValue, behind = NSEvent.modifierFlags.contains(.command), pick = list.chosen
		end()
		if let pick { choose(pick, behind: behind) } else if !t.trimmingCharacters(in: .whitespaces).isEmpty { owner?.go(Typed.read(t), behind: behind) }
	}
	func choose(_ s: Suggestion, behind: Bool = false) {
		end()
		if let t = s.tab { owner?.select(t); return }
		owner?.go(s.isSearch ? .words(s.title) : Typed.read(s.address), behind: behind)
	}
}

struct Suggestion {
	var title: String, address = "", isSearch = false, section = "", symbol = "globe", icon: NSImage? = nil, completes = "", tab: Tab? = nil
}
/// The list under the field. The keyboard stays in the field.
@MainActor final class Suggestions: NSObject {
	private unowned let over: AddressView
	private var window: NSWindow?, page: ListView?, all: [Suggestion] = [], at = -1, words = "", asked = 0, found: [String: [String]] = [:]
	private(set) var chosenByHand = false
	var names: [String] { all.map(\.title) }
	static let row: CGFloat = 34, head: CGFloat = 26, most = 12
	init(_ a: AddressView) { over = a; super.init() }
	var isShown: Bool { window != nil }
	var chosen: Suggestion? { all.indices.contains(at) ? all[at] : nil }
	var top: Suggestion? { all.first }

	func show(for text: String) {
		words = text.trimmingCharacters(in: .whitespaces); chosenByHand = false
		fill()
		let t = words, secret = over.owner?.isPrivate == true, engine = Search.chosen
		asked += 1
		let mine = asked
		// Nothing is sent in private windows, nor anything that looks like an address.
		if t.count > 1, !t.lowercased().hasPrefix("file:"), !t.lowercased().hasPrefix("view-source:file:"), Choice.suggests, !secret, found[t] == nil, !t.contains("://"), !t.contains("@"), case .words = Typed.read(t), let u = Search.fill(engine.suggestions, t) {
			DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) { [weak self] in
				guard let self, self.asked == mine else { return }
				var q = URLRequest(url: u); q.timeoutInterval = 3; q.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
				Suggestions.net.dataTask(with: q) { d, _, _ in
					guard let d, let a = (try? JSONSerialization.jsonObject(with: d)) as? [Any] ?? (try? JSONSerialization.jsonObject(with: Data(String(decoding: d, as: UTF8.self).utf8))) as? [Any], a.count > 1, let list = a[1] as? [String] else { return }
					DispatchQueue.main.async { if self.found.count > 200 { self.found = [:] }; self.found[t] = list; if self.words == t, self.over.editing { self.fill() } }
				}.resume()
			}
		}
	}
	/// Asks without cookies and keeps nothing.
	nonisolated(unsafe) private static let net: URLSession = { let c = URLSessionConfiguration.ephemeral; c.httpCookieStorage = nil; c.urlCache = nil; return URLSession(configuration: c) }()

	private func fill() {
		var out: [Suggestion] = []
		let s = Store.shared, low = words.lowercased(), secret = over.owner?.isPrivate == true
		if words.hasPrefix("/") || words.hasPrefix("~/") || low.hasPrefix("file:") || low.hasPrefix("view-source:file:") {
			// No remote suggestions, history completion or default search action for disk paths.
			at = -1; all = []; over.complete(""); hide(); return
		}
		if words.isEmpty {
			out = s.marks(in: Store.favorites).filter { !$0.isFolder }.prefix(8).map { m in Suggestion(title: m.title, address: m.url, section: "Favorites", icon: URL(string: m.url)?.host.flatMap { Tab.icon($0) }) }
			all = out; at = -1; over.complete(""); place(); return
		}
		var seen: Set<String> = []
		func plain(_ u: String) -> String { var v = u; for p in ["https://", "http://", "www."] where v.hasPrefix(p) { v = String(v.dropFirst(p.count)) }; return v }
		// What begins with these letters and was visited before is what is meant most often.
		let pages = s.matching(words), marks = s.marks(matching: words, limit: 6)
		if !low.contains(" "), let hit = pages.first(where: { plain($0.url.lowercased()).hasPrefix(low) }) ?? marks.first(where: { plain($0.url.lowercased()).hasPrefix(low) }).map({ Page(url: $0.url, title: $0.title, host: URL(string: $0.url)?.host ?? "") }) {
			// Letters of a name mean the site, not one page deep in it.
			let host = short(hit.host), whole = host.hasPrefix(low) && !low.contains("/"), address = whole ? (hit.url.hasPrefix("http:") ? "http://" : "https://") + hit.host : hit.url, shown = whole ? host : plain(hit.url)
			out.append(Suggestion(title: whole && hit.url.split(separator: "/").count > 2 ? host : hit.title.isEmpty ? shown : hit.title, address: address, section: "Top Hit", icon: Tab.icon(hit.host), completes: String(shown.dropFirst(low.count))))
			seen.insert(plain(address)); seen.insert(plain(address) + "/")
		}
		if case .address(let u, _) = Typed.read(words), out.isEmpty { out.append(Suggestion(title: plain(u.absoluteString), address: words, section: "Open Website", icon: u.host.flatMap { Tab.icon($0) })) }
		let tabs = (over.owner.map { secret ? [$0] : BrowserWindow.all.filter { !$0.isPrivate } } ?? []).flatMap(\.tabs).filter { $0 !== over.owner?.current && ($0.title.lowercased().contains(low) || $0.url?.absoluteString.lowercased().contains(low) == true) }
		for t in tabs.prefix(2) { out.append(Suggestion(title: t.title, address: t.url?.absoluteString ?? "", section: "Switch to Tab", symbol: "square.on.square", icon: t.icon, tab: t)); if let u = t.url { seen.insert(plain(u.absoluteString)) } }
		let name = Search.chosen.name + " Search"
		out.append(Suggestion(title: words, isSearch: true, section: name, symbol: "magnifyingglass"))
		for g in (secret ? [] : found[words] ?? nearest(words)).filter({ $0.lowercased() != low }).prefix(5) { out.append(Suggestion(title: g, isSearch: true, section: name, symbol: "magnifyingglass")) }
		func rest(_ list: [(String, String, String)], _ section: String, _ most: Int) {
			var n = 0
			for (title, url, host) in list where n < most && out.count < Suggestions.most && seen.insert(plain(url)).inserted { out.append(Suggestion(title: title.isEmpty ? plain(url) : title, address: url, section: section, icon: Tab.icon(host))); n += 1 }
		}
		rest(marks.map { ($0.title, $0.url, URL(string: $0.url)?.host ?? "") }, "Bookmarks", 3)
		rest(pages.map { ($0.title, $0.url, $0.host) }, "History", 4)
		all = out
		let first = out.first
		at = first.map { !$0.isSearch && ($0.section == "Top Hit" || $0.section == "Open Website") } == true ? 0 : all.firstIndex { $0.isSearch } ?? -1
		over.complete(at == 0 && first?.isSearch == false ? (first!.completes + (first!.title.isEmpty || first!.title == words + first!.completes ? "" : " — " + cut(first!.title, 50))) : " — Search \(Search.chosen.name)")
		place()
	}
	/// Until the answer for these letters is there, the last one stays. The list doesn't jump.
	private func nearest(_ w: String) -> [String] { var p = w; while p.count > 1 { p = String(p.dropLast()); if let f = found[p] { return f.filter { $0.lowercased().hasPrefix(w.lowercased()) } } }; return [] }

	func move(_ by: Int) {
		if all.isEmpty { return }
		if window == nil { place() }
		at = at + by < -1 ? all.count - 1 : at + by >= all.count ? -1 : at + by
		chosenByHand = true; over.complete(""); page?.needsDisplay = true
	}
	func choose(_ n: Int) { if all.indices.contains(n) { let s = all[n]; over.choose(s, behind: NSEvent.modifierFlags.contains(.command)) } }
	func point(_ n: Int) { if n != at { at = n; chosenByHand = true; page?.needsDisplay = true } }
	func hide() { asked += 1; window?.close(); window = nil; page = nil }

	// ---- the window, always as high as it can get; only the glass in it grows
	private var height: CGFloat { var h: CGFloat = 16, s = ""; for a in all { if a.section != s { s = a.section; h += Suggestions.head }; h += Suggestions.row }; return h }
	private func place() {
		guard !all.isEmpty, let top = over.window else { hide(); return }
		let field = over.convert(NSRect(origin: .zero, size: over.frame.size).origin, to: nil), y = (top.contentView?.frame.height ?? 0) - field.y
		let room = top.contentView?.frame.width ?? 800, w = min(room - 24, over.frame.width + 130), x = min(max(12, field.x - 65), room - w - 12)
		let high = CGFloat(Suggestions.most + 1) * Suggestions.row + 6 * Suggestions.head + 16
		if window == nil {
			let n = NSWindow(contentRect: NSRect(x: 0, y: 0, width: w, height: high), styleMask: [], backing: .buffered, defer: false), v = ListView(self)
			v.frame = NSRect(x: 0, y: 0, width: w, height: high)
			n.contentView = v; window = n; page = v
			n._popover(over: top, NSRect(x: x, y: y + over.frame.height + 5, width: w, height: 1), 0, quiet: true)
		}
		page?.wide = w
		window?._pane(NSRect(x: 0, y: 0, width: w, height: height), radius: 20)
		page?.needsDisplay = true
	}

	@MainActor final class ListView: Flipped {
		unowned let list: Suggestions
		var wide: CGFloat = 0
		init(_ l: Suggestions) { list = l; super.init(frame: .zero) }
		required init?(coder: NSCoder) { return nil }
		private func each(_ f: (Int, Suggestion, NSRect, NSRect?) -> Void) {
			var y: CGFloat = 8, s = ""
			for (n, a) in list.all.enumerated() { var head: NSRect?; if a.section != s { s = a.section; head = NSRect(x: 0, y: y, width: wide, height: Suggestions.head); y += Suggestions.head }; f(n, a, NSRect(x: 8, y: y, width: wide - 16, height: Suggestions.row), head); y += Suggestions.row }
		}
		override func draw(_ r: NSRect) {
			guard let c = NSGraphicsContext.current?.cgContext else { return }
			c.ground(NSRect(x: 0, y: 0, width: wide, height: list.height), radius: 20)
			let f = NSFont.systemFont(ofSize: 13), strong = NSFont.systemFont(ofSize: 13, weight: .medium), low = list.words.lowercased()
			each { n, a, p, head in
				if let h = head { c.line(a.section, .systemFont(ofSize: 11, weight: .semibold), .secondaryLabelColor, x: 20, middle: h.midY + 1) }
				let on = n == list.at, ink = on ? NSColor(0xffffff) : .labelColor, dim = on ? NSColor(0xffffff, 0.8) : NSColor.secondaryLabelColor
				if on { c._fill(p, .controlAccentColor, radius: 11) }
				let box = NSRect(x: p.minX + 8, y: p.midY - 11, width: 22, height: 22)
				if let i = a.icon { c.picture(i, in: box.insetBy(dx: 2.5, dy: 2.5), radius: 3) } else { c._fill(box, on ? NSColor(0xffffff, 0.2) : NSColor.labelColor.withAlphaComponent(0.08), radius: 6); c.symbol(a.symbol, in: box, size: 12.5, ink) }
				var x = box.maxX + 10
				let end = p.maxX - 12
				if a.isSearch, a.title.lowercased().hasPrefix(low), !low.isEmpty { // what was typed stands out from what is added
					let lead = String(a.title.prefix(low.count)), more = String(a.title.dropFirst(low.count))
					c.line(lead, strong, ink, x: x, middle: p.midY, width: end - x); x += strong._width(lead)
					c.line(more, f, dim, x: x, middle: p.midY, width: max(0, end - x))
				} else {
					c.line(a.title, strong, ink, x: x, middle: p.midY, width: min(end - x, (end - x) * 0.62)); x += min(strong._width(a.title), (end - x) * 0.62)
					var u = a.address; for lead in ["https://", "http://", "www."] where u.hasPrefix(lead) { u = String(u.dropFirst(lead.count)) }; if u.hasSuffix("/") { u.removeLast() }
					if !a.isSearch, u != a.title { c.line(" — " + (u.removingPercentEncoding ?? u), f, dim, x: x, middle: p.midY, width: max(0, end - x)) }
				}
			}
		}
		private func at(_ e: NSEvent) -> Int { let p = convert(e.locationInWindow, from: nil); var hit = -1; each { n, _, r, _ in if r.contains(p) { hit = n } }; return hit }
		override func mouseMoved(with e: NSEvent) { let n = at(e); if n >= 0 { list.point(n) } }
		override func mouseUp(with e: NSEvent) { list.choose(at(e)) }
	}
}
