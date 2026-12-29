// NSResponder, NSView and the controls. A window draws its views in one pass; controls are PacificKit's own.
import CPacific

/// Stands for #selector. The build step turns "#selector(Thing.method(_:))" into "Selector(Thing.method(_:))".
public struct Selector {
	/// Whether the object has such a method, which was then called.
	let call: (AnyObject?, Any?) -> Bool, name: String
	public init<T: AnyObject, A>(_ method: @escaping (T) -> (A) -> Void) { name = ""; call = { t, sender in if let t = t as? T, let a = sender as? A { method(t)(a); return true }; return false } }
	public init<T: AnyObject>(_ method: @escaping (T) -> () -> Void) { name = ""; call = { t, _ in if let t = t as? T { method(t)(); return true }; return false } }
	@_disfavoredOverload public init<A>(_ method: @escaping (A) -> Void) { name = ""; call = { _, sender in if let a = sender as? A { method(a); return true }; return false } }
	@_disfavoredOverload public init(_ method: @escaping () -> Void) { name = ""; call = { _, _ in method(); return true } }
	/// By name, only what every app has in its menus is known.
	public init(_ name: String) {
		self.name = name
		let known: [String: (NSText) -> Void] = ["undo:": { $0.undo(nil) }, "redo:": { $0.redo(nil) }, "cut:": { $0.cut(nil) }, "copy:": { $0.copy(nil) }, "paste:": { $0.paste(nil) }, "selectAll:": { $0.selectAll(nil) }, "delete:": { $0.delete(nil) }]
		call = { t, sender in
			if let t = t as? NSText, let f = known[name] { f(t); return true }
			switch (t, name) {
			case (let w as NSWindow, "performClose:"): w.performClose(sender)
			case (let w as NSWindow, "performMiniaturize:"), (let w as NSWindow, "miniaturize:"): w.miniaturize(sender)
			case (let w as NSWindow, "performZoom:"), (let w as NSWindow, "zoom:"): w.zoom(sender)
			case (let w as NSWindow, "toggleFullScreen:"): w.toggleFullScreen(sender)
			case (let a as NSApplication, "terminate:"): a.terminate(sender)
			default: return false
			}
			return true
		}
	}
}

public struct NSEvent: Sendable {
	public struct ModifierFlags: OptionSet, Sendable {
		public let rawValue: UInt
		public init(rawValue: UInt) { self.rawValue = rawValue }
		public static let shift = ModifierFlags(rawValue: 1 << 17), control = ModifierFlags(rawValue: 1 << 18), option = ModifierFlags(rawValue: 1 << 19), command = ModifierFlags(rawValue: 1 << 20), capsLock = ModifierFlags(rawValue: 1 << 16), numericPad = ModifierFlags(rawValue: 1 << 21), help = ModifierFlags(rawValue: 1 << 22), function = ModifierFlags(rawValue: 1 << 23), deviceIndependentFlagsMask = ModifierFlags(rawValue: 0xffff0000)
		init(pacific m: UInt32) { self = []; if m & 1 != 0 { insert(.shift) }; if m & 2 != 0 { insert(.control) }; if m & 4 != 0 { insert(.option) }; if m & 8 != 0 { insert(.command) } }
	}
	public enum EventType: UInt, Sendable { case leftMouseDown = 1, leftMouseUp, rightMouseDown, rightMouseUp, mouseMoved, leftMouseDragged, rightMouseDragged, mouseEntered, mouseExited, keyDown, keyUp, flagsChanged, scrollWheel = 22, otherMouseDown = 25, otherMouseUp, otherMouseDragged, magnify = 30, swipe }
	public struct EventTypeMask: OptionSet, Sendable { public let rawValue: UInt64; public init(rawValue: UInt64) { self.rawValue = rawValue }; public init(type: EventType) { rawValue = 1 << UInt64(type.rawValue) }
		public static let leftMouseDown = Self(type: .leftMouseDown), leftMouseUp = Self(type: .leftMouseUp), rightMouseDown = Self(type: .rightMouseDown), rightMouseUp = Self(type: .rightMouseUp), mouseMoved = Self(type: .mouseMoved), leftMouseDragged = Self(type: .leftMouseDragged), rightMouseDragged = Self(type: .rightMouseDragged), mouseEntered = Self(type: .mouseEntered), mouseExited = Self(type: .mouseExited)
		public static let keyDown = Self(type: .keyDown), keyUp = Self(type: .keyUp), flagsChanged = Self(type: .flagsChanged), scrollWheel = Self(type: .scrollWheel), otherMouseDown = Self(type: .otherMouseDown), otherMouseUp = Self(type: .otherMouseUp), magnify = Self(type: .magnify), swipe = Self(type: .swipe), any = Self(rawValue: .max) }
	/// Sees the events of this program's own windows before they do. Without a result, the event ends there.
	public static func addLocalMonitorForEvents(matching m: EventTypeMask, handler: @escaping (NSEvent) -> NSEvent?) -> Any? { number += 1; NSApplication.shared._monitors.append((number, m, handler)); return number }
	/// Other programs' keys and clicks stay private on this desktop, so this never calls.
	public static func addGlobalMonitorForEvents(matching m: EventTypeMask, handler: @escaping (NSEvent) -> Void) -> Any? { number += 1; return number }
	public static func removeMonitor(_ m: Any) { if let m = m as? Int { NSApplication.shared._monitors.removeAll { $0.id == m } } }
	nonisolated(unsafe) private static var number = 0
	public nonisolated(unsafe) internal(set) static var mouseLocation = NSPoint.zero, pressedMouseButtons = 0
	weak nonisolated(unsafe) var _window: NSWindow?
	public var window: NSWindow? { _window }
	public var isARepeat = false, pressure: Float = 1
	public var type: EventType
	public var locationInWindow = NSPoint.zero
	public var modifierFlags: ModifierFlags = []
	/// What is held down right now, as far as this program saw it.
	public nonisolated(unsafe) static var modifierFlags: ModifierFlags = []
	public var clickCount = 0, buttonNumber = 0, keyCode: UInt16 = 0
	public var characters: String?, charactersIgnoringModifiers: String?
	public var scrollingDeltaX: CGFloat = 0, scrollingDeltaY: CGFloat = 0, deltaX: CGFloat = 0, deltaY: CGFloat = 0
	public var hasPreciseScrollingDeltas = false
	public var timestamp = ProcessInfo.processInfo.systemUptime
}

@MainActor @preconcurrency open class NSResponder: NSObject {
	open weak var nextResponder: NSResponder? // only points: a window holds its views, not the other way round
	open var acceptsFirstResponder: Bool { false }
	public override init() { super.init() }
	open func mouseDown(with e: NSEvent) { nextResponder?.mouseDown(with: e) }
	open func mouseDragged(with e: NSEvent) { nextResponder?.mouseDragged(with: e) }
	open func mouseUp(with e: NSEvent) { nextResponder?.mouseUp(with: e) }
	open func mouseMoved(with e: NSEvent) { nextResponder?.mouseMoved(with: e) }
	open func rightMouseDown(with e: NSEvent) { nextResponder?.rightMouseDown(with: e) }
	/// The pointer came over this view, or left it. Only the view under the pointer is told.
	open func mouseEntered(with e: NSEvent) {}
	open func mouseExited(with e: NSEvent) {}
	open func scrollWheel(with e: NSEvent) { nextResponder?.scrollWheel(with: e) }
	open func keyDown(with e: NSEvent) { nextResponder?.keyDown(with: e) }
	/// A shortcut that some view in the window may want before the menus are asked.
	open func performKeyEquivalent(with e: NSEvent) -> Bool { false }
	open func becomeFirstResponder() -> Bool { true }
	open func resignFirstResponder() -> Bool { true }
}

/// What a view gives PacificKit to show a control. Frames are in the view's own coordinates.
public struct _NativeControl {
	public var key: Int, kind: Int32, frame: CGRect
	public var accessibilityLabel: String?, accessibilityHelp: String?
	public var accessibilityHidden = false
	public var title = "", text = "", placeholder = "", help: String?
	public var value = 0.0, least = 0.0, most = 1.0, step = 0.0
	public var on = false, enabled = true, prominent = false, plain = false, destructive = false
	public var items: [String] = [], chosen = 0
	public var symbol = "", scale: Int32 = 0, pulldown = false, bordered = false
	/// The part of the view that it may show in.
	public var clip: CGRect?
	/// 1 can't be seen.
	public var faded = 0.0
	/// A widget of your own, for kind 9.
	public var widget: UnsafeMutableRawPointer?
	/// true takes the keyboard, once it changes to true
	public var focus = false
	public var event: (Int32, Double, String) -> Void = { _, _, _ in }
	public init(key: Int, kind: Int32, frame: CGRect) { self.key = key; self.kind = kind; self.frame = frame }
}

@MainActor @preconcurrency open class NSView: NSResponder {
	public struct AutoresizingMask: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }
		public static let minXMargin = AutoresizingMask(rawValue: 1), width = AutoresizingMask(rawValue: 2), maxXMargin = AutoresizingMask(rawValue: 4), minYMargin = AutoresizingMask(rawValue: 8), height = AutoresizingMask(rawValue: 16), maxYMargin = AutoresizingMask(rawValue: 32) }
	public static let noIntrinsicMetric: CGFloat = -1
	open var frame: NSRect { didSet { if frame.size != oldValue.size { _resized(oldValue.size) }; if frame != oldValue { window?._refresh() } } }
	open var bounds: NSRect { NSRect(origin: .zero, size: frame.size) }
	public internal(set) weak var superview: NSView?
	public private(set) var subviews: [NSView] = []
	weak var _window: NSWindow?
	open var window: NSWindow? { _window }
	open var isHidden = false { didSet { if isHidden != oldValue { window?._refresh() } } }
	open var alphaValue: CGFloat = 1 { didSet { needsDisplay = true } }
	/// The desktop changed between light and dark.
	/// The window came to the front or left it.
	open func _stateChanged() { for v in subviews { v._stateChanged() } }
	open func _appearanceChanged() { needsDisplay = true; needsLayout = true; for v in subviews { v._appearanceChanged() } }
	open var toolTip: String?, identifier: NSUserInterfaceItemIdentifier?, tag = 0
	open var focusRingType: NSFocusRingType = .default
	/// What the right mouse button opens.
	open var menu: NSMenu?
	open func menu(for e: NSEvent) -> NSMenu? { menu }
	open override func rightMouseDown(with e: NSEvent) { if let m = menu(for: e) { NSMenu.popUpContextMenu(m, with: e, for: self) } else { super.rightMouseDown(with: e) } }
	open var autoresizingMask: AutoresizingMask = []
	open var translatesAutoresizingMaskIntoConstraints = true
	open var wantsLayer = false
	open var needsDisplay = true { didSet { if needsDisplay { window?._redraw() } } }
	open var needsLayout = false { didSet { if needsLayout { window?._refresh() } } }
	open var isFlipped: Bool { false }
	open var isOpaque: Bool { false }
	open var intrinsicContentSize: NSSize { NSSize(width: NSView.noIntrinsicMetric, height: NSView.noIntrinsicMetric) }
	open var fittingSize: NSSize { let i = intrinsicContentSize; return NSSize(width: max(i.width, 0), height: max(i.height, 0)) }
	/// What SwiftUI's host and the AppKit controls put here. Order is tab order.
	public var _controls: [_NativeControl] = [] { didSet { window?._refresh() } }
	public var _pointer: ((Int32, CGPoint, Int) -> Void)?
	public var _scrolled: ((CGPoint, CGFloat, CGFloat) -> Void)?
	/// Two fingers on a touchpad: 0 begin, 1 change, 2 end; how far apart they are, and how far they turned in radians.
	public var _pinched: ((Int32, CGPoint, CGFloat, CGFloat) -> Void)?
	/// Something is dragged over it (0: true if it may be dropped here), left it (1) or was dropped (2: true if it was used). 3 only asks whether it would be taken.
	public var _dropping: ((Int32, CGPoint, [NSItemProvider]) -> Bool)?
	var _takes: [NSPasteboard.PasteboardType] = [], _session: _Dragged?
	open func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation { [] }
	open func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation { (sender as? _Dragged)?.operation ?? [] }
	open func draggingExited(_ sender: (any NSDraggingInfo)?) {}
	open func draggingEnded(_ sender: any NSDraggingInfo) {}
	open func prepareForDragOperation(_ sender: any NSDraggingInfo) -> Bool { true }
	open func performDragOperation(_ sender: any NSDraggingInfo) -> Bool { false }
	open func concludeDragOperation(_ sender: (any NSDraggingInfo)?) {}
	/// Called with nil when the pointer leaves the window.
	public var _hovered: ((CGPoint?) -> Void)?

	/// The first view starts the graphics, also long before `run`: many apps make their buttons as properties of the delegate.
	public init(frame: NSRect) { NSApplication.shared._start(); self.frame = frame; super.init() }
	public override convenience init() { self.init(frame: .zero) }
	public required init?(coder: NSCoder) { return nil }

	open func setFrameSize(_ s: NSSize) { frame.size = s }
	open func setFrameOrigin(_ p: NSPoint) { frame.origin = p }
	var settingSize = false
	private func _resized(_ old: NSSize) {
		for v in subviews {
			var f = v.frame
			let dw = frame.width - old.width, dh = frame.height - old.height, m = v.autoresizingMask
			if m.contains(.width) { f.size.width += dw } else if m.contains(.minXMargin) { f.origin.x += m.contains(.maxXMargin) ? dw / 2 : dw }
			if m.contains(.height) { f.size.height += dh } else if m.contains(isFlipped ? .minYMargin : .minYMargin) { f.origin.y += m.contains(.maxYMargin) ? dh / 2 : dh }
			if f != v.frame { v.frame = f }
		}
		if !settingSize { settingSize = true; setFrameSize(frame.size); settingSize = false }
		needsLayout = true
	}
	open func addSubview(_ v: NSView) {
		v.removeFromSuperview()
		v.superview = self; v._link(self)
		subviews.append(v)
		v._moved(to: _window)
		window?._refresh()
	}
	open func removeFromSuperview() {
		_hostAccessibility(nil, hint: nil, hidden: false)
		guard let s = superview else { return }
		s.subviews.removeAll { $0 === self }
		superview = nil; _link(nil)
		let w = _window
		_moved(to: nil)
		w?._refresh()
	}
	func _moved(to w: NSWindow?) {
		_window = w; for v in subviews { v._moved(to: w) }; viewDidMoveToWindow()
		if let c = _controller { let on = w?._visible == true; c._appear(on, false); c._appear(on, true) }
	}
	weak var _controller: NSViewController?
	/// Events go from a view to its controller, and from there to what holds the view.
	func _link(_ up: NSResponder?) { if let c = _controller { nextResponder = c; c.nextResponder = up } else { nextResponder = up } }
	/// The window appears or goes away; `done` says whether that has happened already.
	func _appear(_ on: Bool, _ done: Bool) { _controller?._appear(on, done); for v in subviews { v._appear(on, done) } }
	open func viewDidMoveToWindow() {}
	open func viewDidMoveToSuperview() {}
	open func layout() {}
	open override func performKeyEquivalent(with e: NSEvent) -> Bool { for v in subviews where !v.isHidden { if v.performKeyEquivalent(with: e) { return true } }; return false }
	open func layoutSubtreeIfNeeded() { _controller?.viewWillLayout(); layout(); needsLayout = false; for v in subviews { v.layoutSubtreeIfNeeded() }; _controller?.viewDidLayout() }
	open func invalidateIntrinsicContentSize() {}
	open func draw(_ dirtyRect: NSRect) {}
	open func display() { needsDisplay = true }
	open func setNeedsDisplay(_ r: NSRect) { needsDisplay = true }
	open func sizeToFit() { let f = fittingSize; if f.width > 0 { frame.size = f } }

	/// Where a child is, measured from the top left of this view, as PacificKit draws.
	func _place(_ v: NSView) -> CGPoint { CGPoint(x: v.frame.minX, y: isFlipped ? v.frame.minY : frame.height - v.frame.maxY) }
	func _origin() -> CGPoint { // in the window, from its top left
		guard let s = superview else { return .zero }
		let o = s._origin(), p = s._place(self)
		return CGPoint(x: o.x + p.x, y: o.y + p.y)
	}
	func _own(_ p: CGPoint) -> CGPoint { CGPoint(x: p.x, y: isFlipped ? p.y : frame.height - p.y) } // from the top left to this view's coordinates
	open func convert(_ p: NSPoint, from v: NSView?) -> NSPoint {
		var q = p
		if let v { let o = v._origin(); q = CGPoint(x: o.x + p.x, y: o.y + (v.isFlipped ? p.y : v.frame.height - p.y)) } else { q.y = (window?._root?.frame.height ?? 0) - p.y }
		let o = _origin()
		return _own(CGPoint(x: q.x - o.x, y: q.y - o.y))
	}
	open func convert(_ p: NSPoint, to v: NSView?) -> NSPoint {
		if let v { return v.convert(p, from: self) }
		let o = _origin(), q = isFlipped ? p.y : frame.height - p.y
		return CGPoint(x: o.x + p.x, y: (window?._root?.frame.height ?? 0) - (o.y + q))
	}
	open func hitTest(_ p: NSPoint) -> NSView? { _hit(_own(p)) }
	func _hit(_ p: CGPoint) -> NSView? { // p from the top left
		if isHidden || p.x < 0 || p.y < 0 || p.x >= frame.width || p.y >= frame.height { return nil }
		for v in subviews.reversed() { let o = _place(v); if let h = v._hit(CGPoint(x: p.x - o.x, y: p.y - o.y)) { return h } }
		return self
	}
	public func _render(_ c: CGContext) {
		if isHidden || alphaValue <= 0 { return }
		c.saveGState()
		if alphaValue < 1 { c.setAlpha(alphaValue) }
		c.saveGState()
		if !isFlipped { c.translateBy(x: 0, y: frame.height); c.scaleBy(x: 1, y: -1) }
		c._up = !isFlipped
		let before = NSGraphicsContext.current
		NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: isFlipped)
		draw(bounds)
		NSGraphicsContext.current = before
		c.restoreGState()
		needsDisplay = false
		for v in subviews {
			let p = _place(v)
			c.saveGState()
			c.translateBy(x: p.x, y: p.y)
			v._render(c)
			c.restoreGState()
		}
		c.restoreGState()
	}
	private var controlName: String?, controlHint: String?, controlHidden = false
	// Keep SwiftUI decorations separate so removing a modifier restores the AppKit name.
	private var hostedName: String?, hostedHint: String?, hostedHidden = false
	public func _hostAccessibility(_ label: String?, hint: String?, hidden: Bool) {
		hostedName = label; hostedHint = hint; hostedHidden = hidden
	}
	open func setAccessibilityLabel(_ value: String?) {
		if controlName != value { controlName = value; window?._refresh() }
	}
	open func setAccessibilityHelp(_ value: String?) {
		if controlHint != value { controlHint = value; window?._refresh() }
	}
	open func setAccessibilityHidden(_ value: Bool) {
		if controlHidden != value { controlHidden = value; window?._refresh() }
	}
	func _collect(_ o: CGPoint, _ found: inout [(NSView, _NativeControl, CGPoint)], hidden: Bool = false) {
		if isHidden { return }
		let excluded = hidden || controlHidden || hostedHidden
		for var c in _controls {
			if _controls.count == 1 {
				c.accessibilityLabel = hostedName ?? controlName ?? c.accessibilityLabel
				c.accessibilityHelp = hostedHint ?? controlHint ?? c.accessibilityHelp
			}
			c.accessibilityHidden = excluded || c.accessibilityHidden
			found.append((self, c, o))
		}
		for v in subviews { let p = _place(v); v._collect(CGPoint(x: o.x + p.x, y: o.y + p.y), &found, hidden: excluded) }
	}
	open func bitmapImageRepForCachingDisplay(in r: NSRect) -> NSBitmapImageRep? { _snapshot(r) }
	open func cacheDisplay(in r: NSRect, to rep: NSBitmapImageRep) {
		guard let c = rep._canvasContext else { return }
		c.saveGState(); c.translateBy(x: -r.minX, y: isFlipped ? -r.minY : r.maxY - frame.height); _render(c); c.restoreGState()
	}
}

/// What has text to edit. The field editor passes the commands on to the text field that has the keyboard.
@MainActor @preconcurrency open class NSText: NSView {
	open var string = ""
	open func undo(_ sender: Any?) {}
	open func redo(_ sender: Any?) {}
	open func cut(_ sender: Any?) {}
	open func copy(_ sender: Any?) {}
	open func paste(_ sender: Any?) {}
	open func selectAll(_ sender: Any?) {}
	open func delete(_ sender: Any?) {}
}
final class _FieldEditor: NSText {
	nonisolated(unsafe) static let shared = _FieldEditor(frame: .zero)
	private func tell(_ what: String) { _ = NSApplication.shared.keyWindow?._edit(what) }
	override func undo(_ sender: Any?) { tell("undo") }
	override func redo(_ sender: Any?) { tell("redo") }
	override func cut(_ sender: Any?) { tell("cut") }
	override func copy(_ sender: Any?) { tell("copy") }
	override func paste(_ sender: Any?) { tell("paste") }
	override func selectAll(_ sender: Any?) { tell("select all") }
}

/// A control that PacificKit draws and runs.
@MainActor @preconcurrency open class NSControl: NSView {
	open weak var target: AnyObject?
	open var action: Selector?
	open var isEnabled = true { didSet { _update() } }
	open var font: NSFont? = .systemFont(ofSize: 13) { didSet { _update() } }
	open var alignment: NSTextAlignment = .natural { didSet { _update() } }
	open var stringValue = "" { didSet { if stringValue != oldValue { _update() } } }
	open var doubleValue = 0.0 { didSet { if doubleValue != oldValue { _update() } } }
	open var integerValue: Int { get { Int(doubleValue) } set { doubleValue = Double(newValue) } }
	open var floatValue: Float { get { Float(doubleValue) } set { doubleValue = Double(newValue) } }
	public override init(frame: NSRect) { super.init(frame: frame); _update() }
	public required init?(coder: NSCoder) { return nil }
	open override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); _update() }
	open func sendAction(_ a: Selector?, to t: Any?) -> Bool { guard let a else { return false }; return NSApplication.shared.sendAction(a, to: t, from: self) }
	func _fire() { _ = sendAction(action, to: target) }
	open func performClick(_ sender: Any?) { _fire() }
	func _native() -> _NativeControl? { nil }
	public func _update() { _controls = _native().map { [$0] } ?? []; needsDisplay = true }
	func _natural(_ kind: Int32, _ title: String) -> NSSize { var w = 0.0, h = 0.0; pk_control_natural(kind, title, &w, &h); return NSSize(width: w, height: h) }
}

@MainActor @preconcurrency open class NSButton: NSControl {
	open override var isFlipped: Bool { true }
	public enum ButtonType: UInt, Sendable { case momentaryPushIn = 7, `switch` = 3, radio = 4, toggle = 2 }
	public enum BezelStyle: UInt, Sendable { case rounded = 1, regularSquare = 2, inline = 15, push = 100 }
	public struct StateValue: RawRepresentable, Hashable, Sendable { public let rawValue: Int; public init(rawValue: Int) { self.rawValue = rawValue }; public static let on = StateValue(rawValue: 1), off = StateValue(rawValue: 0), mixed = StateValue(rawValue: -1) }
	open var title = "" { didSet { _update() } }
	open var state: StateValue = .off { didSet { if state != oldValue { _update() } } }
	open var keyEquivalent = "" { didSet { _update() } }
	open var keyEquivalentModifierMask: NSEvent.ModifierFlags = []
	open override func performKeyEquivalent(with e: NSEvent) -> Bool {
		guard isEnabled, !keyEquivalent.isEmpty, keyEquivalent.lowercased() == (e.charactersIgnoringModifiers ?? "").lowercased() else { return super.performKeyEquivalent(with: e) }
		let held = e.modifierFlags.intersection([.command, .option, .control, .shift]), wanted = keyEquivalent == keyEquivalent.lowercased() ? keyEquivalentModifierMask : keyEquivalentModifierMask.union(.shift)
		if held != wanted { return false }
		performClick(nil); return true
	}
	open var bezelStyle: BezelStyle = .rounded
	open var isBordered = true { didSet { _update() } }
	open var image: NSImage? { didSet { needsDisplay = true } }
	var kind: ButtonType = .momentaryPushIn
	open func setButtonType(_ t: ButtonType) { kind = t; _update() }
	public convenience init(title: String, target: Any?, action: Selector?) { self.init(frame: .zero); self.title = title; self.target = target as AnyObject?; self.action = action; sizeToFit() }
	public convenience init(checkboxWithTitle title: String, target: Any?, action: Selector?) { self.init(frame: .zero); kind = .switch; self.title = title; self.target = target as AnyObject?; self.action = action; sizeToFit() }
	var ticks: Bool { kind == .switch || kind == .radio }
	open override var intrinsicContentSize: NSSize { let n = _natural(ticks ? 1 : 0, title); return ticks ? NSSize(width: n.width + 5 + TextPiece(title, font!, .labelColor).size.width, height: n.height) : n }
	open override func performClick(_ sender: Any?) { if ticks { state = state == .on ? .off : .on }; _fire() }
	override func _native() -> _NativeControl? {
		var c = _NativeControl(key: 0, kind: ticks ? 1 : 0, frame: bounds)
		if ticks { c.frame.size.width = min(c.frame.width, _natural(1, "").width) }
		c.title = title; c.on = state == .on; c.enabled = isEnabled; c.prominent = keyEquivalent == "\r"; c.plain = !isBordered; c.help = toolTip
		c.event = { [weak self] what, n, _ in guard let self, what == (self.ticks ? 3 : 0) else { return }; if self.ticks { self.state = n != 0 ? .on : .off }; self._fire() }
		return c
	}
	open override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext, ticks else { return }
		let t = TextPiece(title, font!, isEnabled ? .labelColor : .tertiaryLabelColor)
		_upright(c) { t.draw(c, NSRect(x: _natural(1, "").width + 5, y: (bounds.height - t.size.height) / 2, width: t.size.width, height: t.size.height)) }
	}
}
extension NSView {
	/// Draws from the top left even when the view counts from the bottom, so that text is not upside down.
	func _upright(_ c: CGContext, _ body: () -> Void) { c.saveGState(); let up = c._up; if !isFlipped { c.translateBy(x: 0, y: frame.height); c.scaleBy(x: 1, y: -1) }; c._up = false; body(); c._up = up; c.restoreGState() }
}

@MainActor @preconcurrency public protocol NSControlTextEditingDelegate: AnyObject {}
@MainActor @preconcurrency public protocol NSTextFieldDelegate: NSControlTextEditingDelegate { func controlTextDidChange(_ n: Notification); func controlTextDidEndEditing(_ n: Notification) }
extension NSTextFieldDelegate { public func controlTextDidChange(_ n: Notification) {}; public func controlTextDidEndEditing(_ n: Notification) {} }

@MainActor @preconcurrency open class NSTextField: NSControl {
	open override var isFlipped: Bool { true }
	open var isEditable = true { didSet { _update() } }
	open var isSelectable = true
	open var isBezeled = true { didSet { _update() } }
	open var isBordered = true
	open var drawsBackground = true
	open var backgroundColor: NSColor? { didSet { needsDisplay = true } }
	open var textColor: NSColor? = .labelColor { didSet { needsDisplay = true } }
	open var placeholderString: String? { didSet { _update() } }
	open var maximumNumberOfLines = 0
	open weak var delegate: NSTextFieldDelegate?
	var secure: Bool { false }
	public convenience init(labelWithString s: String) { self.init(frame: .zero); isEditable = false; isBezeled = false; drawsBackground = false; stringValue = s; sizeToFit() }
	public convenience init(wrappingLabelWithString s: String) { self.init(labelWithString: s) }
	public convenience init(string s: String) { self.init(frame: .zero); stringValue = s; sizeToFit() }
	var piece: TextPiece { let t = TextPiece(stringValue, font ?? .systemFont(ofSize: 13), textColor ?? .labelColor); t.layout.alignment = alignment == .center ? 1 : alignment == .right ? 2 : 0; t.layout.lines = Int32(maximumNumberOfLines); return t }
	open override var intrinsicContentSize: NSSize { isEditable ? _natural(2, "") : piece.size }
	override func _native() -> _NativeControl? {
		guard isEditable else { return nil }
		var c = _NativeControl(key: 0, kind: secure ? 7 : 2, frame: bounds)
		c.text = stringValue; c.placeholder = placeholderString ?? ""; c.enabled = isEnabled; c.help = toolTip; c.plain = !isBezeled
		c.event = { [weak self] what, n, text in
			guard let self else { return }
			switch what {
			case 1: self.stringValue = text; self.delegate?.controlTextDidChange(Notification(name: Notification.Name("NSControlTextDidChangeNotification"), object: self))
			case 2: self._fire(); self.delegate?.controlTextDidEndEditing(Notification(name: Notification.Name("NSControlTextDidEndEditingNotification"), object: self))
			default: break
			}
		}
		return c
	}
	open override func draw(_ r: NSRect) {
		guard !isEditable, let c = NSGraphicsContext.current?.cgContext else { return }
		if drawsBackground, let b = backgroundColor { c.setFillColor(b.cgColor); c.fill(bounds) }
		let t = piece
		t.layout.width = Double(bounds.width)
		_upright(c) { t.draw(c, NSRect(origin: .zero, size: bounds.size)) }
	}
}
@MainActor @preconcurrency open class NSSecureTextField: NSTextField { override var secure: Bool { true } }

@MainActor @preconcurrency open class NSSlider: NSControl {
	open override var isFlipped: Bool { true }
	open var minValue = 0.0 { didSet { _update() } }
	open var maxValue = 1.0 { didSet { _update() } }
	open var isContinuous = true
	public convenience init(value: Double, minValue: Double, maxValue: Double, target: Any?, action: Selector?) { self.init(frame: .zero); self.minValue = minValue; self.maxValue = maxValue; doubleValue = value; self.target = target as AnyObject?; self.action = action; sizeToFit() }
	open override var intrinsicContentSize: NSSize { _natural(3, "") }
	override func _native() -> _NativeControl? {
		var c = _NativeControl(key: 0, kind: 3, frame: bounds)
		c.value = doubleValue; c.least = minValue; c.most = maxValue; c.enabled = isEnabled
		c.event = { [weak self] what, n, _ in if what == 3 { self?.doubleValue = n; self?._fire() } }
		return c
	}
}

@MainActor @preconcurrency open class NSPopUpButton: NSControl {
	open override var isFlipped: Bool { true }
	open private(set) var itemTitles: [String] = []
	open var indexOfSelectedItem = 0 { didSet { if indexOfSelectedItem != oldValue { _update() } } }
	open var titleOfSelectedItem: String? { itemTitles.indices.contains(indexOfSelectedItem) ? itemTitles[indexOfSelectedItem] : nil }
	public convenience init(frame: NSRect, pullsDown: Bool) { self.init(frame: frame) }
	open func addItem(withTitle t: String) { itemTitles.append(t); _update() }
	open func addItems(withTitles t: [String]) { itemTitles += t; _update() }
	open func removeAllItems() { itemTitles = []; _update() }
	open func selectItem(at n: Int) { indexOfSelectedItem = n }
	open func selectItem(withTitle t: String) { if let n = itemTitles.firstIndex(of: t) { indexOfSelectedItem = n } }
	open override var intrinsicContentSize: NSSize { _natural(4, itemTitles.max { $0.count < $1.count } ?? "") }
	override func _native() -> _NativeControl? {
		var c = _NativeControl(key: 0, kind: 4, frame: bounds)
		c.items = itemTitles; c.chosen = indexOfSelectedItem; c.enabled = isEnabled
		c.event = { [weak self] what, n, _ in if what == 4 { self?.indexOfSelectedItem = Int(n); self?._fire() } }
		return c
	}
}

@MainActor @preconcurrency open class NSImageView: NSControl {
	open var image: NSImage? { didSet { needsDisplay = true } }
	open var contentTintColor: NSColor?
	public convenience init(image: NSImage) { self.init(frame: NSRect(origin: .zero, size: image.size)); self.image = image }
	open override var intrinsicContentSize: NSSize { image?.size ?? .zero }
	open override func draw(_ r: NSRect) {
		guard let image, let c = NSGraphicsContext.current?.cgContext, image.size.width > 0, image.size.height > 0 else { return }
		let s = min(bounds.width / image.size.width, bounds.height / image.size.height, 1), w = image.size.width * s, h = image.size.height * s
		_upright(c) { image._draw(NSRect(x: (bounds.width - w) / 2, y: (bounds.height - h) / 2, width: w, height: h), contentTintColor.map { let t = $0.make(); return [Double(t.0), Double(t.1), Double(t.2), Double(t.3)] }) }
	}
}

/// Frosted glass in an AppKit view. The window has one such area; the last one that is drawn gets it.
@MainActor @preconcurrency open class NSVisualEffectView: NSView {
	public enum Material: Int, Sendable { case titlebar = 3, menu = 5, popover = 6, sidebar = 7, headerView = 10, sheet = 11, windowBackground = 12, hudWindow = 13, fullScreenUI = 15, contentBackground = 18, underWindowBackground = 21 }
	public enum BlendingMode: Int, Sendable { case behindWindow, withinWindow }
	public enum State: Int, Sendable { case followsWindowActiveState, active, inactive }
	open var material: Material = .sidebar { didSet { needsDisplay = true } }
	open var blendingMode: BlendingMode = .behindWindow
	open var state: State = .followsWindowActiveState
	open override func draw(_ r: NSRect) { window?._glass(self, material == .menu || material == .popover ? "menu" : material == .sidebar ? "side" : "glass") }
}

public enum NSUserInterfaceLayoutOrientation: Int, Sendable { case horizontal, vertical }
@MainActor @preconcurrency open class NSStackView: NSView {
	public enum Distribution: Int, Sendable { case gravityAreas = -1, fill, fillEqually, fillProportionally, equalSpacing, equalCentering }
	open private(set) var arrangedSubviews: [NSView] = []
	open var orientation: NSUserInterfaceLayoutOrientation = .horizontal { didSet { needsLayout = true } }
	open var spacing: CGFloat = 8 { didSet { needsLayout = true } }
	open var distribution: Distribution = .gravityAreas
	open var edgeInsets = NSEdgeInsets() { didSet { needsLayout = true } }
	open override var isFlipped: Bool { true }
	public convenience init(views: [NSView]) { self.init(frame: .zero); for v in views { addArrangedSubview(v) } }
	open func addArrangedSubview(_ v: NSView) { arrangedSubviews.append(v); addSubview(v); needsLayout = true }
	open func removeArrangedSubview(_ v: NSView) { arrangedSubviews.removeAll { $0 === v }; needsLayout = true }
	private func natural(_ v: NSView) -> CGSize { let i = v.intrinsicContentSize; return CGSize(width: i.width >= 0 ? i.width : v.frame.width, height: i.height >= 0 ? i.height : v.frame.height) }
	open override var intrinsicContentSize: NSSize {
		let s = arrangedSubviews.filter { !$0.isHidden }.map(natural), gaps = spacing * CGFloat(max(0, s.count - 1)), w = edgeInsets.left + edgeInsets.right, h = edgeInsets.top + edgeInsets.bottom
		return orientation == .horizontal ? NSSize(width: s.map(\.width).reduce(gaps, +) + w, height: (s.map(\.height).max() ?? 0) + h) : NSSize(width: (s.map(\.width).max() ?? 0) + w, height: s.map(\.height).reduce(gaps, +) + h)
	}
	open override func layout() {
		var at = orientation == .horizontal ? edgeInsets.left : edgeInsets.top
		for v in arrangedSubviews where !v.isHidden {
			let s = natural(v)
			if orientation == .horizontal { v.frame = NSRect(x: at, y: ((frame.height - s.height) / 2).rounded(), width: s.width, height: s.height); at += s.width + spacing }
			else { v.frame = NSRect(x: edgeInsets.left, y: at, width: v.intrinsicContentSize.width < 0 ? frame.width - edgeInsets.left - edgeInsets.right : s.width, height: s.height); at += s.height + spacing }
		}
	}
}
#if os(Linux)
public struct NSEdgeInsets: Equatable, Sendable { public var top, left, bottom, right: CGFloat; public init(top: CGFloat = 0, left: CGFloat = 0, bottom: CGFloat = 0, right: CGFloat = 0) { self.top = top; self.left = left; self.bottom = bottom; self.right = right } }
#endif
