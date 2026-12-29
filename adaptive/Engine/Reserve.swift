// Background work that keeps the whole processor busy leaves two fast cores to everything else. With only one, a starting app and the
// desktop would fight for it, and pictures would come late.
import CPacific
import Foundation

struct Mask: Equatable {
	var words = [UInt64](repeating: 0, count: Int(PAE_WORDS))
	init(_ cores: [Int]) { for c in cores where c >= 0 && c < 1024 { words[c / 64] |= 1 << UInt64(c % 64) } }
	init?(of pid: Int32) { if pae_affinity_get(pid, &words) < 0 { return nil } }
	var digits: String { words.reversed().map { let s = String($0, radix: 16); return String(repeating: "0", count: 16 - s.count) + s }.joined() }
}

/// Programs that were started together, for example by one command in a terminal.
struct Job: Equatable { let group: Int32, name: String, cores: Double, pids: [Int32] }

final class Reserve {
	let machine: Machine, whole: Mask, less: Mask, free: [Int]
	private(set) var open: (id: String, before: Set<Int32>, groups: Set<Int32>)?
	private var windows: [Int32: (UInt64, Bool)] = [:]
	private var used: (time: Double, seconds: [Int32: Double]) = (0, [:])

	init?(_ m: Machine) {
		guard m.cores.count >= 4, !m.fast.isEmpty else { return nil }
		let f = Array(m.fast.prefix(m.cores.count >= 12 ? 2 : 1)) // on a small processor a second one would cost too much
		machine = m; free = f; whole = Mask(m.cores); less = Mask(m.cores.filter { !f.contains($0) })
	}

	/// Heavy work of this user without a window. What draws, plays sound or belongs to the desktop is left alone.
	func jobs(_ s: SystemSample) -> [Job] {
		let me = geteuid(), own = pae_group(getpid()), drawing = Set(s.processes.filter { ($0.gpu > 1) || $0.isApp }.map(\.pid))
		var groups: [Int32: [SystemProcess]] = [:]
		for p in s.processes where p.uid == me && p.pid > 1 { let g = pae_group(p.pid); if g > 1, g != own { groups[g, default: []].append(p) } }
		// A compiler runs hundreds of short programs, and most of them begin and end between two looks. What they used is then counted
		// at the one that started them. So a command is asked for its time as a whole, and not only for that of the programs seen twice.
		let before = used, t = now(), span = t - before.time
		used = (t, groups.mapValues { $0.reduce(0) { $0 + pae_used($1.pid) } })
		return groups.compactMap { g, all in
			var whole = span > 0.3 && span < 5 ? before.seconds[g].map { (used.seconds[g]! - $0) / span } ?? 0 : 0
			if whole > Double(machine.cores.count) * 1.1 { whole = 0 } // a shell gets the time of a long command all at once when that ends
			let cores = max(whole, all.reduce(0) { $0 + $1.cpu } / 100)
			guard cores >= Double(machine.cores.count) * 0.5, !all.contains(where: { drawing.contains($0.pid) || hasWindow($0.pid) }) else { return nil }
			return Job(group: g, name: all.max { $0.cpu < $1.cpu }?.name ?? "?", cores: cores, pids: all.map(\.pid))
		}
	}
	/// A program that could show a window or play sound has loaded a library for it.
	private func hasWindow(_ pid: Int32) -> Bool {
		let began = pae_started(pid)
		if let w = windows[pid], w.0 == began { return w.1 }
		let maps = text("/proc/\(pid)/maps") ?? ""
		if maps.isEmpty { // it has just ended, or it doesn't let anybody look. Then it could have a window.
			guard began > 0, let stat = text("/proc/\(pid)/stat"), let state = stat[(stat.lastIndex(of: ")") ?? stat.startIndex)...].dropFirst(2).first else { return false }
			if state == "Z" || state == "X" { return false }
		}
		let yes = maps.isEmpty || ["libwayland-client", "libxcb.so", "libX11.so", "libGL.so", "libEGL", "libpipewire", "libpulse", "libasound", "wine"].contains { maps.contains($0) }
		if windows.count > 4000 { windows = [:] }
		windows[pid] = (began, yes)
		return yes
	}

	/// First what will be done is on the disk, and then it is done.
	func apply(_ jobs: [Job]) -> Int {
		if open == nil {
			let id = "reserve-\(Int(now()))", before = Self.mine().filter { Mask(of: $0) == less }
			guard pae_save(Place.open + "/" + id, (["affinity", whole.digits, less.digits] + before.map { String($0) }).joined(separator: "\n") + "\n") else { return -1 }
			open = (id, Set(before), [])
		}
		return keep(jobs)
	}
	/// Programs that a job started in the meantime usually inherit it. This is for the others.
	@discardableResult func keep(_ jobs: [Job]) -> Int {
		guard open != nil else { return 0 }
		var n = 0
		for j in jobs {
			open!.groups.insert(j.group)
			for p in j.pids where !open!.before.contains(p) && pae_is_mine(p) { n += max(0, Int(pae_affinity_set(p, whole.words, less.words))) }
		}
		return n
	}
	@discardableResult func undo() -> Int {
		guard let o = open else { return 0 }
		var n = 0
		for _ in 0..<2 { for p in Self.mine() where !o.before.contains(p) { n += max(0, Int(pae_affinity_set(p, less.words, whole.words))) } }
		unlink(Place.open + "/" + o.id)
		open = nil
		return n
	}
	static func mine() -> [Int32] { ((try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? []).compactMap { Int32($0) }.filter { pae_is_mine($0) } }
}
