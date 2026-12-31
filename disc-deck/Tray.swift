import AppKit
/// What a device offers, on a card beside it: each theme as a small picture of the device itself, its arrangements, size, light and music. Everything takes effect at once, and the device stays free to be touched.
@MainActor final class Tray: NSView {
    static let width: CGFloat = 248
    enum Look { case theme(Int, String), sections([[Int]], [Double]), glyph(String), text(String), primary(String), check(String), size, light, close, caption(String) }
    struct Item { let look: Look, r: NSRect, on: Bool, act: () -> Void }
    private unowned let stage: Stage; private var items: [Item] = [], down: Int?
    private var over: Int? { didSet { if over != oldValue { needsDisplay = true } } }
    private(set) var focus: Int?
    init(_ s: Stage) { stage = s; super.init(frame: NSRect(x: 0, y: 0, width: Tray.width, height: 100)); build() }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    private(set) var tall: CGFloat = 0
    /// Lays everything out for the present state. Cheap, so it is done after every action.
    func build() { var o: [Item] = [], y: CGFloat = 12; let x: CGFloat = 16, w = Tray.width - 32, s = stage, p = s.player
        func add(_ l: Look, _ r: NSRect, _ on: Bool = false, _ act: @escaping () -> Void = {}) { o.append(Item(look: l, r: r, on: on, act: act)) }
        func row(_ n: Int, _ h: CGFloat, gap: CGFloat = 8) -> [NSRect] { let c = (w - gap * CGFloat(n - 1)) / CGFloat(n); defer { y += h }; return (0..<n).map { NSRect(x: x + CGFloat($0) * (c + gap), y: y, width: c, height: h) } }
        add(.caption(appName), NSRect(x: x, y: y, width: 160, height: 20)); add(.close, NSRect(x: Tray.width - 34, y: y, width: 20, height: 20)) { s.closeTray() }; y += 30
        let themes = s.model?.themes ?? []; for (i, r) in row(max(1, themes.count), s.thumb.height + 18).enumerated() where i < themes.count { add(.theme(i, themes[i]), r, themes[i] == s.theme) { s.choose(themes[i]) } }; y += 12
        if let k = p.machine.rack { add(.caption("Drag a section to move it"), NSRect(x: x, y: y, width: w, height: 18)); y += 22; for (c, r) in zip(k.choices, row(3, 46)) { add(.sections(c, k.units.map(\.height)), r, c == k.columns) { k.arrange(c); s.reframe() } }; y += 12 }
        for (g, r) in zip(["previous", p.playing ? "pause" : "play", "next"], row(3, 32)) { add(.glyph(g), r) { switch g { case "previous": p.skip(-1); case "next": p.skip(1); default: p.play() } } }; y += 8
        add(.text(p.machine.special), row(1, 28)[0]) { p.machine.act(p) }; y += 12
        add(.size, row(1, 26)[0]); y += 8; add(.light, row(1, 58)[0]); y += 12
        for (t, r) in zip(["3D", "2D"], row(2, 28)) { let flat = t == "2D"; add(.text(t), r, (s.eye.flat == 1) == flat) { s.view(flat) } }; y += 8
        if s.bare { add(.check("Keep in Front"), row(1, 26)[0], s.front) { s.keepFront(!s.front) } }; add(.check("Show in a Window"), row(1, 26)[0], !s.bare) { s.float(!s.bare) }; y += 8
        add(.primary("Open Music…"), row(1, 30)[0]) { s.open() }; y += 8; for (t, r) in zip(["How to Use", "Quit"], row(2, 28)) { add(.text(t), r) { if t == "Quit" { NSApp.terminate(nil) } else { s.help() } } }
        items = o; tall = y + 14; needsDisplay = true }
    private var usable: [Int] { items.indices.filter { if case .caption = items[$0].look { return false }; return true } }
    override func draw(_ dirty: CGRect) { let blue = NSColor(red: 0.04, green: 0.48, blue: 1, alpha: 1), ink = NSColor.labelColor, card = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 14, yRadius: 14); NSColor.windowBackgroundColor.setFill(); card.fill(); NSColor.separatorColor.setStroke(); card.lineWidth = 1; card.stroke()
        func say(_ t: String, _ r: NSRect, _ size: CGFloat = 13, _ w: NSFont.Weight = .regular, _ c: NSColor? = nil, left: Bool = false) { var f = size, a = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: f, weight: w), .foregroundColor: c ?? ink]); while a.size().width > r.width, f > 8 { f -= 0.5; a = NSAttributedString(string: t, attributes: [.font: NSFont.systemFont(ofSize: f, weight: w), .foregroundColor: c ?? ink]) }; let s = a.size(); a.draw(at: CGPoint(x: left ? r.minX : r.midX - s.width / 2, y: r.midY - s.height / 2)) }
        func pad(_ r: NSRect, _ i: Int, _ on: Bool = false) { (on ? blue.withAlphaComponent(0.16) : ink.withAlphaComponent(down == i ? 0.18 : over == i ? 0.12 : 0.06)).setFill(); NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill(); if on { ring(r, blue, 1.5) } }
        func ring(_ r: NSRect, _ c: NSColor, _ w: CGFloat) { c.setStroke(); let p = NSBezierPath(roundedRect: r.insetBy(dx: w / 2, dy: w / 2), xRadius: 7, yRadius: 7); p.lineWidth = w; p.stroke() }
        for (i, it) in items.enumerated() { let r = it.r; switch it.look {
            case .caption(let t): say(t, r, i == 0 ? 14 : 12, i == 0 ? .semibold : .regular, i == 0 ? nil : .secondaryLabelColor, left: true)
            case .close: pad(r, i); ink.setStroke(); let p = NSBezierPath(); p.move(to: CGPoint(x: r.midX - 3.5, y: r.midY - 3.5)); p.line(to: CGPoint(x: r.midX + 3.5, y: r.midY + 3.5)); p.move(to: CGPoint(x: r.midX + 3.5, y: r.midY - 3.5)); p.line(to: CGPoint(x: r.midX - 3.5, y: r.midY + 3.5)); p.lineWidth = 1.5; p.stroke()
            case .theme(let n, let t): let box = NSRect(x: r.minX, y: r.minY, width: r.width, height: r.height - 18); pad(box, i, it.on); if let d = stage.device, let c = NSGraphicsContext.current?.cgContext { let h = box.height - 6, w = min(box.width - 4, h * stage.thumb.width / stage.thumb.height), q = w * stage.thumb.height / stage.thumb.width; deviceShow(d, Int32(n), c._handle, Float(box.midX - w / 2), Float(box.midY - q / 2), Float(w), Float(q)) }; say(t, NSRect(x: r.minX - 3, y: r.maxY - 16, width: r.width + 6, height: 14), 10.5)
            case .sections(let c, let h): pad(r, i, it.on); let most = c.map { $0.reduce(0) { $0 + h[$1] } }.max() ?? 1, u = min(34 / 333, Double(r.width - 12) / (Double(c.count) * 165)), wide = Double(c.count) * 165 * u - 14 * u, floor = Double(r.midY) + most * u / 2; for (k, col) in c.enumerated() { var y = floor; for v in col { y -= h[v] * u; (it.on ? blue : ink.withAlphaComponent(0.55)).setFill(); NSBezierPath(roundedRect: NSRect(x: Double(r.midX) - wide / 2 + Double(k) * 165 * u, y: y + 0.8, width: 151 * u, height: h[v] * u - 1.4), xRadius: 1, yRadius: 1).fill() } }
            case .glyph(let g): pad(r, i); ink.setFill(); let m = CGPoint(x: r.midX, y: r.midY); func tri(_ x: CGFloat, _ d: CGFloat) { let p = NSBezierPath(); p.move(to: CGPoint(x: m.x + x - 5 * d, y: m.y - 6)); p.line(to: CGPoint(x: m.x + x + 5 * d, y: m.y)); p.line(to: CGPoint(x: m.x + x - 5 * d, y: m.y + 6)); p.close(); p.fill() }
                switch g { case "play": tri(1, 1.1); case "pause": NSRect(x: m.x - 5, y: m.y - 6, width: 3.5, height: 12).fill(); NSRect(x: m.x + 1.5, y: m.y - 6, width: 3.5, height: 12).fill(); case "next": tri(-5, 1); tri(5, 1); default: tri(-5, -1); tri(5, -1) }
            case .text(let t): pad(r, i, it.on); say(t, r)
            case .primary(let t): (down == i ? NSColor(red: 0, green: 0.36, blue: 0.82, alpha: 1) : blue).setFill(); NSBezierPath(roundedRect: r, xRadius: 7, yRadius: 7).fill(); say(t, r, 13, .medium, .white)
            case .check(let t): let b = NSRect(x: r.minX + 1, y: r.midY - 8, width: 16, height: 16); (it.on ? blue : ink.withAlphaComponent(over == i ? 0.2 : 0.12)).setFill(); NSBezierPath(roundedRect: b, xRadius: 4, yRadius: 4).fill(); if it.on { NSColor.white.setStroke(); let p = NSBezierPath(); p.move(to: CGPoint(x: b.minX + 4, y: b.midY)); p.line(to: CGPoint(x: b.minX + 7, y: b.maxY - 4.5)); p.line(to: CGPoint(x: b.maxX - 3.5, y: b.minY + 4.5)); p.lineWidth = 1.8; p.stroke() }; say(t, NSRect(x: b.maxX + 8, y: r.minY, width: r.width - 26, height: r.height), left: true)
            case .size: say("Size", NSRect(x: r.minX, y: r.minY, width: 40, height: r.height), 12, .regular, .secondaryLabelColor, left: true); let l = track(r); ink.withAlphaComponent(0.15).setFill(); NSBezierPath(roundedRect: NSRect(x: l.minX, y: r.midY - 2, width: l.width, height: 4), xRadius: 2, yRadius: 2).fill(); let k = l.minX + l.width * stage.scaleShare; blue.setFill(); NSBezierPath(roundedRect: NSRect(x: l.minX, y: r.midY - 2, width: k - l.minX, height: 4), xRadius: 2, yRadius: 2).fill(); NSColor.white.setFill(); let b = NSBezierPath(ovalIn: NSRect(x: k - 8, y: r.midY - 8, width: 16, height: 16)); b.fill(); ink.withAlphaComponent(0.25).setStroke(); b.lineWidth = 0.7; b.stroke()
            case .light: pad(r, i); ink.withAlphaComponent(0.18).setFill(); NSBezierPath(roundedRect: NSRect(x: r.midX - 7, y: r.maxY - 20, width: 14, height: 14), xRadius: 2, yRadius: 2).fill(); let q = sun(r); NSColor(red: 1, green: 0.72, blue: 0.2, alpha: 0.25).setFill(); NSBezierPath(ovalIn: NSRect(x: q.x - 12, y: q.y - 12, width: 24, height: 24)).fill(); NSColor(red: 1, green: 0.72, blue: 0.2, alpha: 1).setFill(); NSBezierPath(ovalIn: NSRect(x: q.x - 7, y: q.y - 7, width: 14, height: 14)).fill(); say("Light", NSRect(x: r.minX + 9, y: r.minY + 4, width: 50, height: 16), 11, .regular, .secondaryLabelColor, left: true) }
            if focus == i { ring(r.insetBy(dx: -2, dy: -2), blue, 2) } } }
    private func track(_ r: NSRect) -> NSRect { NSRect(x: r.minX + 46, y: r.minY, width: r.width - 56, height: r.height) }
    private func sun(_ r: NSRect) -> CGPoint { CGPoint(x: r.midX + CGFloat(stage.light.turn) / 90 * (r.width / 2 - 14), y: r.maxY - 12 - CGFloat((stage.light.height - 12) / 76) * (r.height - 24)) }
    private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); return usable.first { items[$0].r.contains(p) } }
    private func slide(_ i: Int, _ p: CGPoint) { let r = items[i].r; switch items[i].look { case .size: let l = track(r); stage.scaleShare = min(1, max(0, (p.x - l.minX) / l.width)); case .light: stage.light = (Float(min(1, max(-1, (p.x - r.midX) / (r.width / 2 - 14))) * 90), Float(12 + 76 * min(1, max(0, (r.maxY - 12 - p.y) / (r.height - 24))))); default: return }; needsDisplay = true; stage.wake() }
    override func mouseMoved(with e: NSEvent) { over = at(e) }
    override func mouseExited(with e: NSEvent) { over = nil }
    override func mouseDown(with e: NSEvent) { focus = nil; down = at(e); if let d = down { slide(d, convert(e.locationInWindow, from: nil)) }; needsDisplay = true }
    override func mouseDragged(with e: NSEvent) { if let d = down { slide(d, convert(e.locationInWindow, from: nil)) } }
    override func mouseUp(with e: NSEvent) { let d = down; down = nil; needsDisplay = true; if let d, d == at(e) { fire(d) } }
    override func rightMouseDown(with e: NSEvent) { stage.closeTray() }
    private func fire(_ i: Int) { items[i].act(); stage.wake(); if stage.tray === self { build() } }
    /// From the keyboard: Tab goes round, Return or Space presses, the arrows move size and light.
    func step(_ d: Int) { let u = usable; focus = u[((focus.flatMap { u.firstIndex(of: $0) } ?? (d > 0 ? -1 : 0)) + d + u.count) % u.count]; needsDisplay = true }
    func press() -> Bool { guard let f = focus, items.indices.contains(f) else { return false }; fire(f); return true }
    func nudge(_ dx: Double, _ dy: Double) -> Bool { guard let f = focus else { return false }; switch items[f].look { case .size: stage.scaleShare += (dx + dy) * 0.05; case .light: stage.light = (min(90, max(-90, stage.light.turn + Float(dx) * 6)), min(88, max(12, stage.light.height + Float(dy) * 5))); default: return false }; needsDisplay = true; stage.wake(); return true }
}
