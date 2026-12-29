// Every change is tried on this computer before it may be used: in turns without and with it, in changing order, on a processor
// that has cooled down. It counts only if the gain is larger than the noise and the work still gives the right answers.
import CPacific
import Foundation

struct Worker { // the engine's own heavy work, in a process of its own
	let program: Program
	init?(_ threads: Int) {
		guard let p = Program([Place.engine, "work", String(threads)]) else { return nil }
		program = p
		usleep(60_000)
	}
	func use(_ from: Mask, _ to: Mask) { _ = pae_affinity_set(program.pid, from.words, to.words) }
	func mark() { pae_mark(program.pid) }
	/// How much it did in a second, and between each two marks. nil if an answer was wrong.
	func stop() -> (rate: Double, parts: [Double])? {
		kill(program.pid, SIGTERM)
		guard let r = program.finish(5), r.status == 0 else { return nil }
		let v = r.text.split(separator: "\n").map { $0.split(separator: " ").compactMap { Double($0) } }
		guard let first = v.first, first.count == 2, first[1] == 0, v.allSatisfy({ $0.count == 2 }) else { return nil }
		let m = Array(v.dropFirst())
		return (first[0], stride(from: 1, to: m.count, by: 2).map { (m[$0][1] - m[$0 - 1][1]) / max(1, m[$0][0] - m[$0 - 1][0]) })
	}
}

final class Trials {
	let machine: Machine, alive: () -> Void
	init(_ m: Machine, alive: @escaping () -> Void) { machine = m; self.alive = alive }

	/// How long a small program of this desktop takes to start, in ms.
	static let launch = ["/usr/bin/python3", "-I", "-c", "import gi; gi.require_version('Gtk','4.0'); from gi.repository import Gtk"]
	private func launched() -> Double? {
		let a = DispatchTime.now().uptimeNanoseconds
		return command(Self.launch, most: 10) == nil ? nil : Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6
	}
	private func cool() {
		guard let w = machine.warmth, !Engine.stop else { return }
		for _ in 0..<24 { if (Double(line(w) ?? "") ?? 0) < 64_000 { return }; usleep(250_000); alive() }
	}
	private var conditions: String { [machine.warmth.flatMap { line($0) }.flatMap { Double($0) }.map { "\(short($0 / 1000, 0)) °C" }, { let p = pae_power_now(); defer { pk_free(p) }; return p.map { "power profile " + String(cString: $0) } }()].compactMap { $0 }.joined(separator: ", ") }

	func run(_ policy: Policy) -> Trial { policy == .reserve ? reserve() : power() }

	/// As in real use: long work is running, and then the cores are freed. Right after its start the scheduler doesn't know the work yet,
	/// and everything else is slow for a second. That would flatter the change, so it doesn't count.
	/// In three parts, so that the processor stays cool.
	/// Meanwhile something draws like a desktop, because nobody wants apps that start faster and pictures that stutter.
	private func reserve(_ parts: Int = 3) -> Trial {
		var t = Trial(policy: .reserve, date: now(), system: machine.system, unit: "ms", what: "Starting a small app during long heavy work", without: [], with: [], calm: nil, conditions: conditions)
		guard let r = Reserve(machine), launched() != nil else { return t }
		_ = launched()
		let calm = (0..<8).compactMap { _ -> Double? in alive(); return launched() }
		t.calm = Statistics.middle(calm)
		var done: [Bool: [Double]] = [false: [], true: []], slow = done, shown = [false: 0.0, true: 0.0], late = shown
		for part in 0..<parts {
			cool(); alive()
			guard !Engine.stop, let screen = Program([Place.engine, "pictures"]) else { return t }
			var seen = false; defer { if !seen { kill(screen.pid, SIGTERM); _ = screen.finish(3) } }
			guard let w = Worker(machine.cores.count * 2) else { return t }
			for _ in 0..<25 where !Engine.stop { usleep(100_000) }
			var order: [Bool] = [], freed = false, whole = true
			for round in 0..<3 {
				for with in (round + part) % 2 == 0 ? [false, true] : [true, false] {
					alive()
					if with != freed { w.use(freed ? r.less : r.whole, with ? r.less : r.whole); freed = with }
					usleep(150_000)
					w.mark(); pae_mark(screen.pid); let l = (0..<8).compactMap { _ in Engine.stop ? nil : launched() }; w.mark(); pae_mark(screen.pid); usleep(5_000)
					if l.count < 8 { whole = false; break }
					if with { t.with.append(l.reduce(0, +) / 8) } else { t.without.append(l.reduce(0, +) / 8) }
					slow[with]!.append(l.max()!); order.append(with)
				}
				if !whole { break }
			}
			guard let amount = w.stop(), whole, amount.parts.count == order.count else { return t }
			for (with, a) in zip(order, amount.parts) { done[with]!.append(a) }
			seen = true; kill(screen.pid, SIGTERM)
			let v = (screen.finish(3)?.text ?? "").split(separator: "\n").dropFirst().map { $0.split(separator: " ").compactMap { Double($0) } }
			guard v.count == order.count * 2, v.allSatisfy({ $0.count == 2 }) else { return t }
			for (i, with) in order.enumerated() { shown[with]! += v[i * 2 + 1][0] - v[i * 2][0]; late[with]! += v[i * 2 + 1][1] - v[i * 2][1] }
		}
		t.slowWithout = Statistics.middle(slow[false]!); t.slowWith = Statistics.middle(slow[true]!)
		_ = judged(&t, cost: 1 - Statistics.middle(done[true]!) / Statistics.middle(done[false]!), noise: Statistics.spread(calm))
		t.lateWithout = late[false]! / max(1, shown[false]!); t.lateWith = late[true]! / max(1, shown[true]!)
		if t.lateWith! > t.lateWithout! + 0.01 { t.verdict = .worse }
		return t
	}
	private func power(_ rounds: Int = 9) -> Trial {
		var t = Trial(policy: .power, date: now(), system: machine.system, unit: "ms", what: "The same work on all cores", without: [], with: [], calm: nil, conditions: conditions)
		for round in 0..<rounds {
			for with in round % 2 == 0 ? [false, true] : [true, false] {
				cool(); alive()
				if Engine.stop { return t }
				let hold = with ? pae_power_hold("performance") : 0
				if with && hold == 0 { return t }
				defer { pae_power_release(hold) }
				usleep(300_000)
				guard let w = Worker(machine.cores.count) else { return t }
				usleep(900_000)
				guard let amount = w.stop()?.rate, amount > 0 else { return t }
				if with { t.with.append(1e5 / amount) } else { t.without.append(1e5 / amount) }
			}
		}
		return judged(&t, cost: 0, noise: Statistics.spread(t.without))
	}
	private func judged(_ t: inout Trial, cost: Double, noise: Double) -> Trial {
		let g = Statistics.gain(without: t.without, with: t.with)
		t.gain = g.gain; t.low = max(-9, g.low); t.high = min(9, g.high); t.cost = max(0, cost); t.needed = min(0.5, max(0.03, noise))
		t.verdict = Statistics.judge(gain: t.gain, low: t.low, high: t.high, needed: t.needed, cost: t.cost, most: 0.15) // quick answers are worth more here than the end of the work
		return t
	}
}

/// How fast this computer is with the tasks of PacificBench. Compared again after an update of the system, it shows what became slower.
enum Baselines {
	static let program = NSHomeDirectory() + "/Applications/PacificBench.app/Contents/Helpers/bench", groups = ["cpu", "memory", "opencl", "vulkan"]
	private struct Line: Decodable { let part: String, id: String?, mode: String?, rate: Double?, valid: Bool? }
	static func measure(_ m: Machine, rounds: Int = 5, alive: () -> Void) -> Baseline? {
		var all: [String: [Double]] = [:]
		for _ in 0..<rounds { for g in groups {
			alive()
			guard let out = command([program, g, "0.1"], most: 60) else { continue }
			for l in out.split(separator: "\n") { if let r = try? JSONDecoder().decode(Line.self, from: Data(l.utf8)), r.part == "result", r.valid == true, let v = r.rate, v > 0 { all["\(g) \(r.mode ?? "") \(r.id ?? "")", default: []].append(v) } }
		} }
		all = all.filter { $0.value.count == rounds }
		return all.isEmpty ? nil : Baseline(date: now(), system: m.system, middle: all.mapValues(Statistics.middle), spread: all.mapValues(Statistics.spread))
	}
	/// Tasks that are clearly slower than before, with how much.
	static func slower(_ b: Baseline, than a: Baseline) -> [(String, Double)] {
		b.middle.compactMap { k, v in a.middle[k].flatMap { old in let loss = 1 - v / old; return loss > max(0.05, 2 * max(a.spread[k] ?? 0, b.spread[k] ?? 0)) ? (k, loss) : nil } }.sorted { $0.1 > $1.1 }
	}
}
