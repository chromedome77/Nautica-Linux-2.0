// Is a difference real, or only noise?
import Foundation

enum Statistics {
	static func middle(_ v: [Double]) -> Double { let s = v.sorted(), n = s.count; return n == 0 ? .nan : n % 2 == 1 ? s[n / 2] : (s[n / 2 - 1] + s[n / 2]) / 2 }
	static func quarter(_ v: [Double], _ part: Double) -> Double { let s = v.sorted(); return s.isEmpty ? .nan : s[min(s.count - 1, Int(Double(s.count) * part))] }
	/// How far the middle half of the values is spread, as a part of the middle value.
	static func spread(_ v: [Double]) -> Double { let m = middle(v); return m > 0 ? (quarter(v, 0.75) - quarter(v, 0.25)) / m : .infinity }

	/// How much smaller the values with a change are, as a part of those without, and between which limits it is in 95 of 100 cases.
	/// Each round has one value of both kinds, taken shortly after another, so what changes slowly (warmth) meets both. Rounds are drawn
	/// again and again from those that were measured. The same values always give the same limits.
	static func gain(without a: [Double], with b: [Double]) -> (gain: Double, low: Double, high: Double) {
		let n = min(a.count, b.count)
		guard n >= 5, a.allSatisfy({ $0 > 0 && $0.isFinite }), b.allSatisfy({ $0 > 0 && $0.isFinite }) else { return (0, -.infinity, .infinity) }
		var seed: UInt64 = 0x9e37_79b9_7f4a_7c15, all: [Double] = []
		func next() -> Int { seed ^= seed << 13; seed ^= seed >> 7; seed ^= seed << 17; return Int(seed % UInt64(n)) }
		for _ in 0..<4000 { let pick = (0..<n).map { _ in next() }; all.append(1 - middle(pick.map { b[$0] }) / middle(pick.map { a[$0] })) }
		return (1 - middle(b) / middle(a), quarter(all, 0.025), quarter(all, 0.975))
	}
	/// needed: a smaller gain isn't worth a change, or can't be told from noise.
	static func judge(gain: Double, low: Double, high: Double, needed: Double, cost: Double, most: Double) -> Trial.Verdict {
		if high < -0.02 { return .worse }
		if gain < needed || low <= 0 { return .noGain }
		return cost > most ? .tooCostly : .proved
	}

	enum Growth { case leak, cache, steady }
	/// values: how much memory a program has, one after another in equal steps. A leak grows all the time and still does at the end.
	/// A cache grows, too, but then it stays, or becomes smaller now and then.
	static func growth(_ v: [Double], leastBytes: Double = 100e6, leastPart: Double = 0.3) -> (kind: Growth, perStep: Double) {
		let n = v.count
		guard n >= 24 else { return (.steady, 0) }
		let slope = steepness(v), start = middle(Array(v.prefix(3))), grown = max(slope * Double(n - 1), middle(Array(v.suffix(3))) - start)
		guard grown > leastBytes, grown > start * leastPart else { return (.steady, slope) }
		let last = steepness(Array(v.suffix(n / 3))), falls = zip(v, v.dropFirst()).reduce(0) { $0 + max(0, $1.0 - $1.1) }
		return (last > slope * 0.4 && falls < grown * 0.25 ? .leak : .cache, slope)
	}
	/// The middle one of the slopes between all pairs of values (Theil and Sen). Single jumps don't matter.
	static func steepness(_ v: [Double]) -> Double {
		var s: [Double] = []
		for i in v.indices { for j in v.indices where j > i { s.append((v[j] - v[i]) / Double(j - i)) } }
		return s.isEmpty ? 0 : middle(s)
	}
}
