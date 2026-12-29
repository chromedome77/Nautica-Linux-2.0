// What this computer lets the engine measure and change, found out by trying. What doesn't work is named and never pretended.
import CPacific
import Foundation

struct Machine {
	let cores: [Int], fast: [Int], efficient: [Int], model: String, kernel: String, scheduler: String, card: GraphicsCard?
	let warmth: String?, throttle: String?
	/// Results count only for the system that they were measured on.
	var system: String { [model, kernel, scheduler, card.map { "\($0.name) \($0.driver)" } ?? "no NVIDIA card"].joined(separator: " · ") }

	init() {
		let cpu = "/sys/devices/system/cpu/"
		cores = Self.range(line(cpu + "online") ?? "0")
		let speeds = cores.map { Int(line(cpu + "cpu\($0)/cpufreq/cpuinfo_max_freq") ?? "") ?? 0 }, small = Set(Self.range(line("/sys/devices/cpu_atom/cpus") ?? ""))
		efficient = cores.filter { small.contains($0) }
		let big = zip(cores, speeds).filter { !small.contains($0.0) }, top = big.map(\.1).max() ?? 0
		fast = big.filter { Double($0.1) >= Double(top) * 0.95 }.map(\.0)
		model = (text("/proc/cpuinfo") ?? "").split(separator: "\n").first { $0.hasPrefix("model name") }?.split(separator: ":").last.map { $0.trimmingCharacters(in: .whitespaces) } ?? "Processor"
		var u = utsname(); uname(&u)
		kernel = withUnsafeBytes(of: u.release) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
		scheduler = line("/sys/kernel/sched_ext/root/ops").flatMap { $0.isEmpty ? nil : "scx_" + ($0.split(separator: "_").first.map(String.init) ?? $0) } ?? "the kernel’s scheduler"
		card = SystemSampler.cards().first
		warmth = (try? FileManager.default.contentsOfDirectory(atPath: "/sys/class/hwmon"))?.map { "/sys/class/hwmon/" + $0 }.first { ["coretemp", "k10temp", "zenpower"].contains(line($0 + "/name") ?? "") }.map { $0 + "/temp1_input" }
		let t = cpu + "cpu\(cores.first ?? 0)/thermal_throttle/package_throttle_count"; throttle = line(t) == nil ? nil : t
	}
	static func range(_ s: String) -> [Int] { s.split(separator: ",").flatMap { p -> [Int] in let e = p.split(separator: "-").compactMap { Int($0) }; return e.count == 2 && e[0] <= e[1] && e[1] < 1024 ? Array(e[0]...e[1]) : e.count == 1 ? e : [] } }

	func capabilities() -> [Capability] {
		var c: [Capability] = []
		func say(_ name: String, _ can: Capability.Can, _ detail: String) { c.append(Capability(name: name, can: can, detail: detail)) }
		say("Processor", .yes, "\(model): \(fast.count) fast and \(efficient.count) efficient cores of \(cores.count)")
		say("Task scheduler", .yes, scheduler.hasPrefix("scx_") ? "\(scheduler), an extension of the kernel. It treats priorities in its own way." : "The kernel’s own")
		say("Waiting for processor and memory", Self.trigger("cpu") && Self.trigger("memory") ? .yes : line("/proc/pressure/cpu") != nil ? .partly : .no, Self.trigger("cpu") ? "The kernel wakes the engine up when programs have to wait. No polling is needed." : "The kernel doesn’t wake the engine up, so it looks every ten seconds.")
		say("Processor temperature", warmth != nil ? .yes : .no, warmth != nil ? "Readable, \(throttle != nil ? "also how often heat slowed the processor down" : "without a count of slowdowns by heat")" : "No sensor was found.")
		if let card { say("Graphics card", .yes, "\(card.name), driver \(card.driver): load, memory, temperature and power") } else { say("Graphics card", .no, "Only NVIDIA’s cards can be read.") }
		say("Processors of a program", canPin() ? .yes : .no, canPin() ? "The engine may choose which cores your own programs use, and undo it." : "The kernel refused it.")
		let profile = pae_power_now(); defer { pk_free(profile) }
		say("Power profile", profile != nil ? .yes : .no, profile.map { "Now “\(String(cString: $0))”. It is given back by itself if the engine fails." } ?? "power-profiles-daemon doesn’t answer.")
		let (read, all) = Self.shared()
		say("Shared memory of programs", read == 0 ? .no : read < all ? .partly : .yes, "Readable for \(read) of your \(all) programs. For the others only the memory of their own is known.")
		say("Where a program spends its time", .no, FileManager.default.isExecutableFile(atPath: "/usr/bin/perf") ? "perf is installed, but the engine doesn’t use it yet." : "Needs the package perf, which isn’t installed.")
		say("Time slices of the graphics card", .no, "The driver changes them only for administrators, so the engine can’t protect the desktop from other programs’ graphics work.")
		say("Fans and power limits", .no, "Only administrators may change them.")
		say("Pictures of the desktop", .partly, "How long a picture takes can be measured for a window of this app. The compositor doesn’t tell it for others, nor what it redraws or hands directly to the screen.")
		say("Shader compilation", .partly, "Size, age and new entries of the driver’s caches. How often a program found its shaders there is not told.")
		return c
	}
	private static func trigger(_ what: String) -> Bool { let f = pae_pressure(what, 200_000, 2_000_000); if f >= 0 { close(f) }; return f >= 0 }
	private func canPin() -> Bool {
		var a = [UInt64](repeating: 0, count: Int(PAE_WORDS)); let me = getpid()
		return pae_affinity_get(me, &a) > 0 && pae_affinity_set(me, a, a) >= 0 && cores.count > 3 && !fast.isEmpty
	}
	private static func shared() -> (Int, Int) {
		var read = 0, all = 0
		for name in (try? FileManager.default.contentsOfDirectory(atPath: "/proc")) ?? [] { if let p = Int32(name), pae_is_mine(p) { all += 1; if Self.proportional(p) != nil { read += 1 } } }
		return (read, all)
	}
	/// Memory with a fair part of what is shared with others.
	static func proportional(_ pid: Int32) -> Double? { text("/proc/\(pid)/smaps_rollup")?.split(separator: "\n").first { $0.hasPrefix("Pss:") }?.split(separator: " ").dropFirst().first.flatMap { Double($0) }.map { $0 * 1024 } }

	// ---- quick readings, without looking at each program
	private static var last: (busy: Double, all: Double)?
	func reading() -> Reading {
		var r = Reading(); r.time = now()
		if let v = text("/proc/stat")?.split(separator: "\n").first?.split(separator: " ").dropFirst().compactMap({ Double($0) }), v.count > 7 {
			let all = v.prefix(8).reduce(0, +), busy = all - v[3] - v[4]
			if let l = Self.last, all > l.all { r.cpu = (busy - l.busy) / (all - l.all) * 100 }
			Self.last = (busy, all)
		}
		r.waiting = text("/proc/pressure/cpu").flatMap { $0.split(separator: " ").dropFirst().first }.flatMap { Double($0.dropFirst(6)) } ?? 0
		r.cpuTemp = warmth.flatMap { line($0) }.flatMap { Double($0) }.map { $0 / 1000 }
		r.throttled = throttle.flatMap { line($0) }.flatMap { Int($0) } ?? 0
		if card != nil, let g = SystemSampler.cards().first { r.gpu = g.busy; r.gpuTemp = g.temperature; r.gpuPower = g.power; r.gpuMemory = g.memoryUsed.map { Double($0) }; r.gpuMemoryTotal = g.memoryTotal.map { Double($0) } }
		if let m = text("/proc/meminfo") {
			func kb(_ w: String) -> Double { m.split(separator: "\n").first { $0.hasPrefix(w) }?.split(separator: " ").dropFirst().first.flatMap { Double($0) } ?? 0 }
			let t = kb("MemTotal:"); if t > 0 { r.memory = (1 - kb("MemAvailable:") / t) * 100 }
		}
		return r
	}
}
