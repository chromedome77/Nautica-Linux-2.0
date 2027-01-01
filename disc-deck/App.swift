import AppKit
import Dispatch
import Foundation
let resources = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
private let about = (try? Data(contentsOf: resources.deletingLastPathComponent().appendingPathComponent("Info.plist"))).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] } ?? [:]
/// Name, version and the rest come from the bundle, so that each device app only brings its own Info.plist.
func identity(_ k: String) -> String { about[k] as? String ?? "" }
let appName = identity("CFBundleName")
@main struct Start { @MainActor static func main() { setenv("PACIFIC_APP_NAME", appName, 1); let app = App(); NSApplication.shared.delegate = app; withExtendedLifetime(app) { NSApplication.shared.run() } } }
@MainActor final class App: NSObject, NSApplicationDelegate {
    var window: NSWindow!
    func applicationDidFinishLaunching(_ n: Notification) {
        let s = Stage(frame: NSRect(x: 0, y: 0, width: 980, height: 720)); s.begin(); s.surround = { [unowned self] in present(s, bare: $0) }; present(s, bare: s.bare)
    }
    /// Shows the same device in an ordinary window, or by itself on the desktop. The new window comes first, because the app ends with its last one.
    func present(_ s: Stage, bare: Bool) {
        floatFrame(bare ? 0 : 1); let old = window, r = NSRect(origin: .zero, size: bare ? s.floatSize : NSSize(width: 980, height: 720)); let w = NSWindow(contentRect: r, styleMask: bare ? .borderless : [.titled, .resizable, .miniaturizable, .closable], backing: .buffered, defer: false)
        w.title = appName; if bare { w.isOpaque = false; w.backgroundColor = .clear } else { w.contentMinSize = NSSize(width: 620, height: 460) }
        old?.contentView = NSView(); s.bare = bare; s.frame = r; w.contentView = s; window = w; w.center(); w.makeKeyAndOrderFront(nil); if bare, s.front { floatFront(w._handle, Int32(s.place0.x), Int32(s.place0.y), Int32(r.width), Int32(r.height)) }; w.makeFirstResponder(s); s.place(); s.wake(); old?.close()
    }
    func applicationWillTerminate(_ n: Notification) { if let s = window?.contentView as? Stage, s.tray != nil { s.closeTray() }; (window?.contentView as? Stage)?.player.stop(); Memory.save() }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { true }
}
/// The one button that is meant to be clicked. Always blue, also when the desktop's accent is gray, which NSButton here can't do.
@MainActor final class Primary: NSView {
    let title: String; var act: () -> Void = {}; var down = false { didSet { needsDisplay = true } }
    init(title: String) { self.title = title; super.init(frame: .zero) }
    required init?(coder: NSCoder) { nil }
    override func draw(_ r: CGRect) { (down ? NSColor(red: 0, green: 0.36, blue: 0.82, alpha: 1) : NSColor(red: 0.04, green: 0.48, blue: 1, alpha: 1)).setFill(); NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        let t = NSAttributedString(string: title, attributes: [.font: NSFont.systemFont(ofSize: 13, weight: .medium), .foregroundColor: NSColor.white]), s = t.size(); t.draw(at: CGPoint(x: (bounds.width - s.width) / 2, y: (bounds.height - s.height) / 2)) }
    override func mouseDown(with e: NSEvent) { down = true }
    override func mouseUp(with e: NSEvent) { down = false; if bounds.contains(convert(e.locationInWindow, from: nil)) { act() } }
}
/// The window: shows the device, turns pointer and keys into camera, light and device actions.
@MainActor final class Stage: NSView {
    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    let device = deviceCreate(resources.appendingPathComponent("Shaders").path), player: Player; let model: Model?; var fault = ""
    var home: Eye { model?.home ?? eye }
    override init(frame: NSRect) { do { model = try Model(resources.appendingPathComponent("Device.plist")) } catch { model = nil; fault = "The device file can't be read. \(error.localizedDescription)" }
        tall = model?.tall ?? 0.921; zoom = Memory.number("size") ?? model?.width ?? 760; player = Player(machine(for: model)); super.init(frame: frame); eye = home; floatSize = fitted().size }
    required init?(coder: NSCoder) { nil }
    var eye = Eye(), light: (turn: Float, height: Float) = (-26, 46), theme = Memory.text("theme") ?? ""
    var pressed: [String: Double] = [:], held: String?, drag: ((CGPoint, CGPoint) -> Void)?, last = CGPoint.zero, down = CGPoint.zero, moved = false, grabbed = ""
    var turning: (from: Eye, to: Eye, at: Double, time: Double, then: () -> Void)?, tray: Panel?, front = Memory.number("front") != 0, place0 = CGPoint(x: Memory.number("x") ?? -1, y: Memory.number("y") ?? -1)
    var sign = false, timer: DispatchSourceTimer?, before = 0.0, actions: [() -> Void] = [], fixed = 0, buttons: [NSButton] = [], primary = Primary(title: "Open Music…"), themes = NSPopUpButton(frame: .zero, pullsDown: false)
    /// Without a window around it: no table, no buttons, the desktop shows through.
    var bare = Memory.number("bare") != 0, surround: (Bool) -> Void = { _ in }, floatSize: NSSize = .zero, zoom: Double; let tall: Double
    var strip: CGFloat { bare ? 0 : 52 }
    /// Where the device is drawn: beside the card, if that is open. Sections need room on both sides to be moved, so there the card stands in that room.
    private var roomy: Bool { bare && player.machine.rack != nil }
    var canvas: CGRect { let t = roomy ? 0 : tray.map { $0.wide + 12 } ?? 0; return CGRect(x: trayLeft ? t : 0, y: 0, width: max(2, bounds.width - t), height: max(2, bounds.height - strip)) }
    var trayLeft = false
    /// From the foot to the side of the device where the card is, for each point of its size. The window has room for turning, which would leave a gap.
    private var side = 0.5
    /// The window for a device by itself, and where the middle of its foot is in it. A device in sections gets as much as it needs, more while they can be moved.
    func fitted() -> (size: NSSize, foot: CGPoint) {
        var w = zoom, h = zoom * tall; if let k = player.machine.rack { let u = units(k), s = pointsPerUnit(u); w = u.w * s; h = u.h * s; if let t = tray { return (NSSize(width: max(w, 2 * (reach(k) + 4)).rounded(), height: max(h, Double(t.tall) + 8).rounded()), CGPoint(x: max(w, 2 * (reach(k) + 4)) / 2, y: max(h, Double(t.tall) + 8))) } }
        let t = tray.map { ($0.tall, Double($0.wide) + 12) } ?? (0, 0), high = max(h, Double(t.0) + 8)
        return (NSSize(width: (w + t.1).rounded(), height: high.rounded()), CGPoint(x: (trayLeft ? t.1 : 0) + w / 2, y: high)) }
    /// From the middle of the sections to the far edge of the card beside them. The front is nearer than the middle, hence a little wider.
    private func reach(_ k: Rack) -> Double { k.extent.w * 0.55 * pointsPerUnit(units(k)) + 20 + Double(tray?.wide ?? 0) }
    private var screen: (w: Double, h: Double) { var w: Int32 = 0, h: Int32 = 0; floatScreen(window?._handle, &w, &h); return (Double(w), Double(h)) }
    private func units(_ k: Rack) -> (w: Double, h: Double) { let e = k.extent, apart = tray is Tray, wide = e.w + (apart ? 2 * (Rack.width + k.gap) : 0), high = !apart ? e.h : k.units.reduce(40) { $0 + $1.height }; return (wide + 186, high + 105 + 0.3 * (e.w - Rack.width)) }
    private func pointsPerUnit(_ u: (w: Double, h: Double)) -> Double { let c = screen; return min(zoom / 337, tray == nil ? c.w / u.w : (c.w - Double(tray?.wide ?? 0) - 40) / ((player.machine.rack?.extent.w ?? u.w) * 1.1), c.h / u.h) }
    /// Gives the window its new size around the device, whose foot stays where it is.
    func reframe() { guard bare else { tray?.build(); place(); wake(); return }; let old = foot, f = fitted(); tray?.build(); foot = f.foot; if f.size != floatSize { floatSize = f.size; window?.setContentSize(f.size); if front { shift(old.x - f.foot.x, old.y - f.foot.y) } }; if tray != nil { nudged += keepOnScreen() }; place(); wake() }
    private var foot = CGPoint.zero, nudged = 0.0
    private var before0: [[Int]] = []
    /// A new arrangement, or the card, may reach over the edge of the screen: all of it moves over. `by` what it moved.
    private func keepOnScreen() -> Double { guard roomy, front, let k = player.machine.rack else { return 0 }; let x = screen.w - Double(floatRoom(window?._handle)) + foot.x, card = tray.map { 20 + Double($0.wide) } ?? 0, half = k.extent.w * 0.55 * pointsPerUnit(units(k)) + 8, l = half + (trayLeft ? card : 0), r = half + (trayLeft ? 0 : card), to = l + r > screen.w ? (screen.w + l - r) / 2 : min(screen.w - r, max(l, x)); if abs(to - x) >= 1 { shift(to - x, 0); return to - x }; return 0 }
    /// The slider: 0 smallest, 1 largest.
    var scaleShare: Double { get { let r = bare ? log(zoom / 300) / log(1500.0 / 300) : log(2400 / Double(eye.distance)) / log(2400.0 / 220); return min(1, max(0, r)) }
        set { let v = min(1, max(0, newValue)); if bare { zoom = 300 * pow(1500.0 / 300, v); Memory.keep("size", zoom); reframe() } else { eye.distance = Float(2400 / pow(2400.0 / 220, v)) } } }
    func begin() {
        if device == nil { fault = "3D graphics can't start. " + String(cString: deviceError()) }
        if model?.themes.contains(theme) != true { theme = model?.themes.first ?? "" }; reload()
        func button(_ t: String, _ act: @escaping () -> Void) { let b = NSButton(title: t, target: self, action: Selector(Stage.tapped)); b.tag = actions.count; actions.append(act); buttons.append(b); addSubview(b) }
        addSubview(primary); primary.act = { self.open(); self.wake() }; button("3D") { self.view(false) }; button("2D") { self.view(true) }; button(player.machine.special) { self.player.machine.act(self.player) }; button("Reset View") { self.eye = self.home; self.light = (-26, 46) }; button("Hide Window") { self.float(true) }
        for t in model?.themes ?? [] { themes.addItem(withTitle: t) }; themes.selectItem(withTitle: theme); themes.target = self; themes.action = Selector(Stage.picked); addSubview(themes)
        foot = fitted().foot; registerForDraggedTypes([.fileURL]); _scrolled = { [unowned self] p, _, dy in scrolled(p, dy) }; menus(); place(); let found = Player.music(in: [FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")]); if !found.isEmpty { player.load(found) }; player.shelf.scan { [weak self] in guard let self else { return }; if player.tracks.isEmpty, let a = player.shelf.albums.first { player.load(a.files, at: a.start) }; wake() }; wake()
    }
    func reload() { if let device, let model, !model.load(device, theme: theme, texts: [:]) { fault = String(cString: deviceError()) }; needsDisplay = true }
    override func setFrameSize(_ s: NSSize) { super.setFrameSize(s); place() }
    func place() { if let t = tray { let far = roomy ? player.machine.rack.map { reach($0) } : nil; t.frame = NSRect(x: far.map { trayLeft ? foot.x - $0 : foot.x + $0 - t.wide } ?? (!bare ? bounds.width - t.wide - 6 : trayLeft ? max(0, foot.x - side * zoom - 16 - t.wide) : min(bounds.width - t.wide, foot.x + side * zoom + 16)), y: bare ? max(0, bounds.height - t.tall - 4) : max(8, (bounds.height - strip - t.tall) / 2), width: t.wide, height: t.tall) }; guard buttons.count == 5 else { return }; for v in [primary, themes] + buttons { v.isHidden = bare }; if bare { return }; let y = bounds.height - strip + 12; primary.frame = NSRect(x: 16, y: y, width: 118, height: 28); var x: CGFloat = 150; for (i, w) in [48, 48, 92, 98, 108].enumerated() { buttons[i].frame = NSRect(x: x, y: y, width: CGFloat(w), height: 28); x += CGFloat(w) + (i == 1 ? 16 : 6) }; themes.frame = NSRect(x: max(x + 10, bounds.width - 146), y: y, width: 130, height: 28) }
    // Runs only while something moves; a device at rest costs nothing.
    func wake() { needsDisplay = true; guard timer == nil else { return }; before = ProcessInfo.processInfo.systemUptime; let t = DispatchSource.makeTimerSource(queue: .main); t.schedule(deadline: .now(), repeating: .milliseconds(16), leeway: .milliseconds(1))
        t.setEventHandler { [weak self] in guard let self else { return }; let now = ProcessInfo.processInfo.systemUptime, dt = min(0.1, now - self.before); self.before = now; self.player.advance(dt); self.swing(dt); if let h = self.held { self.player.machine.hold(h, dt, self.player) }; self.buttons[2].title = self.player.machine.special; if let t = self.tray, self.sign != self.player.playing { self.sign = self.player.playing; t.build() }; self.tray?.advance(dt); if let f = self.flight, f.advance(dt) { self.land(f) }
            for (k, v) in self.pressed { let to = self.held == k ? 1.0 : 0; let n = v + (to - v) * min(1, dt * 22); self.pressed[k] = n < 0.01 && to == 0 ? nil : n }
            self.needsDisplay = true; if !self.player.moving && self.turning == nil && self.flight == nil && self.tray?.moving != true && self.pressed.isEmpty && self.held == nil { self.timer?.cancel(); self.timer = nil } }
        timer = t; t.resume() }
    func poses() -> [Pose] { return (model?.nodes ?? []).map { n in var q = Pose(parent: n.parent, px: n.pivot[0], py: n.pivot[1], pz: n.pivot[2], ax: n.axis[0], ay: n.axis[1], az: n.axis[2], angle: 0, mx: 0, my: 0, mz: -n.press * Float(pressed[n.name] ?? 0), gx: 1, gy: 1, gz: 1); player.machine.pose(n, &q, player); return q } }
    private var lastFov: Float = 24, lastFar: Float = 1000
    override func draw(_ r: CGRect) {
        guard let c = NSGraphicsContext.current?.cgContext else { return }; if !bare || !fault.isEmpty { NSColor.windowBackgroundColor.setFill(); bounds.fill() }; let v = canvas
        guard fault.isEmpty, let device, let model else { NSAttributedString(string: fault, attributes: [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor.labelColor]).draw(in: v.insetBy(dx: 40, dy: 60)); return }
        if tray is Tray { pictures(device, model) }; for (k, t) in player.machine.words(player) { if let i = model.labels[k] { deviceText(device, i, t) } }
        let lit = player.machine.lights(player); if !lit.isEmpty { deviceLights(device, lit, Int32(lit.count / 2)) }; var s = model.studio; s.bare = bare ? 1 : 0; let a = light.turn * .pi / 180, b = light.height * .pi / 180; s.key = (sin(a) * cos(b), sin(b), cos(a) * cos(b)); let p = poses(); defer { tray?.needsDisplay = true }
        var e = eye; if let k = player.machine.rack { let x = k.extent, u = bare ? units(k) : (w: x.w + 140, h: max(x.h + 75, 1) + 0.3 * (x.w - Rack.width)), high = bare ? v.height / pointsPerUnit(u) : max(u.h, u.w * v.height / v.width) // the picture of a window stays 24 degrees or narrower: wide arrangements are seen from further away
            if bare { e.distance = Float(max(1030, 1.9 * x.w)); e.fov = Float(2 * atan(high / 2 / Double(e.distance)) * 180 / .pi); e.ty = 166; e.sy += Float(-1 + (128 + 0.97 * 333) / high) } else { e.distance *= Float(high / 408); e.ty = Float(x.h / 2) } }
        else if bare { e.distance = model.alone; e.sy += model.rise; if v.height > v.width * tall { e.distance *= Float(v.height / v.width / tall) } } else if v.width / v.height < 1.25 { e.distance *= Float(1.25 * v.height / v.width) }
        let density: Float = deviceSoftware(device) != 0 && (drag != nil || turning != nil || player.moving) ? 1 : v.width > 1500 ? 1.25 : 2
        lastFov = e.fov; lastFar = e.distance; if deviceDraw(device, p, Int32(p.count), e, s, c._handle, Int32(v.minX), 0, Int32(v.width), Int32(v.height), density) == 0 { fault = String(cString: deviceError()); needsDisplay = true } else if bare { let t = tray?.frame ?? .zero; floatShape(window?._handle, device, Int32(v.minX), 0, tray == nil ? nil : [Float(t.minX), Float(t.minY), Float(t.width), Float(t.height)]) }
    }
    /// The device in each theme, once for each opening of the card.
    var thumb: NSSize { tall > 1 ? NSSize(width: 46, height: 84) : NSSize(width: 60, height: 50) }
    private var shown = false
    private func pictures(_ d: OpaquePointer, _ m: Model) { guard !shown else { return }; shown = true; var s = m.studio; s.bare = 1; var e = m.home; e.yaw = 22; e.pitch = 12; e.distance = m.home.distance * (tall > 1 ? 0.93 : 1.12); let k = player.machine.rack?.units
        let p = m.nodes.map { n -> Pose in var q = Pose(parent: n.parent, px: n.pivot[0], py: n.pivot[1], pz: n.pivot[2], ax: n.axis[0], ay: n.axis[1], az: n.axis[2], angle: 0, mx: 0, my: 0, mz: 0, gx: 1, gy: 1, gz: 1); if k?.contains(where: { $0.name == n.name }) != true { player.machine.pose(n, &q, player) }; return q }
        for (i, t) in m.themes.prefix(16).enumerated() { m.tint(d, t); if deviceDraw(d, p, Int32(p.count), e, s, nil, 0, 0, Int32(thumb.width), Int32(thumb.height), 3) != 0 { deviceKeep(d, Int32(i)) } }; m.tint(d, theme) }
    // MARK: pointer
    func part(_ p: CGPoint) -> String { guard let device, let model, canvas.contains(p) else { return "" }; let i = Int(devicePick(device, Float(p.x - canvas.minX), Float(p.y), nil)); return model.parts.indices.contains(i) ? model.parts[i] : "" }
    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self); turning = nil; let p = convert(e.locationInWindow, from: nil); guard canvas.contains(p) else { return }; down = p; last = p; moved = false; grabbed = part(p)
        if e.modifierFlags.contains(.option) { grabbed = ""; drag = { [unowned self] a, b in light.turn += Float(b.x - a.x) * 0.5; light.height = min(88, max(12, light.height - Float(b.y - a.y) * 0.4)) } }
        else if e.modifierFlags.contains(.shift), bare, front { grabbed = ""; drag = { [unowned self] _, b in carry(b) } }
        else if e.modifierFlags.contains(.shift), bare { grabbed = ""; drag = nil; floatCarry(window?._handle); return }
        else if e.modifierFlags.contains(.shift) { grabbed = ""; drag = { [unowned self] a, b in pan(b.x - a.x, b.y - a.y) } }
        else if let k = player.machine.rack, tray is Tray, let u = k.index(grabbed) { k.grab(u); tray?.alphaValue = 0.3; let s = 2 * tan(Double(lastFov) / 2 * .pi / 180) * Double(lastFar) / Double(canvas.height); drag = { a, b in k.pull(Double(b.x - a.x) * s, -Double(b.y - a.y) * s) } }
        else if twist(grabbed, 0) { drag = { [unowned self] a, b in _ = twist(grabbed, Double((b.x - a.x) - (b.y - a.y)) / 220) } }
        else if player.machine.pull(grabbed, by: 0, ended: false, player) { drag = { [unowned self] a, b in _ = player.machine.pull(grabbed, by: Double(b.x - a.x) / 420, ended: false, player) } }
        else if let n = model?.nodes.first(where: { $0.name == grabbed }), n.press > 0 { held = grabbed; pressed[grabbed] = pressed[grabbed] ?? 0.02; drag = nil }
        else { drag = { [unowned self] a, b in if eye.flat == 1 { if bare { return }; pan(b.x - a.x, b.y - a.y) } else { eye.yaw -= Float(b.x - a.x) * 0.4; eye.pitch = min(89, max(1, eye.pitch + Float(b.y - a.y) * 0.35)) } } }
        wake()
    }
    /// In the front layer the window doesn't follow the pointer by itself. Its own origin moves, so the distance to the place that was pressed is what is left to go.
    func carry(_ p: CGPoint) { shift(p.x - down.x, p.y - down.y) }
    func shift(_ dx: CGFloat, _ dy: CGFloat) { var x = Int32(dx), y = Int32(dy); floatMove(window?._handle, &x, &y); if tray == nil { Memory.keep("x", Int(x)); Memory.keep("y", Int(y)) }; place0 = CGPoint(x: Int(x), y: Int(y)) }
    func keepFront(_ on: Bool) { if tray != nil { closeTray() }; front = on; Memory.keep("front", on ? 1 : 0); if bare { surround(true) } }
    /// Turns the knob that is called `part`, if it is one.
    func twist(_ part: String, _ by: Double, wheel: Bool = false) -> Bool { if part == "volume" { if by != 0 { turn(Float(by)) }; return true }; return player.machine.turn(part, by: by, wheel: wheel, player) }
    func turn(_ by: Float) { player.volume += by; player.tell("VOLUME \(Int((player.volume * 100).rounded()))") }
    /// By itself the device gets larger with its window; in a window the eye comes closer.
    func grow(_ by: Double) { if bare { zoom = min(1500, max(300, zoom * by)); Memory.keep("size", zoom); reframe() } else { eye.distance = min(2400, max(220, eye.distance / Float(by))) } }
    func pan(_ dx: CGFloat, _ dy: CGFloat) { eye.sx += Float(2 * dx / canvas.width); eye.sy -= Float(2 * dy / canvas.height) }
    override func mouseDragged(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil); if hypot(p.x - down.x, p.y - down.y) > 3 { moved = true }; if moved { drag?(last, p); last = p; wake() } }
    override func mouseUp(with e: NSEvent) { if let k = player.machine.rack, k.holding { k.drop(); tray?.alphaValue = 1; grabbed = ""; drag = nil; reframe(); return }; let p = convert(e.locationInWindow, from: nil); if let h = held { if part(p) == h { player.machine.key(h, player) }; held = nil } else { _ = player.machine.pull(grabbed, by: 0, ended: true, player); if !moved, !grabbed.isEmpty { player.machine.tap(grabbed, player) } }; grabbed = ""; drag = nil; wake() }
    /// The kit gives plain views no scrollWheel; this is its hook, in steps of a wheel.
    func scrolled(_ p: CGPoint, _ dy: CGFloat) { let d = Float(dy); if !twist(part(p), Double(d) * 0.03, wheel: true) { grow(exp(Double(d) * 0.09)) }; wake() }
    override func keyDown(with e: NSEvent) { if let t = tray { switch e.keyCode { case 0xff1b: closeTray(); return; case 0xff09: t.step(e.modifierFlags.contains(.shift) ? -1 : 1); return; case 0xfe20: t.step(-1); return; case 0xff0d, 0x20: if t.press() { return }; case 0xff51: if t.nudge(-1, 0) { return }; case 0xff53: if t.nudge(1, 0) { return }; case 0xff52: if t.nudge(0, 1) { return }; case 0xff54: if t.nudge(0, -1) { return }; case 0xffff, 0xff08: if t.erase() { return }; default: break } }; switch e.keyCode { /* X11's numbers: Return, ←, →, ↓, ↑ */ case 0xff0d: open(); case 0xff51: player.skip(-1); case 0xff53: player.skip(1); case 0xff54: turn(-0.05); case 0xff52: turn(0.05); default: let shift = e.modifierFlags.contains(.shift); switch (e.charactersIgnoringModifiers?.lowercased()).map({ shift && $0 != "+" ? $0.uppercased() : $0 }) { case " ": player.play(); case "l", "f", "L", "F": player.machine.act(player); case "+", "=": grow(1.15); case "-": grow(1 / 1.15); case "2": view(true); case "3": view(false); case "0": eye = home; case let c?: guard player.machine.typed(c, player) else { super.keyDown(with: e); return }; default: super.keyDown(with: e); return } }; wake() }
    override func draggingEntered(_ s: any NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ s: any NSDraggingInfo) -> Bool { dropped(s, play: true) }
    func dropped(_ s: any NSDraggingInfo, play: Bool) -> Bool { let u = (s.draggingPasteboard.readObjects(forClasses: [NSURL.self], options: nil) ?? []).compactMap { $0 as? URL }; guard !u.isEmpty else { return false }; take(u, play: play); return true }
    /// The device turns to face you, then says what it can do.
    override func rightMouseDown(with e: NSEvent) { if tray != nil { closeTray(); return }; guard canvas.contains(convert(e.locationInWindow, from: nil)) else { return }; drag = nil; held = nil; face { [weak self] in self?.speak() } }
    func face(_ then: @escaping () -> Void) { var to = eye; if eye.flat == 0 { to.yaw = (eye.yaw / 360).rounded() * 360; to.pitch = bare ? 14 : home.pitch /* lower, the table's far edge shows */ }; let far = max(abs(to.yaw - eye.yaw), abs(to.pitch - eye.pitch)); turning = (eye, to, 0, far < 1 ? 0.01 : 0.3 + Double(far) / 400, then); wake() }
    func swing(_ dt: Double) { guard var t = turning else { return }; t.at = min(1, t.at + dt / t.time); let k = Float(t.at * t.at * (3 - 2 * t.at)); eye.yaw = t.from.yaw + (t.to.yaw - t.from.yaw) * k; eye.pitch = t.from.pitch + (t.to.pitch - t.from.pitch) * k; turning = t
        if t.at == 1 { turning = nil; needsDisplay = true; DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { MainActor.assumeIsolated { t.then() } } } }
    /// Where the device is in the last picture.
    func outline() -> NSRect { var b: [Float] = [0, 0, 0, 0]; guard let device, deviceBounds(device, &b) != 0 else { return canvas }; return NSRect(x: Double(b[0]), y: Double(b[1]), width: Double(b[2]), height: Double(b[3])).intersection(canvas) }
    func speak() { guard tray == nil else { return }; shown = false; show(Tray(self)) }
    private func show(_ t: Panel) { let o = outline(), room = CGFloat(floatRoom(window?._handle)); nudged = 0; before0 = player.machine.rack?.columns ?? []; trayLeft = bare && front && room < o.maxX + t.wide + 28 && CGFloat(screen.w) - room + o.minX > t.wide + 28; side = (trayLeft ? foot.x - o.minX : o.maxX - foot.x) / zoom; tray = t; addSubview(t); player.machine.rack?.open = t is Tray; player.machine.rack?.stir(); reframe() }
    func closeTray() { tray?.removeFromSuperview(); tray = nil; player.machine.rack?.open = false; player.machine.rack?.stir(); player.machine.rack?.drop(); trayLeft = false; reframe(); if nudged != 0 { shift(-nudged, 0); nudged = 0 }; if player.machine.rack?.columns ?? [] != before0 { _ = keepOnScreen() }; window?.makeFirstResponder(self) }
    // MARK: actions
    func float(_ on: Bool) { guard on != bare else { return }; if tray != nil { closeTray() }; Memory.keep("bare", on ? 1 : 0); surround(on) }
    func view(_ flat: Bool) { eye = flat ? model?.straight ?? home : home; wake() }
    // MARK: music
    /// Pictures of what the device plays, made when the drawer first opens.
    lazy var media = Media(player.machine.medium, wide: 172)
    private(set) var flight: Flight?
    func open() { guard !(tray is Drawer) else { return }; if tray != nil { closeTray() }; player.shelf.scan { [weak self] in self?.wake() }; face { [weak self] in guard let self, tray == nil else { return }; show(Drawer(self)) } }
    /// Sends something through the air. A second one lets the first arrive at once.
    func launch(_ f: Flight) { if let old = flight { land(old) }; flight = f; f.at = 0; wake() }
    private func land(_ f: Flight) { flight = nil; f.removeFromSuperview(); f.done() }
    /// Puts an album into the device: it opens, the album flies in, and it plays.
    func put(_ a: Album, _ f: Flight) { if !player.on { player.power() }; player.stop(); player.machine.receive(); var o = outline(); if let q = player.machine.rack?.share("deck") { o = NSRect(x: o.minX + o.width * q.x, y: o.minY + o.height * q.y, width: 0, height: 0) } else { o = NSRect(x: o.midX, y: o.midY, width: 0, height: 0) }
        let w = f.frame.width * 0.55, h = f.frame.height * 0.55; f.to = NSRect(x: o.minX - w / 2, y: o.minY - h / 2, width: w, height: h); f.time = 0.5; f.landed = { [unowned self] in player.machine.open }; f.done = { [unowned self] in player.load(a.files, at: a.start); player.play(); tray?.needsDisplay = true }; launch(f) }
    /// Something dropped or chosen. On the drawer it only goes into it, otherwise the first of it goes into the device.
    func take(_ u: [URL], play: Bool) { guard let a = player.shelf.add(u).first else { player.tell("NO MUSIC FOUND"); wake(); return }; if play { player.machine.load(); player.load(a.files, at: a.start) }; wake() }
    func browse() { let p = NSOpenPanel(); p.canChooseDirectories = true; p.allowsMultipleSelection = true; p.prompt = "Insert"; if asking({ p.runModal() }) == .OK { take(p.urls, play: true) } }
    /// A dialog of ours would open behind a device that stays in front.
    func asking<T>(_ f: () -> T) -> T { floatYield(window?._handle, 1); defer { floatYield(window?._handle, 0) }; return f() }
    func choose(_ t: String) { theme = t; Memory.keep("theme", t); themes.selectItem(withTitle: t); reload(); wake() }
    func tapped(_ b: NSButton) { actions[b.tag](); window?.makeFirstResponder(self); wake() }
    func picked(_ b: NSPopUpButton) { if let t = b.titleOfSelectedItem { choose(t) }; window?.makeFirstResponder(self) }
    func invoke(_ i: NSMenuItem) { if actions.indices.contains(i.tag) { actions[i.tag]() }; wake() }
    func about() { let a = NSAlert(); a.messageText = appName; a.informativeText = "Version \(identity("CFBundleShortVersionString")) (\(identity("CFBundleVersion")))\n\(identity("CFBundleDeveloperName"))\n\n" + (device.map { String(cString: deviceName($0)) } ?? ""); a.addButton(withTitle: "OK"); _ = asking { a.runModal() } }
    func help() { let a = NSAlert(); a.messageText = "Using the player"; a.informativeText = "Drag to turn the device, Shift-drag to move it, scroll to make it larger or smaller.\nHide Window in the View menu leaves only the device on the desktop. Right-click it: it turns to you and a card shows what it can do. Right-click again, or press Escape, to close it.\nOption-drag moves the light and its shadows.\nOpen Music pulls out the drawer. Click one to put it in, or drag it over. Music that you drop on the player goes into the drawer too.\n\(player.machine.help)\n\nSpace plays and pauses, ← and → change the track, ↑ and ↓ the volume, + and − change the size."; a.addButton(withTitle: "OK"); _ = asking { a.runModal() } }
    func menus() {
        let bar = NSMenu(); func menu(_ t: String) -> NSMenu { let i = NSMenuItem(), m = NSMenu(title: t); i.title = t; i.submenu = m; bar.addItem(i); return m }
        func item(_ m: NSMenu, _ t: String, _ k: String = "", _ act: @escaping () -> Void) { let i = m.addItem(withTitle: t, action: Selector(Stage.invoke), keyEquivalent: k); i.target = self; i.tag = actions.count; actions.append(act) }
        let app = menu(appName); item(app, "About " + appName) { self.about() }; item(app, "Quit " + appName, "q") { NSApp.terminate(nil) }
        let file = menu("File"); item(file, "Open Music…", "o") { self.open() }; item(file, "Choose Files…", "O") { self.browse() }; item(file, "Close Window", "w") { self.window?.close() }
        let c = menu("Controls"); item(c, "Play or Pause") { self.player.play() }; item(c, "Stop", ".") { self.player.stop() }; item(c, "Next Track") { self.player.skip(1) }; item(c, "Previous Track") { self.player.skip(-1) }; item(c, player.machine.command.title, player.machine.command.key) { self.player.machine.act(self.player) }
        let v = menu("View"); item(v, "3D", "3") { self.view(false) }; item(v, "2D", "2") { self.view(true) }; item(v, "Show or Hide Window", "b") { self.float(!self.bare) }; item(v, "Keep in Front") { self.keepFront(!self.front) }; item(v, "Show Options", "i") { self.tray == nil ? self.face { self.speak() } : self.closeTray() }; item(v, "Reset View", "0") { self.eye = self.home; self.light = (-26, 46) }
        let t = menu("Theme"); for n in model?.themes ?? [] { item(t, n) { self.choose(n) } }
        item(menu("Help"), "How to Use", "?") { self.help() }; NSApp.mainMenu = bar; fixed = actions.count
    }
}
