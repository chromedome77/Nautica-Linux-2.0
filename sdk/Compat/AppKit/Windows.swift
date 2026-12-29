// NSWindow, NSApplication, menus, alerts and the pasteboard's neighbours.
import CPacific

public enum NSBackingStoreType: UInt, Sendable { case buffered = 2 }

@MainActor @preconcurrency open class NSWindow: NSResponder {
	public struct StyleMask: OptionSet, Sendable {
		public let rawValue: UInt
		public init(rawValue: UInt) { self.rawValue = rawValue }
		public static let borderless: StyleMask = [], titled = StyleMask(rawValue: 1), closable = StyleMask(rawValue: 2), miniaturizable = StyleMask(rawValue: 4), resizable = StyleMask(rawValue: 8), fullScreen = StyleMask(rawValue: 1 << 14), fullSizeContentView = StyleMask(rawValue: 1 << 15), nonactivatingPanel = StyleMask(rawValue: 1 << 7)
	}
	public struct Level: RawRepresentable, Hashable, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let normal = Level(rawValue: 0), floating = Level(rawValue: 3), screenSaver = Level(rawValue: 1000) }
	public internal(set) var _handle: OpaquePointer?
	open var styleMask: StyleMask { didSet { if let _handle, styleMask != oldValue { pk_window_resizable(_handle, styleMask.contains(.resizable)); _mayClose = styleMask.contains(.closable) } } }
	var _isAlert = false
	var _quietly = false // closed by the program, as a part of something else: the app goes on
	public var _mayClose = true, _asksToClose: (() -> Bool)?
	open var representedURL: URL?
	open var title = "" { didSet { if let _handle, titleVisibility == .visible { pk_window_title(_handle, title) } } }
	public enum TitleVisibility: Int, Sendable { case visible, hidden }
	/// What only a Mac's window server knows about. It is kept, so that a program reads back what it set.
	public var _more = _WindowMore()
	open weak var windowController: NSWindowController?
	open var canBecomeKey: Bool { true }
	open var canBecomeMain: Bool { true }
	open var level: Level = .normal { didSet { if let _handle { pk_window_above(_handle, level.rawValue > 0) } } }
	open var isReleasedWhenClosed = true
	open var isDocumentEdited = false { didSet { if let _handle { pk_window_edited(_handle, isDocumentEdited) } } }
	open var alphaValue: CGFloat = 1 { didSet { if let _handle { pk_window_opacity(_handle, Double(alphaValue)) } } }
	open var hasShadow = true { didSet { if let _handle, !hasShadow { pk_window_shadow(_handle, 0, 0, 0) } } }
	open var backgroundColor: NSColor? = .windowBackgroundColor
	open var isOpaque = true
	open var titleVisibility: TitleVisibility = .visible { didSet { if let _handle { pk_window_title(_handle, titleVisibility == .hidden ? "" : title) } } }
	open var titlebarAppearsTransparent = false, isMovableByWindowBackground = false
	open weak var delegate: NSWindowDelegate?
	open var contentMinSize = NSSize.zero { didSet { if let _handle { pk_window_minimum(_handle, Double(contentMinSize.width), Double(contentMinSize.height + _barHeight)) } } }
	open var minSize: NSSize { get { contentMinSize } set { contentMinSize = newValue } }
	private var size: NSSize
	open var contentView: NSView? { didSet {
		oldValue?._moved(to: nil); contentView?.frame = NSRect(origin: .zero, size: size)
		if let _frame { _frame.content = contentView } else { contentView?._moved(to: self) }
		contentView?._link(self); _refresh()
	} }
	/// Shown under the title, in a window with a toolbar.
	open var subtitle = "" { didSet { if subtitle != oldValue { _frame?.bar.needsLayout = true; _frame?.bar.needsDisplay = true } } }
	/// Set it before the window is shown. The title then shares one bar with the toolbar's items.
	open var toolbar: NSToolbar? { didSet {
		guard _handle == nil, let toolbar else { return }
		let f = _frame ?? _WindowFrame(size)
		f.bar.toolbar = toolbar; toolbar._bar = f.bar; f.content = contentView; _frame = f
		f._moved(to: self); f.nextResponder = self; contentView?._link(self)
	} }
	var _frame: _WindowFrame?
	/// Everything that PacificKit's canvas shows: the content, and above it the toolbar if there is one.
	var _root: NSView? { _frame ?? contentView }
	var _barHeight: CGFloat { _frame == nil ? 0 : _ToolbarView.height }
	private weak var hovered: NSView?
	private var unused = false
	private weak var typing: NSView?
	open var contentViewController: NSViewController? { didSet { if let v = contentViewController?.view { contentView = v } } }
	open private(set) var firstResponder: NSResponder?
	private var held: NSView?, pending = false, handlers: [Int64: (Int32, Double, String) -> Void] = [:], keep: Unmanaged<NSWindow>?
	public var _keys: ((NSEvent) -> Bool)?
	/// The style bits of a sheet or popover, which has another window under it.
	var _child: Int?
	weak var _dropView: NSView?

	public init(contentRect r: NSRect, styleMask: StyleMask, backing: NSBackingStoreType, defer: Bool) {
		self.styleMask = styleMask; size = r.size
		super.init()
		contentView = NSView(frame: NSRect(origin: .zero, size: r.size))
		contentView?._moved(to: self); contentView?._link(self)
	}
	public convenience init(contentViewController c: NSViewController) { self.init(contentRect: NSRect(origin: .zero, size: c.view.fittingSize), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false); contentViewController = c; contentView = c.view }

	open var frame: NSRect { NSRect(origin: .zero, size: size) } // a Wayland program can't know where its window is
	open var isVisible: Bool { _handle.map { pk_window_state($0) & 8 != 0 } ?? false }
	open var isKeyWindow: Bool { _handle.map { pk_window_state($0) & 1 != 0 } ?? false }
	open var isMainWindow: Bool { isKeyWindow }
	open var isZoomed: Bool { _handle.map { pk_window_state($0) & 2 != 0 } ?? false }
	open func setFrame(_ r: NSRect, display: Bool) { setContentSize(r.size) }
	open func setFrame(_ r: NSRect, display: Bool, animate: Bool) { setContentSize(r.size) }
	open func setContentSize(_ s: NSSize) { size = s; if let _handle { pk_window_resize(_handle, Double(s.width), Double(s.height + _barHeight)) } else { contentView?.frame.size = s } }
	open func center() {} // the compositor centres new windows
	private var saved = ""
	/// The window opens with the size that it had the last time under this name.
	@discardableResult open func setFrameAutosaveName(_ n: String) -> Bool {
		saved = "NSWindow Frame "+n
		if let s = UserDefaults.standard.string(forKey: saved)?.split(separator: " ").compactMap({ Double($0) }), s.count == 2, s[0] >= contentMinSize.width, s[1] >= contentMinSize.height { setContentSize(NSSize(width: s[0], height: s[1])) }
		return true
	}
	private func _saveSize() { if !saved.isEmpty, let _handle, pk_window_state(_handle) & 6 == 0 { UserDefaults.standard.set("\(Int(size.width)) \(Int(size.height))", forKey: saved) } }
	@discardableResult open func makeFirstResponder(_ r: NSResponder?) -> Bool { if firstResponder?.resignFirstResponder() == false { return false }; firstResponder = r; return r?.becomeFirstResponder() ?? true }

	private func open() {
		var e = pk_window_events()
		e.size = MemoryLayout<pk_window_events>.size
		func me(_ p: UnsafeMutableRawPointer?) -> NSWindow { Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue() }
		e.draw = { p, cr, w, h in let s = Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue(); s._root?._render(CGContext(_handle: cr!)) }
		e.pointer = { p, phase, button, x, y, clicks, mods in Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue().pointer(phase, button, CGPoint(x: x, y: y), Int(clicks), mods) }
		e.scroll = { p, x, y, dx, dy in Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue().scroll(CGPoint(x: x, y: y), dx, dy) }
		e.pinch = { p, phase, x, y, scale, turn in
			let s = Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue(), at = CGPoint(x: x, y: y)
			var v = s._root?._hit(at)
			while let n = v, n._pinched == nil { v = n.superview }
			guard let v else { return }
			let o = v._origin(); v._pinched?(phase, v._own(CGPoint(x: at.x - o.x, y: at.y - o.y)), CGFloat(scale), CGFloat(turn))
		}
		e.key = { p, key, text, mods in
			let s = Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue()
			var v = NSEvent(type: .keyDown); v.keyCode = UInt16(truncatingIfNeeded: key); v.modifierFlags = .init(pacific: mods); NSEvent.modifierFlags = v.modifierFlags
			let t = String(cString: text!); v.characters = key == 0xff0d || key == 0xff8d ? "\r" : key == 0xff1b ? "\u{1b}" : key == 0xff08 ? "\u{7f}" : key == 0xff09 || key == 0xfe20 ? "\t" : NSWindow._special[key] ?? t; v.charactersIgnoringModifiers = v.characters
			guard let seen = NSApplication.shared._seen(v, in: s) else { return true }
			v = seen
			// The order is Apple's: shortcuts of what is in the window, then the menus, then the key itself for the focused view.
			if !v.modifierFlags.isDisjoint(with: [.command, .control]), s.performKeyEquivalent(with: v) { return true }
			// Other keys with ⌃ are for the view: a terminal needs them.
			if v.modifierFlags.contains(.command) || (v.modifierFlags.contains(.control) && v.characters == "\t"), let h = s._handle, pk_window_shortcut(h) { return true }
			if s._keys?(v) == true { return true }
			if key == 0xff1b, let f = s.typing as? NSSearchField, f.window === s { f._cancel(); return true }
			guard let r = s.firstResponder else { return false }
			s.unused = false
			r.keyDown(with: v); return !s.unused
		}
		e.should_close = { p in let s = Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue(); return s._mayClose && (s._asksToClose?() ?? true) && (s.delegate?.windowShouldClose(s) ?? true) }
		e.closed = { p in Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue().closed() }
		e.changed = { p in Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue().changed() }
		e.control = { p, id, what, n, text in let s = Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue()
			if what == 5 { // a text field took the keyboard, or gave it back; letters are not for the view that had it before
				s.typing = n != 0 ? s.owners[id]?.view : nil
				if n != 0 { s.makeFirstResponder(nil) }
			}
			s.handlers[id]?(what, n, text.map { String(cString: $0) } ?? "")
		}
		e.drop = { p, phase, x, y, types, bytes, length in Unmanaged<NSWindow>.fromOpaque(p!).takeUnretainedValue()._dropped(phase, CGPoint(x: x, y: y), String(cString: types!), bytes.map { Data(bytes: $0, count: Int(length)) }) }
		keep = Unmanaged.passRetained(self)
		let style = (_child != nil ? UInt32(_child!) : _frame != nil ? UInt32(PK_TITLED | PK_UNIFIED) : styleMask.contains(.titled) ? UInt32(PK_TITLED) | (styleMask.contains(.fullSizeContentView) ? UInt32(PK_UNIFIED) : 0) : UInt32(PK_CLEAR)) | (styleMask.contains(.resizable) ? UInt32(PK_RESIZABLE) : 0) | (level.rawValue >= 1000 ? UInt32(PK_SCREEN) : level.rawValue > 0 ? UInt32(PK_PANEL) : 0)
		_handle = pk_window_new(titleVisibility == .hidden ? "" : title, Double(size.width), Double(size.height + _barHeight), style, &e, keep!.toOpaque())
		if contentMinSize != .zero { pk_window_minimum(_handle, Double(contentMinSize.width), Double(contentMinSize.height + _barHeight)) }
		if _frame != nil { pk_window_lights(_handle, _ToolbarView.lights.x, _ToolbarView.lights.y) }
		NSApplication.shared._windows.append(self)
		sync()
	}
	open override func performKeyEquivalent(with e: NSEvent) -> Bool { _root?.performKeyEquivalent(with: e) ?? false }
	open func makeKeyAndOrderFront(_ sender: Any?) { orderFront(sender) }
	/// Whether it was shown. A window behind others or in the Dock still counts.
	var _visible = false
	private func appear(_ show: () -> Void) { let new = !_visible; if new { _root?._appear(true, false) }; _visible = true; show(); if new { _root?._appear(true, true) } }
	private func vanish(_ hide: () -> Void) { let was = _visible; if was { _root?._appear(false, false) }; _visible = false; hide(); if was { _root?._appear(false, true) } }
	open func orderFront(_ sender: Any?) { NSApplication.shared._start(); if _handle == nil { open() }; appear { pk_window_show(_handle) } }
	public func _sheet(over parent: NSWindow) { _child = 0; open(); if let p = parent._handle { pk_window_child(_handle, p) }; appear { pk_window_show(_handle) } }
	func _modal(over parent: NSWindow?) { NSApplication.shared._start(); if _handle == nil { open(); if let p = parent?._handle { pk_window_child(_handle, p) } }; appear { pk_window_show(_handle) } }
	/// quiet: without a beak, and the keyboard stays where it is. It is as large as _pane says.
	public func _popover(over parent: NSWindow, _ r: CGRect, _ edge: Int32, quiet: Bool = false) { guard let p = parent._handle else { return }; _child = Int(quiet ? PK_POPOVER | PK_QUIET : PK_POPOVER); if quiet { _quietly = true }; open(); appear { pk_popover_show(_handle, p, Double(r.minX), Double(r.minY), Double(r.width), Double(r.height), edge) } }
	open func orderFrontRegardless() { orderFront(nil) }
	open func orderOut(_ sender: Any?) { if let _handle { vanish { pk_window_hide(_handle) } } }
	open func close() { if let _handle { pk_window_close(_handle) } }
	open func performClose(_ sender: Any?) { if delegate?.windowShouldClose(self) ?? true { close() } }
	open func miniaturize(_ sender: Any?) { if let _handle { _more.small = true; pk_window_minimize(_handle); let n = Notification(name: NSWindow.didMiniaturizeNotification, object: self); delegate?.windowDidMiniaturize(n); NotificationCenter.default.post(n) } }
	open func zoom(_ sender: Any?) { if let _handle { pk_window_zoom(_handle) } }
	open func toggleFullScreen(_ sender: Any?) { if let _handle { pk_window_full(_handle, pk_window_state(_handle) & 4 == 0) } }
	private func closed() {
		vanish { _handle = nil }; handlers = [:]
		let n = Notification(name: NSWindow.willCloseNotification, object: self)
		delegate?.windowWillClose(n); NotificationCenter.default.post(n)
		if _quietly { NSApplication.shared._windows.removeAll { $0 === self } } else { NSApplication.shared._closed(self) }
		keep?.release(); keep = nil
	}
	private var wasKey = false
	private func changed() {
		guard let _handle else { return }
		var w = 0.0, h = 0.0
		pk_window_size(_handle, &w, &h)
		let key = pk_window_state(_handle) & 1 != 0
		if key != wasKey {
			wasKey = key; _root?._stateChanged()
			let n = Notification(name: key ? NSWindow.didBecomeKeyNotification : NSWindow.didResignKeyNotification, object: self)
			if key { _more.small = false; delegate?.windowDidBecomeKey(n); delegate?.windowDidBecomeMain(n) } else { delegate?.windowDidResignKey(n); delegate?.windowDidResignMain(n) }
			NotificationCenter.default.post(n)
			if !key, _more.hidesOnDeactivate, NSApplication.shared.keyWindow == nil { orderOut(nil) }
			NSApplication.shared._front(key)
		}
		_frame?.bar.needsDisplay = true // its text is paler while another window is in front
		h -= Double(_barHeight)
		if w > 1, h > 1, CGSize(width: w, height: h) != contentView?.frame.size { size = CGSize(width: w, height: h); if let _frame { _frame.frame.size = CGSize(width: w, height: h + Double(_barHeight)) } else { contentView?.frame.size = size }; _saveSize(); delegate?.windowDidResize(Notification(name: Notification.Name("NSWindowDidResizeNotification"), object: self)) }
	}

	// ---- keeping PacificKit's window in step with the views
	public func _redraw() { if let _handle { pk_window_redraw(_handle) } }
	public func _refresh() {
		if pending || _handle == nil { return }
		pending = true
		DispatchQueue.main.async { [weak self] in self?.pending = false; self?.sync() }
	}
	/// The letters that a Mac has for keys without one.
	static let _special: [UInt32: String] = [0xff52: "\u{F700}", 0xff54: "\u{F701}", 0xff51: "\u{F702}", 0xff53: "\u{F703}", 0xff50: "\u{F729}", 0xff57: "\u{F72B}", 0xff55: "\u{F72C}", 0xff56: "\u{F72D}", 0xffff: "\u{F728}"]
	private var focusWanted: Int64?
	private func sync() {
		guard let _handle, let root = _root else { return }
		root.layoutSubtreeIfNeeded()
		var found: [(NSView, _NativeControl, CGPoint)] = [], wanted: Int64?
		root._collect(.zero, &found)
		handlers = [:]; owners = [:]
		pk_controls_begin(_handle)
		for (view, c, o) in found {
			// The same number for the same control, so that typing survives a new layout.
			var hash = Hasher(); hash.combine(ObjectIdentifier(view)); hash.combine(c.key); hash.combine(c.kind)
			let id = Int64(hash.finalize())
			handlers[id] = c.event; owners[id] = Owner(view: view)
			var items = c.items.map { UnsafePointer<CChar>(strdup($0)) }
			defer { for i in items { free(UnsafeMutablePointer(mutating: i)) } }
			c.symbol.withCString { symbol in c.title.withCString { title in c.text.withCString { text in c.placeholder.withCString { hint in (c.help ?? "").withCString { help in items.withUnsafeMutableBufferPointer { b in
				var p = pk_control()
				p.size = MemoryLayout<pk_control>.size; p.control = id; p.kind = c.kind
				p.x = Double(o.x + c.frame.minX); p.y = Double(o.y + c.frame.minY); p.width = Double(c.frame.width); p.height = Double(c.frame.height)
				p.title = title; p.text = text; p.placeholder = hint; p.help = c.help == nil ? nil : help
				p.value = c.value; p.least = c.least; p.most = c.most; p.step = c.step
				p.on = c.on; p.enabled = c.enabled; p.prominent = c.prominent; p.destructive = c.destructive; p.plain = c.plain
				p.items = UnsafePointer(b.baseAddress); p.count = Int64(b.count); p.chosen = Int64(c.chosen)
				if let k = c.clip { p.clip = (Double(o.x + k.minX), Double(o.y + k.minY), Double(k.width), Double(k.height)) }
				p.widget = c.widget; p.faded = c.faded
				p.scale = c.scale; p.pulldown = c.pulldown; p.bordered = c.bordered; p.symbol = c.symbol.isEmpty ? nil : symbol
				p.accessibility_hidden = c.accessibilityHidden
				(c.accessibilityLabel ?? "").withCString { name in
					(c.accessibilityHelp ?? "").withCString { detail in
						p.accessibility_label = c.accessibilityLabel == nil ? nil : name
						p.accessibility_hint = c.accessibilityHelp == nil ? nil : detail
						pk_controls_add(_handle, &p)
					}
				}
			} } } } } }
			if c.focus { wanted = id }
		}
		pk_controls_end(_handle)
		if let wanted, wanted != focusWanted { pk_control_focus(_handle, wanted) }
		focusWanted = wanted
		pk_window_redraw(_handle)
	}
	func _glass(_ v: NSView, _ palette: String) {
		guard let _handle else { return }
		var tint = [0.0, 0, 0, 0]
		pk_color(palette, &tint)
		let o = v._origin()
		pk_window_glass(_handle, Double(o.x), Double(o.y), Double(v.frame.width), Double(v.frame.height), 0, tint)
	}

	/// The glass of a quiet popover, with round corners. palette is a name such as "menu".
	public func _pane(_ r: CGRect, radius: CGFloat, _ palette: String = "menu") {
		guard let _handle else { return }
		var tint = [0.0, 0, 0, 0]
		pk_color(palette, &tint)
		pk_window_glass(_handle, Double(r.minX), Double(r.minY), Double(r.width), Double(r.height), Double(radius), tint)
	}

	private struct Owner { weak var view: NSView? }
	private var owners: [Int64: Owner] = [:]
	private func hover(_ v: NSView?, _ e: NSEvent) {
		if v === hovered { return }
		let old = hovered
		hovered = v
		old?.mouseExited(with: e); v?.mouseEntered(with: e)
		if let _handle, old?.toolTip != v?.toolTip { pk_window_help(_handle, v?.toolTip) }
	}
	/// "cut", "copy", "paste" or "select all" in the text field that has the keyboard. False if none has it.
	var _edits: Bool { typing != nil }
	public func _edit(_ what: String) -> Bool { _handle.map { pk_window_edit($0, what) } ?? false }
	/// Puts the keyboard into a text field.
	public func _focus(_ v: NSView) { if let _handle, let id = owners.first(where: { $0.value.view === v })?.key { pk_control_focus(_handle, id) } }
	open override func keyDown(with e: NSEvent) { unused = true } // nobody on the way here used it, so it may be a shortcut
	private func pointer(_ phase: Int32, _ button: Int32, _ p: CGPoint, _ clicks: Int, _ mods: UInt32) {
		guard let root = _root else { return }
		NSEvent.modifierFlags = .init(pacific: mods); NSEvent.mouseLocation = CGPoint(x: p.x, y: size.height + _barHeight - p.y)
		if phase == 0 { NSEvent.pressedMouseButtons = button == 3 ? 2 : 1 } else if phase == 2 { NSEvent.pressedMouseButtons = 0 }
		if phase >= 3 {
			let now = phase == 3 ? root._hit(p) : nil
			if let old = hovered, old !== now { old._hovered?(nil) }
			hover(now, NSEvent(type: .mouseMoved, locationInWindow: CGPoint(x: p.x, y: size.height + _barHeight - p.y)))
			if let now { let o = now._origin(); now._hovered?(now._own(CGPoint(x: p.x - o.x, y: p.y - o.y))) }
		}
		if phase == 0, let _handle { pk_window_help(_handle, nil) } // a click puts the note away
		if phase == 0 { held = root._hit(p); if let h = held, h.acceptsFirstResponder { makeFirstResponder(h) } }
		guard let v = phase == 3 ? root._hit(p) : held else { return }
		let o = v._origin()
		if let hook = v._pointer { if button != 3, phase <= 2 { hook(phase, v._own(CGPoint(x: p.x - o.x, y: p.y - o.y)), clicks) } }
		var e = NSEvent(type: button == 3 ? (phase == 0 ? .rightMouseDown : .rightMouseUp) : [.leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved, .mouseMoved][Int(phase)])
		e.locationInWindow = CGPoint(x: p.x, y: size.height + _barHeight - p.y); e.clickCount = clicks; e.modifierFlags = .init(pacific: mods); e.buttonNumber = button == 3 ? 1 : 0
		guard let seen = NSApplication.shared._seen(e, in: self) else { return }
		e = seen
		switch e.type {
		case .leftMouseDown: v.mouseDown(with: e)
		case .leftMouseDragged: v.mouseDragged(with: e)
		case .leftMouseUp: v.mouseUp(with: e)
		case .rightMouseDown: v.rightMouseDown(with: e)
		case .mouseMoved: v.mouseMoved(with: e)
		default: break
		}
		if phase == 2 { held = nil }
	}
	private func scroll(_ p: CGPoint, _ dx: Double, _ dy: Double) {
		var v = _root?._hit(p)
		while let s = v, s._scrolled == nil, !(s is NSScrollView) { v = s.superview }
		guard let v else { return }
		let o = v._origin()
		if let hook = v._scrolled { hook(v._own(CGPoint(x: p.x - o.x, y: p.y - o.y)), -dx, -dy); return }
		var e = NSEvent(type: .scrollWheel); e.locationInWindow = CGPoint(x: p.x, y: size.height + _barHeight - p.y); e.hasPreciseScrollingDeltas = dx != dx.rounded() || dy != dy.rounded(); e.scrollingDeltaX = -dx * 24; e.scrollingDeltaY = -dy * 24; e.deltaX = -dx; e.deltaY = -dy
		if let seen = NSApplication.shared._seen(e, in: self) { v.scrollWheel(with: seen) }
	}
	/// How long drawing and answering input took, for tests.
	public func _stats(reset: Bool = false) -> pk_frame_stats { var s = pk_frame_stats(); s.size = MemoryLayout<pk_frame_stats>.size; if let _handle { pk_window_stats(_handle, &s, reset) }; return s }
	public func _picture(_ path: String) -> Bool { _handle.map { pk_window_picture($0, path) } ?? false }
}
extension NSWindow { public static let didBecomeKeyNotification = Notification.Name("NSWindowDidBecomeKeyNotification"), didResignKeyNotification = Notification.Name("NSWindowDidResignKeyNotification"), didBecomeMainNotification = Notification.Name("NSWindowDidBecomeMainNotification"), didResignMainNotification = Notification.Name("NSWindowDidResignMainNotification"), didResizeNotification = Notification.Name("NSWindowDidResizeNotification"), didMoveNotification = Notification.Name("NSWindowDidMoveNotification"), willCloseNotification = Notification.Name("NSWindowWillCloseNotification"), didMiniaturizeNotification = Notification.Name("NSWindowDidMiniaturizeNotification"), didDeminiaturizeNotification = Notification.Name("NSWindowDidDeminiaturizeNotification"), didEnterFullScreenNotification = Notification.Name("NSWindowDidEnterFullScreenNotification"), didExitFullScreenNotification = Notification.Name("NSWindowDidExitFullScreenNotification"), didChangeOcclusionStateNotification = Notification.Name("NSWindowDidChangeOcclusionStateNotification"), didChangeScreenNotification = Notification.Name("NSWindowDidChangeScreenNotification") }
extension NSWindow { public func _mayResize(_ on: Bool) { if let _handle { pk_window_resizable(_handle, on) } } }
@MainActor @preconcurrency open class NSPanel: NSWindow {
	open var isFloatingPanel: Bool { get { level == .floating } set { level = newValue ? .floating : .normal } }
	open var becomesKeyOnlyIfNeeded = false, worksWhenModal = false
}

@MainActor @preconcurrency public protocol NSWindowDelegate: AnyObject { func windowShouldClose(_ sender: NSWindow) -> Bool; func windowWillClose(_ n: Notification); func windowDidResize(_ n: Notification); func windowDidBecomeKey(_ n: Notification); func windowDidResignKey(_ n: Notification); func windowDidBecomeMain(_ n: Notification); func windowDidResignMain(_ n: Notification); func windowDidMiniaturize(_ n: Notification); func windowDidEnterFullScreen(_ n: Notification); func windowDidExitFullScreen(_ n: Notification); func windowDidMove(_ n: Notification); func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize }
extension NSWindowDelegate { public func windowShouldClose(_ sender: NSWindow) -> Bool { true }; public func windowWillClose(_ n: Notification) {}; public func windowDidResize(_ n: Notification) {}; public func windowDidBecomeKey(_ n: Notification) {}; public func windowDidResignKey(_ n: Notification) {}; public func windowDidBecomeMain(_ n: Notification) {}; public func windowDidResignMain(_ n: Notification) {}; public func windowDidMiniaturize(_ n: Notification) {}; public func windowDidEnterFullScreen(_ n: Notification) {}; public func windowDidExitFullScreen(_ n: Notification) {}; public func windowDidMove(_ n: Notification) {}; public func windowWillResize(_ sender: NSWindow, to frameSize: NSSize) -> NSSize { frameSize } }

@MainActor @preconcurrency open class NSViewController: NSResponder {
	private var made: NSView?
	open var view: NSView {
		get { if made == nil { loadView(); viewDidLoad() }; return made! }
		set { let up: NSResponder? = newValue.nextResponder; made?._controller = nil; made = newValue; newValue._controller = self; newValue._link(up) }
	}
	open var title: String?
	open var preferredContentSize = NSSize.zero
	public init(nibName: String?, bundle: Bundle?) { super.init() }
	public override convenience init() { self.init(nibName: nil, bundle: nil) }
	public required init?(coder: NSCoder) { return nil }
	open func loadView() { view = NSView(frame: .zero) }
	weak var _parent: NSViewController?
	private var phase = 0 // 0 away, 1 about to appear, 2 there, 3 about to go
	func _appear(_ on: Bool, _ done: Bool) {
		if on, phase == 0 || phase == 1 && done { if phase == 0 { phase = 1; viewWillAppear() }; if done { phase = 2; viewDidAppear() } }
		if !on, phase == 2 || phase == 3 && done { if phase == 2 { phase = 3; viewWillDisappear() }; if done { phase = 0; viewDidDisappear() } }
	}
	open func viewDidLoad() {}
	open func viewWillAppear() {}
	open func viewDidAppear() {}
	open func viewWillDisappear() {}
	open func viewDidDisappear() {}
	open func viewWillLayout() {}
	open func viewDidLayout() {}
	open var children: [NSViewController] = []
	open var representedObject: Any?, identifier: NSUserInterfaceItemIdentifier?
	public internal(set) weak var presentingViewController: NSViewController?
	public internal(set) var presentedViewControllers: [NSViewController]?
	var _popover: NSPopover?
	public var isViewLoaded: Bool { made != nil }
	public func loadViewIfNeeded() { _ = view }
}

@MainActor @preconcurrency public protocol NSApplicationDelegate: AnyObject {
	func applicationWillFinishLaunching(_ n: Notification)
	func applicationDidFinishLaunching(_ n: Notification)
	func applicationWillTerminate(_ n: Notification)
	func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool
	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply
	func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
	func applicationDidBecomeActive(_ n: Notification)
	func applicationDidResignActive(_ n: Notification)
	func application(_ application: NSApplication, open urls: [URL])
	func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool
}
extension NSApplicationDelegate {
	public func applicationWillFinishLaunching(_ n: Notification) {}
	public func applicationDidFinishLaunching(_ n: Notification) {}
	public func applicationWillTerminate(_ n: Notification) {}
	public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
	public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply { .terminateNow }
	public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { true }
	public func applicationDidBecomeActive(_ n: Notification) {}
	public func applicationDidResignActive(_ n: Notification) {}
	public func application(_ application: NSApplication, open urls: [URL]) {}
	public func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}

// What Foundation's own run loop uses to run the main queue. Named here, they are found in a program with everything linked into it, too.
@_silgen_name("_dispatch_get_main_queue_handle_4CF") private func _mainQueueHandle() -> Int32
@_silgen_name("_dispatch_main_queue_callback_4CF") private func _mainQueueDrain(_ message: UnsafeMutableRawPointer?)

@MainActor @preconcurrency open class NSApplication: NSResponder {
	public enum ActivationPolicy: Int, Sendable { case regular, accessory, prohibited }
	nonisolated(unsafe) public static let shared = NSApplication()
	public static let didFinishLaunchingNotification = Notification.Name("NSApplicationDidFinishLaunchingNotification"), willTerminateNotification = Notification.Name("NSApplicationWillTerminateNotification")
	open weak var delegate: NSApplicationDelegate?
	public internal(set) var _windows: [NSWindow] = []
	open var windows: [NSWindow] { _windows }
	open var keyWindow: NSWindow? { _windows.first { $0.isKeyWindow } }
	open var mainWindow: NSWindow? { keyWindow ?? _windows.first }
	open var mainMenu: NSMenu? { didSet { if started { install() } } }
	/// SwiftUI apps end with their last window only if they ask for it, but an app without a window can't be reached here.
	public var _quitsWithLastWindow = true
	private var started = false
	/// Whether the desktop shows its dark look now.
	public var _isDark: Bool { _start(); return pk_dark() }
	/// nil follows the desktop.
	public var appearance: NSAppearance? { didSet { _start(); let n = appearance?.name; pk_appearance(n == nil ? 0 : n == .darkAqua || n == .vibrantDark ? 2 : 1) } }
	@discardableResult open func setActivationPolicy(_ p: ActivationPolicy) -> Bool { policy = p; return true }
	open func activate(ignoringOtherApps: Bool) {}
	open func activateIgnoringOtherApps(_ f: Bool) {}
	open func activate() {}

	func _start() {
		if started { return }
		started = true
		let name = appName
		var id = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.environment["PACIFIC_APP_ID"] ?? "local.swift.\(name.filter { $0.isLetter || $0.isNumber })"
		// Code that was opened without making an app of it has no launcher. By this name the desktop knows that it reads ⌘ itself.
		if !id.hasPrefix("local.swift."), Bundle.main.bundlePath.contains("/pacific-swift/apps/") { id = "local.swift." + id }
		pk_main_queue({ _mainQueueHandle() }, { _mainQueueDrain($0) })
		guard pk_start(id, name) else { FileHandle.standardError.write(Data("This app needs a graphical desktop.\n".utf8)); exit(1) }
		// Timers belong to Foundation's run loop. This runs those that are due and says when the next one is.
		pk_on_turn { let next = RunLoop.main.limitDate(forMode: .default); return next.map { $0 == .distantFuture ? -1 : max(0, $0.timeIntervalSinceNow) } ?? -1 }
		pk_on_appearance({ _ in for w in NSApplication.shared._windows { w._root?._appearanceChanged() } }, nil)
		install()
	}
	private var appName: String { (Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String) ?? ProcessInfo.processInfo.environment["PACIFIC_APP_NAME"] ?? ProcessInfo.processInfo.processName }
	/// The first menu always has the app's name, whatever the code calls it. Others go by the name of the menu, as on a Mac.
	private func install() { for (n, item) in (mainMenu?.items ?? []).enumerated() { if let m = item.submenu { m._install(n == 0 ? appName : m.title.isEmpty ? item.title : m.title) } } }
	open func run() {
		_start()
		let n = Notification(name: NSApplication.didFinishLaunchingNotification, object: self)
		delegate?.applicationWillFinishLaunching(n)
		delegate?.applicationDidFinishLaunching(n)
		NotificationCenter.default.post(n)
		isRunning = true
		pk_run()
	}
	open private(set) var isRunning = false, isHidden = false, currentEvent: NSEvent?
	open var windowsMenu: NSMenu?, servicesMenu: NSMenu?, helpMenu: NSMenu?, applicationIconImage: NSImage?, presentationOptions: PresentationOptions = []
	private var policy = ActivationPolicy.regular, answers: [ModalResponse?] = []
	public struct PresentationOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let autoHideDock = Self(rawValue: 1), hideDock = Self(rawValue: 2), autoHideMenuBar = Self(rawValue: 4), hideMenuBar = Self(rawValue: 8), fullScreen = Self(rawValue: 1024) }
	/// Programs that look at every key or click first. Without an event nothing else happens with it.
	var _monitors: [(id: Int, mask: NSEvent.EventTypeMask, call: (NSEvent) -> NSEvent?)] = []
	func _seen(_ e: NSEvent, in w: NSWindow) -> NSEvent? {
		var e = e; e._window = w; currentEvent = e
		for m in _monitors where m.mask.contains(NSEvent.EventTypeMask(type: e.type)) { guard let next = m.call(e) else { return nil }; e = next }
		return e
	}
	open func hide(_ sender: Any?) { if !isHidden { isHidden = true; for w in _windows { w.miniaturize(nil) } } }
	open func unhide(_ sender: Any?) { isHidden = false; for w in _windows { w.orderFront(nil) } }
	open func unhideWithoutActivation() { unhide(nil) }
	open func hideOtherApplications(_ sender: Any?) {}
	open func unhideAllApplications(_ sender: Any?) { unhide(sender) }
	open func deactivate() {}
	open func arrangeInFront(_ sender: Any?) { for w in _windows { w.orderFront(nil) } }
	open func miniaturizeAll(_ sender: Any?) { for w in _windows { w.miniaturize(nil) } }
	open func activationPolicy() -> ActivationPolicy { policy }
	/// Shows the window and waits until stopModal, or until the window is closed.
	open func runModal(for w: NSWindow) -> ModalResponse {
		_start(); answers.append(nil); let over = keyWindow ?? mainWindow
		if w._isAlert, let over { w._sheet(over: over) } else { w._modal(over: over) }
		while answers.last! == nil, w._handle != nil { pk_turn() }
		return answers.removeLast() ?? .abort
	}
	open func stopModal(withCode code: ModalResponse) { if !answers.isEmpty { answers[answers.count - 1] = code } }
	open func stopModal() { stopModal(withCode: .stop) }
	open func abortModal() { stopModal(withCode: .abort) }
	open func endSheet(_ sheet: NSWindow) { endSheet(sheet, returnCode: 0) }
	open func endSheet(_ sheet: NSWindow, returnCode: Int) { sheet.sheetParent?.endSheet(sheet, returnCode: ModalResponse(rawValue: returnCode)) }
	open func orderFrontStandardAboutPanel(_ sender: Any?) { orderFrontStandardAboutPanel(options: [:]) }
	open func orderFrontStandardAboutPanel(options o: [AboutPanelOptionKey: Any]) {
		func plist(_ k: String) -> String? { Bundle.main.object(forInfoDictionaryKey: k) as? String }
		let a = NSAlert()
		a.messageText = o[.applicationName] as? String ?? plist("CFBundleName") ?? ProcessInfo.processInfo.processName
		a.informativeText = [(o[.applicationVersion] as? String ?? plist("CFBundleShortVersionString")).map { "Version \($0)" }, (o[.credits] as? NSAttributedString)?.string, o[.init(rawValue: "Copyright")] as? String ?? plist("NSHumanReadableCopyright")].compactMap { $0 }.joined(separator: "\n")
		_ = a.runModal()
	}
	public struct AboutPanelOptionKey: RawRepresentable, Hashable, Sendable { public let rawValue: String; public init(rawValue: String) { self.rawValue = rawValue }; public static let applicationName = Self(rawValue: "ApplicationName"), applicationVersion = Self(rawValue: "ApplicationVersion"), version = Self(rawValue: "Version"), credits = Self(rawValue: "Credits"), applicationIcon = Self(rawValue: "ApplicationIcon") }
	public enum RequestUserAttentionType: UInt, Sendable { case criticalRequest = 0, informationalRequest = 10 }
	@discardableResult open func requestUserAttention(_ t: RequestUserAttentionType) -> Int { _start(); if !isActive { pk_sound_bell() }; return 1 }
	open func cancelUserAttentionRequest(_ n: Int) {}
	open private(set) lazy var dockTile = NSDockTile()
	open func finishLaunching() { _start() }
	open private(set) var isActive = false
	public static let didBecomeActiveNotification = Notification.Name("NSApplicationDidBecomeActiveNotification"), didResignActiveNotification = Notification.Name("NSApplicationDidResignActiveNotification")
	/// One of its windows came to the front, or left it. Between two windows of the app it stays active.
	func _front(_ key: Bool) {
		DispatchQueue.main.async { [self] in
			let now = keyWindow != nil
			if now == isActive { return }
			isActive = now
			let n = Notification(name: now ? NSApplication.didBecomeActiveNotification : NSApplication.didResignActiveNotification, object: self)
			if now { delegate?.applicationDidBecomeActive(n) } else { delegate?.applicationDidResignActive(n) }
			NotificationCenter.default.post(n)
		}
	}
	public enum TerminateReply: UInt, Sendable { case terminateCancel, terminateNow, terminateLater }
	/// SwiftUI's own windows: whether the app may end, and what takes files and links.
	public var _asksToQuit: (() -> Bool)?, _opens: (([URL]) -> Void)?
	open func reply(toApplicationShouldTerminate yes: Bool) { if yes { end() } }
	open func terminate(_ sender: Any?) {
		if delegate?.applicationShouldTerminate(self) ?? .terminateNow == .terminateNow, _asksToQuit?() ?? true { end() }
	}
	private func end() {
		let n = Notification(name: NSApplication.willTerminateNotification, object: self)
		delegate?.applicationWillTerminate(n)
		NotificationCenter.default.post(n)
		exit(0)
	}
	/// Without a target, whoever has such a method gets it: the view with the keyboard and what it lies in, then the window, the app and its delegate.
	@discardableResult open func sendAction(_ a: Selector, to target: Any?, from sender: Any?) -> Bool {
		if let target { return a.call(target as AnyObject, sender) }
		let w = keyWindow ?? mainWindow
		if let w, w._edits, a.call(_FieldEditor.shared, sender) { return true }
		var r = w?.firstResponder ?? w?.contentView
		while let one = r { if a.call(one, sender) { return true }; r = one.nextResponder }
		for one in [w, w?.delegate, self, delegate] as [AnyObject?] { if let one, a.call(one, sender) { return true } }
		return false
	}
	open func stop(_ sender: Any?) { pk_quit() }
	func _closed(_ w: NSWindow) {
		_windows.removeAll { $0 === w }
		if _windows.isEmpty, delegate?.applicationShouldTerminateAfterLastWindowClosed(self) ?? false || _quitsWithLastWindow { terminate(nil) }
	}
}
nonisolated(unsafe) public let NSApp: NSApplication! = NSApplication.shared
public func NSApplicationMain(_ argc: Int32, _ argv: UnsafeMutablePointer<UnsafeMutablePointer<CChar>?>) -> Int32 { NSApplication.shared.run(); return 0 }

@MainActor @preconcurrency open class NSMenuItem: NSObject {
	open var title: String { didSet { if title != oldValue { menu?._changed() } } }
	open var action: Selector?, keyEquivalent: String, tag = 0, representedObject: Any?
	open var submenu: NSMenu? { didSet { submenu?.supermenu = menu; menu?._changed() } }
	open var isEnabled = true { didSet { if isEnabled != oldValue { menu?._changed() } } }
	open var isHidden = false { didSet { if isHidden != oldValue { menu?._changed() } } }
	open weak var target: AnyObject?
	public internal(set) weak var menu: NSMenu?
	open var state: NSButton.StateValue = .off { didSet { if state != oldValue { marked = true; menu?._changed() } } }
	var marked = false // it had a check mark once, so it keeps the room for one
	open var keyEquivalentModifierMask: NSEvent.ModifierFlags = .command
	public let isSeparatorItem: Bool
	public init(title: String, action: Selector?, keyEquivalent: String) { self.title = title; self.action = action; self.keyEquivalent = keyEquivalent; isSeparatorItem = false }
	public override convenience init() { self.init(title: "", action: nil, keyEquivalent: "") }
	open var image: NSImage? { didSet { menu?._changed() } }
	open var attributedTitle: NSAttributedString? { didSet { if let t = attributedTitle { title = t.string } } }
	open var view: NSView?, isAlternate = false, indentationLevel = 0, toolTip: String?, allowsKeyEquivalentWhenHidden = false, badge: NSMenuItemBadge?
	open var hasSubmenu: Bool { submenu != nil }
	open var parent: NSMenuItem? { menu?.supermenu?.items.first { $0.submenu === menu } }
	public static func sectionHeader(title: String) -> NSMenuItem { let i = NSMenuItem(title: title, action: nil, keyEquivalent: ""); i.isEnabled = false; return i }
	private init(line: Bool) { title = "-"; action = nil; keyEquivalent = ""; isSeparatorItem = line }
	public static func separator() -> NSMenuItem { NSMenuItem(line: true) }
	var keys: String {
		if keyEquivalent.isEmpty { return "" }
		let m = keyEquivalentModifierMask
		return (m.contains(.command) ? "cmd+" : "") + (m.contains(.control) ? "ctrl+" : "") + (m.contains(.option) ? "opt+" : "") + (m.contains(.shift) || keyEquivalent != keyEquivalent.lowercased() ? "shift+" : "") + keyEquivalent.lowercased()
	}
}
@MainActor @preconcurrency open class NSMenu: NSObject {
	open var title: String
	open var items: [NSMenuItem] = [] { didSet { for i in items { i.menu = self; i.submenu?.supermenu = self }; _changed() } }
	open weak var delegate: NSMenuDelegate?
	open var autoenablesItems = true, minimumWidth: CGFloat = 0, font: NSFont?, showsStateColumn = true
	open var numberOfItems: Int { items.count }
	open var highlightedItem: NSMenuItem? { nil }
	open func insertItem(_ i: NSMenuItem, at n: Int) { items.insert(i, at: min(max(0, n), items.count)) }
	@discardableResult open func insertItem(withTitle t: String, action: Selector?, keyEquivalent k: String, at n: Int) -> NSMenuItem { let i = NSMenuItem(title: t, action: action, keyEquivalent: k); insertItem(i, at: n); return i }
	open func removeItem(_ i: NSMenuItem) { items.removeAll { $0 === i } }
	open func removeItem(at n: Int) { items.remove(at: n) }
	open func item(at n: Int) -> NSMenuItem? { items.indices.contains(n) ? items[n] : nil }
	open func index(of i: NSMenuItem) -> Int { items.firstIndex { $0 === i } ?? -1 }
	open func indexOfItem(withTag t: Int) -> Int { items.firstIndex { $0.tag == t } ?? -1 }
	open func indexOfItem(withTitle t: String) -> Int { items.firstIndex { $0.title == t } ?? -1 }
	open func indexOfItem(withSubmenu m: NSMenu?) -> Int { items.firstIndex { $0.submenu === m } ?? -1 }
	open func update() { _ready(); _changed() }
	open func cancelTracking() {}
	open func performActionForItem(at n: Int) { if let i = item(at: n), let a = i.action { _ = NSApplication.shared.sendAction(a, to: i.target, from: i) } }
	/// Before it shows: the delegate fills it, and whoever gets the action says whether it is possible now.
	func _ready() {
		delegate?.menuNeedsUpdate(self); delegate?.menuWillOpen(self)
		for i in items { if autoenablesItems, i.action != nil { for t in [i.target, NSApplication.shared.keyWindow?.firstResponder, NSApplication.shared.keyWindow?.delegate, NSApplication.shared.delegate] as [AnyObject?] { if let v = t as? NSMenuItemValidation { i.isEnabled = v.validateMenuItem(i); break } } }; i.submenu?._ready() }
	}
	/// Opens it as a context menu. Only under the pointer or in a view, because a program can't place things on the screen here.
	@discardableResult open func popUp(positioning i: NSMenuItem?, at p: NSPoint, in v: NSView?) -> Bool {
		if let v { _popUp(under: NSRect(x: p.x, y: p.y, width: 1, height: 1), of: v) } else if let h = NSApplication.shared.keyWindow?._handle { _ready(); _rows { rows, count, list in pk_menu_under(h, rows, count, 0, 0, 0, 0, _Chosen.call, list) } }
		return true
	}
	weak var supermenu: NSMenu?
	var shown: String?, pending = false // its name in the menu bar
	public init(title: String = "") { self.title = title }
	public override convenience init() { self.init(title: "") }
	open func addItem(_ i: NSMenuItem) { items.append(i) }
	@discardableResult open func addItem(withTitle t: String, action: Selector?, keyEquivalent k: String) -> NSMenuItem { let i = NSMenuItem(title: t, action: action, keyEquivalent: k); addItem(i); return i }
	open func item(withTag t: Int) -> NSMenuItem? { items.first { $0.tag == t } }
	open func item(withTitle t: String) -> NSMenuItem? { items.first { $0.title == t } }
	open func setSubmenu(_ m: NSMenu?, for i: NSMenuItem) { i.submenu = m }
	open func removeAllItems() { for i in items { i.menu = nil }; items = [] }
	/// The menu bar shows a copy, so a change is sent there once, after everything that belongs to it.
	func _changed() {
		if let s = supermenu, shown == nil { s._changed(); return }
		if shown == nil || pending { return }
		pending = true
		DispatchQueue.main.async { [self] in pending = false; if let shown { _install(shown) } }
	}
	/// Every row in order, and how deep it is.
	func _flat(_ depth: Int32 = 0) -> [(NSMenuItem, Int32)] { items.filter { !$0.isHidden }.flatMap { i in [(i, depth)] + (i.submenu?._flat(depth + 1) ?? []) } }
	func _rows(_ body: (UnsafePointer<pk_menu_row>, Int64, UnsafeMutableRawPointer) -> Void) {
		let all = _flat()
		var rows = all.map { i, depth in pk_menu_row(title: strdup(i.title), keys: strdup(i.keys), depth: depth, state: i.state == .on ? 2 : i.marked ? 1 : 0, enabled: i.isEnabled && (i.submenu != nil || i.action != nil)) }
		defer { for r in rows { free(UnsafeMutablePointer(mutating: r.title)); free(UnsafeMutablePointer(mutating: r.keys)) } }
		let list = _Chosen(all.map(\.0))
		rows.withUnsafeMutableBufferPointer { b in if let p = b.baseAddress { body(p, Int64(b.count), Unmanaged.passRetained(list).toOpaque()) } }
	}
	final class _Chosen { let items: [NSMenuItem]; init(_ i: [NSMenuItem]) { items = i }
		static let call: @convention(c) (UnsafeMutableRawPointer?, Int64) -> Void = { p, n in let l = Unmanaged<_Chosen>.fromOpaque(p!).takeUnretainedValue(); if l.items.indices.contains(Int(n)) { let i = l.items[Int(n)]; if let a = i.action { _ = NSApplication.shared.sendAction(a, to: i.target, from: i) } } }
	}
	private var kept: UnsafeMutableRawPointer?
	func _install(_ title: String) {
		shown = title
		_rows { rows, count, list in
			pk_live_menu(title, rows, count, _Chosen.call, list)
			if let kept { Unmanaged<_Chosen>.fromOpaque(kept).release() }
			kept = list
		}
	}
	open class func popUpContextMenu(_ m: NSMenu, with e: NSEvent, for v: NSView) {
		guard let h = v.window?._handle else { return }
		m._ready()
		m._rows { rows, count, list in pk_menu_under(h, rows, count, 0, 0, 0, 0, _Chosen.call, list) }
	}
	/// Opens the menu under a part of a view.
	open func _popUp(under r: NSRect, of v: NSView) {
		guard let h = v.window?._handle else { return }
		_ready()
		let o = v._origin(), top = v.isFlipped ? r.minY : v.frame.height - r.maxY
		_rows { rows, count, list in pk_menu_under(h, rows, count, Double(o.x + r.minX), Double(o.y + top), Double(r.width), Double(r.height), _Chosen.call, list) }
	}
}

@MainActor @preconcurrency open class NSAlert: NSObject {
	public enum Style: UInt, Sendable { case warning, informational, critical }
	open var messageText = "", informativeText = "", alertStyle: Style = .warning
	open private(set) var buttons: [NSButton] = []
	open var accessoryView: NSView?, icon: NSImage?, showsSuppressionButton = false, showsHelp = false, helpAnchor: String?
	open private(set) lazy var suppressionButton: NSButton? = NSButton(checkboxWithTitle: "Do not show this message again", target: nil, action: nil)
	open private(set) lazy var window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: true)
	public override init() { super.init() }
	public convenience init(error: Error) { self.init(); messageText = error.localizedDescription; informativeText = (error as? LocalizedError)?.recoverySuggestion ?? "" }
	@discardableResult open func addButton(withTitle t: String) -> NSButton { let b = NSButton(frame: .zero); b.title = t; if buttons.isEmpty { b.keyEquivalent = "\r" }; b.tag = 1000 + buttons.count; buttons.append(b); return b }
	open func layout() {}
	open func beginSheetModal(for w: NSWindow, completionHandler done: ((NSApplication.ModalResponse) -> Void)? = nil) { DispatchQueue.main.async { [self] in let r = runModal(); done?(r) } }
	open func beginSheetModal(for w: NSWindow) async -> NSApplication.ModalResponse { await withCheckedContinuation { c in beginSheetModal(for: w) { c.resume(returning: $0) } } }
	open func runModal() -> NSApplication.ModalResponse {
		NSApplication.shared._start()
		if accessoryView != nil || showsSuppressionButton { return _own() }
		let names = buttons.isEmpty ? ["OK"] : buttons.map(\.title) // the first is the default, which PacificKit puts last
		var c = names.reversed().map { UnsafePointer<CChar>(strdup($0)) }
		defer { for p in c { free(UnsafeMutablePointer(mutating: p)) } }
		let n = pk_ask(NSApp.keyWindow?._handle, messageText, informativeText, &c, Int64(c.count))
		return NSApplication.ModalResponse(rawValue: n < 0 ? 1000 + names.count - 1 : 1000 + names.count - 1 - Int(n))
	}
}
extension NSApplication {
	public struct ModalResponse: RawRepresentable, Hashable, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }
		public static let alertFirstButtonReturn = ModalResponse(rawValue: 1000), alertSecondButtonReturn = ModalResponse(rawValue: 1001), alertThirdButtonReturn = ModalResponse(rawValue: 1002), OK = ModalResponse(rawValue: 1), cancel = ModalResponse(rawValue: 0), stop = ModalResponse(rawValue: -1000), abort = ModalResponse(rawValue: -1001), `continue` = ModalResponse(rawValue: -1002) }
}
open class NSWorkspace: NSObject {
	nonisolated(unsafe) public static let shared = NSWorkspace()
	@discardableResult open func open(_ u: URL) -> Bool { NSApplication.shared._start(); pk_open_url(u.absoluteString); return true }
}

public struct NSMenuItemBadge: Sendable { public let stringValue: String?, itemCount: Int; public init(string: String) { stringValue = string; itemCount = 0 }; public init(count: Int) { stringValue = nil; itemCount = count } }
@MainActor @preconcurrency public protocol NSMenuDelegate: AnyObject { func menuNeedsUpdate(_ menu: NSMenu); func menuWillOpen(_ menu: NSMenu); func menuDidClose(_ menu: NSMenu); func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) }
extension NSMenuDelegate { public func menuNeedsUpdate(_ menu: NSMenu) {}; public func menuWillOpen(_ menu: NSMenu) {}; public func menuDidClose(_ menu: NSMenu) {}; public func menu(_ menu: NSMenu, willHighlight item: NSMenuItem?) {} }
@MainActor @preconcurrency public protocol NSMenuItemValidation: AnyObject { func validateMenuItem(_ menuItem: NSMenuItem) -> Bool }
