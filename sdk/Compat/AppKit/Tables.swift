// NSTableView and NSOutlineView. A table draws its rows itself, and only those that can be seen, so a thousand rows cost
// as much as twenty. Text is laid out once and kept.
import CPacific

// ---------------------------------------------------------------- text
extension NSFont {
	/// Inter's letters are wider than those of the Mac's system font at small sizes. With this size and spacing a line is as
	/// long as it is on a Mac, so columns, tabs and labels keep their measures. Larger text needs no change.
	var _fit: (size: CGFloat, spacing: CGFloat) {
		if !fontName.isEmpty || design == 3 || pointSize > 14 { return (pointSize, 0) }
		if pointSize <= 12 {
			// With fractional advances, Inter's tabular figures need less space between them in compact columns.
			return (pointSize * 1.027, (design == 4 ? -0.035 : -0.016) * pointSize)
		}
		return weight >= 600 ? (pointSize, 0.014 * pointSize) : (pointSize * 0.985, -0.0125 * pointSize)
	}
}
/// One line of text in one colour, ready to draw.
final class _Line {
	private let handle: OpaquePointer
	private var layout = pk_text_layout(width: -1, lines: 1, truncation: 0, line_spacing: 0, smallest: 1, alignment: 0)
	let width: CGFloat, baseline: CGFloat, height: CGFloat
	init(_ s: String, _ f: NSFont, _ c: (CGFloat, CGFloat, CGFloat, CGFloat)) {
		NSApplication.shared._start()
		let fit = f._fit
		handle = s.withCString { text in f.fontName.withCString { name in
			var run = pk_run_of_text(text: text, family: f.fontName.isEmpty ? nil : name, size: Double(fit.size), weight: f.weight, design: f.design, italic: false, underline: false, strike: false, spacing: Double(fit.spacing), rgba: (Double(c.0), Double(c.1), Double(c.2), Double(c.3)), rise: 0, back: (0, 0, 0, 0), digits: false)
			return pk_text_new(&run, 1)
		} }
		let m = pk_text_measure(handle, &layout)
		width = m.width; baseline = m.first_baseline; height = m.height
	}
	deinit { pk_text_free(handle) }
	/// x is the left, middle or right of the text. y is where its letters stand.
	func draw(_ c: CGContext, _ x: CGFloat, _ y: CGFloat, _ room: CGFloat, _ align: NSTextAlignment, middle: Bool = false) {
		if room <= 0 { return }
		layout.width = width > room ? Double(room) : -1; layout.truncation = middle ? 2 : 0
		let w = min(width, room)
		pk_text_draw(handle, c._handle, Double(align == .right ? x - w : align == .center ? x - w / 2 : x), Double(y - baseline), Double(w), &layout)
	}
	private struct Key: Hashable { let text: String, name: String, size: CGFloat, weight: Int32, design: Int32, r: CGFloat, g: CGFloat, b: CGFloat, a: CGFloat }
	nonisolated(unsafe) private static var young: [Key: _Line] = [:], old: [Key: _Line] = [:]
	/// The same text again, if it was drawn not long ago.
	static func kept(_ s: String, _ f: NSFont, _ color: NSColor) -> _Line {
		let c = color.make(), k = Key(text: s, name: f.fontName, size: f.pointSize, weight: f.weight, design: f.design, r: c.0, g: c.1, b: c.2, a: c.3)
		if let l = young[k] { return l }
		let l = old[k] ?? _Line(s, f, c)
		if young.count >= 3000 { old = young; young = [:] }
		young[k] = l
		return l
	}
}
extension CGContext {
	/// One line of text. y is where its letters stand, and x its left, middle or right.
	public func _text(_ s: String, _ f: NSFont, _ c: NSColor, x: CGFloat, baseline y: CGFloat, width: CGFloat = 10000, align: NSTextAlignment = .left, middle: Bool = false) { _Line.kept(s, f, c).draw(self, x, y, width, align, middle: middle) }
	public func _fill(_ r: CGRect, _ c: NSColor, radius: CGFloat = 0) {
		setFillColor(c.cgColor)
		if radius > 0 { addPath(CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)); fillPath() } else { fill(r) }
	}
	public func _line(_ points: [CGPoint], _ c: NSColor, width: CGFloat = 1, round: Bool = false) {
		guard let first = points.first else { return }
		setStrokeColor(c.cgColor); setLineWidth(width); setLineCap(round ? .round : .butt); setLineJoin(round ? .round : .miter)
		beginPath(); move(to: first); for p in points.dropFirst() { addLine(to: p) }; strokePath()
	}
}
extension NSFont {
	public func _width(_ s: String) -> CGFloat { _Line.kept(s, self, .labelColor).width }
	/// How far below the middle of a line its letters stand, so that capitals are in the middle.
	public var _drop: CGFloat { _fit.size * 0.3636 }
}
extension NSColor {
	/// The rows of a table, and every second one.
	public static let alternatingContentBackgroundColors: [NSColor] = [.controlBackgroundColor, pair(0xf4f6f5, 0x252529)]
	public static let unemphasizedSelectedContentBackgroundColor = pair(0xdcdcdc, 0x464649), alternateSelectedControlTextColor = NSColor(white: 1, alpha: 1), headerTextColor = NSColor.labelColor
	/// Lines between a bar and the content, and between column titles.
	public static let _barLine = pair(0xdadada, 0x3c3c42), _headLine = pair(0xe5e5e5, 0x38383d), _cellText = pair(0x1c1c1c, 0xf0f0f2)
}

// ---------------------------------------------------------------- columns
public struct NSUserInterfaceItemIdentifier: RawRepresentable, Hashable, ExpressibleByStringLiteral, Sendable {
	public let rawValue: String
	public init(rawValue: String) { self.rawValue = rawValue }
	public init(_ s: String) { rawValue = s }
	public init(stringLiteral s: String) { rawValue = s }
}
open class NSTableHeaderCell: NSObject { open var stringValue = "", alignment = NSTextAlignment.left }
@MainActor @preconcurrency open class NSTableColumn: NSObject {
	public struct ResizingOptions: OptionSet, Sendable { public let rawValue: UInt; public init(rawValue: UInt) { self.rawValue = rawValue }; public static let autoresizingMask = ResizingOptions(rawValue: 1), userResizingMask = ResizingOptions(rawValue: 2) }
	public let identifier: NSUserInterfaceItemIdentifier
	open var headerCell = NSTableHeaderCell(), headerToolTip: String?
	open var title: String { get { headerCell.stringValue } set { headerCell.stringValue = newValue } }
	open var width: CGFloat = 100 { didSet { width = min(max(width, minWidth), maxWidth); if width != oldValue { tableView?._columnsChanged() } } }
	open var minWidth: CGFloat = 10, maxWidth: CGFloat = 10000
	open var isHidden = false { didSet { if isHidden != oldValue { tableView?._columnsChanged() } } }
	open var resizingMask: ResizingOptions = [.autoresizingMask, .userResizingMask]
	/// Where the text of the rows is. The title follows unless headerCell says otherwise.
	open var alignment = NSTextAlignment.left { didSet { headerCell.alignment = alignment } }
	/// Digits of one width, so that numbers stand below each other.
	open var _digits = false
	open var sortDescriptorPrototype: NSSortDescriptor?
	public internal(set) weak var tableView: NSTableView?
	public init(identifier: NSUserInterfaceItemIdentifier) { self.identifier = identifier }
}
#if os(Linux)
/// Foundation on Linux sorts only by key paths. A table needs no more than a name and a direction.
public struct NSSortDescriptor: Equatable, Sendable {
	public let key: String?, ascending: Bool
	public init(key: String?, ascending: Bool) { self.key = key; self.ascending = ascending }
	public var reversedSortDescriptor: NSSortDescriptor { NSSortDescriptor(key: key, ascending: !ascending) }
}
#endif
/// What one cell shows. A data source may also give a plain String or number.
public struct NSTableCellContent {
	public var text: String, image: NSImage?, color: NSColor?, level = 0, opens: Bool?
	/// level and opens are for rows inside rows: how deep it is, and whether its own rows are shown. nil: it has none.
	public init(_ text: String, image: NSImage? = nil, color: NSColor? = nil, level: Int = 0, opens: Bool? = nil) { self.text = text; self.image = image; self.color = color; self.level = level; self.opens = opens }
}

@MainActor @preconcurrency public protocol NSTableViewDataSource: AnyObject {
	func numberOfRows(in tableView: NSTableView) -> Int
	func tableView(_ tableView: NSTableView, objectValueFor column: NSTableColumn?, row: Int) -> Any?
	func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor])
}
extension NSTableViewDataSource {
	public func tableView(_ tableView: NSTableView, objectValueFor column: NSTableColumn?, row: Int) -> Any? { nil }
	public func tableView(_ tableView: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) {}
}
@MainActor @preconcurrency public protocol NSTableViewDelegate: AnyObject {
	func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView?
	func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool
	func tableViewSelectionDidChange(_ n: Notification)
	func tableViewColumnDidResize(_ n: Notification)
	func tableViewColumnDidMove(_ n: Notification)
	/// The small arrow of a row with rows inside was clicked.
	func tableView(_ tableView: NSTableView, didToggleRow row: Int)
}
extension NSTableViewDelegate {
	public func tableView(_ tableView: NSTableView, viewFor column: NSTableColumn?, row: Int) -> NSView? { nil }
	public func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { true }
	public func tableViewSelectionDidChange(_ n: Notification) {}
	public func tableViewColumnDidResize(_ n: Notification) {}
	public func tableViewColumnDidMove(_ n: Notification) {}
	public func tableView(_ tableView: NSTableView, didToggleRow row: Int) {}
}

// ---------------------------------------------------------------- the table
@MainActor @preconcurrency open class NSTableView: NSControl {
	public enum Style: Int, Sendable { case automatic, fullWidth, inset, sourceList, plain }
	open weak var dataSource: NSTableViewDataSource? { didSet { reloadData() } }
	open weak var delegate: NSTableViewDelegate?
	open private(set) var tableColumns: [NSTableColumn] = []
	open var headerView: NSTableHeaderView? { didSet { headerView?.tableView = self } }
	open var rowHeight: CGFloat = 24 { didSet { _columnsChanged() } }
	open var style = Style.inset { didSet { _columnsChanged() } }
	open var usesAlternatingRowBackgroundColors = false, allowsMultipleSelection = false, allowsEmptySelection = true, allowsColumnReordering = true, allowsColumnResizing = true, allowsTypeSelect = true
	open var doubleAction: Selector?
	open var sortDescriptors: [NSSortDescriptor] = [] { didSet { if sortDescriptors != oldValue { dataSource?.tableView(self, sortDescriptorsDidChange: oldValue); headerView?.needsDisplay = true; needsDisplay = true } } }
	open private(set) var clickedRow = -1, clickedColumn = -1, numberOfRows = 0
	open private(set) var selectedRowIndexes = IndexSet()
	open var selectedRow: Int { selectedRowIndexes.first ?? -1 }
	open override var isFlipped: Bool { true }
	open override var acceptsFirstResponder: Bool { true }
	/// How far a row inside another one moves to the right.
	var _indent: CGFloat { 0 }
	private var anchor = -1, lead = -1, typed = "", typedAt = 0.0
	private var views: [Int: [NSView]] = [:] // of rows that the delegate gives views for

	public override init(frame: NSRect) { super.init(frame: frame); headerView = NSTableHeaderView(frame: NSRect(x: 0, y: 0, width: frame.width, height: 27.5)); headerView?.tableView = self }
	public required init?(coder: NSCoder) { return nil }
	open override var intrinsicContentSize: NSSize { NSSize(width: -1, height: -1) }
	open var enclosingScrollView: NSScrollView? { superview as? NSScrollView }

	// ---- measures, taken from a Mac: an inset table has 9 points at the sides and 5 above the first row
	var edge: CGFloat { style == .inset || style == .automatic || style == .sourceList ? 9 : 0 }
	var above: CGFloat { edge > 0 ? 5 : 0 }
	var shownColumns: [NSTableColumn] { tableColumns.filter { !$0.isHidden } }
	open func rect(ofRow n: Int) -> NSRect { NSRect(x: 0, y: above + CGFloat(n) * rowHeight, width: frame.width, height: rowHeight) }
	open func rect(ofColumn n: Int) -> NSRect {
		var x: CGFloat = 0
		for (i, c) in tableColumns.enumerated() where !c.isHidden { if i == n { return NSRect(x: x, y: 0, width: c.width, height: frame.height) }; x += c.width }
		return .zero
	}
	open func row(at p: NSPoint) -> Int { let n = Int(((p.y - above) / rowHeight).rounded(.down)); return p.y >= above && n < numberOfRows ? n : -1 }
	open func column(at p: NSPoint) -> Int { tableColumns.indices.first { !tableColumns[$0].isHidden && rect(ofColumn: $0).minX <= p.x && p.x < rect(ofColumn: $0).maxX } ?? -1 }
	open func column(withIdentifier i: NSUserInterfaceItemIdentifier) -> Int { tableColumns.firstIndex { $0.identifier == i } ?? -1 }
	open func tableColumn(withIdentifier i: NSUserInterfaceItemIdentifier) -> NSTableColumn? { tableColumns.first { $0.identifier == i } }
	open var _visibleRows: Range<Int> {
		let seen = enclosingScrollView?.documentVisibleRect ?? bounds
		let first = max(0, Int(((seen.minY - above) / rowHeight).rounded(.down))), last = max(first, Int(((seen.maxY - above) / rowHeight).rounded(.up)))
		return min(first, numberOfRows)..<min(last, numberOfRows)
	}
	/// Called with the room that the scroll view has.
	func _tile(_ room: NSSize) {
		let wide = max(room.width, shownColumns.map(\.width).reduce(0, +)), high = max(room.height, above * 2 + CGFloat(numberOfRows) * rowHeight)
		if frame.size != NSSize(width: wide, height: high) { frame.size = NSSize(width: wide, height: high) }
		if let h = headerView, h.frame.width != wide { h.frame.size.width = wide }
		placeViews()
	}
	func _columnsChanged() { enclosingScrollView?.needsLayout = true; headerView?.needsDisplay = true; needsDisplay = true }

	open func addTableColumn(_ c: NSTableColumn) { c.tableView = self; tableColumns.append(c); _columnsChanged() }
	open func removeTableColumn(_ c: NSTableColumn) { tableColumns.removeAll { $0 === c }; c.tableView = nil; _columnsChanged() }
	open func moveColumn(_ from: Int, toColumn to: Int) {
		guard tableColumns.indices.contains(from), tableColumns.indices.contains(to), from != to else { return }
		tableColumns.insert(tableColumns.remove(at: from), at: to); _columnsChanged()
		delegate?.tableViewColumnDidMove(Notification(name: Notification.Name("NSTableViewColumnDidMoveNotification"), object: self))
	}
	open func reloadData() {
		let before = numberOfRows
		numberOfRows = dataSource?.numberOfRows(in: self) ?? 0
		for v in views.values.joined() { v.removeFromSuperview() }
		views = [:]
		if numberOfRows < before { selectedRowIndexes = selectedRowIndexes.filteredIndexSet { $0 < numberOfRows } }
		if numberOfRows != before { enclosingScrollView?.needsLayout = true }
		needsDisplay = true
	}
	open func scrollRowToVisible(_ n: Int) { if n >= 0, n < numberOfRows { var r = rect(ofRow: n); if n == 0 { r.size.height += above; r.origin.y = 0 }; enclosingScrollView?._reveal(r) } }

	// ---- selecting
	open func selectRowIndexes(_ i: IndexSet, byExtendingSelection more: Bool) {
		let new = (more ? selectedRowIndexes.union(i) : i).filteredIndexSet { $0 >= 0 && $0 < numberOfRows }
		if new == selectedRowIndexes { return }
		selectedRowIndexes = new; anchor = i.last ?? -1; lead = anchor
		needsDisplay = true
		delegate?.tableViewSelectionDidChange(Notification(name: Notification.Name("NSTableViewSelectionDidChangeNotification"), object: self))
	}
	open func deselectAll(_ sender: Any?) { selectRowIndexes(IndexSet(), byExtendingSelection: false) }
	/// After sorting or filtering: the same things are selected, in other rows. Nobody is told, because nothing changed.
	open func _moveSelection(to i: IndexSet) { selectedRowIndexes = i; anchor = i.last ?? -1; lead = anchor; needsDisplay = true }
	private func choose(_ n: Int, _ m: NSEvent.ModifierFlags) {
		if n < 0 { if allowsEmptySelection, !m.contains(.command), !m.contains(.shift) { deselectAll(nil) }; return }
		guard delegate?.tableView(self, shouldSelectRow: n) ?? true else { return }
		if allowsMultipleSelection, m.contains(.shift), anchor >= 0 {
			let from = anchor
			selectRowIndexes(IndexSet(integersIn: min(from, n)...max(from, n)), byExtendingSelection: false); anchor = from; lead = n
		} else if m.contains(.command), selectedRowIndexes.contains(n) {
			if allowsEmptySelection || selectedRowIndexes.count > 1 { var s = selectedRowIndexes; s.remove(n); selectRowIndexes(s, byExtendingSelection: false) }
		} else { selectRowIndexes(IndexSet(integer: n), byExtendingSelection: allowsMultipleSelection && m.contains(.command)); anchor = n; lead = n }
	}
	open override func mouseDown(with e: NSEvent) {
		let p = convert(e.locationInWindow, from: nil)
		clickedRow = row(at: p); clickedColumn = column(at: p)
		if clickedRow >= 0, let arrow = arrow(clickedRow), arrow.insetBy(dx: -4, dy: -6).contains(p) { delegate?.tableView(self, didToggleRow: clickedRow); return }
		if e.clickCount == 2 { if clickedRow >= 0 { _ = sendAction(doubleAction, to: target) }; return }
		choose(clickedRow, e.modifierFlags)
		if clickedRow >= 0 { _fire() }
	}
	open override func mouseDragged(with e: NSEvent) { // selects along the way
		let n = row(at: convert(e.locationInWindow, from: nil))
		if n >= 0, n != lead, e.clickCount < 2 { choose(n, allowsMultipleSelection ? .shift : []); scrollRowToVisible(n) }
	}
	open override func rightMouseDown(with e: NSEvent) {
		let p = convert(e.locationInWindow, from: nil)
		clickedRow = row(at: p); clickedColumn = column(at: p)
		if clickedRow >= 0, !selectedRowIndexes.contains(clickedRow) { choose(clickedRow, []) }
		super.rightMouseDown(with: e)
	}
	open override func keyDown(with e: NSEvent) {
		let seen = max(1, _visibleRows.count - 2), now = lead >= 0 ? lead : selectedRow
		var to: Int?
		if e.modifierFlags.contains(.control) || (e.modifierFlags.contains(.command) && e.keyCode != 0xff52 && e.keyCode != 0xff54) { return super.keyDown(with: e) }
		switch e.keyCode { // X11's names for keys
		case 0xff52: to = e.modifierFlags.contains(.command) ? 0 : now < 0 ? numberOfRows - 1 : now - 1
		case 0xff54: to = e.modifierFlags.contains(.command) ? numberOfRows - 1 : now + 1
		case 0xff55: to = max(0, now - seen)
		case 0xff56: to = min(numberOfRows - 1, now + seen)
		case 0xff50: enclosingScrollView?._scroll(to: .zero); return
		case 0xff57: enclosingScrollView?._scroll(to: CGPoint(x: 0, y: frame.height)); return
		case 0xff1b: deselectAll(nil); return
		default:
			guard allowsTypeSelect, let t = e.characters, let letter = t.unicodeScalars.first, letter.value >= 32, letter.value != 127, !e.modifierFlags.contains(.option) else { return super.keyDown(with: e) }
			if e.timestamp - typedAt > 1 { typed = "" }
			typed += t.lowercased(); typedAt = e.timestamp
			if let c = shownColumns.first, let n = (0..<numberOfRows).first(where: { _content(c, $0).text.lowercased().hasPrefix(typed) }) { choose(n, []); scrollRowToVisible(n) }
			return
		}
		if let to, numberOfRows > 0 { let n = min(max(0, to), numberOfRows - 1); choose(n, allowsMultipleSelection && e.modifierFlags.contains(.shift) ? .shift : []); scrollRowToVisible(n) }
	}

	// ---- drawing
	open func _content(_ c: NSTableColumn, _ row: Int) -> NSTableCellContent {
		switch dataSource?.tableView(self, objectValueFor: c, row: row) {
		case let v as NSTableCellContent: return v
		case let v as String: return NSTableCellContent(v)
		case let v?: return NSTableCellContent("\(v)")
		case nil: return NSTableCellContent("")
		}
	}
	/// Whether some rows have rows inside them. Then every name makes room for an arrow.
	var _nested: Bool { false }
	private func arrow(_ n: Int) -> NSRect? {
		guard let c = shownColumns.first else { return nil }
		let v = _content(c, n)
		return v.opens == nil ? nil : NSRect(x: edge + 16 + CGFloat(v.level) * _indent, y: rect(ofRow: n).midY - 4, width: 8, height: 8)
	}
	private func shape(_ first: Int, _ last: Int) -> NSRect { let a = rect(ofRow: first), b = rect(ofRow: last); return NSRect(x: edge, y: a.minY, width: frame.width - (edge > 0 ? 2 * edge + 1 : 0), height: b.maxY - a.minY) }
	/// Whether the selection has the colour of the window in front.
	private var emphasized: Bool { window?.isKeyWindow ?? true }
	open override func draw(_ dirty: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext else { return }
		let seen = enclosingScrollView?.documentVisibleRect ?? bounds, colors = NSColor.alternatingContentBackgroundColors
		c._fill(seen, colors[0])
		if usesAlternatingRowBackgroundColors {
			var n = max(0, Int(((seen.minY - above) / rowHeight).rounded(.down)))
			while rect(ofRow: n).minY < seen.maxY { if n % 2 == 1 { c._fill(shape(n, n), colors[1], radius: edge > 0 ? 5 : 0) }; n += 1 }
		}
		let strong = emphasized, visible = _visibleRows
		for range in selectedRowIndexes.rangeView where range.overlaps(visible) { // rows that touch share one shape
			c._fill(shape(range.lowerBound, range.upperBound - 1), strong ? .selectedContentBackgroundColor : .unemphasizedSelectedContentBackgroundColor, radius: edge > 0 ? 5 : 0)
		}
		let plain = font ?? .systemFont(ofSize: 11), digits = NSFont.monospacedDigitSystemFont(ofSize: plain.pointSize)
		let shown = shownColumns
		for n in visible where views[n] == nil {
			let chosen = selectedRowIndexes.contains(n), middle = rect(ofRow: n).midY, base = middle + plain._drop
			var x: CGFloat = 0
			for (i, col) in shown.enumerated() {
				defer { x += col.width }
				if x > seen.maxX || x + col.width < seen.minX { continue }
				let v = _content(col, n), ink = chosen && strong ? NSColor.alternateSelectedControlTextColor : v.color ?? ._cellText
				if i > 0 {
					let right = col.alignment == .right, centered = col.alignment == .center
					c._text(v.text, col._digits ? digits : plain, ink, x: right ? x + col.width - 11 : centered ? x + col.width / 2 : x + 10, baseline: base, width: col.width - 14, align: col.alignment)
					continue
				}
				// The first column has room for an arrow, an icon and then the name.
				let from = x + edge + (_nested ? 30 : 17) + CGFloat(v.level) * _indent
				if let open = v.opens {
					let a = CGPoint(x: from - 10, y: middle), ink = chosen && strong ? NSColor.white : .secondaryLabelColor
					c._line(open ? [CGPoint(x: a.x - 3.5, y: a.y - 1.75), CGPoint(x: a.x, y: a.y + 1.75), CGPoint(x: a.x + 3.5, y: a.y - 1.75)] : [CGPoint(x: a.x - 1.75, y: a.y - 3.5), CGPoint(x: a.x + 1.75, y: a.y), CGPoint(x: a.x - 1.75, y: a.y + 3.5)], ink, width: 1.4, round: true)
				}
				v.image?._draw(NSRect(x: from, y: middle - 8, width: 16, height: 16), nil)
				c._text(v.text, plain, ink, x: from + 27, baseline: base, width: x + col.width - from - 38)
			}
		}
	}
	// ---- rows made of views
	private func placeViews() {
		guard let delegate else { return }
		let visible = _visibleRows
		for (n, list) in views where !visible.contains(n) { for v in list { v.removeFromSuperview() }; views[n] = nil }
		for n in visible where views[n] == nil {
			var made: [NSView] = [], x: CGFloat = 0
			for c in shownColumns {
				if let v = delegate.tableView(self, viewFor: c, row: n) { v.frame = NSRect(x: x + (made.isEmpty ? edge + 7 : 8), y: rect(ofRow: n).minY, width: c.width - 16, height: rowHeight); addSubview(v); made.append(v) }
				x += c.width
			}
			if made.isEmpty { return } // this table draws its cells
			views[n] = made
		}
	}
}

// ---------------------------------------------------------------- the column titles
@MainActor @preconcurrency open class NSTableHeaderView: NSView {
	open internal(set) weak var tableView: NSTableView?
	open override var isFlipped: Bool { true }
	private var pressed: NSTableColumn?, sizing: NSTableColumn?, began = CGPoint.zero, width: CGFloat = 0, moved: CGFloat = 0, shape = false
	private func column(_ x: CGFloat, edge: Bool) -> NSTableColumn? {
		var at: CGFloat = 0
		for c in tableView?.shownColumns ?? [] {
			at += c.width
			if edge ? abs(x - at) <= 4 : x < at { return c }
		}
		return nil
	}
	private func left(_ c: NSTableColumn) -> CGFloat { tableView.map { $0.rect(ofColumn: $0.tableColumns.firstIndex { $0 === c } ?? 0).minX } ?? 0 }
	private func here(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
	private func pointer(_ wide: Bool) { if wide != shape, let h = window?._handle { shape = wide; pk_window_cursor(h, wide ? "col-resize" : nil) } }
	open override func mouseMoved(with e: NSEvent) { pointer(tableView?.allowsColumnResizing == true && column(here(e).x, edge: true) != nil) }
	open override func mouseExited(with e: NSEvent) { if sizing == nil { pointer(false) } }
	open override func mouseDown(with e: NSEvent) {
		began = here(e); moved = 0
		if tableView?.allowsColumnResizing == true, let c = column(began.x, edge: true), c.resizingMask.contains(.userResizingMask) {
			if e.clickCount == 2 { fit(c) } else { sizing = c; width = c.width }
		} else if e.clickCount < 3 { pressed = column(began.x, edge: false); needsDisplay = true }
	}
	/// A double click on the line makes the column as wide as what it shows.
	private func fit(_ c: NSTableColumn) {
		guard let t = tableView else { return }
		let f = t.font ?? .systemFont(ofSize: 11), first = t.shownColumns.first === c
		c.width = max(f._width(c.title) + 40, (t._visibleRows.map { f._width(t._content(c, $0).text) }.max() ?? 0) + (first ? 66 : 24)).rounded(.up)
		t.delegate?.tableViewColumnDidResize(Notification(name: Notification.Name("NSTableViewColumnDidResizeNotification"), object: t))
	}
	open override func mouseDragged(with e: NSEvent) {
		if let sizing { sizing.width = width + here(e).x - began.x; return }
		if pressed != nil, tableView?.allowsColumnReordering == true { let d = here(e).x - began.x; if abs(d) > 5 || moved != 0 { moved = d; needsDisplay = true } }
	}
	open override func mouseUp(with e: NSEvent) {
		defer { pressed = nil; sizing = nil; moved = 0; needsDisplay = true }
		guard let t = tableView else { return }
		if sizing != nil { t.delegate?.tableViewColumnDidResize(Notification(name: Notification.Name("NSTableViewColumnDidResizeNotification"), object: t)); return }
		guard let c = pressed, let from = t.tableColumns.firstIndex(where: { $0 === c }) else { return }
		if moved != 0 {
			let middle = left(c) + moved + c.width / 2
			if let to = t.tableColumns.firstIndex(where: { !$0.isHidden && left($0) <= middle && middle < left($0) + $0.width }) { t.moveColumn(from, toColumn: to) }
		} else if column(here(e).x, edge: false) === c, let p = c.sortDescriptorPrototype {
			t.sortDescriptors = [t.sortDescriptors.first?.key == p.key ? t.sortDescriptors[0].reversedSortDescriptor as! NSSortDescriptor : p]
		}
	}
	open override func draw(_ dirty: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext, let t = tableView else { return }
		c._fill(bounds, .controlBackgroundColor)
		let plain = NSFont.systemFont(ofSize: 11), bold = NSFont.systemFont(ofSize: 11, weight: .semibold)
		func title(_ col: NSTableColumn, _ x: CGFloat, _ first: Bool) {
			let sorted = t.sortDescriptors.first.map { $0.key != nil && $0.key == col.sortDescriptorPrototype?.key } ?? false, f = sorted ? bold : plain, middle: CGFloat = 13.5
			let right = x + col.width - (sorted ? 27.5 : 13), align = col.headerCell.alignment, from = x + (first ? t.edge + 19 : 12.5)
			let ink = window?.isKeyWindow ?? true ? NSColor._cellText : .secondaryLabelColor
			c._text(col.title, f, ink, x: align == .right ? right : align == .center ? (from + right) / 2 : from, baseline: middle + f._drop, width: right - from + 4, align: align)
			if sorted { let m = CGPoint(x: x + col.width - 12.5, y: middle), s: CGFloat = t.sortDescriptors[0].ascending ? -1 : 1
				c._line([CGPoint(x: m.x - 3, y: m.y - 1.5 * s), CGPoint(x: m.x, y: m.y + 1.5 * s), CGPoint(x: m.x + 3, y: m.y - 1.5 * s)], .pair(0x969696, 0x98989f), width: 1.3, round: true) }
		}
		var x: CGFloat = 0
		for (i, col) in t.shownColumns.enumerated() {
			if col === pressed { c._fill(NSRect(x: x, y: 0, width: col.width, height: bounds.height - 1), NSColor.labelColor.withAlphaComponent(0.06)) }
			if col !== pressed || moved == 0 { title(col, x, i == 0) }
			x += col.width
			c._fill(NSRect(x: x - 1, y: 5.5, width: 1, height: 16), ._headLine)
		}
		c._fill(NSRect(x: 0, y: bounds.height - 1, width: bounds.width, height: 1), ._headLine)
		if let p = pressed, moved != 0 { let r = NSRect(x: left(p) + moved, y: 0, width: p.width, height: bounds.height - 1); c._fill(r, NSColor.alternatingContentBackgroundColors[1].withAlphaComponent(0.92)); title(p, r.minX, p === t.shownColumns.first) }
	}
}

// ---------------------------------------------------------------- rows inside rows
@MainActor @preconcurrency public protocol NSOutlineViewDataSource: AnyObject {
	func outlineView(_ v: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int
	func outlineView(_ v: NSOutlineView, child index: Int, ofItem item: Any?) -> Any
	func outlineView(_ v: NSOutlineView, isItemExpandable item: Any) -> Bool
	func outlineView(_ v: NSOutlineView, objectValueFor column: NSTableColumn?, byItem item: Any?) -> Any?
	func outlineView(_ v: NSOutlineView, sortDescriptorsDidChange old: [NSSortDescriptor])
}
extension NSOutlineViewDataSource { public func outlineView(_ v: NSOutlineView, sortDescriptorsDidChange old: [NSSortDescriptor]) {} }
/// A table whose rows open. Items that are Hashable keep their state when the data is loaded again.
@MainActor @preconcurrency open class NSOutlineView: NSTableView, NSTableViewDataSource {
	open weak var outlineDataSource: NSOutlineViewDataSource? { didSet { dataSource = self; reloadData() } }
	open var indentationPerLevel: CGFloat = 16 { didSet { needsDisplay = true } }
	override var _indent: CGFloat { indentationPerLevel }
	private(set) var nested = false
	override var _nested: Bool { nested }
	private var list: [(item: Any, level: Int, opens: Bool?)] = [], open: Set<AnyHashable> = []
	private func key(_ i: Any) -> AnyHashable { i as? AnyHashable ?? ObjectIdentifier(i as AnyObject) as AnyHashable }
	open func item(atRow n: Int) -> Any? { list.indices.contains(n) ? list[n].item : nil }
	open func level(forRow n: Int) -> Int { list.indices.contains(n) ? list[n].level : -1 }
	open func row(forItem i: Any) -> Int { let k = key(i); return list.firstIndex { key($0.item) == k } ?? -1 }
	open func isItemExpanded(_ i: Any) -> Bool { open.contains(key(i)) }
	open func expandItem(_ i: Any?) { if let i { open.insert(key(i)); reloadData() } }
	open func collapseItem(_ i: Any?) { if let i { open.remove(key(i)); reloadData() } }
	open override func reloadData() {
		list = []
		func add(_ parent: Any?, _ level: Int) {
			guard let s = outlineDataSource, level < 64 else { return }
			for n in 0..<s.outlineView(self, numberOfChildrenOfItem: parent) {
				let i = s.outlineView(self, child: n, ofItem: parent), can = s.outlineView(self, isItemExpandable: i), shown = can && open.contains(key(i))
				list.append((i, level, can ? shown : nil))
				if shown { add(i, level + 1) }
			}
		}
		add(nil, 0)
		nested = list.contains { $0.opens != nil }
		super.reloadData()
	}
	public func numberOfRows(in tableView: NSTableView) -> Int { list.count }
	public func tableView(_ t: NSTableView, objectValueFor c: NSTableColumn?, row: Int) -> Any? {
		let v = outlineDataSource?.outlineView(self, objectValueFor: c, byItem: list[row].item)
		var cell = v as? NSTableCellContent ?? NSTableCellContent(v.map { "\($0)" } ?? "")
		cell.level = list[row].level; cell.opens = list[row].opens
		return cell
	}
	public func tableView(_ t: NSTableView, sortDescriptorsDidChange old: [NSSortDescriptor]) { outlineDataSource?.outlineView(self, sortDescriptorsDidChange: old) }
	private func toggle(_ n: Int) { if let o = list[n].opens { if o { collapseItem(list[n].item) } else { expandItem(list[n].item) } } }
	open override func mouseDown(with e: NSEvent) {
		let p = convert(e.locationInWindow, from: nil), n = row(at: p)
		if n >= 0, list[n].opens != nil, p.x >= edge + CGFloat(list[n].level) * _indent, p.x < edge + 29 + CGFloat(list[n].level) * _indent { toggle(n) } else { super.mouseDown(with: e) }
	}
	open override func keyDown(with e: NSEvent) { // left closes, right opens
		if selectedRow >= 0, e.keyCode == 0xff51 || e.keyCode == 0xff53, let o = list[selectedRow].opens, o == (e.keyCode == 0xff51) { toggle(selectedRow) } else { super.keyDown(with: e) }
	}
}

// ---------------------------------------------------------------- what apps need for drawing of their own
extension NSColor {
	/// A colour that is asked for each time, so it can differ between light and dark.
	public convenience init(name: String?, dynamicProvider f: @escaping (NSAppearance) -> NSColor) { self.init { f(NSAppearance(named: pk_dark() ? .darkAqua : .aqua)!).make() } }
}
extension NSImage {
	/// The icon of an installed app, by the name in its desktop file or by its path.
	public convenience init?(_icon name: String, pixels: Int) {
		NSApplication.shared._start()
		var n: Int64 = 0
		guard let p = pk_icon(name, Int32(pixels), &n) else { return nil }
		defer { pk_free(p) }
		self.init(data: Data(bytes: p, count: Int(n)))
	}
}
/// When a window's pictures reached the screen.
public struct NSWindowPresentation: Sendable {
	/// Milliseconds from the start of drawing until a picture was on the screen: on average, the middle one, the time that 95 of 100 kept, and the longest.
	public let shown: Int, dropped: Int, mean: Double, middle: Double, most: Double, worst: Double, refresh: Double, inStep: Bool, byHardware: Bool, direct: Bool
}
extension NSWindow {
	/// nil if the desktop can't tell. Measuring starts with the first call.
	public func _presentation(reset: Bool = false) -> NSWindowPresentation? {
		guard let _handle else { return nil }
		var p = pk_presentation(); p.size = MemoryLayout<pk_presentation>.size
		return pk_window_presentation(_handle, &p, reset) ? NSWindowPresentation(shown: Int(p.presented), dropped: Int(p.dropped), mean: p.mean, middle: p.middle, most: p.most, worst: p.worst, refresh: p.refresh, inStep: p.in_step, byHardware: p.by_hardware, direct: p.direct) : nil
	}
	/// Draws a new picture for every refresh of the screen, for some seconds.
	public func _animate(_ seconds: Double, _ done: @escaping () -> Void) {
		guard let _handle else { return done() }
		final class Box { let h: OpaquePointer, s: Double, d: () -> Void; init(_ h: OpaquePointer, _ s: Double, _ d: @escaping () -> Void) { self.h = h; self.s = s; self.d = d } }
		pk_window_animate(_handle, 0x6275727374, { p, t in
			let b = Unmanaged<Box>.fromOpaque(p!)
			if t < b.takeUnretainedValue().s { pk_window_redraw(b.takeUnretainedValue().h); return true }
			DispatchQueue.main.async { b.takeRetainedValue().d() }
			return false
		}, Unmanaged.passRetained(Box(_handle, seconds, done)).toOpaque())
	}
}
