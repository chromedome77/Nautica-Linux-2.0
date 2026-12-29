// Memory that only grows, graphics memory that nobody uses, and the driver's shader caches.
import CPacific
import Foundation

final class MemoryInspector {
	struct Series: Codable { var name: String, pid: Int32, began: UInt64, graphics: Bool, times: [Double], values: [Double], used: Double? = nil, shares: [Double]? = nil, rest: Double? = nil }
	static let step = Double(ProcessInfo.processInfo.environment["PACIFIC_ADAPTIVE_MEMORY_STEP"] ?? "") ?? 300, most = 288 // a day
	private(set) var series: [String: Series]
	private var path: String { Place.home + "/memory.json" }
	init() { series = Place.read([String: Series].self, Place.home + "/memory.json") ?? [:] }

	func add(_ s: SystemSample, at time: Double = now(), save: Bool = true) {
		let me = geteuid(); var seen = Set<String>()
		func put(_ p: SystemProcess, _ v: Double, _ graphics: Bool) {
			let began = pae_started(p.pid), key = "\(p.pid)-\(began)\(graphics ? "-g" : "")"
			guard began > 0 else { return }
			seen.insert(key)
			var x = series[key] ?? Series(name: p.app ?? p.name, pid: p.pid, began: began, graphics: graphics, times: [], values: [])
			// A program that does nothing can't leak. So the time in which it hardly worked doesn't count, or a locked screen would make a leak look like a full cache.
			let used = pae_used(p.pid), before = x.used; x.used = used
			if let before, let t = x.times.last, time > t {
				let share = max(0, used - before) / (time - t), usual = Statistics.middle(x.shares ?? [])
				if Self.rests(share, usual, known: x.shares?.count ?? 0) { x.rest = (x.rest ?? 0) + time - t; x.times[x.times.count - 1] = time; x.values[x.values.count - 1] = v; series[key] = x; return }
				x.shares = ((x.shares ?? []) + [share]).suffix(Self.most)
			}
			x.times.append(time); x.values.append(v)
			if x.values.count > Self.most { x.times.removeFirst(); x.values.removeFirst() }
			series[key] = x
		}
		for p in s.processes where p.uid == me {
			if p.memory > 50_000_000 { put(p, Double(p.memory), false) }
			if let g = p.gpuMemory, g > 50_000_000 { put(p, Double(g), true) }
		}
		series = series.filter { seen.contains($0.key) } // a program that ended can't leak any more
		if save { Store.save(series, path) }
	}
	/// Whether a program that usually works did next to nothing since the last reading.
	static func rests(_ share: Double, _ usual: Double, known: Int) -> Bool { known >= 3 && share < usual * 0.25 }
	var growers: [Grower] {
		series.map { k, s in
			let g = Statistics.growth(s.values), long = max(0, (s.times.last ?? 0) - (s.times.first ?? 0) - (s.rest ?? 0)), perHour = long > 0 ? g.perStep * Double(s.values.count - 1) / long * 3600 : 0, kind: Grower.Kind = switch g.kind { case .leak: .leak; case .cache: .cache; case .steady: .steady }
			return Grower(id: k, name: s.name, pid: s.pid, kind: kind, first: s.values.first ?? 0, now: s.values.last ?? 0, perHour: perHour, hours: long / 3600, graphics: s.graphics, shared: s.graphics ? nil : Machine.proportional(s.pid))
		}.sorted { ($0.kind == .leak ? 1 : 0, $0.now) > ($1.kind == .leak ? 1 : 0, $1.now) }
	}
}

/// What is known about a program that leaks: written down for Codex, and told to the person.
final class Leaks {
	private var told: [String: Double] = Place.read([String: Double].self, Place.leaks + "/told.json") ?? [:]
	/// Once for each run of a program, and again when it has become twice as large.
	func look(_ growers: [Grower], _ series: [String: MemoryInspector.Series]) {
		var new = told.filter { series[$0.key] != nil }
		for g in growers where g.kind == .leak && g.now > (told[g.id] ?? 0) * 2 { if Leaks.tell(g, series[g.id]) { new[g.id] = g.now } }
		if new != told { told = new; Store.save(told, Place.leaks + "/told.json") }
	}
	static func key(_ g: Grower) -> String { String(g.name.map { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_") ? $0 : "_" }.prefix(40)) + "-\(g.pid)" }
	/// Only sizes, times and the name of the program. Nothing that it shows, opened or was started with.
	@discardableResult static func write(_ g: Grower, _ s: MemoryInspector.Series?) -> Bool {
		struct Evidence: Codable { var name: String, program: String, memory: Double, per_hour: Double, hours: Double, graphics: Bool, kinds: [String: Double], readings: [[Double]], threads: Int, files: Int }
		let pid = g.pid, first = s?.times.first ?? 0
		let program = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/\(pid)/exe"))?.replacingOccurrences(of: " (deleted)", with: "") ?? ""
		let e = Evidence(name: g.name, program: program.hasPrefix("/usr/") || program.hasPrefix("/opt/") ? program : "", memory: g.now, per_hour: g.perHour, hours: g.hours, graphics: g.graphics, kinds: kinds(pid),
			readings: zip(s?.times ?? [], s?.values ?? []).map { [($0 - first).rounded(), $1] },
			threads: (try? FileManager.default.contentsOfDirectory(atPath: "/proc/\(pid)/task").count) ?? 0, files: (try? FileManager.default.contentsOfDirectory(atPath: "/proc/\(pid)/fd").count) ?? 0)
		try? FileManager.default.createDirectory(atPath: Place.leaks, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		return Store.save(e, "\(Place.leaks)/\(key(g)).json")
	}
	static func tell(_ g: Grower, _ s: MemoryInspector.Series?) -> Bool {
		guard write(g, s) else { return false }
		Store.log("leak", g.name, nil, "\(size(g.first)) → \(size(g.now)), about \(size(g.perHour)) for each hour of work")
		return Program([Place.engine + "-tell", "leak", g.name, String(g.pid), String(pae_started(g.pid)), String(Int(g.now)), String(Int(g.perHour)), key(g)], bound: false) != nil
	}
	/// Starts Codex. It needs the network, which the engine itself may not use, so it is a service of its own.
	@discardableResult static func ask(_ g: Grower, _ s: MemoryInspector.Series?) -> Bool {
		guard write(g, s), command(["/usr/bin/systemctl", "--user", "start", "--no-block", "pacific-adaptive-review@\(key(g)).service"], bound: false) != nil else { return false }
		Store.log("asked", g.name, nil, "Codex looks at its memory"); return true
	}
	/// Whose memory it is: the program's heap, its stacks, memory without a name (drivers and large pieces), or changed parts of a library.
	static func kinds(_ pid: Int32) -> [String: Double] {
		var sums: [String: Double] = [:], kind = "", largest = 0.0, count = 0.0
		for l in (text("/proc/\(pid)/smaps") ?? "").split(separator: "\n") {
			let w = l.split(separator: " ", omittingEmptySubsequences: true)
			guard let head = w.first else { continue }
			if !head.hasSuffix(":") {
				let name = w.count > 5 ? w.dropFirst(5).joined(separator: " ") : ""
				kind = name == "[heap]" ? "heap" : name.hasPrefix("[stack") ? "stacks" : name.isEmpty || name.hasPrefix("[anon") ? "without a name" : name.hasPrefix("/dev/") ? "devices" : name.hasPrefix("/usr/") ? "libraries" : "other"
				if kind == "without a name" { count += 1 }
			} else if ["Private_Dirty:", "Swap:", "AnonHugePages:"].contains(head), w.count > 1, let v = Double(w[1]) {
				if head == "AnonHugePages:" { sums["huge pages", default: 0] += v * 1024 } else { sums[kind, default: 0] += v * 1024; if kind == "without a name" { largest = max(largest, v * 1024) } }
			}
		}
		if count > 0 { sums["pieces without a name"] = count; sums["largest piece without a name"] = largest }
		return sums.filter { $0.value > 0 }
	}
}

enum Shaders {
	static func look(_ m: Machine) -> [ShaderCache] {
		let cache = ProcessInfo.processInfo.environment["XDG_CACHE_HOME"] ?? NSHomeDirectory() + "/.cache"
		// Files that nobody touched since before this driver came were made for another one. A driver makes its own anew.
		let driver = m.card.map { "/usr/lib/libnvidia-ml.so." + $0.driver }.flatMap { (try? FileManager.default.attributesOfItem(atPath: $0))?[.modificationDate] as? Date }
		return [("NVIDIA driver", ProcessInfo.processInfo.environment["__GL_SHADER_DISK_CACHE_PATH"] ?? cache + "/nvidia/GLCache"), ("GTK 4", cache + "/gtk-4.0/vulkan-pipeline-cache"), ("Mesa", cache + "/mesa_shader_cache_db"), ("Mesa, older kind", cache + "/mesa_shader_cache")].compactMap { name, folder in
			guard let all = FileManager.default.enumerator(at: URL(fileURLWithPath: folder), includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]) else { return nil }
			var c = ShaderCache(name: name, folder: folder, bytes: 0, files: 0, old: 0, fresh: 0)
			for case let f as URL in all {
				guard let v = try? f.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]), v.isRegularFile == true else { continue }
				let b = Double(v.fileSize ?? 0), t = v.contentModificationDate ?? .distantPast
				c.bytes += b; c.files += 1
				if let driver, t < driver { c.old += b }
				if t > Date().addingTimeInterval(-3600) { c.fresh += 1 }
			}
			return c.files > 0 ? c : nil
		}
	}
}
