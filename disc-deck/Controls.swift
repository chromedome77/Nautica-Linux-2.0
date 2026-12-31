import Foundation
/// The parts of `Devices/controls.py` in motion. A device gives its list of controls and asks for their values; how they look, turn, slide and are remembered is settled here.
@MainActor final class Controls {
    enum Kind: String { case knob, `switch`, meter, pointer }
    private struct Spec { let kind: Kind, positions: Int, marks: [(share: Double, dB: Double)] }
    private var specs: [String: Spec] = [:], goal: [String: Double] = [:], shown: [String: Double] = [:], speed: [String: Double] = [:]
    init(_ raw: [String: Any]) { for (n, v) in raw { guard let d = v as? [String: Any], let k = (d["kind"] as? String).flatMap(Kind.init) else { continue }
        let s = Spec(kind: k, positions: max(2, Int(Model.float(d["positions"]))), marks: (d["marks"] as? [Any] ?? []).map { let q = Model.floats($0); return (Double(q[0]), Double(q[1])) }); specs[n] = s
        let kept = k == .knob || k == .switch ? Memory.number("control " + n) : nil, most = k == .switch ? Double(s.positions - 1) : 1; goal[n] = min(most, max(0, kept ?? Double(Model.float(d["value"])))); shown[n] = goal[n] } }
    /// Knobs, meters and pointers 0 to 1, switches their position.
    subscript(_ n: String) -> Double { goal[n] ?? 0 }
    func on(_ n: String) -> Bool { self[n] > 0.5 }
    func kind(_ n: String) -> Kind? { specs[n]?.kind }
    func set(_ n: String, _ v: Double) { guard let s = specs[n] else { return }; let v = min(s.kind == .switch ? Double(s.positions - 1) : 1, max(0, v)); if v == goal[n] { return }; goal[n] = v; if s.kind == .knob || s.kind == .switch { Memory.keep("control " + n, v) } }
    /// Middle stop: a knob that passes the centre slowly stays there.
    func turn(_ n: String, _ by: Double, centre: Bool) { let old = raw[n].flatMap { abs($0 - self[n]) < 0.04 ? $0 : nil } ?? self[n], v = min(1, max(0, old + by)); raw[n] = v; set(n, centre && abs(v - 0.5) < 0.03 ? 0.5 : v) }
    private var raw: [String: Double] = [:]
    /// The next position, back to the first after the last.
    func click(_ n: String) { guard let s = specs[n], s.kind == .switch else { return }; set(n, (self[n] + 1).truncatingRemainder(dividingBy: Double(s.positions))) }
    /// Moves a needle to a loudness on its own printed scale.
    func measure(_ n: String, _ dB: Double) { guard let m = specs[n]?.marks, let a = m.first, let z = m.last else { return }; if dB <= a.dB { set(n, 0); return }; if dB >= z.dB { set(n, 1); return }
        let i = m.lastIndex { $0.dB <= dB }!; set(n, m[i].share + (m[i + 1].share - m[i].share) * (dB - m[i].dB) / (m[i + 1].dB - m[i].dB)) }
    private(set) var moving = false
    func advance(_ dt: Double) { moving = false; for (n, s) in specs { var x = shown[n]!; let to = goal[n]!; if x == to && speed[n, default: 0] == 0 { continue }; moving = true
        switch s.kind {
        case .knob: x = to
        case .meter: var v = speed[n, default: 0]; for _ in 0..<4 { let h = dt / 4; v += (260 * (to - x) - 26 * v) * h; x += v * h } // a needle with weight: 99 % after 0.3 s, a little too far
            if abs(v) < 0.002 && abs(to - x) < 0.0005 { v = 0; x = to }; speed[n] = v
        default: x += (to - x) * min(1, dt * (s.kind == .switch ? 24 : 7)); if abs(to - x) < 0.001 { x = to } }
        shown[n] = x } }
    /// Places the node of a control. False when `n` isn't one.
    func pose(_ n: Model.Node, _ q: inout Pose) -> Bool { guard let s = specs[n.name] else { return false }; let x = Float(shown[n.name]!)
        switch s.kind { case .knob, .meter: q.angle = n.range[0] + (n.range[1] - n.range[0]) * x; case .switch: let t = x / Float(s.positions - 1); q.mx = n.travel[0] * t; q.my = n.travel[1] * t; case .pointer: q.mx = n.travel[0] * x; q.my = n.travel[1] * x }; return true }
}
/// Two reels that turn as tape does. `left` is the share of the tape on the left one.
@MainActor final class Winder {
    private let reels: Reels, unit: Double; private var spins = [0.0, 0.0], rate = 0.0; private(set) var left = 1.0, winding = false
    init(_ r: [String: Any]) { reels = Reels(r); unit = Double(max(0.01, Model.float(r["millimetre"]))) }
    var moving: Bool { winding || abs(rate) > 0.01 }
    func advance(_ dt: Double, to: Double, running: Bool) { let gap = to - left; winding = abs(gap) > 0.004; let goal = winding ? (gap < 0 ? 1.0 : -1.0) * 500 * unit * min(1, abs(gap) * 12 + 0.1) : running ? 47.6 * unit : 0 // mm a second
        rate += (goal - rate) * min(1, dt * 9); left = winding ? left + max(-dt * 0.45, min(dt * 0.45, gap * min(1, dt * 7))) : to; for (i, s) in [left, 1 - left].enumerated() { spins[i] = (spins[i] + rate / Double(reelRadius(reels, Float(s))) * dt * 180 / .pi).truncatingRemainder(dividingBy: 360) } }
    func pose(_ n: Model.Node, _ q: inout Pose) -> Bool { let i = n.name.hasSuffix("right") ? 1 : 0; switch n.name { case "left", "right": q.angle = Float(spins[i]); case "packleft", "packright": q.gx = reelRadius(reels, Float(i == 0 ? left : 1 - left)) / reels.full; q.gy = q.gx; default: return false }; return true }
}
/// The columns of a light display: up at once, down slowly, and the highest lamp stays for a moment.
struct Columns {
    var lit: [Float], stay: [Float], wait: [Double]
    init(_ n: Int) { lit = .init(repeating: 0, count: n); stay = lit; wait = .init(repeating: 0, count: n) }
    var moving: Bool { lit.contains { $0 > 0 } || stay.contains { $0 > 0 } }
    /// `to` in rows, 0 to 40; nil lets everything fall.
    mutating func advance(_ dt: Double, _ to: [Float]?) { for i in lit.indices { let t = to?[i] ?? 0; lit[i] = max(0, t > lit[i] ? lit[i] + (t - lit[i]) * Float(min(1, dt * 28)) : max(t, lit[i] - Float(dt) * 42)); wait[i] -= dt; if lit[i] >= stay[i] { stay[i] = lit[i]; wait[i] = 0.7 } else if wait[i] < 0 { stay[i] = max(0, stay[i] - Float(dt) * 24) } } }
}
