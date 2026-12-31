import AppKit
/// A card beside the device: its options (`Tray`) or its music (`Drawer`).
@MainActor class Panel: NSView {
    unowned let stage: Stage; let wide: CGFloat; var tall: CGFloat = 0
    init(_ s: Stage, wide w: CGFloat) { stage = s; wide = w; super.init(frame: NSRect(x: 0, y: 0, width: w, height: 100)) }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    /// Lays everything out for the present state. Cheap, so it is done after every action.
    func build() {}
    func step(_ d: Int) {}
    func press() -> Bool { false }
    func nudge(_ dx: Double, _ dy: Double) -> Bool { false }
    func erase() -> Bool { false }
    var moving: Bool { false }
    func advance(_ dt: Double) {}
    override func rightMouseDown(with e: NSEvent) { stage.closeTray() }
}
/// The cassette or disc that lies in the drawer: Devices/media.py, drawn once in each colour by the same 3D core.
@MainActor final class Media {
    private let device = deviceCreate(resources.appendingPathComponent("Shaders").path); private(set) var colours = 0; var size = NSSize(width: 172, height: 114)
    private var places: [String: [Double]] = [:], grounds: [NSColor] = [], arts: [String: NSImage] = [:], asked: Set<String> = [], queue: [(String, Album)] = [], busy = false
    /// A cover arrived.
    var changed: () -> Void = {}
    init(_ kind: String, wide: CGFloat) { let url = resources.appendingPathComponent(kind + ".plist"); guard let device, let m = try? Model(url), let raw = (try? Data(contentsOf: url)).flatMap({ try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String: Any] }), m.load(device, theme: "1", texts: [:]) else { return }
        let s = Model.floats(raw["size"]); size = NSSize(width: wide, height: (wide * CGFloat(s[1] / s[0])).rounded()); places = (raw["face"] as? [String: Any] ?? [:]).mapValues { Model.floats($0).map(Double.init) }; var light = m.studio; light.bare = 1
        let p = m.nodes.map { Pose(parent: $0.parent, px: $0.pivot[0], py: $0.pivot[1], pz: $0.pivot[2], ax: $0.axis[0], ay: $0.axis[1], az: $0.axis[2], angle: 0, mx: 0, my: 0, mz: 0, gx: 1, gy: 1, gz: 1) }
        for (i, t) in m.themes.prefix(16).enumerated() { m.tint(device, t); if deviceDraw(device, p, Int32(p.count), m.straight, light, nil, 0, 0, Int32(size.width), Int32(size.height), 3) != 0 { deviceKeep(device, Int32(i)); colours = i + 1 } } }
    private func place(_ n: String, _ r: NSRect) -> NSRect? { places[n].map { NSRect(x: r.minX + r.width * $0[0], y: r.minY + r.height * $0[1], width: r.width * $0[2], height: r.height * $0[3]) } }
    static func say(_ t: String, _ r: NSRect, _ size: CGFloat, _ w: NSFont.Weight, _ c: NSColor, centre: Bool = false) { func text(_ s: String) -> NSAttributedString { NSAttributedString(string: s, attributes: [.font: NSFont.systemFont(ofSize: size, weight: w), .foregroundColor: c]) }
        var s = t, a = text(t); if a.size().width > r.width { let keep = max(1, Int(CGFloat(t.count) * r.width / a.size().width)); s = String(t.prefix(keep)); a = text(s + "…"); while a.size().width > r.width, s.count > 1 { s.removeLast(); a = text(s + "…") } }; let z = a.size(); a.draw(at: CGPoint(x: centre ? r.midX - z.width / 2 : r.minX, y: r.midY - z.height / 2)) }
    /// Words over up to `n` lines.
    private static func wrap(_ t: String, _ width: CGFloat, _ size: CGFloat, _ n: Int) -> [String] { var o = [""]; for w in t.split(separator: " ").map(String.init) { let next = o[o.count - 1].isEmpty ? w : o[o.count - 1] + " " + w; if o[o.count - 1].isEmpty || o.count == n || NSAttributedString(string: next, attributes: [.font: NSFont.systemFont(ofSize: size, weight: .bold)]).size().width <= width { o[o.count - 1] = next } else { o.append(w) } }; return o }
    func draw(_ a: Album, _ r: NSRect) { guard let c = NSGraphicsContext.current?.cgContext else { return }; let shade = place("cover", r) ?? r; for k in 1...4 { let k = CGFloat(k); NSColor.black.withAlphaComponent(0.10).setFill(); NSBezierPath(roundedRect: NSRect(x: shade.minX - k + 1, y: shade.minY + k, width: shade.width + 2 * k - 2, height: shade.height + k), xRadius: 5 + k, yRadius: 5 + k).fill() }
        guard let device, colours > 0 else { NSColor.gray.setFill(); r.fill(); Media.say(a.title, r.insetBy(dx: 8, dy: 8), 11, .semibold, .white); return }; deviceShow(device, Int32(a.colour(of: colours)), c._handle, Float(r.minX), Float(r.minY), Float(r.width), Float(r.height)); let u = r.width / 172
        if let t = place("title", r), let n = place("note", r) { let ink = NSColor(red: 0.13, green: 0.12, blue: 0.13, alpha: 1); Media.say(a.title, t, 11 * u, .semibold, ink); Media.say(a.note, n, 8.5 * u, .medium, ink.withAlphaComponent(0.8)) }
        if let v = place("cover", r) { if let i = art(a) { i.draw(in: v) } else { let b = v.insetBy(dx: 9 * u, dy: 9 * u); for (k, l) in Media.wrap(a.title, b.width, 14 * u, 3).enumerated() { Media.say(l, NSRect(x: b.minX, y: b.minY + CGFloat(k) * 17 * u, width: b.width, height: 17 * u), 14 * u, .bold, .white) }; NSColor.white.withAlphaComponent(0.55).setFill(); NSRect(x: b.minX, y: b.maxY - 17 * u, width: 22 * u, height: 1.5 * u).fill(); Media.say(a.note, NSRect(x: b.minX, y: b.maxY - 12 * u, width: b.width, height: 12 * u), 9 * u, .regular, NSColor.white.withAlphaComponent(0.85)) }
            let s = NSBezierPath(); s.move(to: CGPoint(x: v.minX, y: v.minY)); s.line(to: CGPoint(x: v.minX + v.width * 0.5, y: v.minY)); s.line(to: CGPoint(x: v.minX, y: v.minY + v.height * 0.8)); s.close(); NSColor.white.withAlphaComponent(0.07).setFill(); s.fill() } }
    // MARK: covers
    /// The picture in the first track, or cover.jpg and the like beside it. Looked up one at a time when it is first shown, kept in the caches.
    private func art(_ a: Album) -> NSImage? { let u = a.files[a.start], k = u.path; if let i = arts[k] { return i }; if asked.insert(k).inserted { queue.append((k, a)); next() }; return nil }
    private func next() { guard !busy, !queue.isEmpty else { return }; busy = true; let (k, a) = queue.removeFirst(), dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches/\(identity("CFBundleIdentifier"))/Covers"); Task.detached { let f = Media.cover(a, dir); await MainActor.run { if let f, let i = NSImage(contentsOfFile: f) { self.arts[k] = i; self.changed() }; self.busy = false; self.next() } } }
    nonisolated static func cover(_ a: Album, _ dir: URL) -> String? { let u = a.files[a.start], fm = FileManager.default, day = ((try? fm.attributesOfItem(atPath: u.path))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0, name = String("\(u.path) \(day)".utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 }, radix: 16), out = dir.appendingPathComponent(name + ".png")
        if let s = (try? fm.attributesOfItem(atPath: out.path))?[.size] as? NSNumber { return s.intValue > 0 ? out.path : nil } // an empty file: there is none
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true); let beside = a.home.map { h in ["cover", "folder", "front", "Cover", "Folder", "Front"].flatMap { n in ["jpg", "jpeg", "png"].map { h.appendingPathComponent(n + "." + $0) } }.filter { fm.fileExists(atPath: $0.path) } } ?? []
        for f in beside.prefix(1) + [u] { let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/ffmpeg"); p.arguments = ["-nostdin", "-v", "error", "-y", "-i", "file:" + f.path, "-an", "-frames:v", "1", "-vf", "scale=372:372:force_original_aspect_ratio=increase,crop=372:372", "-f", "image2", "-c:v", "png", "-update", "1", "file:" + out.path]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; if (try? p.run()) != nil { p.waitUntilExit(); if p.terminationStatus == 0, fm.fileExists(atPath: out.path) { return out.path } } }
        _ = fm.createFile(atPath: out.path, contents: Data()); return nil }
}
/// One cassette or disc on its way between drawer and device. The pointer goes through it.
@MainActor final class Flight: NSView {
    let album: Album, media: Media; var from = NSRect.zero, to = NSRect.zero, at = 0.0, time = 0.5, landed: () -> Bool = { true }, done: () -> Void = {}
    init(_ a: Album, _ m: Media, _ r: NSRect) { album = a; media = m; super.init(frame: r); from = r; to = r }
    required init?(coder: NSCoder) { nil }
    override var isFlipped: Bool { true }
    override func hitTest(_ p: NSPoint) -> NSView? { nil }
    override func draw(_ r: CGRect) { media.draw(album, bounds.insetBy(dx: 8, dy: 8)) }
    /// True when it has arrived.
    func advance(_ dt: Double) -> Bool { at = min(1, at + dt / time); let k = CGFloat(at * at * (3 - 2 * at)), w = from.width + (to.width - from.width) * k, h = from.height + (to.height - from.height) * k, x = from.midX + (to.midX - from.midX) * k, y = from.midY + (to.midY - from.midY) * k - CGFloat(sin(at * .pi)) * 36; frame = NSRect(x: x - w / 2, y: y - h / 2, width: w, height: h); needsDisplay = true; return at == 1 && landed() }
}
/// The music, laid out in a drawer that slides out beside the device: a click puts one in, or it is dragged over. What is in the device leaves its place empty.
@MainActor final class Drawer: Panel {
    private let media: Media, columns = 2, pad: CGFloat = 16, space: CGFloat = 12, top: CGFloat = 44, low: CGFloat = 56
    private var slide = 0.0, offset: CGFloat = 0, lift: [Int: Double] = [:], down: Int?, start = CGPoint.zero, taken: (i: Int, view: Flight)?, focus: Int?
    private var over: Int? { didSet { if over != oldValue { stage.wake() } } }
    private var albums: [Album] { stage.player.shelf.albums }
    init(_ s: Stage) { media = s.media; super.init(s, wide: 388); media.changed = { [weak self] in self?.needsDisplay = true }; build(); registerForDraggedTypes([.fileURL]); _scrolled = { [unowned self] _, _, dy in scroll(dy) }; if let i = loaded { show(i) } }
    required init?(coder: NSCoder) { nil }
    private var rows: Int { max(1, (albums.count + columns - 1) / columns) }
    private var pitch: CGFloat { media.size.height + space }
    private var well: NSRect { NSRect(x: 8, y: top, width: wide - 16, height: tall - top - low) }
    override func build() { tall = top + low + min(CGFloat(max(2, rows)) * pitch + space, 516); offset = min(max(0, offset), most); needsDisplay = true }
    private var most: CGFloat { max(0, CGFloat(rows) * pitch + space - (tall - top - low)) }
    private func spot(_ i: Int) -> NSRect { NSRect(x: pad + CGFloat(i % columns) * (media.size.width + space), y: top + space + CGFloat(i / columns) * pitch - offset, width: media.size.width, height: media.size.height) }
    /// The same place in the window, with room for the shadow.
    private func air(_ i: Int) -> NSRect { spot(i).offsetBy(dx: frame.minX, dy: frame.minY).insetBy(dx: -8, dy: -8) }
    private func show(_ i: Int) { let y = CGFloat(i / columns) * pitch; offset = min(most, max(0, min(max(offset, y + pitch + space - well.height), y))) }
    /// What is in the device now. A track of a loose list counts as its own cassette or disc.
    private var loaded: Int? { let p = stage.player; return albums.firstIndex { $0.files == p.tracks && ($0.start == p.index || !albums.contains { [a = $0] in $0.files == a.files && $0.start != a.start }) } }
    private var close: NSRect { NSRect(x: wide - 36, y: 12, width: 20, height: 20) }
    private var choose: NSRect { NSRect(x: pad, y: tall - 43, width: 128, height: 30) }
    private func bin(_ i: Int) -> NSRect { let r = spot(i); return NSRect(x: r.maxX - 14, y: r.minY - 6, width: 20, height: 20) }
    // MARK: time
    override var moving: Bool { slide < 1 || albums.indices.contains { abs((over == $0 || focus == $0 ? 1 : 0) - (lift[$0] ?? 0)) > 0.01 } }
    override func advance(_ dt: Double) { slide = min(1, slide + dt / 0.3); for i in Set(lift.keys).union([over, focus].compactMap { $0 }) { let to = over == i || focus == i ? 1.0 : 0, n = (lift[i] ?? 0) + (to - (lift[i] ?? 0)) * min(1, dt * 18); lift[i] = to == 0 && n < 0.01 ? nil : abs(to - n) < 0.01 ? to : n }; if seen != stage.player.shelf.version { seen = stage.player.shelf.version; let old = tall; build(); if tall != old { stage.reframe() } }; needsDisplay = true }
    private var seen = 0
    // MARK: drops
    /// What is dropped here only goes on the shelf; beside it the device takes it and plays.
    override func draggingEntered(_ s: any NSDraggingInfo) -> NSDragOperation { .copy }
    override func performDragOperation(_ s: any NSDraggingInfo) -> Bool { stage.dropped(s, play: false) }
    // MARK: picture
    override func draw(_ dirty: CGRect) { guard let c = NSGraphicsContext.current?.cgContext else { return }; c.saveGState(); defer { c.restoreGState() }; c.clip(to: bounds); let s = 1 - slide; c.translateBy(x: CGFloat(s * s * (stage.trayLeft ? 1 : -1)) * wide, y: 0)
        func rgb(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> NSColor { NSColor(red: r, green: g, blue: b, alpha: a) }; let light = rgb(0.95, 0.92, 0.87), body = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), xRadius: 12, yRadius: 12)
        rgb(0.235, 0.215, 0.195).setFill(); body.fill(); rgb(1, 1, 1, 0.14).setStroke(); body.lineWidth = 1; body.stroke(); Media.say(stage.player.machine.medium == "disc" ? "Discs" : "Cassettes", NSRect(x: pad, y: 10, width: 200, height: 24), 14, .semibold, light)
        rgb(1, 1, 1, over == -1 ? 0.22 : 0.1).setFill(); NSBezierPath(ovalIn: close).fill(); light.setStroke(); let x = NSBezierPath(); for d in [1.0, -1.0] { x.move(to: CGPoint(x: close.midX - 3.5, y: close.midY - 3.5 * d)); x.line(to: CGPoint(x: close.midX + 3.5, y: close.midY + 3.5 * d)) }; x.lineWidth = 1.5; x.stroke()
        let w = NSBezierPath(roundedRect: well, xRadius: 6, yRadius: 6); rgb(0.105, 0.095, 0.09).setFill(); w.fill(); c.saveGState(); w.addClip()
        for r in 0..<rows { let y = top + CGFloat(r) * pitch - offset + space / 2 - 2; rgb(1, 1, 1, 0.05).setFill(); NSRect(x: 8, y: y, width: wide - 16, height: 1).fill() }
        let inside = loaded; for (i, a) in albums.enumerated() { var r = spot(i); guard r.maxY > top - 10, r.minY < tall - low + 10 else { continue }
            let away = taken?.i == i || stage.flight.map { $0.album.same(a) } == true; if i == inside && stage.flight == nil || away { let e = NSBezierPath(roundedRect: r.insetBy(dx: 1, dy: 1), xRadius: 6, yRadius: 6); rgb(0, 0, 0, 0.35).setFill(); e.fill(); (focus == i ? rgb(0.04, 0.48, 1) : rgb(1, 1, 1, 0.1)).setStroke(); e.lineWidth = focus == i ? 2 : 1; e.stroke(); Media.say(a.title, NSRect(x: r.minX + 10, y: r.midY - 17, width: r.width - 20, height: 16), 11.5, .semibold, light.withAlphaComponent(0.75), centre: true); if i == inside, !away { Media.say("In the player", NSRect(x: r.minX + 10, y: r.midY + 1, width: r.width - 20, height: 14), 10, .regular, light.withAlphaComponent(0.55), centre: true) }; continue }
            let k = CGFloat(lift[i] ?? 0); r = r.insetBy(dx: -2.5 * k, dy: -1.7 * k).offsetBy(dx: 0, dy: -3 * k); media.draw(a, r); if focus == i { rgb(0.04, 0.48, 1).setStroke(); let f = NSBezierPath(roundedRect: r.insetBy(dx: -2, dy: -2), xRadius: 7, yRadius: 7); f.lineWidth = 2.5; f.stroke() }
            if a.dropped, over == i { let b = bin(i); rgb(0.15, 0.14, 0.13).setFill(); NSBezierPath(ovalIn: b).fill(); NSColor.white.setStroke(); NSBezierPath(ovalIn: b.insetBy(dx: 0.5, dy: 0.5)).stroke(); let p = NSBezierPath(); for d in [1.0, -1.0] { p.move(to: CGPoint(x: b.midX - 3, y: b.midY - 3 * d)); p.line(to: CGPoint(x: b.midX + 3, y: b.midY + 3 * d)) }; p.lineWidth = 1.5; p.stroke() } }
        if albums.isEmpty { Media.say("Drop music or a folder here", NSRect(x: 20, y: well.midY - 22, width: wide - 40, height: 20), 14, .medium, light.withAlphaComponent(0.85), centre: true); Media.say("Music in your Music folder shows up by itself.", NSRect(x: 20, y: well.midY + 2, width: wide - 40, height: 18), 11.5, .regular, light.withAlphaComponent(0.55), centre: true) }
        c.restoreGState(); if most > 0 { let h = max(28, well.height * well.height / (well.height + most)); rgb(1, 1, 1, 0.28).setFill(); NSBezierPath(roundedRect: NSRect(x: wide - 13, y: top + 3 + (well.height - h - 6) * offset / most, width: 3.5, height: h), xRadius: 1.7, yRadius: 1.7).fill() }
        (down == -2 ? rgb(0, 0.36, 0.82) : rgb(0.04, 0.48, 1)).setFill(); NSBezierPath(roundedRect: choose, xRadius: 7, yRadius: 7).fill(); Media.say("Choose Files…", choose, 13, .medium, .white, centre: true)
        let named = (over ?? focus).flatMap { albums.indices.contains($0) ? albums[$0] : nil }; Media.say(!stage.player.shelf.saved ? "Can't save this list" : named.map { $0.title + "  ·  " + $0.note } ?? "Or drop music on the player", NSRect(x: choose.maxX + 14, y: choose.minY, width: wide - choose.maxX - 30, height: 30), 11.5, .regular, light.withAlphaComponent(0.6)) }
    // MARK: hands
    /// An album, or −1 to close, −2 to choose files, −3 to take the one under the pointer out.
    private func at(_ e: NSEvent) -> Int? { let p = convert(e.locationInWindow, from: nil); if close.insetBy(dx: -4, dy: -4).contains(p) { return -1 }; if choose.contains(p) { return -2 }; guard well.contains(p) else { return nil }; if let o = over, albums.indices.contains(o), albums[o].dropped, bin(o).contains(p) { return -3 }; return albums.indices.first { spot($0).contains(p) } }
    override func mouseMoved(with e: NSEvent) { let i = at(e); if i != -3 { over = i } }
    override func mouseExited(with e: NSEvent) { over = nil }
    override func mouseDown(with e: NSEvent) { focus = nil; down = at(e); start = e.locationInWindow; needsDisplay = true }
    override func mouseDragged(with e: NSEvent) { let p = e.locationInWindow; if taken == nil, let i = down, i >= 0, i != loaded, hypot(p.x - start.x, p.y - start.y) > 5 { let f = Flight(albums[i], media, air(i)); stage.addSubview(f); taken = (i, f) }
        if let t = taken { let q = stage.convert(p, from: nil); t.view.setFrameOrigin(NSPoint(x: q.x - t.view.frame.width / 2, y: q.y - t.view.frame.height / 2)); t.view.needsDisplay = true; needsDisplay = true } }
    override func mouseUp(with e: NSEvent) { let d = down; down = nil; needsDisplay = true
        if let t = taken { let q = stage.convert(e.locationInWindow, from: nil); t.view.from = t.view.frame; if stage.outline().insetBy(dx: -24, dy: -24).contains(q) { taken = nil; stage.put(t.view.album, t.view) } else { t.view.to = air(t.i); t.view.time = 0.25; t.view.done = { [weak self] in self?.taken = nil; self?.needsDisplay = true }; stage.launch(t.view) }; return }
        guard let d, d == at(e) else { return }; switch d { case -1: stage.closeTray(); case -2: stage.browse(); case -3: if let o = over { over = nil; stage.player.shelf.remove(albums[o]); stage.wake() }; default: put(d) } }
    private func put(_ i: Int) { guard i != loaded else { stage.player.play(); stage.wake(); return }; let f = Flight(albums[i], media, air(i)); stage.addSubview(f); stage.put(albums[i], f) }
    private func scroll(_ dy: CGFloat) { offset = min(most, max(0, offset - dy * 48)); over = nil; needsDisplay = true }
    // MARK: keys
    override func step(_ d: Int) { guard !albums.isEmpty else { return }; focus = focus.map { ($0 + d + albums.count) % albums.count } ?? loaded ?? 0; show(focus!); stage.wake() }
    override func press() -> Bool { guard let f = focus, albums.indices.contains(f) else { return false }; put(f); return true }
    override func nudge(_ dx: Double, _ dy: Double) -> Bool { guard !albums.isEmpty else { return true }; focus = focus.map { min(albums.count - 1, max(0, $0 + Int(dx) - Int(dy) * columns)) } ?? loaded ?? 0; show(focus!); stage.wake(); return true }
    override func erase() -> Bool { guard let f = focus, albums.indices.contains(f), albums[f].dropped else { return true }; focus = nil; stage.player.shelf.remove(albums[f]); stage.wake(); return true }
}
