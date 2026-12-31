import Foundation
/// What sets one device apart from another: its moving parts, and what a click on them does. Pictures, sound and window are the same for all.
@MainActor protocol Machine: AnyObject {
    /// Ready to give a sound, once `load` has been asked for.
    var loaded: Bool { get }
    var moving: Bool { get }
    /// Stays where it was stopped, as tape does; a disc starts from the beginning.
    var keepsPlace: Bool { get }
    var special: String { get }
    var help: String { get }
    func load()
    func act(_ p: Player)
    func tap(_ part: String, _ p: Player)
    /// Parts that are pulled rather than pressed. `ended` when they are let go.
    func pull(_ part: String, by: Double, ended: Bool, _ p: Player) -> Bool
    func advance(_ dt: Double, _ p: Player)
    func pose(_ n: Model.Node, _ q: inout Pose, _ p: Player)
    func words(_ p: Player) -> [String: String]
    /// What it plays: "tape" or "disc".
    var medium: String { get }
    /// Opens to take something in; `open` when there is nothing in the way. `load` closes it again.
    func receive()
    var open: Bool { get }
    // The rest has an answer below for devices that don't need it.
    /// Name and key of `act` in the Controls menu.
    var command: (title: String, key: String) { get }
    /// Whether the last track ends the music instead of beginning again.
    var stopsAtEnd: Bool { get }
    /// Turns a knob, by a share of its whole way. False when the part can't be turned; `by` 0 only asks. `wheel`: one step, there is no letting go.
    func turn(_ part: String, by: Double, wheel: Bool, _ p: Player) -> Bool
    /// A key that goes in was clicked, or is still held down after `dt` more seconds.
    func key(_ part: String, _ p: Player)
    func hold(_ part: String, _ dt: Double, _ p: Player)
    /// A letter typed; false when it means nothing here.
    func typed(_ c: String, _ p: Player) -> Bool
    /// The sections, if the device can be taken apart.
    var rack: Rack? { get }
    /// Pairs for `deviceLights`.
    func lights(_ p: Player) -> [Float]
}
extension Machine {
    var command: (title: String, key: String) { ("Open or Close Lid", "l") }
    var stopsAtEnd: Bool { false }
    var medium: String { "tape" }
    func receive() {}
    var open: Bool { true }
    func turn(_ part: String, by: Double, wheel: Bool, _ p: Player) -> Bool { false }
    func key(_ part: String, _ p: Player) { p.press(part) }
    func hold(_ part: String, _ dt: Double, _ p: Player) {}
    func typed(_ c: String, _ p: Player) -> Bool { false }
    var rack: Rack? { nil }
    func lights(_ p: Player) -> [Float] { [] }
}
/// The machine for a device file.
@MainActor func machine(for m: Model?) -> Machine { switch m?.kind { case "tape": Tape(m!.reel); case "stack": Stack(m!); default: Lid() } }
func smooth(_ q: Double, _ a: Double = 0, _ b: Double = 1) -> Double { let t = min(1, max(0, (q - a) / (b - a))); return t * t * (3 - 2 * t) }

/// Disc Deck. The lid stands up, the disc slides forward and sinks into the case, folds back, rises under the glass, and the lid closes.
/// In this order the parts stay 4.8 mm apart; folding without sinking first cuts through lid and case (Tests/check.py measures it).
@MainActor final class Lid: Machine {
    /// 1 open, 0 closed. `lid` is where it should be, `opening` where it is.
    private var lid = 1.0, opening = 1.0, spin = 0.0, speed = 0.0
    let keepsPlace = false, help = "Turn the volume knob by dragging or scrolling on it.\nClick the lid or the disc to open and close it, or press L."
    var loaded: Bool { opening == 0 }
    var moving: Bool { opening != lid || speed > 0.5 }
    var special: String { lid == 0 ? "Open Lid" : "Close Lid" }
    func load() { lid = 0 }
    let medium = "disc"
    func receive() { lid = 1 }
    var open: Bool { opening == 1 }
    func act(_ p: Player) { if lid == 0 { p.stop(); lid = 1 } else { lid = 0 } }
    func tap(_ part: String, _ p: Player) { if ["lid", "disc", "carrier"].contains(part) { act(p) } else { p.press(part) } }
    func pull(_ part: String, by: Double, ended: Bool, _ p: Player) -> Bool { false }
    func advance(_ dt: Double, _ p: Player) {
        let step = dt / 2.6; opening = opening < lid ? min(lid, opening + step) : max(lid, opening - step)
        speed += ((p.playing || p.wantsPlay && opening == 0 ? 720 : 0) - speed) * min(1, dt * 1.6); spin = (spin + speed * dt).truncatingRemainder(dividingBy: 360) }
    func pose(_ n: Model.Node, _ q: inout Pose, _ p: Player) { let c = 1 - opening
        switch n.name {
        case "volume": q.angle = n.range[1] + (n.range[0] - n.range[1]) * p.volume
        case "lid": q.angle = Float(27 - 25 * smooth(c, 0, 0.2) + 88 * smooth(c, 0.68, 1))
        case "carrier": q.angle = n.range[1] * Float(smooth(c, 0.38, 0.72)); q.my = n.travel[1] * Float(smooth(c, 0.1, 0.4)) + (-n.travel[1] - n.rest) * Float(smooth(c, 0.7, 0.9)); q.mz = n.travel[2] * Float(smooth(c, 0.05, 0.35))
        case "disc": q.angle = -Float(spin)
        case "standby" where !p.on: q.mz = min(q.mz, -n.press / 2)
        default: break } }
    func words(_ p: Player) -> [String: String] { ["line": p.line, "bar": p.bar] }
}

extension Reels { init(_ r: [String: Any]) { func f(_ k: String, _ i: Int = 0) -> Float { let v = Model.floats(r[k]); return v.indices.contains(i) ? v[i] : Model.float(r[k]) }
    self.init(full: f("full"), empty: f("empty"), hubX: f("hub"), hubY: f("hub", 1), rollerX: f("roller"), rollerY: f("roller", 1), rollerR: f("roller", 2), strand: f("strand")) } }

/// Cassette. The first half of the tracks is side A, the rest side B. What has been played is wound on the other reel, so turning it over in the middle lands in the middle of the other side.
@MainActor final class Tape: Machine {
    private let reels: Reels
    /// `left`: how much of the tape is on the reel that is on the left of side A. `turn` is the body's angle, 180 with side B in front.
    private var left = 1.0, turn = 0.0, lone = 0, hand: Double?, spins = [0.0, 0.0], rollers = 0.0, rate = 0.0, winding = false, over = 0.0
    let command = (title: "Turn Over", key: "f")
    init(_ r: [String: Any]) { reels = Reels(r) }
    let keepsPlace = true, loaded = true, special = "Turn Over", help = "Click a reel to play and pause, or drag it to wind the tape.\nClick the label to turn the cassette over, or press F. Side A holds the first half of your music, side B the rest.\n↑ and ↓ change the volume."
    var moving: Bool { abs(rate) > 0.01 || winding || turn != over || hand != nil }
    func load() {}
    private func half(_ p: Player) -> Int { p.tracks.count < 2 ? p.tracks.count : (p.tracks.count + 1) / 2 }
    private func side(_ p: Player) -> Int { p.tracks.count < 2 ? lone : p.index < half(p) ? 0 : 1 }
    private func range(_ s: Int, _ p: Player) -> Range<Int> { p.tracks.count < 2 || s == 0 ? 0..<half(p) : half(p)..<p.tracks.count }
    private func long(_ i: Int, _ p: Player) -> Double { max(1, p.lengths[p.tracks[i]] ?? 240) }
    private func total(_ s: Int, _ p: Player) -> Double { range(s, p).reduce(0) { $0 + long($1, p) } }
    /// 0 at the start of the side that is in front, 1 at its end.
    private func place(_ p: Player) -> Double { let s = side(p), t = total(s, p); guard t > 0 else { return 0 }; return min(1, (range(s, p).lowerBound..<p.index).reduce(p.time) { $0 + long($1, p) } / t) }
    private func go(_ q: Double, _ s: Int, _ p: Player) { var t = min(0.999, max(0, q)) * total(s, p); for i in range(s, p) { if t < long(i, p) { p.go(i, t); return }; t -= long(i, p) } }
    func act(_ p: Player) { let at = place(p), q = at < 0.02 ? 0 : 1 - at /* a tape at its start would begin side B at its end */, s = 1 - side(p); if p.tracks.count < 2 { lone = s; return }; go(q, s, p) }
    func tap(_ part: String, _ p: Player) { if part == "reel" { p.play() } else if part == "label" { act(p) } }
    func pull(_ part: String, by: Double, ended: Bool, _ p: Player) -> Bool { guard part == "reel", !p.tracks.isEmpty else { return false }
        if ended { if let q = hand { hand = nil; go(q, side(p), p) } } else { hand = min(0.999, max(0, (hand ?? place(p)) + by)) }; return true }
    func advance(_ dt: Double, _ p: Player) {
        over = side(p) == 0 ? 0 : 180; turn = over > turn ? min(over, turn + dt * 220) : max(over, turn - dt * 220)
        let q = hand ?? place(p), to = p.tracks.isEmpty ? 1 : side(p) == 0 ? 1 - q : q, gap = to - left; winding = abs(gap) > 0.004
        // Tape runs at 47.6 mm a second and winds at 500; one unit is 1/1.9 mm. Positive turns to the left, which is how side A plays.
        let goal = winding ? (gap < 0 ? 1.0 : -1.0) * 500 * 1.9 * min(1, abs(gap) * 12 + 0.1) : p.playing ? (side(p) == 0 ? 1 : -1) * 47.6 * 1.9 : 0
        rate += (goal - rate) * min(1, dt * 9); left = winding ? left + max(-dt * 0.45, min(dt * 0.45, gap * min(1, dt * 7))) : to
        for (i, s) in [left, 1 - left].enumerated() { spins[i] = (spins[i] + rate / Double(reelRadius(reels, Float(s))) * dt * 180 / .pi).truncatingRemainder(dividingBy: 360) }
        rollers = (rollers - rate / Double(reels.rollerR) * dt * 180 / .pi).truncatingRemainder(dividingBy: 360)
    }
    func pose(_ n: Model.Node, _ q: inout Pose, _ p: Player) {
        if n.name == "body" { q.angle = Float(180 * smooth(turn / 180)); q.my = Float(16 * sin(turn / 180 * .pi)); return }
        let right = n.name.hasSuffix("right"), r = reelRadius(reels, Float(right ? 1 - left : left))
        if n.name.hasPrefix("pack") { q.gx = r / reels.full; q.gy = q.gx } else if n.name.hasPrefix("tape") { let s = reelStrand(reels, r, right ? 1 : -1); q.mx = s.x; q.my = s.y; q.angle = s.angle; q.gy = s.stretch }
        else if n.name.hasPrefix("roller") { q.angle = Float(rollers) } else { q.angle = Float(spins[right ? 1 : 0]) }
    }
    func words(_ p: Player) -> [String: String] { let s = side(p); var o: [String: String] = [:]
        for k in 0...1 { let id = k == 0 ? "A" : "B", r = p.tracks.isEmpty ? 0..<0 : range(k, p), minutes = r.isEmpty ? 0 : 2 * total(k, p) / 60
            o["length" + id] = "C-\([10, 30, 46, 60, 90].first { Double($0) >= minutes } ?? 120)"
            o["title" + id] = k == s && p.noted ? p.note.capitalized : r.isEmpty ? "No music" : k == s ? p.tracks[p.index].deletingPathExtension().lastPathComponent + "  " + Player.clock(p.time) : p.tracks[r.lowerBound].deletingPathExtension().lastPathComponent }
        return o }
}
