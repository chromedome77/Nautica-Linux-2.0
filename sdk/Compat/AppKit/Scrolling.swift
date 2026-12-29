// NSScrollView, with the thin scroll bars that lie on top of the content and fade away.
import CPacific

@MainActor @preconcurrency open class NSScrollView: NSView {
	public enum ScrollerStyle: Int, Sendable { case legacy, overlay }
	open var documentView: NSView? { didSet {
		oldValue?.removeFromSuperview(); head?.removeFromSuperview(); head = nil
		if let d = documentView { addSubview(d); _offset = .zero; head = (d as? NSTableView)?.headerView; if let head { addSubview(head) }; needsLayout = true }
	} }
	open var hasVerticalScroller = false, hasHorizontalScroller = false, drawsBackground = true, autohidesScrollers = true, scrollerStyle = ScrollerStyle.overlay
	open var contentInsets = NSEdgeInsets() { didSet { needsLayout = true } }
	var _offset = CGPoint.zero
	/// A table's column titles. They stay at the top and follow only sideways.
	private var head: NSView?
	private var top: CGFloat { contentInsets.top + (head?.frame.height ?? 0) }
	open var contentSize: NSSize { NSSize(width: max(0, frame.width - contentInsets.left - contentInsets.right), height: max(0, frame.height - top - contentInsets.bottom)) }
	/// The part of the document that can be seen, in the document's coordinates from its top left.
	open var documentVisibleRect: NSRect { NSRect(origin: _offset, size: contentSize) }
	private var most: CGPoint { CGPoint(x: max(0, (documentView?.frame.width ?? 0) - contentSize.width), y: max(0, (documentView?.frame.height ?? 0) - contentSize.height)) }

	override func _place(_ v: NSView) -> CGPoint {
		if v === documentView { return CGPoint(x: contentInsets.left - _offset.x, y: top - _offset.y) }
		if v === head { return CGPoint(x: contentInsets.left - _offset.x, y: contentInsets.top) }
		return super._place(v)
	}
	open override func layout() {
		if let t = documentView as? NSTableView { t._tile(contentSize) }
		let p = CGPoint(x: min(_offset.x, most.x), y: min(_offset.y, most.y))
		if p != _offset { _offset = p }
	}
	public override func _render(_ c: CGContext) {
		c.saveGState(); c.clip(to: bounds)
		if let head, let d = documentView { // the rows must not show through the titles
			c.saveGState(); c.clip(to: NSRect(x: 0, y: top, width: frame.width, height: max(0, frame.height - top)))
			c.translateBy(x: _place(d).x, y: _place(d).y); d._render(c); c.restoreGState()
			c.saveGState(); c.translateBy(x: _place(head).x, y: _place(head).y); head._render(c); c.restoreGState()
		} else { super._render(c) }
		if alpha > 0 { for vertical in [true, false] { if let k = knob(vertical) {
			let wide = held == vertical || over == vertical, r = k.insetBy(dx: vertical && !wide ? 1 : 0, dy: !vertical && !wide ? 1 : 0)
			let dark = pk_dark()
			c.setFillColor(CGColor(red: dark ? 1 : 0, green: dark ? 1 : 0, blue: dark ? 1 : 0, alpha: (wide ? 0.6 : 0.45) * alpha))
			c.addPath(CGPath(roundedRect: r, cornerWidth: min(r.width, r.height) / 2, cornerHeight: min(r.width, r.height) / 2, transform: nil)); c.fillPath()
		} } }
		c.restoreGState()
	}

	// ---- moving
	open func _scroll(to p: CGPoint) {
		let q = CGPoint(x: min(max(0, p.x), most.x), y: min(max(0, p.y), most.y))
		if q == _offset { return }
		_offset = q
		show()
		// Native controls have to move along. Without any, a new picture is enough.
		if let d = documentView, Self.controls(d) { window?._refresh() } else { window?._redraw() }
	}
	private static func controls(_ v: NSView) -> Bool { !v._controls.isEmpty || v.subviews.contains(where: controls) }
	private var goal: CGPoint?, from = CGPoint.zero, began = 0.0
	open override func scrollWheel(with e: NSEvent) {
		guard documentView != nil else { return }
		let sideways = e.modifierFlags.contains(.shift) && e.scrollingDeltaX == 0
		let dx = sideways ? e.scrollingDeltaY : e.scrollingDeltaX, dy = sideways ? 0 : e.scrollingDeltaY
		if e.hasPreciseScrollingDeltas { goal = nil; stop(); _scroll(to: CGPoint(x: _offset.x - dx, y: _offset.y - dy)); return }
		// One notch of a wheel is a jump, so it glides there. More notches move the goal on.
		let start = goal ?? _offset
		goal = CGPoint(x: min(max(0, start.x - dx * 2), most.x), y: min(max(0, start.y - dy * 2), most.y))
		glide()
	}
	private func glide() {
		guard let h = window?._handle else { if let goal { _scroll(to: goal) }; goal = nil; return }
		from = _offset; began = -1
		pk_window_animate(h, motion, { p, t in Unmanaged<NSScrollView>.fromOpaque(p!).takeUnretainedValue().step(t) }, Unmanaged.passUnretained(self).toOpaque())
	}
	private func step(_ t: Double) -> Bool {
		guard let goal else { return false }
		let k = min(1, t / 0.14), e = 1 - (1 - k) * (1 - k) * (1 - k)
		_scroll(to: CGPoint(x: from.x + (goal.x - from.x) * e, y: from.y + (goal.y - from.y) * e))
		if k >= 1 { self.goal = nil }
		return k < 1
	}
	private var motion: Int64 { Int64(bitPattern: UInt64(UInt(bitPattern: ObjectIdentifier(self).hashValue))) }
	private func stop() { if let h = window?._handle { pk_window_stop(h, motion) } }
	open override func viewDidMoveToWindow() { if window == nil { goal = nil } }
	/// Moves as little as needed to show a part of the document.
	open func _reveal(_ r: NSRect) {
		var p = _offset
		if r.minY < p.y { p.y = r.minY } else if r.maxY > p.y + contentSize.height { p.y = r.maxY - contentSize.height }
		if p != _offset { goal = nil; stop(); _scroll(to: p) }
	}

	// ---- the bars
	private var alpha: CGFloat = 0, ends = 0.0, over: Bool?, held: Bool?, grip: CGFloat = 0, waiting = false
	private func knob(_ vertical: Bool) -> NSRect? {
		guard vertical ? hasVerticalScroller && most.y > 0 : hasHorizontalScroller && most.x > 0, let d = documentView else { return nil }
		let track = vertical ? contentSize.height - 4 : contentSize.width - 4, whole = vertical ? d.frame.height : d.frame.width, seen = vertical ? contentSize.height : contentSize.width
		let long = max(26, track * seen / whole), at = 2 + (track - long) * (vertical ? _offset.y / most.y : _offset.x / most.x)
		return vertical ? NSRect(x: frame.width - 10, y: top + at, width: 8, height: long) : NSRect(x: at, y: frame.height - contentInsets.bottom - 10, width: long, height: 8)
	}
	private func show() {
		alpha = 1; ends = ProcessInfo.processInfo.systemUptime + 0.9
		if !waiting { waiting = true; fade() }
	}
	private func fade() {
		let left = ends - ProcessInfo.processInfo.systemUptime
		if held != nil || over != nil { ends = ProcessInfo.processInfo.systemUptime + 0.5 }
		else if left <= -0.25 || !autohidesScrollers { alpha = autohidesScrollers ? 0 : 1; waiting = false; window?._redraw(); return }
		else if left < 0 { alpha = 1 + left / 0.25; window?._redraw() }
		DispatchQueue.main.asyncAfter(deadline: .now() + (left < 0.02 ? 0.03 : min(left, 0.4))) { [weak self] in self?.fade() }
	}
	private func bar(_ p: CGPoint) -> Bool? {
		if alpha > 0, let k = knob(true), p.x >= frame.width - 12, p.y >= k.minY, p.y <= k.maxY { return true }
		if alpha > 0, let k = knob(false), p.y >= frame.height - contentInsets.bottom - 12, p.x >= k.minX, p.x <= k.maxX { return false }
		return nil
	}
	private func spot(_ e: NSEvent) -> CGPoint { let o = _origin(); return CGPoint(x: e.locationInWindow.x - o.x, y: (window?._root?.frame.height ?? 0) - e.locationInWindow.y - o.y) }
	override func _hit(_ p: CGPoint) -> NSView? { // p from the top left; the titles and the bars lie on top of the rows
		if isHidden || p.x < 0 || p.y < 0 || p.x >= frame.width || p.y >= frame.height { return nil }
		if held != nil || bar(p) != nil { return self }
		if let head { if p.y < top { let o = _place(head); return head._hit(CGPoint(x: p.x - o.x, y: p.y - o.y)) ?? self } }
		return super._hit(p)
	}
	open override func mouseMoved(with e: NSEvent) { let now = bar(spot(e)); if now != over { over = now; show(); window?._redraw() } }
	open override func mouseExited(with e: NSEvent) { if over != nil { over = nil; window?._redraw() } }
	open override func mouseDown(with e: NSEvent) {
		let p = spot(e)
		guard let vertical = bar(p), let k = knob(vertical) else { return super.mouseDown(with: e) }
		held = vertical; grip = vertical ? p.y - k.minY : p.x - k.minX; goal = nil; stop()
	}
	open override func mouseDragged(with e: NSEvent) {
		guard let vertical = held, let k = knob(vertical) else { return super.mouseDragged(with: e) }
		let p = spot(e), track = (vertical ? contentSize.height : contentSize.width) - 4 - (vertical ? k.height : k.width)
		let at = max(0, min(1, (vertical ? p.y - top : p.x) - grip - 2 == 0 ? 0 : ((vertical ? p.y - top : p.x) - grip - 2) / max(1, track)))
		_scroll(to: vertical ? CGPoint(x: _offset.x, y: most.y * at) : CGPoint(x: most.x * at, y: _offset.y))
	}
	open override func mouseUp(with e: NSEvent) { if held == nil { super.mouseUp(with: e) }; held = nil; over = nil; show() }
}
