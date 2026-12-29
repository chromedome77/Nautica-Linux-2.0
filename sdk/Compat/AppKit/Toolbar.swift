// NSToolbar, NSSegmentedControl and NSSearchField. A window with a toolbar has one bar for its lights, its title and the items.
import CPacific

// ---------------------------------------------------------------- items
@MainActor @preconcurrency open class NSToolbarItem: NSObject {
	public struct Identifier: RawRepresentable, Hashable, ExpressibleByStringLiteral, Sendable {
		public let rawValue: String
		public init(rawValue: String) { self.rawValue = rawValue }
		public init(_ s: String) { rawValue = s }
		public init(stringLiteral s: String) { rawValue = s }
		public static let flexibleSpace = Identifier("NSToolbarFlexibleSpaceItem"), space = Identifier("NSToolbarSpaceItem")
	}
	public let itemIdentifier: Identifier
	open var label = "", paletteLabel = ""
	open var toolTip: String? { didSet { button?.toolTip = toolTip } }
	open var image: NSImage? { didSet { button?.needsDisplay = true } }
	open var isEnabled = true { didSet { if isEnabled != oldValue { button?.needsDisplay = true; (view as? NSControl)?.isEnabled = isEnabled } } }
	open var isBordered = false
	open weak var target: AnyObject?
	open var action: Selector?
	open var view: NSView?
	var button: _ToolbarButton?
	public init(itemIdentifier i: Identifier) { itemIdentifier = i }
	/// What stands for it in the bar.
	func _view() -> NSView? {
		if let view { return view }
		if itemIdentifier == .flexibleSpace || itemIdentifier == .space { return nil }
		if button == nil { button = _ToolbarButton(self); button?.toolTip = toolTip }
		return button
	}
	func press(_ from: NSView) { if isEnabled, let action { _ = NSApplication.shared.sendAction(action, to: target, from: self) } }
	var width: CGFloat { view.map { max($0.intrinsicContentSize.width, $0.frame.width) } ?? 30 }
}
@MainActor @preconcurrency open class NSMenuToolbarItem: NSToolbarItem {
	open var menu = NSMenu(), showsIndicator = true
	override var width: CGFloat { showsIndicator ? 46 : 30 }
	override func press(_ from: NSView) { if isEnabled { menu._popUp(under: from.bounds, of: from) } }
}
/// The menu » with the buttons for which the window is too narrow.
final class _Overflow: NSToolbarItem {
	var items: [NSToolbarItem] = []
	override func press(_ from: NSView) {
		if items.count == 1, let m = items[0] as? NSMenuToolbarItem { m.press(from); return }
		let menu = NSMenu()
		for i in items {
			let row = NSMenuItem(title: i.label.isEmpty ? i.toolTip ?? "" : i.label, action: Selector { i.press(from) }, keyEquivalent: "")
			row.isEnabled = i.isEnabled
			if let m = i as? NSMenuToolbarItem { row.submenu = m.menu }
			menu.addItem(row)
		}
		menu._popUp(under: from.bounds, of: from)
	}
}
/// A magnifier that turns into a field when it is clicked, or a field all the time when there is room.
@MainActor @preconcurrency open class NSSearchToolbarItem: NSToolbarItem {
	open var searchField = NSSearchField(frame: NSRect(x: 0, y: 0, width: 200, height: 28))
	open var preferredWidthForSearchField: CGFloat = 280, resignsFirstResponderWithCancel = true
	public internal(set) var _open = false
	weak var bar: _ToolbarView?
	public override init(itemIdentifier i: Identifier) {
		super.init(itemIdentifier: i)
		label = "Search"; image = NSImage(systemSymbolName: "magnifyingglass", accessibilityDescription: "Search")
		searchField._ended = { [weak self] in self?.endSearchInteraction() }
	}
	open func beginSearchInteraction() {
		if !_open { _open = true; bar?.place() }
		// The field is there after the next layout.
		DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [weak self] in if let f = self?.searchField { f.window?._focus(f) } }
	}
	open func endSearchInteraction() { if _open, searchField.stringValue.isEmpty { _open = false; bar?.place() } }
	override func press(_ from: NSView) { if isEnabled { beginSearchInteraction() } }
	override func _view() -> NSView? { if button == nil { button = _ToolbarButton(self); button?.toolTip = toolTip ?? "Search" }; return button }
}

@MainActor @preconcurrency public protocol NSToolbarDelegate: AnyObject {
	func toolbar(_ t: NSToolbar, itemForItemIdentifier i: NSToolbarItem.Identifier, willBeInsertedIntoToolbar f: Bool) -> NSToolbarItem?
	func toolbarDefaultItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier]
	func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier]
}
extension NSToolbarDelegate { public func toolbarAllowedItemIdentifiers(_ t: NSToolbar) -> [NSToolbarItem.Identifier] { toolbarDefaultItemIdentifiers(t) } }
@MainActor @preconcurrency open class NSToolbar: NSObject {
	public let identifier: String
	open weak var delegate: NSToolbarDelegate? { didSet { load() } }
	open private(set) var items: [NSToolbarItem] = []
	/// This item stands in the middle of the window as long as it fits there.
	open var centeredItemIdentifiers: Set<NSToolbarItem.Identifier> = [] { didSet { _bar?.place() } }
	weak var _bar: _ToolbarView? { didSet { _bar?.fill() } }
	public init(identifier: String) { self.identifier = identifier }
	private func load() {
		items = delegate?.toolbarDefaultItemIdentifiers(self).compactMap { $0 == .flexibleSpace || $0 == .space ? NSToolbarItem(itemIdentifier: $0) : delegate?.toolbar(self, itemForItemIdentifier: $0, willBeInsertedIntoToolbar: true) } ?? []
		_bar?.fill()
	}
}

// ---------------------------------------------------------------- the bar
/// The whole area of a window with a toolbar.
final class _WindowFrame: NSView {
	let bar = _ToolbarView(frame: .zero)
	var content: NSView? { didSet { oldValue?.removeFromSuperview(); if let content { addSubview(content); layout() } } }
	override var isFlipped: Bool { true }
	init(_ s: NSSize) { super.init(frame: NSRect(x: 0, y: 0, width: s.width, height: s.height + _ToolbarView.height)); addSubview(bar) }
	required init?(coder: NSCoder) { return nil }
	override func layout() {
		bar.frame = NSRect(x: 0, y: 0, width: frame.width, height: _ToolbarView.height)
		content?.frame = NSRect(x: 0, y: _ToolbarView.height, width: frame.width, height: max(0, frame.height - _ToolbarView.height))
	}
}
final class _ToolbarView: NSView {
	/// Measured on a Mac: the bar has 52 points, the lights are in its middle, and the title begins at 90.
	static let height: CGFloat = 52, lights = CGPoint(x: 18, y: 16.5)
	weak var toolbar: NSToolbar?
	override var isFlipped: Bool { true }
	private var room: CGFloat = 0 // for the title
	private let name = NSFont.systemFont(ofSize: 13, weight: .semibold), small = NSFont.systemFont(ofSize: 11)

	func fill() {
		for v in subviews { v.removeFromSuperview() }
		for i in toolbar?.items ?? [] { if let v = i._view() { addSubview(v) }; if let s = i as? NSSearchToolbarItem { s.bar = self; addSubview(s.searchField); s.searchField.isHidden = true } }
		place()
	}
	func place() { needsLayout = true; needsDisplay = true }
	override func layout() {
		guard let items = toolbar?.items, let window else { return }
		let text = max(name._width(window.title), small._width(window.subtitle)), search = items.compactMap { $0 as? NSSearchToolbarItem }.first
		let middle = items.firstIndex { toolbar!.centeredItemIdentifiers.contains($0.itemIdentifier) }
		let before = items[..<(middle ?? items.firstIndex { $0.itemIdentifier == .flexibleSpace } ?? items.count)].filter { $0._view() != nil && !($0 is NSSearchToolbarItem) }
		let after = items[(middle.map { $0 + 1 } ?? before.count)...].filter { $0._view() != nil && !($0 is NSSearchToolbarItem) }
		let full = frame.width - 13
		var places: [(NSView, CGFloat, CGFloat)] = [], away = 0 // a view moves once, to where it stays; so many are in the menu »
		func put(_ v: NSView, _ x: CGFloat, _ w: CGFloat) { places.append((v, x, w)) }
		enum Room { case wide, narrow, close }
		func lay(_ r: Room) -> CGFloat {
			places = []
			let shown = before.dropLast(away), gap: CGFloat = r == .close ? 4 : 8.5
			var x: CGFloat = 90 + (r == .close ? text + 12 : max(text + 12.5, 160.5))
			room = x - 90 - 8
			for i in shown { put(i._view()!, x, i.width); x += i.width + gap }
			if !shown.isEmpty { x -= gap }
			if let middle, let v = items[middle]._view() {
				let w = r == .wide ? items[middle].width : (v as? NSSegmentedControl)?._least ?? items[middle].width
				x = max(x + (r == .wide ? 20 : r == .narrow ? 8 : 16), r == .wide ? (frame.width - w) / 2 : 0)
				put(v, x, w); x += w
			}
			for i in after { x += 8.5; put(i._view()!, x, i.width); x += i.width }
			return x
		}
		// With room for everything first. Then the tabs get narrow, and the last buttons go into a menu, as on a Mac.
		var r = Room.wide, end = lay(r)
		let always = search.map { full - end >= $0.preferredWidthForSearchField + 60 } ?? false, open = search?._open == true || always, wish = search?.preferredWidthForSearchField ?? 0
		func fits() -> Bool { open ? full - end - 17 >= (r == .close ? 120 : wish) : end <= frame.width - (search == nil ? 13 : 62) - (away > 0 ? 34 : 0) }
		if !fits() { r = open ? .close : .narrow; end = lay(r) }
		while !fits(), away < before.count { away += 1; end = lay(r) }
		if let search, let button = search._view() {
			let field = search.searchField
			button.isHidden = open; field.isHidden = !open
			if open { let w = min(wish, full - end - 17); put(field, full - w, w) } else { put(button, frame.width - 42.5, 30) }
		}
		overflow.items = Array(before.suffix(away))
		let arrows = overflow._view()!
		if away > 0 { if arrows.superview == nil { addSubview(arrows) }; put(arrows, open ? end + 1 : frame.width - 74, 30) }
		arrows.isHidden = away == 0 || open
		for (n, i) in before.enumerated() { i._view()!.isHidden = n >= before.count - away }
		for (v, x, w) in places { let f = NSRect(x: x, y: v is _ToolbarButton ? 11 : 11.5, width: w, height: 28); if v.frame != f { v.frame = f } }
	}
	private let overflow = _Overflow(itemIdentifier: "overflow")
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext, let window else { return }
		c._fill(bounds, .controlBackgroundColor)
		c._fill(NSRect(x: 0, y: frame.height - 0.5, width: frame.width, height: 0.5), ._barLine)
		let front = window.isKeyWindow, one = window.subtitle.isEmpty
		c._text(window.title, name, front ? .pair(0x363636, 0xf2f2f5) : .tertiaryLabelColor, x: 90, baseline: one ? 26 + name._drop : 23.5, width: room)
		if !one { c._text(window.subtitle, small, front ? .pair(0x696969, 0xa3a3ac) : .tertiaryLabelColor, x: 90, baseline: 37.7, width: room) }
	}
	// The bar moves the window, and a double click zooms it.
	private var down = CGPoint.zero
	override func mouseDown(with e: NSEvent) { down = e.locationInWindow; if e.clickCount == 2 { window?.zoom(nil) } }
	override func mouseDragged(with e: NSEvent) { if abs(e.locationInWindow.x - down.x) + abs(e.locationInWindow.y - down.y) > 3, let h = window?._handle { pk_window_drag(h) } }
}
final class _ToolbarButton: NSView {
	unowned let item: NSToolbarItem
	private var over = false, pressed = false
	init(_ i: NSToolbarItem) { item = i; super.init(frame: .zero) }
	required init?(coder: NSCoder) { return nil }
	override var isFlipped: Bool { true }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		if item.isEnabled, over || pressed { c._fill(bounds, NSColor.labelColor.withAlphaComponent(pressed ? 0.12 : 0.06), radius: 6) }
		let ink = item.isEnabled && window?.isKeyWindow ?? true ? NSColor.pair(0x5b5b5b, 0xc4c4ca) : .pair(0xaeaeae, 0x6c6c74), t = ink.make(), list = item as? NSMenuToolbarItem
		let x: CGFloat = list == nil ? frame.width / 2 : 17.5, side: CGFloat = item is NSSearchToolbarItem ? 20.8 : 19.6 // the drawing itself is then 16.5 wide, as on a Mac
		if item is _Overflow { let y = frame.height / 2; for d: CGFloat in [-6, 0.5] { c._line([CGPoint(x: x + d, y: y - 4.75), CGPoint(x: x + d + 5, y: y), CGPoint(x: x + d, y: y + 4.75)], ink, width: 1.4, round: true) } }
		item.image?._draw(NSRect(x: x - side / 2, y: frame.height / 2 - side / 2, width: side, height: side), [Double(t.0), Double(t.1), Double(t.2), Double(t.3)])
		if list?.showsIndicator == true { let y = frame.height / 2; c._line([CGPoint(x: 34.25, y: y - 1.7), CGPoint(x: 37.5, y: y + 1.7), CGPoint(x: 40.75, y: y - 1.7)], ink, width: 1.5, round: true) }
	}
	override func mouseEntered(with e: NSEvent) { over = true; needsDisplay = true }
	override func mouseExited(with e: NSEvent) { over = false; needsDisplay = true }
	override func mouseDown(with e: NSEvent) { pressed = item.isEnabled; needsDisplay = true; if item is NSMenuToolbarItem { pressed = false; item.press(self) } }
	override func mouseDragged(with e: NSEvent) { let now = item.isEnabled && bounds.contains(convert(e.locationInWindow, from: nil)); if now != pressed, !(item is NSMenuToolbarItem) { pressed = now; needsDisplay = true } }
	override func mouseUp(with e: NSEvent) { if pressed { pressed = false; needsDisplay = true; item.press(self) } }
}

// ---------------------------------------------------------------- tabs in a row
@MainActor @preconcurrency open class NSSegmentedControl: NSControl {
	public enum SwitchTracking: UInt, Sendable { case selectOne, selectAny, momentary }
	public enum Distribution: Int, Sendable { case fit, fill, fillEqually, fillProportionally }
	private var labels: [String] = [], widths: [CGFloat] = [], tips: [String?] = [], down = -1
	open var segmentDistribution = Distribution.fillEqually { didSet { needsDisplay = true } }
	open var selectedSegment = -1 { didSet { if selectedSegment != oldValue { needsDisplay = true } } }
	open var segmentCount: Int { get { labels.count } set { while labels.count < newValue { labels.append(""); widths.append(0); tips.append(nil) }; labels.removeLast(labels.count - newValue); widths.removeLast(widths.count - newValue); tips.removeLast(tips.count - newValue) } }
	public convenience init(labels: [String], trackingMode: SwitchTracking, target: Any?, action: Selector?) {
		self.init(frame: .zero); segmentCount = labels.count; self.labels = labels; self.target = target as AnyObject?; self.action = action; sizeToFit()
	}
	open override var isFlipped: Bool { true }
	open func setLabel(_ l: String, forSegment n: Int) { labels[n] = l; needsDisplay = true }
	open func label(forSegment n: Int) -> String? { labels.indices.contains(n) ? labels[n] : nil }
	open func setWidth(_ w: CGFloat, forSegment n: Int) { widths[n] = w; needsDisplay = true }
	open func setToolTip(_ t: String?, forSegment n: Int) { tips[n] = t }
	private func text(_ n: Int) -> CGFloat { (font ?? .systemFont(ofSize: 13))._width(labels[n]) }
	private var widest: CGFloat { labels.indices.map { widths[$0] > 0 ? widths[$0] : text($0) + 14 }.max() ?? 0 }
	/// As narrow as it can be without cutting a label.
	var _least: CGFloat { labels.indices.map { text($0) + 11 }.reduce(0, +) }
	open override var intrinsicContentSize: NSSize { NSSize(width: segmentDistribution == .fillEqually ? widest * CGFloat(labels.count) : labels.indices.map { max(widths[$0], text($0) + 20) }.reduce(0, +), height: 28) }
	private func edges() -> [CGFloat] {
		let natural = labels.indices.map { text($0) + 11 }, equal = segmentDistribution == .fillEqually && frame.width >= (natural.max() ?? 0) * CGFloat(labels.count)
		let more = (frame.width - natural.reduce(0, +)) / CGFloat(max(1, labels.count))
		var x: CGFloat = 0, out: [CGFloat] = [0]
		for n in labels.indices { x += equal ? frame.width / CGFloat(labels.count) : natural[n] + more; out.append(x) }
		return out
	}
	/// Where a segment is, in this view.
	open func _rect(_ n: Int) -> NSRect { let e = edges(); return NSRect(x: e[n], y: 0, width: e[n + 1] - e[n], height: frame.height) }
	open override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext, !labels.isEmpty else { return }
		let e = edges(), f = font ?? .systemFont(ofSize: 13), radius: CGFloat = 6, line = NSColor.pair(0xf0f0f0, 0x3a3a3f), front = window?.isKeyWindow ?? true
		c.setStrokeColor(line.cgColor); c.setLineWidth(1)
		c.addPath(CGPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius, cornerHeight: radius, transform: nil)); c.strokePath()
		for n in labels.indices {
			let chosen = n == selectedSegment || n == down
			if chosen { // a rounded shape with a faint edge
				let shape = CGPath(roundedRect: NSRect(x: e[n], y: 0, width: e[n + 1] - e[n], height: frame.height).insetBy(dx: 0.5, dy: 0.5), cornerWidth: radius, cornerHeight: radius, transform: nil)
				c.setFillColor((n == down && n != selectedSegment ? NSColor.labelColor.withAlphaComponent(0.08) : .pair(0xf1f1f1, 0x4b4b51)).cgColor); c.addPath(shape); c.fillPath()
				c.setStrokeColor(NSColor.pair(0xeaeaea, 0x57575e).cgColor); c.setLineWidth(1); c.addPath(shape); c.strokePath()
			} else if n > 0, n - 1 != selectedSegment, n - 1 != down { c._fill(NSRect(x: e[n] - 0.5, y: 4, width: 1, height: frame.height - 8.5), line) }
			let ink: NSColor = !isEnabled || !front ? .pair(0xa0a0a0, 0x74747c) : n == selectedSegment ? .pair(0x343434, 0xf5f5f7) : .pair(0x5f5f5f, 0xc4c4ca)
			c._text(labels[n], f, ink, x: (e[n] + e[n + 1]) / 2, baseline: frame.height / 2 + f._drop, width: e[n + 1] - e[n] - 4, align: .center)
		}
	}
	private func segment(_ e: NSEvent) -> Int { let p = convert(e.locationInWindow, from: nil), x = edges(); return bounds.contains(p) ? labels.indices.first { p.x >= x[$0] && p.x < x[$0 + 1] } ?? -1 : -1 }
	open override func mouseDown(with e: NSEvent) { if isEnabled { down = segment(e); needsDisplay = true } }
	open override func mouseDragged(with e: NSEvent) { if down >= 0 { let n = segment(e); if n >= 0, n != down { down = n; needsDisplay = true } } }
	open override func mouseUp(with e: NSEvent) { let n = down; down = -1; needsDisplay = true; if n >= 0, segment(e) == n { if n != selectedSegment { selectedSegment = n; _fire() } } }
}

// ---------------------------------------------------------------- searching
@MainActor @preconcurrency open class NSSearchField: NSTextField {
	open var sendsSearchStringImmediately = true, sendsWholeSearchString = false
	var _ended: () -> Void = {}
	open override var intrinsicContentSize: NSSize { NSSize(width: 200, height: _natural(8, "").height) }
	func _cancel() { if stringValue.isEmpty { window?.makeFirstResponder(nil) } else { stringValue = ""; changed() }; _ended() }
	private func changed() { delegate?.controlTextDidChange(Notification(name: Notification.Name("NSControlTextDidChangeNotification"), object: self)); _fire() }
	override func _native() -> _NativeControl? {
		var c = _NativeControl(key: 0, kind: 8, frame: bounds)
		c.text = stringValue; c.placeholder = placeholderString ?? "Search"; c.enabled = isEnabled; c.help = toolTip
		c.event = { [weak self] what, n, text in
			guard let self else { return }
			if what == 1, text != self.stringValue { self.stringValue = text; self.changed() }
			if what == 5, n == 0 { self._ended() } // the keyboard went elsewhere; an empty field closes
		}
		return c
	}
}
