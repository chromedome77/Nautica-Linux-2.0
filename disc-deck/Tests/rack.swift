// Every arrangement into every other one: no section goes through another, all arrive. Built with Rack.swift by check.py; Memory, Model and Pose stand in for the app's.
import Foundation
@MainActor enum Memory { static func text(_ k: String) -> String? { nil }; static func keep(_ k: String, _ v: String) {} }
struct Model { struct Node { let name: String }; static func float(_ v: Any?) -> Float { Float(v as? Double ?? 0) } }
struct Pose { var mx: Float = 0, my: Float = 0, mz: Float = 0 }
@main @MainActor struct Check { static func main() {
    let heights = [151.5, 74.2, 42.9, 64.0]; var bottom = 0.0; var raw: [Any] = []; for (i, h) in heights.enumerated().reversed() { raw.insert(["name": "\(i)", "bottom": bottom, "height": h], at: 0); bottom += h }
    let k = Rack(raw)!; var all: [[[Int]]] = []
    func orders(_ a: [Int]) -> [[Int]] { a.isEmpty ? [[]] : a.flatMap { x in orders(a.filter { $0 != x }).map { [x] + $0 } } }
    for o in orders([0, 1, 2, 3]) { for cut in 0..<8 { var c = [[o[0]]]; for i in 1..<4 { if cut >> (i - 1) & 1 == 1 { c.append([o[i]]) } else { c[c.count - 1].append(o[i]) } }; all.append(c) } }
    var worst = 0.0, sum = 0.0, count = 0, failed = 0
    func settle(_ what: String) { var t = 0.0; while !k.settled, t < 12 { k.advance(1 / 60); t += 1 / 60; if !k.collisions.isEmpty { failed += 1; print("through each other:", k.collisions, what); break } }; if !k.settled { failed += 1; print("never arrives:", what); while !k.settled, t < 30 { k.advance(1 / 60); t += 1 / 60 } }; worst = max(worst, t); sum += t; count += 1 }
    for open in [false, true] { k.open = open; k.stir(); settle("open \(open)"); for a in 0..<all.count { for b in stride(from: a % 5, to: all.count, by: 5) { k.arrange(all[a]); settle("\(all[a])"); k.arrange(all[b]); settle("\(all[a]) to \(all[b])") } } }
    // Held and swept about: still nothing goes through anything, and it lands where it snapped.
    var seed: UInt64 = 7; func random(_ r: Double) -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return (Double(seed >> 33) / Double(UInt64(1) << 31) - 0.5) * 2 * r }
    var snaps = 0; for i in 0..<400 { k.grab(i % 4); for _ in 0..<6 { let dx = random(14), dy = random(10); for _ in 0..<25 { k.pull(dx, dy); k.advance(1 / 60); if !k.collisions.isEmpty { failed += 1; print("held through:", k.collisions) } } }; if k.snapped { snaps += 1 }; k.drop(); settle("dropped") }
    // What is dropped on a section one sees lands on it, also when its own column was between.
    k.arrange([[0], [1], [2], [3]]); settle("row"); k.grab(2); for _ in 0..<60 { k.pull((Rack.width + k.gap) / 60, 60.0 / 60); k.advance(1 / 60) }; if !k.snapped { failed += 1; print("no snap") }; k.drop(); if k.columns != [[0], [1], [3, 2]] { failed += 1; print("landed", k.columns) }; settle("on top")
    // A light touch must not move anything.
    k.arrange([[3, 2, 1, 0]]); settle("tower"); k.grab(1); k.pull(3, 2); for _ in 0..<60 { k.advance(1 / 60) }; if !k.settled { failed += 1; print("a light touch moved it") }; k.drop()
    print("moves \(count), mean \(sum / Double(count)) s, longest \(worst) s, jumps \(k.jumps), snapped \(snaps), failed \(failed)"); exit(failed == 0 && k.jumps == 0 && snaps > 0 ? 0 : 1)
} }
