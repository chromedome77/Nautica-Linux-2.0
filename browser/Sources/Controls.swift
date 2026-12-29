// The parts that the window is made of, drawn as Safari 27 has them.
import AppKit
import CPacific

extension NSColor {
	convenience init(_ rgb: Int, _ a: CGFloat = 1) { self.init(srgbRed: CGFloat(rgb >> 16 & 255) / 255, green: CGFloat(rgb >> 8 & 255) / 255, blue: CGFloat(rgb & 255) / 255, alpha: a) }
	var components: [Double] { [Double(redComponent), Double(greenComponent), Double(blueComponent), Double(alphaComponent)] }
	var light: CGFloat { 0.299 * redComponent + 0.587 * greenComponent + 0.114 * blueComponent }
}
/// The colours of the upper part of a window. It takes the colour of the page's upper edge.
struct Look: Equatable {
	let bar: NSColor, isDark: Bool, ink: NSColor, dim: NSColor, faint: NSColor, capsule: NSColor, rim: NSColor, idle: NSColor, active: NSColor, over: NSColor, line: NSColor
	@MainActor init(edge: NSColor?) {
		let dark = NSApp._isDark, b = edge ?? (dark ? NSColor(0x1f1f21) : NSColor(0xffffff))
		bar = b; isDark = b.light < 0.55
		ink = isDark ? NSColor(0xffffff, 0.92) : NSColor(0x000000, 0.85)
		dim = isDark ? NSColor(0xffffff, 0.62) : NSColor(0x000000, 0.52)
		faint = isDark ? NSColor(0xffffff, 0.28) : NSColor(0x000000, 0.25)
		capsule = isDark ? NSColor(0xffffff, 0.13) : NSColor(0xffffff, b.light > 0.97 ? 1 : 0.62)
		rim = isDark ? NSColor(0xffffff, 0.12) : NSColor(0x000000, 0.1)
		idle = isDark ? NSColor(0xffffff, 0.1) : NSColor(0x000000, 0.09)
		active = isDark ? NSColor(0xffffff, 0.24) : NSColor(0xffffff)
		over = isDark ? NSColor(0xffffff, 0.12) : NSColor(0x000000, 0.06)
		line = isDark ? NSColor(0xffffff, 0.1) : NSColor(0x000000, 0.1)
	}
	static func == (a: Look, b: Look) -> Bool { a.bar.components == b.bar.components && a.isDark == b.isDark }
}
@MainActor extension CGContext {
	/// A pane of glass as the buttons of Safari lie on: nearly the colour of the bar, with a rim and a soft shadow.
	func pane(_ r: CGRect, _ radius: CGFloat, _ fill: NSColor, _ rim: NSColor, shadow: Bool) {
		if shadow { for n in [2.0, 1.0] { _fill(r.insetBy(dx: -n, dy: -n).offsetBy(dx: 0, dy: 1), NSColor(0, 0.018), radius: radius + n) } }
		let inner = r.insetBy(dx: 0.5, dy: 0.5)
		addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)); addPath(CGPath(roundedRect: inner, cornerWidth: radius - 0.5, cornerHeight: radius - 0.5, transform: nil))
		setFillColor(rim.cgColor); fillPath(using: .evenOdd)
		_fill(inner, fill, radius: radius - 0.5)
	}
	func symbol(_ name: String, in r: CGRect, size: CGFloat, _ c: NSColor) {
		if name == "square.and.arrow.up" { // the set of symbols has none
			let u = size / 17, x = r.midX, y = r.midY + 0.5 * u, w = 1.45 * u
			_line([CGPoint(x: x - 2.6 * u, y: y - 2.2 * u), CGPoint(x: x - 5.6 * u, y: y - 2.2 * u), CGPoint(x: x - 5.6 * u, y: y + 7 * u), CGPoint(x: x + 5.6 * u, y: y + 7 * u), CGPoint(x: x + 5.6 * u, y: y - 2.2 * u), CGPoint(x: x + 2.6 * u, y: y - 2.2 * u)], c, width: w, round: true)
			_line([CGPoint(x: x, y: y + 2.8 * u), CGPoint(x: x, y: y - 8 * u)], c, width: w, round: true)
			_line([CGPoint(x: x - 2.9 * u, y: y - 5.2 * u), CGPoint(x: x, y: y - 8.1 * u), CGPoint(x: x + 2.9 * u, y: y - 5.2 * u)], c, width: w, round: true)
			return
		}
		Symbols.of(name)?._draw(NSRect(x: r.midX - size / 2, y: r.midY - size / 2, width: size, height: size), c.components) }
	func picture(_ i: NSImage, in r: CGRect, radius: CGFloat = 0) {
		saveGState()
		if radius > 0 { addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)); clip() }
		i._draw(r, nil)
		restoreGState()
	}
	/// One line, with its middle at y.
	func line(_ s: String, _ f: NSFont, _ c: NSColor, x: CGFloat, middle y: CGFloat, width: CGFloat = 10000, align: NSTextAlignment = .left) { _text(s, f, c, x: x, baseline: y + f._drop, width: width, align: align) }
}
@MainActor enum Symbols {
	private static var all: [String: NSImage?] = [:]
	static func of(_ n: String) -> NSImage? { if let i = all[n] { return i }; let i = NSImage(systemSymbolName: n, accessibilityDescription: nil); all[n] = i; return i }
}
/// The picture of a site, or its letter on a colour when it has none.
@MainActor func drawIcon(_ c: CGContext, _ icon: NSImage?, _ name: String, _ r: CGRect, radius: CGFloat = 3) {
	if let icon { c.picture(icon, in: r, radius: radius); return }
	let letter = name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() }
	guard let letter else { c.symbol("globe", in: r, size: r.width, .secondaryLabelColor); return }
	let shades = [0x5b8def, 0xe8734a, 0x4caf7a, 0xb066d6, 0xd65c8a, 0x3aa6b9, 0xc99a2e, 0x7a869a], n = name.unicodeScalars.reduce(0) { ($0 &* 31 &+ Int($1.value)) & 0xffff }
	c._fill(r, NSColor(shades[n % shades.count]), radius: radius)
	c.line(letter, .systemFont(ofSize: r.height * 0.58, weight: .semibold), NSColor(0xffffff), x: r.midX, middle: r.midY, align: .center)
}

@MainActor class Flipped: NSView { override var isFlipped: Bool { true } }
extension CGContext {
	/// What lies over a page has to be readable over any page: a dark list over a white one too. So there is more colour in its glass.
	@MainActor func ground(_ r: NSRect, radius: CGFloat) { _fill(r, NSApp._isDark ? NSColor(0x29292b, 0.78) : NSColor(0xfafafa, 0.72), radius: radius) }
}

/// Several buttons in one capsule.
@MainActor final class Capsule: Flipped {
	struct Item {
		let symbol: String, tip: String, act: (Capsule, NSRect) -> Void
		var enabled = true, on = false, size: CGFloat = 17, width: CGFloat = 36, word = "", ring: Double?, more: ((Capsule, NSRect) -> Void)?
		@MainActor static let font = NSFont.systemFont(ofSize: 13, weight: .medium)
		/// With a word beside the symbol.
		@MainActor mutating func say(_ s: String) { word = s; width = size + Item.font._width(s) + 25 }
		init(_ symbol: String, _ tip: String, width: CGFloat = 36, size: CGFloat = 17, _ act: @escaping (Capsule, NSRect) -> Void) { self.symbol = symbol; self.tip = tip; self.act = act; self.width = width; self.size = size }
	}
	var items: [Item] = [] { didSet { needsDisplay = true } }
	var look = Look(edge: nil) { didSet { if look != oldValue { needsDisplay = true } } }
	var divided = false, bare = false
	private var over = -1, down = -1, held = false
	var wanted: CGFloat { items.reduce(0) { $0 + $1.width } }
	func place(_ n: Int) -> NSRect { NSRect(x: items[..<n].reduce(0) { $0 + $1.width }, y: 0, width: items[n].width, height: frame.height) }
	private func at(_ e: NSEvent) -> Int { let p = convert(e.locationInWindow, from: nil); return items.indices.first { place($0).contains(p) } ?? -1 }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext, !items.isEmpty else { return }
		let front = window?.isKeyWindow ?? true
		if !bare { c.pane(bounds, frame.height / 2, look.capsule, look.rim, shadow: !look.isDark) }
		for (n, i) in items.enumerated() {
			let p = place(n)
			if i.enabled, n == over || n == down || i.on { c._fill(p.insetBy(dx: 3, dy: 3), n == down ? look.faint : look.over, radius: (frame.height - 6) / 2) }
			if divided, n > 0 { c._fill(NSRect(x: p.minX - 0.25, y: frame.height / 2 - 8.5, width: 0.75, height: 17), look.faint) }
			if let ring = i.ring {
				let m = CGPoint(x: p.midX, y: p.midY + 11)
				c._fill(NSRect(x: m.x - 8, y: m.y - 1.5, width: 16, height: 3), look.faint, radius: 1.5)
				c._fill(NSRect(x: m.x - 8, y: m.y - 1.5, width: 16 * max(0.06, min(1, ring)), height: 3), .controlAccentColor, radius: 1.5)
			}
			let ink = i.enabled ? (front ? look.ink : look.dim) : look.faint
			if !i.word.isEmpty {
				c.symbol(i.symbol, in: NSRect(x: p.minX + 9, y: 0, width: i.size, height: p.height), size: i.size, ink)
				c.line(i.word, Item.font, look.dim, x: p.minX + 9 + i.size + 7, middle: p.midY); continue
			}
			c.symbol(i.symbol, in: i.ring == nil ? p : p.offsetBy(dx: 0, dy: -2.5), size: i.size, ink)

		}
	}
	private func tip() { toolTip = over >= 0 ? items[over].tip : nil; window?._help(toolTip) }
	override func mouseMoved(with e: NSEvent) { let n = at(e); if n != over { over = n; tip(); needsDisplay = true } }
	override func mouseEntered(with e: NSEvent) { mouseMoved(with: e) }
	override func mouseExited(with e: NSEvent) { over = -1; needsDisplay = true; window?._help(nil) }
	override func mouseDown(with e: NSEvent) {
		window?._help(nil) // no hint over what opens now
		down = at(e); if down < 0 || !items[down].enabled { down = -1; return }
		needsDisplay = true
		// Held down, the buttons for back and forward show where they can go.
		if items[down].more != nil { let n = down; held = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in if let self, self.down == n, self.items.indices.contains(n) { self.down = -1; self.needsDisplay = true; self.items[n].more?(self, self.place(n)) } } }
	}
	override func mouseUp(with e: NSEvent) { let n = down; down = -1; needsDisplay = true; if n >= 0, at(e) == n, items.indices.contains(n) { items[n].act(self, place(n)) } }
	override func rightMouseDown(with e: NSEvent) { let n = at(e); if n >= 0, items[n].enabled, let m = items[n].more { m(self, place(n)) } else { super.rightMouseDown(with: e) } }
	func open(_ m: NSMenu, _ r: NSRect) { m._popUp(under: r, of: self) }
}
extension NSWindow { func _help(_ s: String?) { if let h = _handle { pk_window_help(h, s) } } }

/// A round button with a word or a symbol, for bars.
@MainActor final class Push: Flipped {
	var title: String { didSet { needsDisplay = true } }
	var look: Look? { didSet { needsDisplay = true } }
	var enabled = true { didSet { needsDisplay = true } }
	var symbol = "", prominent = false, act: () -> Void
	private var over = false, down = false
	let font = NSFont.systemFont(ofSize: 12, weight: .medium)
	init(_ t: String, _ a: @escaping () -> Void) { title = t; act = a; super.init(frame: .zero) }
	required init?(coder: NSCoder) { return nil }
	var wanted: CGFloat { symbol.isEmpty ? font._width(title) + 24 : 28 }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		let l = look ?? Look(edge: .windowBackgroundColor)
		c._fill(bounds, prominent ? .controlAccentColor : down ? l.faint : over && enabled ? l.over : l.idle, radius: frame.height / 2)
		if symbol.isEmpty { c.line(title, font, prominent ? NSColor(0xffffff) : enabled ? l.ink : l.faint, x: frame.width / 2, middle: frame.height / 2, align: .center) } else { c.symbol(symbol, in: bounds, size: 13, enabled ? l.ink : l.faint) }
	}
	override func mouseEntered(with e: NSEvent) { over = true; needsDisplay = true }
	override func mouseExited(with e: NSEvent) { over = false; needsDisplay = true; window?._help(nil) }
	override func mouseDown(with e: NSEvent) { down = enabled; needsDisplay = true }
	override func mouseUp(with e: NSEvent) { let was = down; down = false; needsDisplay = true; if was, bounds.contains(convert(e.locationInWindow, from: nil)) { act() } }
}

/// Menus from a list, without a class for each.
@MainActor final class MenuMaker {
	let menu = NSMenu()
	@discardableResult func add(_ t: String, _ key: String = "", _ mask: NSEvent.ModifierFlags = .command, on: Bool? = nil, enabled: Bool = true, icon: NSImage? = nil, _ act: @escaping () -> Void) -> NSMenuItem {
		let i = NSMenuItem(title: t, action: Selector { act() }, keyEquivalent: key)
		i.keyEquivalentModifierMask = mask; i.isEnabled = enabled
		if let on { i.state = .on; i.state = on ? .on : .off }
		menu.addItem(i); return i
	}
	func line() { if let l = menu.items.last, !l.isSeparatorItem { menu.addItem(.separator()) } }
	func sub(_ t: String, _ fill: (MenuMaker) -> Void) { let m = MenuMaker(); fill(m); m.menu.title = t; let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.submenu = m.menu; menu.addItem(i) }
	static func make(_ fill: (MenuMaker) -> Void) -> NSMenu { let m = MenuMaker(); fill(m); return m.menu }
}
func cut(_ s: String, _ n: Int = 60) -> String { s.count > n ? s.prefix(n - 1).trimmingCharacters(in: .whitespaces) + "…" : s }
