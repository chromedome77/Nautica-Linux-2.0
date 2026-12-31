import Foundation
/// Sections of a device that can be taken apart: `p.unit` in Devices/controls.py. They stand in columns; a section that is pulled away finds a new place, the others make room.
/// Sections are solid: each step along an axis ends where it would touch another one. A section that can't get through is lifted in front of the rest. Near a free place the one that is held snaps in.
@MainActor final class Rack {
    struct Unit { let name: String, bottom, height: Double }
    static let width = 151.0, depth = 118.0 // room for knobs in front and sockets behind
    private static let snap = 34.0, loose = 52.0
    let units: [Unit]
    /// Left to right, each from the table up.
    private(set) var columns: [[Int]]
    /// Lifted a little apart, to show that they can be moved.
    var open = false
    var gap: Double { open ? 14 : 3 }
    private var at: [(x: Double, y: Double, z: Double)] = [], held: (unit: Int, x: Double, y: Double)?, still = false, waits: [Double] = [], stuck = 0.0
    /// The held section sits in its place.
    private(set) var snapped = false
    init?(_ raw: [Any]) { units = raw.compactMap { ($0 as? [String: Any]).map { Unit(name: $0["name"] as? String ?? "", bottom: Double(Model.float($0["bottom"])), height: Double(Model.float($0["height"]))) } }; guard units.count > 1 else { return nil }
        columns = []; let kept = Memory.text("sections").map { $0.split(separator: "|").map { $0.split(separator: ",").compactMap { Int($0) } } } ?? []; columns = kept.flatMap { $0 }.sorted() == Array(units.indices) ? kept : [tower]; waits = units.map { _ in 0 }; at = units.indices.map { let g = goals(columns)[$0]!; return (g.x, g.y, 0) } }
    var tower: [Int] { units.indices.sorted { units[$0].bottom < units[$1].bottom } }
    /// Ready-made arrangements: one tower, the first section beside the others, and a row.
    var choices: [[[Int]]] { [[tower], [tower.filter { $0 != 0 }, [0]], units.indices.map { [$0] }] }
    func arrange(_ c: [[Int]]) { columns = c; still = false; keep() }
    private func keep() { Memory.keep("sections", columns.map { $0.map(String.init).joined(separator: ",") }.joined(separator: "|")) }
    private func goals(_ c: [[Int]]) -> [Int: (x: Double, y: Double)] { var o: [Int: (x: Double, y: Double)] = [:]; for (i, col) in c.enumerated() { let x = (Double(i) - Double(c.count - 1) / 2) * (Rack.width + gap); var y = 0.0; for u in col { o[u] = (x, y); y += units[u].height + (open ? 12 : 0) } }; return o }
    /// Width and height of the arrangement, without the gaps of an open one.
    var extent: (w: Double, h: Double) { (Double(columns.count) * (Rack.width + gap) - gap, columns.map { $0.reduce(0) { $0 + units[$1].height } }.max() ?? 0) }
    func index(_ name: String) -> Int? { units.firstIndex { $0.name == name } }
    var holding: Bool { held != nil }
    func grab(_ u: Int) { held = (u, at[u].x, at[u].y); stood = at.map(\.x); place = goals(columns).mapValues { (x: $0.x, y: $0.y) }; snapped = true; still = false }
    /// The other columns stand where they stood when it was taken, so what one aims at doesn't run away. They only part for a section between two of them, and close up when it is let go.
    func pull(_ dx: Double, _ dy: Double) { guard var h = held else { return }; h.x += dx; h.y = max(0, h.y + dy); held = h; var rest = columns.map { $0.filter { $0 != h.unit } }.filter { !$0.isEmpty }; let ys = goals(rest).mapValues(\.y), centre = h.y + units[h.unit].height / 2, pitch = Rack.width + gap
        var xs = rest.map { stood[$0[0]] }; if let j = xs.firstIndex(where: { abs($0 - h.x) < Rack.width * 0.55 }) { rest[j].insert(h.unit, at: rest[j].filter { ys[$0]! + units[$0].height / 2 < centre }.count) }
        else { let j = xs.filter { $0 < h.x }.count; if rest.isEmpty { xs = [0] } else if j == 0 { xs.insert(xs[0] - pitch, at: 0) } else if j == xs.count { xs.append(xs[j - 1] + pitch) } else { let part = max(0, 2 * pitch - (xs[j] - xs[j - 1])) / 2; for k in xs.indices { xs[k] += k < j ? -part : part }; xs.insert((xs[j - 1] + xs[j]) / 2, at: j) }; rest.insert([h.unit], at: j) }
        columns = rest; let y = goals(rest); place = [:]; for (k, c) in rest.enumerated() { for u in c { place[u] = (xs[k], y[u]!.y) } }
        let p = place[h.unit]!; snapped = hypot(p.x - h.x, p.y - h.y) < (snapped ? Rack.loose : Rack.snap); still = false }
    func drop() { if held != nil { held = nil; snapped = false; still = false; keep() } }
    /// While one is held: where the others stood, and where each one belongs.
    private var stood: [Double] = [], place: [Int: (x: Double, y: Double)] = [:]
    var moving: Bool { !still || held != nil }
    func stir() { still = false }
    private subscript(_ u: Int, _ a: Int) -> Double { get { a == 0 ? at[u].x : a == 1 ? at[u].y : at[u].z } set { if a == 0 { at[u].x = newValue } else if a == 1 { at[u].y = newValue } else { at[u].z = newValue } } }
    private func size(_ u: Int, _ a: Int) -> Double { a == 0 ? Rack.width : a == 1 ? units[u].height : Rack.depth - 2 }
    /// Distance between two sections along an axis; below nothing they overlap there. x and z are measured from the middle, y from the foot.
    private func space(_ u: Int, _ v: Int, _ a: Int) -> Double { let d = self[v, a] - self[u, a]; return a == 1 ? (d > 0 ? d - size(u, 1) : -d - size(v, 1)) : abs(d) - size(u, a) }
    /// Moves along one axis up to the first contact. Returns how far it came.
    private func step(_ u: Int, _ a: Int, _ by: Double) -> Double { guard by != 0 else { return 0 }; var d = abs(by); for v in units.indices where v != u && (0..<3).allSatisfy({ $0 == a || space(u, v, $0) < -0.01 }) { if (self[v, a] - self[u, a]) * by > 0 { d = min(d, max(0, space(u, v, a))) } }; self[u, a] += by < 0 ? -d : d; return d }
    /// Sections that go through each other. Always empty.
    var collisions: [(Int, Int)] { units.indices.flatMap { u in units.indices.filter { v in v > u && (0..<3).allSatisfy { space(u, v, $0) < -0.02 } }.map { (u, $0) } } }
    var settled: Bool { let g = goals(columns); return units.indices.allSatisfy { at[$0].x == g[$0]!.x && at[$0].y == g[$0]!.y && at[$0].z == 0 } }
    func advance(_ dt: Double) { let g = held == nil ? goals(columns) : place; var came = 0.0, rest = held == nil
        func ease(_ u: Int, _ a: Int, _ to: Double, _ k: Double) -> Double { let d = to - self[u, a]; return step(u, a, abs(d) < 0.5 ? d : d * min(1, dt * k)) }
        for u in units.indices { let to = g[u]!; var way = 0.0
            if let h = held, h.unit == u { let x = snapped ? to.x : h.x, y = snapped ? to.y : h.y, near = abs(x - at[u].x) + abs(y - at[u].y); if snapped && near < 1.5 && at[u].z < 1 || snapped && near < 6 { way += ease(u, 2, 0, 14) } else { way += ease(u, 2, Rack.depth, 26) }; way += ease(u, 0, x, 30) + ease(u, 1, y, 30); came += way; continue }
            let there = abs(to.x - at[u].x) + abs(to.y - at[u].y) < 0.05; if there && at[u].z == 0 { waits[u] = 0; continue }; rest = false
            // In front: over to its place, then back. Behind: straight there; what is blocked for a moment goes round the front, one at a time.
            if at[u].z > 0 && there && free(u, to) { way = ease(u, 2, 0, 11) } else if at[u].z > 0 && lifted.contains(u) { let out = Rack.depth * Double(layer[u] ?? 1); way = ease(u, 2, out, 16); if at[u].z > Rack.depth - 1 { let q = free(u, to) ? to : aside(u); way += ease(u, 0, q.x, 11) + ease(u, 1, q.y, 11) } } else { way = ease(u, 0, to.x, 11) + ease(u, 1, to.y, 11) }
            came += way; waits[u] = way < 0.01 ? waits[u] + dt : 0; if waits[u] > 0.12, layer[u] != nil, !there, lifted.contains(where: { $0 != u && abs(at[$0].z - at[u].z) < Rack.depth - 2 }), let top = layer.values.max(), top < 6 { layer[u] = top + 1; for v in units.indices { waits[v] = 0 } } // two of them in each other's way: one goes further out
            if waits[u] > 0.08, !there, !lifted.contains(u), lifted.allSatisfy({ waits[$0] > 0.08 }), held == nil || snapped { layer[u] = 1; waits[u] = 0; at[u].z += step(u, 2, 1) } }
        layer = layer.filter { at[$0.key].z > 0 }; stuck = came < 0.01 && !rest && held == nil ? stuck + dt : 0
        if stuck > 1.5 { for u in units.indices { at[u] = (g[u]!.x, g[u]!.y, 0) }; layer = [:]; jumps += 1; stuck = 0 } // no way found: better there at once than never
        if rest { for u in units.indices { at[u] = (g[u]!.x, g[u]!.y, 0) } }; still = rest }
    /// Nothing stands in the place that `u` is to have.
    private func free(_ u: Int, _ to: (x: Double, y: Double)) -> Bool { units.indices.allSatisfy { v in v == u || at[v].z > Rack.depth - 2.5 || abs(at[v].x - to.x) >= Rack.width - 0.05 || at[v].y >= to.y + units[u].height - 0.05 || to.y >= at[v].y + units[v].height - 0.05 } }
    /// Until then it waits out of the way of the others: beside a tower, above a wide arrangement.
    private func aside(_ u: Int) -> (x: Double, y: Double) { let left = lifted.sorted().firstIndex(of: u).map { $0 % 2 == 0 } ?? true, half = Double(columns.count) / 2 * (Rack.width + gap); return columns.count < 3 ? ((left ? -1 : 1) * (half + Rack.width / 2 + gap), 0) : (at[u].x, extent.h + 20) }
    private var layer: [Int: Int] = [:]
    private var lifted: Set<Int> { Set(layer.keys) }
    private(set) var jumps = 0
    /// Where the middle of a section is in the arrangement, as shares of its width and height from the top left.
    func share(_ name: String) -> (x: Double, y: Double)? { guard let u = index(name), let p = goals(columns)[u] else { return nil }; let e = extent; return (0.5 + p.x / e.w, 1 - (p.y + units[u].height / 2) / e.h) }
    func pose(_ n: Model.Node, _ q: inout Pose) -> Bool { guard let u = index(n.name) else { return false }; q.mx = Float(at[u].x); q.my = Float(at[u].y - units[u].bottom); q.mz = Float(at[u].z); return true }
}
