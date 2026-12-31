import Foundation
/// Stereo Stack: the music lies on one long tape, the dial of the tuner spreads it out. With folders in ~/Music each one is a station, otherwise each track.
@MainActor final class Stack: Machine {
    private let controls: Controls, winder: Winder, lamps: [String: Int]; private var bars = Columns(36), door = 0.0, opening = 0.0, sides: (Double, Double) = (-90, -90), over = 0.0
    private var folders: [[URL]] = [], began = false, hand: Double?, held = 0.0, dial: Double?, tape = Mixtape(), mixed = false // mixed: the first folder is the mixtape
    init(_ m: Model) { controls = Controls(m.controls); winder = Winder(m.reel); rack = Rack(m.units); lamps = m.lamps; look() }
    let rack: Rack?
    let keepsPlace = true, stopsAtEnd = true, command = (title: "Open or Close Door", key: "l")
    let help = "Right-click and the sections lift apart. Drag one to another place, beside the others or in another order.\nDrag a knob or scroll on it. Click a switch.\nVOLUME, BALANCE, BASS and TREBLE do what they say, LOUDNESS helps quiet music. IR takes away rumble, 8K and 12K take away hiss. TAPE SELECT: Normal is plain, CrO2 softer, Metal warmer. HUE changes the colour of the display.\nTUNING looks for another folder of your Music, or another track if there are no folders.\nREW and FF change the track; hold them to wind. RECORD puts the track on your mixtape, the first station of the dial, or takes it off again. STOP, once it has stopped, opens the door.\nKeys: B, T and N turn bass, treble and balance down, with Shift up. [ and ] tune, L opens the door, O is loudness, H hue, M tape, R record."
    var loaded: Bool { opening == 0 }
    var moving: Bool { rack?.moving == true || opening != door || winder.moving || controls.moving || bars.moving || hand != nil || dial != nil || over > 0 }
    var special: String { door == 0 ? "Open Door" : "Close Door" }
    func load() { door = 0 }
    func act(_ p: Player) { if door == 0 { p.stop(); door = 1 } else { door = 0 } }
    // MARK: stations
    private func look() { let music = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music"), inside = (try? FileManager.default.contentsOfDirectory(at: music, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        let deep = inside.filter { $0.hasDirectoryPath || (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory == true }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        let t = tape.tracks; mixed = !t.isEmpty; folders = ([t, Player.music(in: [music])] + deep.prefix(60).map { Player.music(in: [$0]) }).filter { !$0.isEmpty } }
    private func station(_ p: Player) -> (at: Int, of: Int, folder: Bool) { if folders.count > 1, let i = folders.firstIndex(of: p.tracks) { return (i, folders.count, true) }; return (p.index, max(1, p.tracks.count), false) }
    private func share(_ s: (at: Int, of: Int, folder: Bool)) -> Double { s.of < 2 ? 0.44 : (Double(s.at) + 0.5) / Double(s.of) }
    private func tune(_ i: Int, _ p: Player) { let s = station(p), i = min(s.of - 1, max(0, i)); guard i != s.at, !p.tracks.isEmpty else { return }; if !s.folder { p.go(i, 0); return }
        let ran = p.playing; let list = folders[i]; p.insert(list); p.tell(i == 0 && mixed ? "MIXTAPE" : list[0].deletingLastPathComponent().lastPathComponent.uppercased()); if ran { p.play() } }
    // MARK: the tape
    private func long(_ i: Int, _ p: Player) -> Double { max(1, p.lengths[p.tracks[i]] ?? 240) }
    private func total(_ p: Player) -> Double { p.tracks.indices.reduce(0) { $0 + long($1, p) } }
    private func place(_ p: Player) -> Double { p.tracks.isEmpty ? 0 : min(1, (0..<p.index).reduce(p.time) { $0 + long($1, p) } / total(p)) }
    private func go(_ q: Double, _ p: Player) { var t = min(0.999, max(0, q)) * total(p); for i in p.tracks.indices { if t < long(i, p) { p.go(i, t); return }; t -= long(i, p) } }
    // MARK: hands
    func tap(_ part: String, _ p: Player) { switch part { case "door", "cassette": act(p); case _ where controls.kind(part) == .switch: flip(part, p); default: break } }
    private func flip(_ n: String, _ p: Player) { controls.click(n); let on = controls.on(n)
        switch n { case "tape": p.tell(["NORMAL", "CrO2", "METAL"][Int(controls[n])]); case "loudness": p.tell(on ? "LOUDNESS ON" : "LOUDNESS OFF"); case "rumble": p.tell(on ? "RUMBLE FILTER 30 Hz" : "RUMBLE FILTER OFF"); case "cut8": p.tell(on ? "HIGH CUT 8 kHz" : "8K OFF"); case "cut12": p.tell(on ? "HIGH CUT 12 kHz" : "12K OFF"); default: break } }
    func turn(_ part: String, by: Double, wheel: Bool, _ p: Player) -> Bool {
        if part == "tuning" { if wheel { if by != 0 { tune(station(p).at + (by > 0 ? 1 : -1), p) } } else if by != 0, !p.tracks.isEmpty { dial = min(1, max(0, (dial ?? controls["pointer"]) + by * 0.6)) }; return true }
        guard ["bass", "treble", "balance"].contains(part) else { return false }; if by == 0 { return true }; controls.turn(part, by, centre: true); let v = controls[part] * 2 - 1
        if part == "balance" { p.tell(v == 0 ? "BALANCE CENTRE" : "BALANCE \(v < 0 ? "L" : "R") \(Int((abs(v) * 100).rounded()))") } else { let n = Int((v * 12).rounded()); p.tell("\(part.uppercased()) \(n > 0 ? "+" : n < 0 ? "−" : "")\(abs(n)) dB") }; return true }
    func pull(_ part: String, by: Double, ended: Bool, _ p: Player) -> Bool { if part == "tuning", ended, let d = dial { dial = nil; let s = station(p); tune(Int(d * Double(s.of)), p) }; return false }
    func hold(_ part: String, _ dt: Double, _ p: Player) { guard part == "previous" || part == "next", p.on, !p.tracks.isEmpty else { return }; held += dt; if held > 0.35 { hand = min(0.999, max(0, (hand ?? place(p)) + (part == "next" ? dt : -dt) * 0.12)) } }
    func key(_ part: String, _ p: Player) { if hand != nil { land(p); return }; held = 0; guard p.on || part == "standby" else { return }
        switch part { case "play": if !p.playing { p.play() }; case "pause": if p.playing || p.paused { p.play() }; case "stop": if p.playing || p.paused || p.wantsPlay { p.stop() } else { act(p) }
        case "record": guard p.tracks.indices.contains(p.index) else { p.tell("NO MUSIC"); return }; let u = p.tracks[p.index], plays = mixed && folders.first == p.tracks, on = tape.toggle(u), t = tape.tracks; if mixed { folders.removeFirst() }; mixed = !t.isEmpty; if mixed { folders.insert(t, at: 0) }
            if plays { if t.isEmpty { p.stop(); if let f = folders.first { p.insert(f) } } else { p.replace(t) } }; p.tell(!tape.saved ? "CAN'T SAVE MIXTAPE" : on ? "ON THE MIXTAPE" : "OFF THE MIXTAPE")
        default: p.press(part) } }
    private func land(_ p: Player) { if let q = hand { go(q, p) }; hand = nil; held = 0 }
    func typed(_ c: String, _ p: Player) -> Bool { let up = c != c.lowercased(), step = up ? 0.05 : -0.05
        switch c.lowercased() { case "b": return turn("bass", by: step, wheel: true, p); case "t": return turn("treble", by: step, wheel: true, p); case "n": return turn("balance", by: step, wheel: true, p); case "[": return turn("tuning", by: -1, wheel: true, p); case "]": return turn("tuning", by: 1, wheel: true, p)
        case "o": flip("loudness", p); case "h": flip("hue", p); case "m": flip("tape", p); case "r": key("record", p); default: return false }; return true }
    // MARK: time
    func advance(_ dt: Double, _ p: Player) {
        if !began { began = true; if p.tracks.isEmpty, let f = folders.first { p.insert(f) } }
        let step = dt / 0.5; opening = opening < door ? min(door, opening + step) : max(door, opening - step)
        if hand != nil { idle += dt; if held != seen { seen = held; idle = 0 }; if idle > 0.15 { land(p) } } else { idle = 0 } // let go beside the key
        rack?.advance(dt); winder.advance(dt, to: 1 - (hand ?? place(p)), running: p.playing)
        controls.set("pointer", dial ?? share(station(p))); let heard = p.on ? p.scope(36) : nil
        bars.advance(dt, heard?.bands.map { Stack.rows($0 + 24) }); sides = heard.map { (Double($0.left) + 14, Double($0.right) + 14) } ?? (-90, -90); controls.measure("needleleft", sides.0); controls.measure("needleright", sides.1); over = max(sides.0, sides.1) > 3 ? 0.6 : max(0, over - dt)
        controls.advance(dt); var s = Sound(); s.balance = Float(controls["balance"] * 2 - 1); s.bass = Float((controls["bass"] * 2 - 1) * 12); s.treble = Float((controls["treble"] * 2 - 1) * 12); s.loud = controls.on("loudness") ? 9 * (1 - p.volume) : 0
        s.low = controls.on("rumble") ? 30 : 0; s.high = controls.on("cut8") ? 8000 : controls.on("cut12") ? 12000 : 0; s.tape = Int32(controls["tape"]); p.sound = s
    }
    private var idle = 0.0, seen = 0.0
    /// The printed scale of the display: −24, −18, −6, 0 and +6 dB, each 10 rows apart.
    static func rows(_ dB: Float) -> Float { let m: [Float] = [-24, -18, -6, 0, 6]; if dB <= m[0] { return 0 }; for i in 1..<5 where dB < m[i] { return Float(i - 1) * 10 + 10 * (dB - m[i - 1]) / (m[i] - m[i - 1]) }; return 40 }
    func pose(_ n: Model.Node, _ q: inout Pose, _ p: Player) { if rack?.pose(n, &q) == true { return }; let down: Bool; switch n.name { case "volume": q.angle = n.range[0] + (n.range[1] - n.range[0]) * p.volume; return; case "tuning": q.angle = n.range[0] + (n.range[1] - n.range[0]) * Float(dial ?? controls["pointer"]); return; case "door": q.angle = n.range[1] * Float(smooth(opening)); return
        case "play": down = p.playing || p.paused || p.wantsPlay; case "pause": down = p.paused; case "record": down = p.tracks.indices.contains(p.index) && tape.has(p.tracks[p.index]); case "standby": down = p.on; default: _ = controls.pose(n, &q) || winder.pose(n, &q); return }
        if down { q.mz = min(q.mz, -n.press * 0.6) } }
    func lights(_ p: Player) -> [Float] { var o = [Float](repeating: 0, count: 128); for i in 0..<36 { o[2 * i] = bars.lit[i]; o[2 * i + 1] = bars.stay[i] }; guard p.on else { return o }
        func lamp(_ n: String, _ v: Double) { if let i = lamps[n] { o[2 * i] = Float(v) } }; lamp("power", 1); lamp("standby", 1); lamp("signal", min(1, max(0, (max(sides.0, sides.1) + 30) / 30))); lamp("stereo", p.tracks.isEmpty || dial.map { abs($0 - share(station(p))) > 0.02 } == true ? 0 : 1); lamp("peak", min(1, over * 3))
        o[124] = controls.on("hue") ? 1 : 0; o[126] = 1; return o }
    func words(_ p: Player) -> [String: String] { ["line": p.on && p.noted ? p.note : "dB", "title": p.tracks.isEmpty ? "No music" : p.tracks[p.index].deletingPathExtension().lastPathComponent + "   " + Player.clock(p.time)] }
}
/// Tracks put aside with RECORD. Only their places are kept, nothing is copied.
struct Mixtape {
    private static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/\(identity("CFBundleIdentifier"))/Mixtape.plist") }
    private var paths: [String] = []; private(set) var saved = true
    init() { paths = (try? Data(contentsOf: Mixtape.file)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [String] } ?? [] }
    /// What is there now; a missing file (a disk that isn't connected) is skipped, not forgotten.
    var tracks: [URL] { paths.filter { FileManager.default.fileExists(atPath: $0) }.map { URL(fileURLWithPath: $0) } }
    func has(_ u: URL) -> Bool { paths.contains(u.path) }
    /// Puts a track on the tape or takes it off. True when it is on it now.
    mutating func toggle(_ u: URL) -> Bool { let old = paths; if has(u) { paths.removeAll { $0 == u.path } } else { paths.append(u.path) }
        do { try FileManager.default.createDirectory(at: Mixtape.file.deletingLastPathComponent(), withIntermediateDirectories: true); try PropertyListSerialization.data(fromPropertyList: paths, format: .xml, options: 0).write(to: Mixtape.file, options: .atomic); saved = true } catch { paths = old; saved = false }; return has(u) }
}
