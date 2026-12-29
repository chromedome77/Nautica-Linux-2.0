// The rows between the address and the page: favorites, tabs, finding, and short messages.
import AppKit

/// The tabs, each in a capsule of its own. They can be moved with the pointer, also to another window's row.
@MainActor final class TabRow: Flipped {
	weak var owner: BrowserWindow?
	static let height: CGFloat = 32, gap: CGFloat = 6, side: CGFloat = 8, pin: CGFloat = 44
	var look = Look(edge: nil) { didSet { if look != oldValue { needsDisplay = true } } }
	private var over: Tab?, onClose = false, pressed: Tab?, pressedClose = false, grip: CGFloat = 0, dragged: CGFloat?, start = CGPoint.zero
	private var spots: [ObjectIdentifier: CGFloat] = [:], widths: [ObjectIdentifier: CGFloat] = [:], moving = false
	private var tabs: [Tab] { owner?.tabs ?? [] }

	private func wanted() -> [(Tab, CGFloat, CGFloat)] {
		let pins = tabs.filter(\.isPinned).count, free = tabs.count - pins, room = frame.width - 2 * TabRow.side - CGFloat(max(0, tabs.count - 1)) * TabRow.gap - CGFloat(pins) * TabRow.pin
		let w = free > 0 ? max(34, room / CGFloat(free)) : 0
		var x = TabRow.side
		return tabs.map { t in let own = t.isPinned ? TabRow.pin : w; defer { x += own + TabRow.gap }; return (t, x, own) }
	}
	private func rect(_ t: Tab, _ x: CGFloat, _ w: CGFloat) -> NSRect { NSRect(x: t === pressed ? dragged ?? spots[ObjectIdentifier(t)] ?? x : spots[ObjectIdentifier(t)] ?? x, y: 0, width: widths[ObjectIdentifier(t)] ?? w, height: TabRow.height) }
	private func close(_ r: NSRect) -> NSRect { NSRect(x: r.minX + 7, y: r.midY - 9, width: 18, height: 18) }
	private func sound(_ r: NSRect) -> NSRect { NSRect(x: r.maxX - 25, y: r.midY - 9, width: 18, height: 18) }
	/// Glides to where everything belongs, as on a Mac. A new tab grows out of its left edge.
	func arrange(_ animated: Bool) {
		let all = wanted(), there = Set(all.map { ObjectIdentifier($0.0) })
		spots = spots.filter { there.contains($0.key) }; widths = widths.filter { there.contains($0.key) }
		if !animated || all.count < 2 || frame.width < 10 { for (t, x, w) in all { spots[ObjectIdentifier(t)] = x; widths[ObjectIdentifier(t)] = w }; needsDisplay = true; return }
		for (t, x, _) in all where widths[ObjectIdentifier(t)] == nil { spots[ObjectIdentifier(t)] = x; widths[ObjectIdentifier(t)] = 0 }
		if moving { return }
		moving = window?._frames(7001) { [weak self] in
			guard let self else { return false }
			var more = false
			for (t, x, w) in self.wanted() {
				let k = ObjectIdentifier(t), s = self.spots[k] ?? x, v = self.widths[k] ?? w
				func near(_ a: CGFloat, _ b: CGFloat) -> CGFloat { abs(a - b) < 0.6 ? b : a + (b - a) * 0.22 }
				self.spots[k] = near(s, x); self.widths[k] = near(v, w)
				if self.spots[k] != x || self.widths[k] != w { more = true }
			}
			self.needsDisplay = true
			if !more { self.moving = false }
			return more
		} ?? false
		if !moving { arrange(false) }
	}
	override func layout() { if !moving { arrange(false) } }

	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext, let owner else { return }
		let all = wanted(), f = NSFont.systemFont(ofSize: 12.5), front = window?.isKeyWindow ?? true
		for (t, x, w) in all where t !== pressed || dragged == nil { one(c, t, rect(t, x, w), f, front, t === owner.current) }
		if dragged != nil, let (t, x, w) = all.first(where: { $0.0 === pressed }) { one(c, t, rect(t, x, w), f, front, t === owner.current) }
	}
	private func one(_ c: CGContext, _ t: Tab, _ r: NSRect, _ f: NSFont, _ front: Bool, _ on: Bool) {
		if r.width < 4 { return }
		let h = r.height / 2
		if on { c.pane(r, min(h, r.width / 2), look.active, look.rim, shadow: !look.isDark) } else { c._fill(r, look.idle, radius: min(h, r.width / 2)); if t === over { c._fill(r, look.over, radius: min(h, r.width / 2)) } }
		c.saveGState(); c.clip(to: r.insetBy(dx: 3, dy: 0)); defer { c.restoreGState() }
		let hovering = t === over && !t.isPinned && r.width > 60
		let name = t.title, ink = front ? (on ? look.ink : look.dim) : look.dim, pad: CGFloat = r.width < 60 || t.isPinned ? 0 : 30, text = t.isPinned || r.width < 60 ? 0 : min(f._width(name), max(0, r.width - 2 * pad - 22))
		let whole = 16 + (text > 0 ? 6 + text : 0), x = r.midX - whole / 2
		let icon = NSRect(x: x, y: r.midY - 8, width: 16, height: 16)
		if t.isEmpty { c.symbol("star.fill", in: icon, size: 13, look.dim) } else if t.problem != nil { c.symbol("exclamationmark.triangle", in: icon, size: 14, look.dim) } else { drawIcon(c, t.icon, t.url?.host.map(short) ?? name, icon) }
		if text > 0 { c.line(name, f, ink, x: x + 22, middle: r.midY, width: text) }
		if hovering { let p = close(r); if onClose { c._fill(p, look.faint, radius: 9) }; c.symbol("xmark", in: p, size: 10, look.ink) }
		if t.isMuted, r.width > 60 { c.symbol("speaker.slash", in: sound(r), size: 13, look.dim) }
	}

	// ---- the pointer
	private func at(_ p: CGPoint) -> (Tab, NSRect)? { wanted().map { ($0.0, rect($0.0, $0.1, $0.2)) }.first { $0.1.contains(p) } }
	override func mouseMoved(with e: NSEvent) {
		let p = convert(e.locationInWindow, from: nil), hit = at(p), x = hit.map { close($0.1).contains(p) } ?? false
		if hit?.0 !== over || x != onClose { over = hit?.0; onClose = x; needsDisplay = true; window?._help(x ? "Close this tab" : hit.map { $0.0.title }) }
	}
	override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
	override func mouseExited(with e: NSEvent) { over = nil; onClose = false; needsDisplay = true; window?._help(nil) }
	override func mouseDown(with e: NSEvent) {
		window?._help(nil) // no hint over what opens now
		let p = convert(e.locationInWindow, from: nil)
		start = p
		guard let (t, r) = at(p) else { if e.clickCount == 2 { owner?.newTab() } else { window?._move() }; return }
		pressed = t; pressedClose = !t.isPinned && r.width > 60 && close(r).contains(p); grip = p.x - r.minX
		if !pressedClose { owner?.select(t) }
	}
	override func mouseDragged(with e: NSEvent) {
		guard let t = pressed, !pressedClose, tabs.count > 1 else { return }
		let p = convert(e.locationInWindow, from: nil)
		if dragged == nil, abs(p.x - start.x) < 5 { return }
		dragged = max(TabRow.side, min(p.x - grip, frame.width - TabRow.side - (widths[ObjectIdentifier(t)] ?? 0)))
		let middle = dragged! + (widths[ObjectIdentifier(t)] ?? 0) / 2
		if let n = wanted().firstIndex(where: { $0.0.isPinned == t.isPinned && middle >= $0.1 && middle < $0.1 + $0.2 + TabRow.gap }), let old = tabs.firstIndex(where: { $0 === t }), n != old { owner?.move(t, to: n); arrange(true) }
		needsDisplay = true
	}
	override func mouseUp(with e: NSEvent) {
		let p = convert(e.locationInWindow, from: nil), t = pressed, was = dragged
		pressed = nil; dragged = nil
		guard let t else { return }
		if pressedClose { if let (n, r) = at(p), n === t, close(r).contains(p) { if e.modifierFlags.contains(.option) { owner?.closeOthers(t) } else { t.close() } }; return }
		if let was {
			spots[ObjectIdentifier(t)] = was
			if p.y < -60 || p.y > 110 { owner?.tearOff(t) } else { arrange(true) } // pulled out of the row: a window of its own
		}
	}
	override func rightMouseDown(with e: NSEvent) {
		let p = convert(e.locationInWindow, from: nil)
		guard let (t, _) = at(p), let w = owner else { return }
		MenuMaker.make { m in
			m.add("New Tab to the Right") { w.newTab(after: t) }
			m.line()
			m.add("Close Tab") { t.close() }
			m.add("Close Other Tabs", enabled: w.tabs.count > 1) { w.closeOthers(t) }
			m.line()
			m.add(t.isPinned ? "Unpin Tab" : "Pin Tab") { w.pin(t, !t.isPinned) }
			m.add("Duplicate Tab", enabled: t.url != nil) { if let u = t.url { w.open(u, from: t, behind: false) } }
			m.add("Move Tab to New Window", enabled: w.tabs.count > 1) { w.tearOff(t) }
			m.line()
			m.add(t.isMuted ? "Unmute Tab" : "Mute Tab") { t.isMuted.toggle(); w.refresh(t) }
			m.add("Reload Tab", enabled: t.url != nil) { t.reload() }
			m.line()
			m.add("Arrange Tabs By Title") { w.sort { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending } }
			m.add("Arrange Tabs By Website") { w.sort { ($0.url?.host ?? "") < ($1.url?.host ?? "") } }
		}._popUp(under: NSRect(x: p.x, y: p.y, width: 1, height: 1), of: self)
	}
}

/// The row of favorites.
@MainActor final class FavoritesBar: Flipped {
	weak var owner: BrowserWindow?
	static let height: CGFloat = 24
	var look = Look(edge: nil) { didSet { if look != oldValue { needsDisplay = true } } }
	private var marks: [Mark] = [], over = -2, pressed = -2, start = CGPoint.zero, moved = false
	private let font = NSFont.systemFont(ofSize: 12)
	func fill() { marks = Store.shared.marks(in: Store.favorites); needsDisplay = true }
	private var spots: [(Int, NSRect)] {
		let wide = marks.map { min(170, font._width($0.title)) + ($0.isFolder ? 42 : 18) }, all = wide.reduce(0, +)
		var x = max(38, (frame.width - all) / 2), out: [(Int, NSRect)] = []
		for (n, w) in wide.enumerated() { if x + w > frame.width - 30 { out.append((-1, NSRect(x: frame.width - 28, y: 0, width: 24, height: FavoritesBar.height))); break }; out.append((n, NSRect(x: x, y: 0, width: w, height: FavoritesBar.height))); x += w }
		return out
	}
	private var grid: NSRect { NSRect(x: 10, y: 0, width: 24, height: FavoritesBar.height) }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		if over == -3 { c._fill(grid.insetBy(dx: 0, dy: 1), look.over, radius: 6) }
		for row in 0..<3 { for col in 0..<4 { c._fill(NSRect(x: grid.midX - 6.2 + CGFloat(col) * 3.6, y: grid.midY - 4.4 + CGFloat(row) * 3.6, width: 1.9, height: 1.9), look.dim, radius: 0.5) } }
		if marks.isEmpty { c.line("Drag addresses here, or press ⌘D on a page, to keep them as favorites.", font, look.faint, x: frame.width / 2, middle: frame.height / 2, align: .center) }
		for (n, p) in spots {
			if n == over { c._fill(p.insetBy(dx: 1, dy: 1), look.over, radius: 6) }
			if n == -1 { c.symbol("chevron.right.2", in: p, size: 12, look.dim); continue }
			let m = marks[n]
			var x = p.minX + 9
			if m.isFolder { c.symbol("folder", in: NSRect(x: x, y: 0, width: 15, height: p.height), size: 14, look.dim); x += 19 }
			c.line(m.title, font, look.dim, x: x, middle: p.midY, width: p.maxX - x - (m.isFolder ? 14 : 5))
			if m.isFolder { let y = p.midY; c._line([CGPoint(x: p.maxX - 13.5, y: y - 1.4), CGPoint(x: p.maxX - 10.5, y: y + 1.6), CGPoint(x: p.maxX - 7.5, y: y - 1.4)], look.dim, width: 1.4, round: true) }
		}
	}
	private func at(_ e: NSEvent) -> Int { let p = convert(e.locationInWindow, from: nil); return grid.contains(p) ? -3 : spots.first { $0.1.contains(p) }?.0 ?? -2 }
	override func mouseMoved(with e: NSEvent) { let n = at(e); if n != over { over = n; needsDisplay = true; window?._help(n == -3 ? "Show the start page" : n >= 0 && !marks[n].isFolder ? marks[n].url : nil) } }
	override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
	override func mouseExited(with e: NSEvent) { over = -2; needsDisplay = true; window?._help(nil) }
	private func list(_ all: ArraySlice<Mark>) -> NSMenu { MenuMaker.make { m in Menus.marks(m, Array(all)) { [weak self] u, e in self?.owner?.visit(u, behind: e) } } }
	override func mouseDown(with e: NSEvent) {
		window?._help(nil) // no hint over what opens now
		pressed = at(e); start = e.locationInWindow; moved = false
		if pressed == -2 { window?._move() }
		if pressed == -1, let s = spots.last { list(marks[(spots.count - 1)...])._popUp(under: s.1, of: self) }
		if pressed >= 0, marks[pressed].isFolder, let s = spots.first(where: { $0.0 == pressed }) { list(Store.shared.marks(in: marks[pressed].id)[...])._popUp(under: s.1, of: self); pressed = -2 }
	}
	override func mouseDragged(with e: NSEvent) { if pressed >= 0, abs(e.locationInWindow.x - start.x) > 6 { moved = true } }
	override func mouseUp(with e: NSEvent) {
		let n = at(e), was = pressed
		pressed = -2
		if was == -3, n == -3 { owner?.showStart(); return }
		guard was >= 0 else { return }
		if moved { if n != was { Store.shared.move(marks[was].id, to: Store.favorites, before: n >= 0 ? (n > was ? (marks.indices.contains(n + 1) ? marks[n + 1].id : nil) : marks[n].id) : nil) }; return }
		if n == was { owner?.visit(marks[n].url, behind: e.modifierFlags.contains(.command)) }
	}
	override func rightMouseDown(with e: NSEvent) {
		let n = at(e), p = convert(e.locationInWindow, from: nil)
		MenuMaker.make { m in
			if n >= 0 { Menus.forMark(m, marks[n], owner) }
			m.line()
			m.add("New Folder") { [weak self] in self?.owner?.newFolder(Store.favorites) }
			m.add("Hide Favorites Bar") { [weak self] in self?.owner?.toggleFavorites() }
		}._popUp(under: NSRect(x: p.x, y: p.y, width: 1, height: 1), of: self)
	}
}

/// Finding words in the page.
@MainActor final class FindBar: Flipped, NSTextFieldDelegate {
	weak var owner: BrowserWindow?
	static let height: CGFloat = 38
	private let field = NSSearchField(frame: .zero)
	private lazy var before = Push("") { [weak self] in self?.next(false) }
	private lazy var after = Push("") { [weak self] in self?.next(true) }
	private lazy var done = Push("Done") { [weak self] in self?.owner?.endFind() }
	private var count = -1, at = 0
	var look = Look(edge: nil) { didSet { for b in [before, after, done] { b.look = look }; needsDisplay = true } }
	init(_ w: BrowserWindow) {
		owner = w
		super.init(frame: .zero)
		before.symbol = "chevron.left"; after.symbol = "chevron.right"; before.toolTip = "Previous"; after.toolTip = "Next"
		field.placeholderString = "Find on page"; field.delegate = self; field.target = self; field.action = Selector { [weak self] in self?.next(!NSEvent.modifierFlags.contains(.shift)) }
		for v in [field, before, after, done] as [NSView] { addSubview(v) }
	}
	required init?(coder: NSCoder) { return nil }
	var words: String { field.stringValue }
	override func layout() {
		let y = (frame.height - 26) / 2, w = done.wanted
		done.frame = NSRect(x: frame.width - w - 10, y: y, width: w, height: 26)
		field.frame = NSRect(x: done.frame.minX - 248, y: y - 1, width: 240, height: 28)
		after.frame = NSRect(x: field.frame.minX - 36, y: y, width: 28, height: 26); before.frame = NSRect(x: after.frame.minX - 32, y: y, width: 28, height: 26)
	}
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		if !words.isEmpty, count >= 0 { c.line(count == 0 ? "Not found" : count == 1 ? "1 match" : at > 0 ? "\(at) of \(count) matches" : "\(count) matches", .systemFont(ofSize: 12), look.dim, x: before.frame.minX - 12, middle: frame.height / 2, align: .right) }
	}
	func start() { window?._refresh(); DispatchQueue.main.async { [weak self] in if let self { self.window?._focus(self.field); DispatchQueue.main.async { _ = self.window?._edit("select all") } } }; if !words.isEmpty { owner?.current?.view?.find(words) } }
	func next(_ forward: Bool) { if !words.isEmpty { owner?.current?.view?.find(words, forward: forward, again: true) } }
	func found(_ n: Int, _ current: Int) { count = n; at = current; before.enabled = n > 1; after.enabled = n > 1; needsDisplay = true }
	func controlTextDidChange(_ n: Notification) { if words.isEmpty { count = -1; owner?.current?.view?.endFinding(); needsDisplay = true } else { owner?.current?.view?.find(words) } }
	func controlTextDidEndEditing(_ n: Notification) {}
}

/// Something that the person may want to know, with one button. It goes away by itself.
@MainActor final class Banner: Flipped {
	static let height: CGFloat = 34
	private(set) var text = ""
	private var button: Push?, cross: Push?
	private var number = 0
	var look = Look(edge: nil) { didSet { button?.look = look; cross?.look = look; needsDisplay = true } }
	func say(_ t: String, _ b: String, stays: Bool, gone: @escaping () -> Void, _ act: @escaping () -> Void) {
		text = t; number += 1
		for v in subviews { v.removeFromSuperview() }
		let end = { [weak self] in self?.text = ""; gone() }
		button = Push(b) { end(); act() }; cross = Push("") { end() }; cross!.symbol = "xmark"; button!.look = look; cross!.look = look
		addSubview(button!); addSubview(cross!)
		let mine = number
		if !stays { DispatchQueue.main.asyncAfter(deadline: .now() + 12) { [weak self] in if let self, self.number == mine, !self.text.isEmpty { end() } } }
		needsLayout = true; needsDisplay = true
	}
	override func layout() { guard let button, let cross else { return }; cross.frame = NSRect(x: frame.width - 34, y: 4, width: 24, height: 24); button.frame = NSRect(x: cross.frame.minX - button.wanted - 8, y: 4, width: button.wanted, height: 24) }
	override func draw(_ r: NSRect) { if let c = NSGraphicsContext.current?.cgContext, let button { c.line(text, .systemFont(ofSize: 12.5), look.ink, x: 16, middle: 16, width: button.frame.minX - 28) } }
}
