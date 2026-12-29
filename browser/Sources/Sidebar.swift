// The sidebar: tabs, bookmarks, the reading list and the history.
import AppKit

@MainActor final class Sidebar: Flipped, NSTextFieldDelegate {
	enum Place: Equatable { case tabs, marks(Int), reading, history }
	struct Line {
		enum Kind { case head, row, tall, note }
		var kind = Kind.row, title = "", more = "", symbol = "", icon: NSImage? = nil, letter = "", depth = 0, count = "", on = false, dim = false, arrow = false
		var act: ((Bool) -> Void)? = nil, menu: ((MenuMaker) -> Void)? = nil, close: (() -> Void)? = nil, mark: Mark? = nil, tab: Tab? = nil
		var height: CGFloat { kind == .head ? 30 : kind == .tall ? 58 : kind == .note ? 70 : 30 }
	}
	unowned let owner: BrowserWindow
	private(set) var place = Place.tabs
	private let glass = NSVisualEffectView(frame: .zero), scroll = NSScrollView(frame: .zero), list: LinesView, search = NSSearchField(frame: .zero)
	private lazy var back = Push("") { [weak self] in self?.up() }
	private lazy var more = Push("") { [weak self] in self?.options() }
	private var pending = false, ground = BarSpace(frame: .zero)

	init(_ w: BrowserWindow) {
		owner = w; list = LinesView(frame: .zero)
		super.init(frame: .zero)
		glass.material = .sidebar; back.symbol = "chevron.left"; more.symbol = "ellipsis"
		search.delegate = self
		scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.documentView = list
		for v in [glass, ground, scroll, back, more, search] as [NSView] { addSubview(v) }
		list.side = self
		fill()
	}
	required init?(coder: NSCoder) { return nil }
	override func layout() {
		glass.frame = bounds; ground.frame = NSRect(x: 0, y: 0, width: frame.width, height: BrowserWindow.bar)
		let deep = place != .tabs
		back.isHidden = !deep; more.isHidden = !deep; search.isHidden = !deep
		var y = BrowserWindow.bar
		if deep { back.frame = NSRect(x: 12, y: y, width: 26, height: 26); more.frame = NSRect(x: frame.width - 38, y: y, width: 26, height: 26); y += 34; search.frame = NSRect(x: 12, y: y, width: frame.width - 24, height: 26); y += 34 }
		scroll.frame = NSRect(x: 0, y: y, width: frame.width, height: max(1, frame.height - y))
		list.fit(scroll.contentSize)
	}
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		c._fill(NSRect(x: frame.width - 0.5, y: 0, width: 0.5, height: frame.height), .separatorColor)
		if place != .tabs { c.line(name, .systemFont(ofSize: 13, weight: .semibold), .labelColor, x: 48, middle: BrowserWindow.bar + 13, width: frame.width - 96) }
	}
	private var name: String { switch place { case .tabs: "Tabs"; case .reading: "Reading List"; case .history: "History"; case .marks(let id): id == Store.other ? "Bookmarks" : Store.shared.mark(id)?.title ?? "Bookmarks" } }
	private var words: String { search.stringValue.trimmingCharacters(in: .whitespaces) }

	func go(_ p: Place) {
		place = p; search.stringValue = ""
		search.placeholderString = p == .history ? "Search History" : p == .reading ? "Search Reading List" : "Search Bookmarks"
		scroll._scroll(to: .zero); needsLayout = true; needsDisplay = true; fill(now: true)
	}
	private func up() { if case .marks(let id) = place, id != Store.other, let m = Store.shared.mark(id) { go(.marks(m.parent == 0 || m.id == Store.favorites ? Store.other : m.parent)) } else { go(.tabs) } }
	func historyChanged() { if place == .history { fill() } }
	func controlTextDidChange(_ n: Notification) { fill(now: true) }
	func controlTextDidEndEditing(_ n: Notification) {}

	/// Tabs change often while pages load, so this happens once for each picture.
	func fill(now: Bool = false) {
		if now { list.lines = make(); list.fit(scroll.contentSize); return }
		if pending || superview == nil && !list.lines.isEmpty { return }
		pending = true
		DispatchQueue.main.async { [weak self] in if let self { self.pending = false; self.fill(now: true) } }
	}
	private func make() -> [Line] {
		let s = Store.shared
		switch place {
		case .tabs:
			var all = [Line(title: owner.isPrivate ? "Private" : owner.tabs.count == 1 ? "1 Tab" : "\(owner.tabs.count) Tabs", symbol: owner.isPrivate ? "hand.raised" : "laptopcomputer")]
			for t in owner.tabs {
				all.append(Line(title: t.title, symbol: t.isEmpty ? "star.fill" : "", icon: t.icon, letter: t.url?.host.map(short) ?? t.title, depth: 1, on: t === owner.current, act: { [weak self] _ in self?.owner.select(t) }, menu: { m in
					m.add("Close Tab") { t.close() }; m.add("Close Other Tabs") { t.owner?.closeOthers(t) }; m.line(); m.add(t.isPinned ? "Unpin Tab" : "Pin Tab") { t.owner?.pin(t, !t.isPinned) }; m.add("Move Tab to New Window") { t.owner?.tearOff(t) }
				}, close: { t.close() }, tab: t))
			}
			all.append(Line(kind: .head, title: "Saved"))
			all.append(Line(title: "Bookmarks", symbol: "book", arrow: true) { [weak self] _ in self?.go(.marks(Store.other)) })
			let unread = s.marks(in: Store.reading).filter { !$0.seen }.count
			all.append(Line(title: "Reading List", symbol: "eyeglasses", count: unread > 0 ? "\(unread)" : "", arrow: true) { [weak self] _ in self?.go(.reading) })
			all.append(Line(title: "History", symbol: "clock", arrow: true) { [weak self] _ in self?.go(.history) })
			return all
		case .marks(let id):
			if !words.isEmpty { let found = s.marks(matching: words, limit: 200); return found.isEmpty ? [Line(kind: .note, title: "No Results")] : found.map(line) }
			var all: [Line] = []
			let here = s.marks(in: id), folders = here.filter(\.isFolder), rest = here.filter { !$0.isFolder }
			if id == Store.other { all.append(Line(kind: .head, title: "Folders")); if let f = s.mark(Store.favorites) { all.append(line(f)) }; all += folders.map(line) } else if !folders.isEmpty { all.append(Line(kind: .head, title: "Folders")); all += folders.map(line) }
			if !rest.isEmpty { all.append(Line(kind: .head, title: "Bookmarks")); all += rest.map(line) }
			if here.isEmpty, id != Store.other { all.append(Line(kind: .note, title: "Nothing here yet", more: "Press ⌘D on a page to keep it.")) }
			return all
		case .reading:
			let all = s.marks(in: Store.reading).filter { m in words.isEmpty || m.title.localizedCaseInsensitiveContains(words) || m.url.localizedCaseInsensitiveContains(words) }
			if all.isEmpty { return [Line(kind: .note, title: words.isEmpty ? "No Articles Saved" : "No Results", more: words.isEmpty ? "Press ⇧⌘D on a page to read it later." : "")] }
			func part(_ t: String, _ a: [Mark]) -> [Line] { a.isEmpty ? [] : [Line(kind: .head, title: t)] + a.map(line) }
			return part("Unread", all.filter { !$0.seen }) + part("Read", all.filter(\.seen))
		case .history:
			let visits = s.visits(words), cal = Calendar.current, f = DateFormatter(), h = DateFormatter()
			f.dateStyle = .full; h.timeStyle = .short
			if visits.isEmpty { return [Line(kind: .note, title: words.isEmpty ? "No History" : "No Results")] }
			var all: [Line] = [], day = "", last = ""
			for v in visits {
				let at = Date(timeIntervalSince1970: v.time), name = cal.isDateInToday(at) ? "Today" : cal.isDateInYesterday(at) ? "Yesterday" : f.string(from: at)
				if name != day { day = name; last = ""; all.append(Line(kind: .head, title: name)) }
				if v.url == last { continue } // loaded again
				last = v.url
				all.append(Line(title: v.title.isEmpty ? v.url : v.title, icon: Tab.icon(v.host), letter: short(v.host), count: h.string(from: at), dim: true, act: { [weak self] b in self?.owner.visit(v.url, behind: b) }, menu: { [weak self] m in
					m.add("Open in New Tab") { self?.owner.visit(v.url, behind: true) }
					m.add("Copy Link") { let p = NSPasteboard.general; p.clearContents(); p.setString(v.url, forType: .string) }
					m.line(); m.add("Delete") { s.forget(visit: v.id); self?.fill(now: true) }
				}, close: { [weak self] in s.forget(visit: v.id); self?.fill(now: true) }))
			}
			return all
		}
	}
	private func line(_ m: Mark) -> Line {
		if m.isFolder { return Line(title: m.title, symbol: m.id == Store.favorites ? "star" : "folder", count: "\(Store.shared.marks(in: m.id).count)", arrow: true, act: { [weak self] _ in self?.go(.marks(m.id)) }, menu: { [weak self] k in Menus.forMark(k, m, self?.owner) }, mark: m) }
		let host = URL(string: m.url)?.host ?? ""
		return Line(kind: m.preview.isEmpty ? .row : .tall, title: m.title.isEmpty ? m.url : m.title, more: m.preview, icon: Tab.icon(host), letter: short(host), dim: m.seen && m.parent == Store.reading, act: { [weak self] b in self?.owner.visit(m.url, behind: b) }, menu: { [weak self] k in Menus.forMark(k, m, self?.owner) }, mark: m)
	}
	private func options() {
		MenuMaker.make { m in
			switch place {
			case .marks(let id): m.add("New Folder…") { [weak self] in self?.owner.newFolder(id) }; m.add("Add Current Page…") { [weak self] in self?.owner.bookmark() }; m.line(); m.add("Import Bookmarks…") { Importer.choose(self.owner) }
			case .reading: m.add("Add Current Page") { [weak self] in if let t = self?.owner.current, let u = t.url { self?.owner.readLater(u.absoluteString, t.title, t.about) } }; m.add("Clear All Items") { for x in Store.shared.marks(in: Store.reading) { Store.shared.remove(x.id) } }
			default: m.add("Clear History…") { Menus.clear() }
			}
		}._popUp(under: more.frame, of: self)
	}

	/// The lines themselves. Only what can be seen is drawn, so a long history is as quick as a short one.
	@MainActor final class LinesView: Flipped {
		weak var side: Sidebar?
		var lines: [Line] = [] { didSet { var y: CGFloat = 2; tops = lines.map { l in defer { y += l.height }; return y }; whole = y + 12; needsDisplay = true } }
		private var tops: [CGFloat] = [], whole: CGFloat = 0, over = -1, onClose = false, pressed = -1, pressedClose = false, start = CGPoint.zero, drop: Int?
		func fit(_ s: NSSize) { let f = NSSize(width: s.width, height: max(s.height, whole)); if frame.size != f { frame.size = f } }
		private func rect(_ n: Int) -> NSRect { NSRect(x: 8, y: tops[n], width: frame.width - 16, height: lines[n].height) }
		private func cross(_ r: NSRect) -> NSRect { NSRect(x: r.maxX - 24, y: r.midY - 9, width: 18, height: 18) }
		override func draw(_ r: NSRect) {
			guard let c = NSGraphicsContext.current?.cgContext else { return }
			let seen = (superview as? NSScrollView)?.documentVisibleRect ?? bounds, f = NSFont.systemFont(ofSize: 13), small = NSFont.systemFont(ofSize: 11)
			let l0 = Look(edge: .windowBackgroundColor)
			for (n, l) in lines.enumerated() {
				let p = rect(n)
				if p.maxY < seen.minY { continue }; if p.minY > seen.maxY { break }
				if l.kind == .head { c.line(l.title, .systemFont(ofSize: 11, weight: .semibold), .secondaryLabelColor, x: 18, middle: p.maxY - 11, width: frame.width - 30); continue }
				if l.kind == .note { c.line(l.title, .systemFont(ofSize: 13, weight: .medium), .secondaryLabelColor, x: frame.width / 2, middle: p.minY + 26, width: frame.width - 24, align: .center); c.line(l.more, small, .tertiaryLabelColor, x: frame.width / 2, middle: p.minY + 46, width: frame.width - 20, align: .center); continue }
				if l.on { c._fill(p.insetBy(dx: 0, dy: 1), NSColor.labelColor.withAlphaComponent(0.11), radius: 8) } else if n == over, l.act != nil { c._fill(p.insetBy(dx: 0, dy: 1), NSColor.labelColor.withAlphaComponent(0.05), radius: 8) }
				if n == drop { c._fill(NSRect(x: p.minX, y: p.minY - 1, width: p.width, height: 2), .controlAccentColor, radius: 1) }
				let x = p.minX + 10 + CGFloat(l.depth) * 18, box = NSRect(x: x, y: p.minY + (l.kind == .tall ? 8 : (p.height - 17) / 2), width: 17, height: 17)
				if !l.symbol.isEmpty { c.symbol(l.symbol, in: box, size: 17, l.symbol == "star.fill" ? .secondaryLabelColor : .controlAccentColor) } else { drawIcon(c, l.icon, l.letter, box) }
				let closes = n == over && l.close != nil
				var end = p.maxX - 10
				if closes { let k = cross(p); if onClose { c._fill(k, l0.over, radius: 9) }; c.symbol("xmark", in: k, size: 9.5, .secondaryLabelColor); end = k.minX - 4 } else {
					if l.arrow { let y = p.midY; c._line([CGPoint(x: end - 4, y: y - 3.5), CGPoint(x: end - 0.5, y: y), CGPoint(x: end - 4, y: y + 3.5)], .tertiaryLabelColor, width: 1.5, round: true); end -= 12 }
					if !l.count.isEmpty { c.line(l.count, small, .secondaryLabelColor, x: end, middle: p.midY, align: .right); end -= small._width(l.count) + 8 }
				}
				let left = box.maxX + 8
				if l.kind == .tall {
					c.line(l.title, .systemFont(ofSize: 12.5, weight: .medium), l.dim ? .secondaryLabelColor : .labelColor, x: left, middle: p.minY + 16, width: end - left)
					c._text(l.more, small, .secondaryLabelColor, x: left, baseline: p.minY + 36, width: end - left); c.line(l.letter, small, .tertiaryLabelColor, x: left, middle: p.minY + 47, width: end - left)
				} else { c.line(l.title, l.depth == 0 && l.symbol == "laptopcomputer" ? .systemFont(ofSize: 13, weight: .medium) : f, l.dim && l.count.isEmpty ? .secondaryLabelColor : .labelColor, x: left, middle: p.midY, width: max(0, end - left)) }
			}
		}
		private func at(_ p: CGPoint) -> Int { lines.indices.first { rect($0).contains(p) && lines[$0].kind != .head && lines[$0].kind != .note } ?? -1 }
		override func mouseMoved(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil), n = at(p), x = n >= 0 && lines[n].close != nil && cross(rect(n)).contains(p); if n != over || x != onClose { over = n; onClose = x; needsDisplay = true; window?._help(n >= 0 ? lines[n].tab?.url?.absoluteString ?? lines[n].mark?.url : nil) } }
		override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
		override func mouseExited(with e: NSEvent) { over = -1; needsDisplay = true; window?._help(nil) }
		override func mouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); pressed = at(p); start = p; pressedClose = pressed >= 0 && lines[pressed].close != nil && cross(rect(pressed)).contains(p) }
		override func mouseDragged(with e: NSEvent) { // a bookmark to another place in its folder
			let p = convert(e.locationInWindow, from: nil)
			guard lines.indices.contains(pressed), let m = lines[pressed].mark, m.id > 3, abs(p.y - start.y) > 5 else { return }
			let n = at(p); let to = n >= 0 && lines[n].mark != nil ? n : nil
			if to != drop { drop = to; needsDisplay = true }
		}
		override func mouseUp(with e: NSEvent) {
			let p = convert(e.locationInWindow, from: nil), n = pressed, to = drop
			pressed = -1; drop = nil; needsDisplay = true
			guard lines.indices.contains(n) else { return }
			if let to, lines.indices.contains(to), let m = lines[n].mark, let o = lines[to].mark, o.id != m.id { if o.isFolder, !m.isFolder { Store.shared.move(m.id, to: o.id) } else { Store.shared.move(m.id, to: o.parent, before: o.id) }; return }
			if at(p) != n { return }
			if pressedClose { lines[n].close?() } else { lines[n].act?(e.modifierFlags.contains(.command)) }
		}
		override func rightMouseDown(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil), n = at(p); if n >= 0, let f = lines[n].menu { MenuMaker.make(f)._popUp(under: NSRect(x: p.x, y: p.y, width: 1, height: 1), of: self) } }
	}
}
