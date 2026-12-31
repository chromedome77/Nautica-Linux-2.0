import AppKit
/// What a device offers, in a bubble that points at it. Pointer, ↑ ↓ Return and Escape work.
@MainActor final class Bubble: NSView {
    enum Row { case line, item(String, on: Bool, act: () -> Void) }
    private static let row: CGFloat = 26, gap: CGFloat = 9, edge: CGFloat = 7, width: CGFloat = 190
    private let rows: [Row], pop = NSPopover(); private var over: Int? { didSet { if over != oldValue { needsDisplay = true } } }
    var gone: () -> Void = {}
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    init(_ rows: [Row]) { self.rows = rows; super.init(frame: NSRect(x: 0, y: 0, width: Bubble.width, height: rows.reduce(2 * Bubble.edge) { if case .line = $1 { $0 + Bubble.gap } else { $0 + Bubble.row } })) }
    required init?(coder: NSCoder) { nil }
    var open: Bool { pop.isShown }
    func show(at r: NSRect, of v: NSView, room: CGFloat) { let c = NSViewController(nibName: nil, bundle: nil); c.view = self; pop.contentViewController = c; pop.contentSize = frame.size; pop.behavior = .transient; pop.delegate = self; pop.show(relativeTo: r, of: v, preferredEdge: r.maxX + Bubble.width + 24 > room ? .minX : .maxX); window?.makeFirstResponder(self) }
    private func each(_ f: (Int, Row, NSRect) -> Void) { var y = Bubble.edge; for (i, r) in rows.enumerated() { var h = Bubble.row; if case .line = r { h = Bubble.gap }; f(i, r, NSRect(x: 6, y: y, width: bounds.width - 12, height: h)); y += h } }
    private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); var n: Int?; each { if case .item = $1, $2.contains(p) { n = $0 } }; return n }
    override func draw(_ r: CGRect) { each { i, row, r in
        guard case let .item(t, on, _) = row else { NSColor.separatorColor.setFill(); NSRect(x: 14, y: r.midY, width: bounds.width - 28, height: 1).fill(); return }
        if i == over { NSColor(red: 0.04, green: 0.48, blue: 1, alpha: 1).setFill(); NSBezierPath(roundedRect: r, xRadius: 6, yRadius: 6).fill() }
        let a: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: i == over ? NSColor.white : NSColor.labelColor], s = NSAttributedString(string: t, attributes: a), y = r.midY - s.size().height / 2
        s.draw(at: CGPoint(x: r.minX + 24, y: y)); if on { NSAttributedString(string: "✓", attributes: a).draw(at: CGPoint(x: r.minX + 8, y: y)) } } }
    private func pick(_ i: Int?) { guard let i, case let .item(_, _, act) = rows[i] else { return }; pop.close(); act() }
    override func mouseMoved(with e: NSEvent) { over = at(e) }
    override func mouseDragged(with e: NSEvent) { over = at(e) }
    override func mouseExited(with e: NSEvent) { over = nil }
    override func mouseDown(with e: NSEvent) { over = at(e) }
    override func mouseUp(with e: NSEvent) { pick(at(e)) }
    override func keyDown(with e: NSEvent) { switch e.keyCode { case 0xff54: step(1); case 0xff52: step(-1); case 0xff0d: pick(over); default: super.keyDown(with: e) } }
    private func step(_ d: Int) { var i = over ?? (d > 0 ? -1 : rows.count); repeat { i = (i + d + rows.count) % rows.count; if case .item = rows[i] { over = i; return } } while true }
}
extension Bubble: NSPopoverDelegate { func popoverDidClose(_ n: Notification) { gone() } }
