// PacificTelemetry: what the computer and its programs are doing, read from the kernel, the graphics driver and the system's
// services. Nothing is estimated unless its comment says so, and what this person may not read is nil instead of zero.
import CPacific
import Foundation

// ---------------------------------------------------------------- what a sample holds
public struct SystemProcess: Sendable {
	public let pid: Int32
	public var parent: Int32 = 0, started = 0.0 // seconds since the computer started
	public var name = "", path = "", command = "", user = "", uid: UInt32 = 0
	/// The installed app that this is, or that it helps.
	public var app: String?, icon: String?, isApp = false
	public var state: Character = "S", threads = 0
	public var cpuTime = 0.0, cpu = 0.0          // seconds; percent of one core
	public var wakeUps = 0                       // how often it woke up to do something, since the sample before
	public var memory: UInt64 = 0, files: Int?   // memory of its own, without files and shared parts
	public var read: UInt64?, written: UInt64?   // bytes from and to drives since it started
	public var readRate = 0.0, writeRate = 0.0
	public var sent: UInt64?, received: UInt64?, packetsOut: UInt64?, packetsIn: UInt64? // TCP, while this sampler looked
	public var gpu = 0.0, gpuTime = 0.0, gpuMemory: UInt64? // percent; seconds since the sampler began
	public var keepsAwake = false
	/// An estimate without a unit: one core at work counts 100, a busy graphics card 100, and 500 wake-ups each second 10.
	public var energy = 0.0
	/// The same for its whole life, from its processor time only.
	public var energyAverage = 0.0
	/// The threads of the kernel count as one program, as on a Mac.
	public var isKernel: Bool { pid == 0 }
	public init(pid: Int32) { self.pid = pid }
}
public struct ProcessorLoad: Sendable, Equatable { public var user = 0.0, system = 0.0, idle = 100.0; public var busy: Double { user + system }; public init() {} }
public struct Processor: Sendable { public let number: Int, core: Int, efficient: Bool; public init(number: Int, core: Int, efficient: Bool) { self.number = number; self.core = core; self.efficient = efficient } }
public struct MemoryUse: Sendable {
	public var total: UInt64 = 0, available: UInt64 = 0, used: UInt64 = 0, cached: UInt64 = 0, swap: UInt64 = 0, swapTotal: UInt64 = 0
	public var app: UInt64 = 0, wired: UInt64 = 0, compressed: UInt64 = 0
	public enum Level: Int, Sendable { case normal, warning, critical }
	/// The share of time in which programs waited for memory, over 10, 60 and 300 seconds: some of them, or all at once.
	public var some = [0.0, 0, 0], all = [0.0, 0, 0], stalled = 0.0
	public var level: Level = .normal
	/// 0 is no pressure and 1 the most: what is in use and can't be freed at once.
	public var pressure: Double { total == 0 ? 0 : 1 - Double(available) / Double(total) }
	public var swappedIn: UInt64 = 0, swappedOut: UInt64 = 0, kills: UInt64 = 0
	public init() {}
}
public struct Traffic: Sendable { // since the computer started, and each second
	public var bytesIn: UInt64 = 0, bytesOut: UInt64 = 0, countIn: UInt64 = 0, countOut: UInt64 = 0
	public var bytesInRate = 0.0, bytesOutRate = 0.0, countInRate = 0.0, countOutRate = 0.0
	public init() {}
	mutating func rates(_ old: Traffic?, _ s: Double) {
		guard let old, s > 0 else { return }
		func r(_ a: UInt64, _ b: UInt64) -> Double { a >= b ? Double(a - b) / s : 0 }
		bytesInRate = r(bytesIn, old.bytesIn); bytesOutRate = r(bytesOut, old.bytesOut); countInRate = r(countIn, old.countIn); countOutRate = r(countOut, old.countOut)
	}
}
public struct GraphicsCard: Sendable {
	public let name: String, driver: String
	public let busy: Double?, memoryBusy: Double?, encoder: Double?, decoder: Double?, memoryUsed: UInt64?, memoryTotal: UInt64?
	public let temperature: Double?, power: Double?, powerLimit: Double?, clock: Double?, memoryClock: Double?, fan: Double?
}
public struct SystemSample: Sendable {
	public var time = 0.0, interval = 0.0
	public var processes: [SystemProcess] = [], threads = 0
	public var load = ProcessorLoad(), cores: [ProcessorLoad] = [], average = [0.0, 0, 0]
	public var memory = MemoryUse(), disks = Traffic(), network = Traffic(), cards: [GraphicsCard] = []
	public init() {}
}

// ---------------------------------------------------------------- reading
/// Reads small files into one buffer that is used again.
final class Files {
	private var buffer = [UInt8](repeating: 0, count: 1 << 16)
	private(set) var count = 0
	func open(_ path: String) -> Bool {
		count = 0
		let fd = Glibc.open(path, O_RDONLY | O_CLOEXEC)
		if fd < 0 { return false }
		defer { close(fd) }
		while true {
			if count == buffer.count { buffer.append(contentsOf: [UInt8](repeating: 0, count: buffer.count)) }
			let n = buffer.withUnsafeMutableBytes { Glibc.read(fd, $0.baseAddress! + count, $0.count - count) }
			if n <= 0 { return n == 0 || count > 0 }
			count += n
		}
	}
	func text(_ path: String) -> String? { open(path) ? String(decoding: buffer[0..<count], as: UTF8.self) : nil }
	var bytes: ArraySlice<UInt8> { buffer[0..<count] }
	/// Calls body with each number after a position. Anything else between them is skipped.
	func numbers(from start: Int = 0, _ body: (Int, UInt64) -> Bool) {
		buffer.withUnsafeBufferPointer { b in
			var i = start, n = 0
			while i < count {
				while i < count, b[i] < 48 || b[i] > 57 { i += 1 }
				if i >= count { return }
				var v: UInt64 = 0
				while i < count, b[i] >= 48, b[i] <= 57 { v = v &* 10 &+ UInt64(b[i] - 48); i += 1 }
				if !body(n, v) { return }
				n += 1
			}
		}
	}
	func last(_ c: UInt8) -> Int? { buffer[0..<count].lastIndex(of: c) }
	/// The first number after a word at the start of a line.
	func value(_ word: StaticString) -> UInt64? {
		let n = word.utf8CodeUnitCount
		return buffer.withUnsafeBufferPointer { b in
			var i = 0
			while i + n < count {
				if memcmp(b.baseAddress! + i, word.utf8Start, n) == 0 {
					i += n
					while i < count, b[i] < 48 || b[i] > 57 { if b[i] == 10 { return nil }; i += 1 }
					var v: UInt64 = 0
					while i < count, b[i] >= 48, b[i] <= 57 { v = v &* 10 &+ UInt64(b[i] - 48); i += 1 }
					return v
				}
				while i < count, b[i] != 10 { i += 1 }
				i += 1
			}
			return nil
		}
	}
}
/// The names in a folder that are numbers.
func numbered(_ path: String) -> [Int32] {
	guard let d = opendir(path) else { return [] }
	defer { closedir(d) }
	var out: [Int32] = []
	while let e = readdir(d) { withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 256) { if $0.pointee >= 48, $0.pointee <= 57 { out.append(Int32(atoi($0))) } } } }
	return out
}
func link(_ path: String) -> String? {
	var b = [CChar](repeating: 0, count: 4096)
	let n = readlink(path, &b, 4095)
	return n > 0 ? String(decoding: b[0..<n].map { UInt8(bitPattern: $0) }, as: UTF8.self) : nil
}

// ---------------------------------------------------------------- installed apps
/// Which programs are apps, with the names and icons that the desktop shows for them.
public struct InstalledApps: Sendable {
	public struct App: Sendable { public let id: String, name: String, icon: String }
	private var programs: [String: App] = [:], ids: [String: App] = [:]
	/// Programs that only run other programs, so their name says nothing.
	static let hosts: Set<String> = ["python", "python3", "sh", "bash", "zsh", "fish", "node", "perl", "ruby", "env", "java", "electron", "bwrap", "flatpak", "wine", "gjs", "systemd-run"]
	public init(folders: [String]? = nil) {
		let home = ProcessInfo.processInfo.environment["XDG_DATA_HOME"] ?? NSHomeDirectory() + "/.local/share"
		let all = folders ?? [home] + (ProcessInfo.processInfo.environment["XDG_DATA_DIRS"] ?? "/usr/local/share:/usr/share").split(separator: ":").map(String.init)
		for folder in all.reversed() { // the person's own folder is last, so it wins
			for file in (try? FileManager.default.contentsOfDirectory(atPath: folder + "/applications")) ?? [] where file.hasSuffix(".desktop") {
				if let text = try? String(contentsOfFile: folder + "/applications/" + file, encoding: .utf8) { add(String(file.dropLast(8)), text) }
			}
		}
	}
	mutating func add(_ id: String, _ text: String) {
		var v: [Substring: Substring] = [:], inside = false
		for line in text.split(separator: "\n") {
			if line.first == "[" { if inside { break }; inside = line == "[Desktop Entry]"; continue }
			if inside, let e = line.firstIndex(of: "="), v[line[..<e]] == nil { v[line[..<e]] = line[line.index(after: e)...] }
		}
		guard v["Type"] == "Application", let name = v["Name"], let exec = v["Exec"], v["Terminal"] != "true" else { return }
		let app = App(id: id, name: String(name), icon: String(v["Icon"] ?? ""))
		ids[id.lowercased()] = app
		if v["NoDisplay"] == "true" { return }
		let words = exec.split(separator: " ").filter { !$0.contains("=") && !$0.hasPrefix("%") }
		guard let first = words.first.map({ Self.last($0.replacingOccurrences(of: "\"", with: "")) }) else { return }
		if Self.isHost(first) { // Pacific's own apps share one script, and the word after it says which
			if let s = Self.script(words.map(String.init)) { let key = s.next.map { s.name + " " + $0 } ?? s.name; if programs[key] == nil { programs[key] = app } }
			// A version of the app in another language is called like the app, without the spaces: ActivityMonitor.
			let own = name.filter { $0 != " " }
			if programs[own] == nil { programs[own] = app }
			return
		}
		let other = words.count > 1 ? words[1] : ""
		// With an option it may do something else with a program, such as end it. Then the names have to agree.
		if other.hasPrefix("-"), !(id + " " + name).lowercased().contains(first.lowercased()) { return }
		let key = other.isEmpty || other.hasPrefix("-") ? first : first + " " + other
		if programs[key] == nil || ids[first.lowercased()]?.id == id { programs[key] = app }
	}
	static func last(_ s: String) -> String { String(s.split(separator: "/").last ?? Substring(s)) }
	static func isHost(_ p: String) -> Bool { hosts.contains(p) || hosts.contains(String(p.prefix { !$0.isNumber && $0 != "." })) }
	/// The script that a host runs, and the first word after it. A script that is called like its purpose, such as main.py, has
	/// the name of its folder.
	static func script(_ words: [String]) -> (name: String, next: String?)? {
		guard let n = words.indices.dropFirst().first(where: { !words[$0].hasPrefix("-") }), words[n].contains("/") || words[n].contains(".") else {
			if let m = words.firstIndex(of: "-m"), m + 1 < words.count { return (words[m + 1], nil) }
			return nil
		}
		if words[1..<n].contains("-c") || words[1..<n].contains("-e") { return nil }
		let parts = words[n].split(separator: "/")
		var s = String(parts.last ?? "")
		for e in [".py", ".js", ".sh", ".pl", ".mjs", ".cjs"] where s.hasSuffix(e) { s = String(s.dropLast(e.count)) }
		if ["main", "run", "index", "__main__", "cli", "app"].contains(s), parts.count > 1 { s = String(parts[parts.count - 2]) }
		return s.isEmpty ? nil : (s, words.dropFirst(n + 1).first { !$0.hasPrefix("-") })
	}
	public func app(id: String) -> App? { ids[id.lowercased()] }
	func app(program: String, next: String?) -> App? { next.flatMap { programs[program + " " + $0] } ?? programs[program] }
	public var count: Int { ids.count }
}

// ---------------------------------------------------------------- the sampler
/// Takes samples. Use one sampler on one queue, because each sample is compared with the one before.
public final class SystemSampler {
	public private(set) var apps: InstalledApps
	public let processors: [Processor]
	public static var hasCard: Bool { var c = pk_gpu(); return pk_gpus(&c, 1) > 0 }
	private let file = Files(), page = UInt64(sysconf(Int32(_SC_PAGESIZE))), tick = Double(sysconf(Int32(_SC_CLK_TCK))), me = geteuid()
	private struct Known { var started: UInt64, cpu: UInt64, wakes: UInt64, threads: [Int32: UInt64] = [:], read: UInt64, written: UInt64, gpuTime = 0.0, label: Label }
	private struct Label { var name = "", path = "", command = "", program = "", next: String?, kind: String?, app: String?, icon: String?, isApp = false, unit: String? }
	private var known: [Int32: Known] = [:], users: [UInt32: String] = [:], cores: [[UInt64]] = [], before: SystemSample?
	private struct Talk { var sent: UInt64 = 0, received: UInt64 = 0, out: UInt64 = 0, `in`: UInt64 = 0 }
	private var sockets: [UInt64: (pid: Int32, last: Talk)] = [:], closed: [Int32: Talk] = [:], since: [UInt64] = Array(repeating: 0, count: 8), awake: (Double, Set<Int32>) = (-100, [])
	private let drives: Set<String>, wires: Set<String>

	public init(apps: InstalledApps = InstalledApps()) {
		self.apps = apps
		let f = FileManager.default
		// Only real devices: partitions and layers above them would count the same bytes twice.
		drives = Set(((try? f.contentsOfDirectory(atPath: "/sys/block")) ?? []).filter { f.fileExists(atPath: "/sys/block/\($0)/device") })
		wires = Set(((try? f.contentsOfDirectory(atPath: "/sys/class/net")) ?? []).filter { f.fileExists(atPath: "/sys/class/net/\($0)/device") })
		func number(_ p: String) -> Int? { (try? String(contentsOfFile: p, encoding: .utf8)).flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } }
		let cpus = numberedCores()
		let small = (try? String(contentsOfFile: "/sys/devices/cpu_atom/cpus", encoding: .utf8)).map(Self.range) ?? []
		processors = cpus.map { Processor(number: $0, core: number("/sys/devices/system/cpu/cpu\($0)/topology/core_id") ?? $0, efficient: small.contains($0)) }
	}
	/// "0-3,8" as numbers.
	static func range(_ s: String) -> Set<Int> {
		Set(s.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ",").flatMap { part -> [Int] in let e = part.split(separator: "-").compactMap { Int($0) }; return e.count == 2 && e[0] <= e[1] ? Array(e[0]...e[1]) : e.count == 1 ? e : [] })
	}
	/// Newly installed apps count from now on.
	public func reloadApps() { apps = InstalledApps(); for k in known.keys { known[k]?.label.program = "" } }

	public func sample() -> SystemSample {
		var s = SystemSample(), now = timespec()
		clock_gettime(CLOCK_BOOTTIME, &now)
		s.time = Double(now.tv_sec) + Double(now.tv_nsec) / 1e9
		s.interval = before.map { s.time - $0.time } ?? 0
		processors(&s); memory(&s); s.disks = disks(); s.network = network()
		s.disks.rates(before?.disks, s.interval); s.network.rates(before?.network, s.interval)
		s.cards = Self.cards()
		processes(&s)
		before = s
		before!.processes = []
		return s
	}

	// ---- the computer as a whole
	private func processors(_ s: inout SystemSample) {
		guard let text = file.text("/proc/stat") else { return }
		var new: [[UInt64]] = []
		for line in text.split(separator: "\n") { if !line.hasPrefix("cpu") { break }; new.append(line.split(separator: " ").dropFirst().compactMap { UInt64($0) }) }
		func load(_ a: [UInt64], _ b: [UInt64]?) -> ProcessorLoad {
			let d = a.indices.map { i in Double(a[i] &- (b.map { i < $0.count && $0[i] <= a[i] ? $0[i] : a[i] } ?? 0)) }
			// user nice system idle iowait irq softirq steal
			let user = d[0] + d[1], system = d[2] + d[5] + d[6] + d[7], all = user + system + d[3] + d[4]
			var l = ProcessorLoad()
			if all > 0 { l.user = user / all * 100; l.system = system / all * 100; l.idle = 100 - l.user - l.system }
			return l
		}
		let loads = new.enumerated().map { n, v in load(v, n < cores.count ? cores[n] : nil) }
		cores = new
		if let first = loads.first { s.load = first; s.cores = Array(loads.dropFirst()) }
		if let t = file.text("/proc/loadavg") { s.average = t.split(separator: " ").prefix(3).compactMap { Double($0) } }
	}
	private func memory(_ s: inout SystemSample) {
		var m = MemoryUse()
		guard file.open("/proc/meminfo") else { return }
		func kb(_ w: StaticString) -> UInt64 { (file.value(w) ?? 0) * 1024 }
		let free = kb("MemFree:"), shared = kb("Shmem:"), slab = kb("SReclaimable:"), anonymous = kb("AnonPages:"), buffers = kb("Buffers:"), cached = kb("Cached:"), squeezed = kb("Zswap:")
		m.total = kb("MemTotal:"); m.available = kb("MemAvailable:"); m.swapTotal = kb("SwapTotal:"); m.swap = m.swapTotal - min(m.swapTotal, kb("SwapFree:"))
		m.cached = cached + buffers + slab - min(shared, cached)
		m.used = m.total - min(m.total, free + m.cached)
		m.compressed = squeezed
		for n in 0..<8 { if let t = file.text("/sys/block/zram\(n)/mm_stat") { let v = t.split(separator: " ").compactMap { UInt64($0) }; if v.count > 2 { m.compressed += v[2] } } else { break } }
		// Programs' own memory and what they share. The rest belongs to the kernel and drivers and can't be moved out.
		m.app = min(m.used - min(m.used, m.compressed), anonymous + shared)
		m.wired = m.used - m.app - min(m.used - m.app, m.compressed)
		if let t = file.text("/proc/pressure/memory") {
			for line in t.split(separator: "\n") {
				let v = line.split(separator: " ").dropFirst().compactMap { Double($0.split(separator: "=").last ?? "") }
				if v.count == 4 { if line.hasPrefix("some") { m.some = Array(v[0..<3]); m.stalled = v[3] / 1e6 } else { m.all = Array(v[0..<3]) } }
			}
		}
		if file.open("/proc/vmstat") { m.swappedIn = (file.value("pswpin ") ?? 0) * page; m.swappedOut = (file.value("pswpout ") ?? 0) * page; m.kills = file.value("oom_kill ") ?? 0 }
		m.level = Self.level(available: m.total == 0 ? 1 : Double(m.available) / Double(m.total), some: m.some[0], all: m.all[0])
		s.memory = m
	}
	/// Programs that wait for memory matter more than how much is in use.
	public static func level(available: Double, some: Double, all: Double) -> MemoryUse.Level { all >= 5 || available < 0.04 ? .critical : some >= 5 || available < 0.1 ? .warning : .normal }
	private func disks() -> Traffic {
		var t = Traffic()
		for line in (file.text("/proc/diskstats") ?? "").split(separator: "\n") {
			let w = line.split(separator: " ")
			if w.count > 10, drives.contains(String(w[2])) { t.countIn += UInt64(w[3]) ?? 0; t.bytesIn += (UInt64(w[5]) ?? 0) * 512; t.countOut += UInt64(w[7]) ?? 0; t.bytesOut += (UInt64(w[9]) ?? 0) * 512 }
		}
		return t
	}
	private func network() -> Traffic {
		var t = Traffic()
		for line in (file.text("/proc/net/dev") ?? "").split(separator: "\n") {
			guard let c = line.firstIndex(of: ":"), wires.contains(line[..<c].trimmingCharacters(in: .whitespaces)) else { continue }
			let v = line[line.index(after: c)...].split(separator: " ").compactMap { UInt64($0) }
			if v.count > 9 { t.bytesIn += v[0]; t.countIn += v[1]; t.bytesOut += v[8]; t.countOut += v[9] }
		}
		return t
	}
	public static func cards() -> [GraphicsCard] {
		var c = [pk_gpu](repeating: pk_gpu(), count: 8)
		let n = Int(pk_gpus(&c, 8))
		func some(_ v: Double) -> Double? { v < 0 ? nil : v }
		func text<T>(_ t: T) -> String { withUnsafeBytes(of: t) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) } }
		return c.prefix(max(0, n)).map { g in GraphicsCard(name: text(g.name), driver: text(g.driver), busy: some(g.busy), memoryBusy: some(g.memory_busy), encoder: some(g.encoder), decoder: some(g.decoder), memoryUsed: some(g.memory_used).map { UInt64($0) }, memoryTotal: some(g.memory_total).map { UInt64($0) }, temperature: some(g.temperature), power: some(g.power), powerLimit: some(g.power_limit), clock: some(g.clock), memoryClock: some(g.memory_clock), fan: some(g.fan)) }
	}

	// ---- programs
	private func processes(_ s: inout SystemSample) {
		var kernel = SystemProcess(pid: 0), fresh: [Int32: Known] = [:], list: [SystemProcess] = [], kernelWakes: UInt64 = 0
		kernel.name = "kernel_task"; kernel.user = "root"; kernel.state = "S"
		fresh.reserveCapacity(known.count + 16); list.reserveCapacity(known.count + 16)
		for pid in numbered("/proc") {
			let base = "/proc/\(pid)/"
			guard file.open(base + "stat"), let end = file.last(41) else { continue } // it ended just now
			var p = SystemProcess(pid: pid), ticks: UInt64 = 0, began: UInt64 = 0, flags: UInt64 = 0
			p.state = Character(UnicodeScalar(file.bytes[end + 2]))
			file.numbers(from: end + 3) { n, v in // 0 is the parent's number, field 4 of proc(5). A minus sign doesn't matter here.
				switch n { case 0: p.parent = Int32(truncatingIfNeeded: v); case 5: flags = v; case 10, 11: ticks += v; case 16: p.threads = Int(v); case 18: began = v; return false; default: break }
				return true
			}
			p.cpuTime = Double(ticks) / tick; p.started = Double(began) / tick
			let old = known[pid].flatMap { $0.started == began ? $0 : nil }
			if s.interval > 0 { p.cpu = Double(ticks - min(ticks, old?.cpu ?? ticks)) / tick / s.interval * 100 }
			if flags & 0x200000 != 0 { // a thread of the kernel
				kernel.threads += 1; kernel.cpuTime += p.cpuTime; kernel.cpu += p.cpu
				var wakes: UInt64 = 0
				if file.open(base + "status") { wakes = file.value("voluntary_ctxt_switches:") ?? 0 }
				if let old, wakes > old.wakes { kernelWakes += wakes - old.wakes }
				fresh[pid] = Known(started: began, cpu: ticks, wakes: wakes, read: 0, written: 0, label: Label())
				continue
			}
			if file.open(base + "status") {
				p.uid = UInt32(truncatingIfNeeded: file.value("Uid:") ?? 0)
				p.memory = ((file.value("RssAnon:") ?? 0) + (file.value("VmSwap:") ?? 0)) * 1024
			}
			p.user = user(p.uid)
			var wakes = file.value("voluntary_ctxt_switches:") ?? 0
			var threads: [Int32: UInt64] = [:]
			if p.threads > 1 { // each thread counts for itself, so one that ended in between takes nothing away
				for t in numbered(base + "task") { if file.open(base + "task/\(t)/status"), let n = file.value("voluntary_ctxt_switches:") { threads[t] = n } }
				wakes = threads[pid] ?? wakes
				if let old { p.wakeUps = threads.reduce(0) { $0 + Int($1.value - min($1.value, old.threads[$1.key] ?? ($1.key == pid ? old.wakes : 0))) } }
			} else if let old, wakes >= old.wakes { p.wakeUps = Int(wakes - old.wakes) }
			var info = stat()
			if stat(base + "fd", &info) == 0 { p.files = Int(info.st_size) }
			if file.open(base + "io") { p.read = file.value("read_bytes:"); p.written = file.value("write_bytes:") }
			if let old, s.interval > 0 { p.readRate = Double((p.read ?? 0) - min(p.read ?? 0, old.read)) / s.interval; p.writeRate = Double((p.written ?? 0) - min(p.written ?? 0, old.written)) / s.interval }
			var label = old?.label ?? Label()
			if label.program.isEmpty { label = describe(pid, base) }
			p.gpuTime = old?.gpuTime ?? 0
			fresh[pid] = Known(started: began, cpu: ticks, wakes: wakes, threads: threads, read: p.read ?? 0, written: p.written ?? 0, gpuTime: p.gpuTime, label: label)
			list.append(p)
		}
		kernel.wakeUps = Int(kernelWakes); kernel.cpuTime = (kernel.cpuTime * 100).rounded() / 100
		graphics(s.interval, &list, &fresh)
		connections(&list)
		if s.time - awake.0 > 10 { awake = (s.time, Self.keepsAwake()) }
		known = fresh
		for i in list.indices {
			let label = name(list[i])
			list[i].name = label.name; list[i].path = label.path; list[i].command = label.command; list[i].app = label.app; list[i].icon = label.icon; list[i].isApp = label.isApp
			list[i].keepsAwake = awake.1.contains(list[i].pid)
		}
		list.append(kernel)
		for i in list.indices {
			let p = list[i]
			list[i].energy = p.cpu + p.gpu + (s.interval > 0 ? Double(p.wakeUps) / s.interval / 50 : 0)
			let life = s.time - p.started
			if life > 1 { list[i].energyAverage = p.cpuTime / life * 100 }
		}
		s.threads = list.reduce(0) { $0 + $1.threads }
		s.processes = list
	}
	private func user(_ uid: UInt32) -> String {
		if let n = users[uid] { return n }
		let n = getpwuid(uid).map { String(cString: $0.pointee.pw_name) } ?? String(uid)
		users[uid] = n
		return n
	}
	/// What a program is, from its file and the words that it was started with. Read once for each program.
	private func describe(_ pid: Int32, _ base: String) -> Label {
		var l = Label()
		let short = (file.text(base + "comm") ?? "?").trimmingCharacters(in: .newlines)
		let words = (file.text(base + "cmdline") ?? "").split(separator: "\0").map(String.init)
		l.path = link(base + "exe").map { $0.hasSuffix(" (deleted)") ? String($0.dropLast(10)) : $0 } ?? (words.first?.hasPrefix("/") == true ? words[0] : "")
		l.command = words.joined(separator: " ")
		let last = InstalledApps.last
		var program = last(l.path.isEmpty ? words.first ?? short : l.path)
		l.next = words.dropFirst().first { !$0.hasPrefix("-") }
		l.name = program
		if InstalledApps.isHost(program) {
			if let s = InstalledApps.script(words) { program = s.name; l.name = s.name; l.next = s.next }
		} else if !short.isEmpty, !program.hasPrefix(short) { // it was started under another name, or chose one for itself
			l.name = words.first.map(last).flatMap { $0.hasPrefix(short) ? $0 : nil } ?? short
		}
		if !l.name.contains(where: \.isLetter), let folder = l.path.split(separator: "/").dropLast().last(where: { $0 != "versions" && $0 != "bin" && $0.contains(where: \.isLetter) }) { l.name = String(folder); program = l.name } // a file that is called like its version
		l.program = program.isEmpty ? short : program
		l.kind = words.first { $0.hasPrefix("--type=") }.map { String($0.dropFirst(7)) }
		// systemd names the unit of a started app after its desktop file: app-gnome-ID-1234.scope
		if let t = file.text(base + "cgroup"), let u = t.split(separator: "\n").last?.split(separator: "/").last(where: { $0.hasPrefix("app-") }) {
			l.unit = u.replacingOccurrences(of: "\\x2d", with: "-")
		}
		return l
	}
	/// The name that people know. Apps have the one from the Dock, and their helpers are called after them.
	private func name(_ p: SystemProcess) -> Label {
		guard var l = known[p.pid]?.label else { return Label() }
		if l.app != nil || l.unit == "-" { return l }
		let parent = known[p.parent]?.label
		if let a = apps.app(program: l.program, next: l.next) {
			l.app = a.name; l.icon = a.icon
			if let kind = l.kind { l.name = a.name + " Helper" + (["renderer": " (Renderer)", "gpu-process": " (GPU)", "zygote": " (Zygote)"][kind] ?? "") }
			else if parent?.program == l.program { l.name = a.name + " Helper" }
			else { l.name = a.name; l.isApp = true }
		} else { l.unit = "-" } // nothing to find: don't look again
		known[p.pid]?.label = l
		return l
	}
	private func graphics(_ seconds: Double, _ list: inout [SystemProcess], _ fresh: inout [Int32: Known]) {
		var found = [pk_gpu_process](repeating: pk_gpu_process(), count: 512), by: [Int32: (Double, Double, Bool)] = [:]
		for card in 0..<Int32(min(8, max(0, before?.cards.count ?? 1))) {
			let n = pk_gpu_processes(card, &since[Int(card)], &found, 512)
			for g in found.prefix(Int(max(0, n))) { let o = by[g.pid] ?? (0, 0, false); by[g.pid] = (o.0 + max(0, g.busy), o.1 + max(0, g.memory), o.2 || g.memory >= 0) }
		}
		for i in list.indices { if let g = by[list[i].pid] {
			list[i].gpu = g.0; list[i].gpuMemory = g.2 ? UInt64(g.1) : nil; list[i].gpuTime += g.0 / 100 * seconds; fresh[list[i].pid]?.gpuTime = list[i].gpuTime
		} }
	}
	/// The kernel counts bytes for each open connection. Closed ones keep what was seen last.
	private func connections(_ list: inout [SystemProcess]) {
		var found = [pk_connection](repeating: pk_connection(), count: 4096)
		let open = Dictionary(found.withUnsafeMutableBufferPointer { b in (0..<Int(max(0, pk_connections(b.baseAddress, 4096)))).map { (b[$0].socket, b[$0]) } }, uniquingKeysWith: { a, _ in a })
		var now: [UInt64: (pid: Int32, last: Talk)] = [:], target = [CChar](repeating: 0, count: 64)
		let newcomers = open.keys.contains { sockets[$0] == nil }
		for (id, c) in open { if let s = sockets[id] { now[id] = (s.pid, Talk(sent: c.sent, received: c.received, out: c.packets_out, in: c.packets_in)) } }
		if newcomers { // find whose they are. Only the person's own programs can be asked
			for p in list where p.uid == me {
				let folder = "/proc/\(p.pid)/fd"
				for fd in numbered(folder) {
					let n = readlink("\(folder)/\(fd)", &target, 63)
					if n > 9, target[0] == 115, target[6] == 58 { // socket:[123]
						let id = target.withUnsafeBufferPointer { strtoull($0.baseAddress! + 8, nil, 10) }
						if now[id] == nil, let c = open[id] { now[id] = (p.pid, Talk(sent: c.sent, received: c.received, out: c.packets_out, in: c.packets_in)) }
					}
				}
			}
		}
		for (id, s) in sockets where now[id] == nil { var t = closed[s.pid] ?? Talk(); t.sent += s.last.sent; t.received += s.last.received; t.out += s.last.out; t.in += s.last.in; closed[s.pid] = t }
		sockets = now
		var total = closed
		for s in now.values { var t = total[s.pid] ?? Talk(); t.sent += s.last.sent; t.received += s.last.received; t.out += s.last.out; t.in += s.last.in; total[s.pid] = t }
		var alive: Set<Int32> = []
		for i in list.indices where list[i].uid == me { let t = total[list[i].pid] ?? Talk(); alive.insert(list[i].pid); list[i].sent = t.sent; list[i].received = t.received; list[i].packetsOut = t.out; list[i].packetsIn = t.in }
		closed = closed.filter { alive.contains($0.key) }
	}

	// ---- services
	static func records(_ p: UnsafeMutablePointer<CChar>?) -> [[String: String]] {
		guard let p else { return [] }
		defer { pk_free(p) }
		return String(cString: p).components(separatedBy: "\n\n").compactMap { block in
			let pairs = block.split(separator: "\n").compactMap { l -> (String, String)? in l.firstIndex(of: "\t").map { (String(l[..<$0]), String(l[l.index(after: $0)...])) } }
			return pairs.isEmpty ? nil : Dictionary(pairs, uniquingKeysWith: { a, _ in a })
		}
	}
	/// Programs that asked for the computer to stay awake.
	public static func keepsAwake() -> Set<Int32> { Set(records(pk_keeps_awake()).compactMap { $0["pid"].flatMap { Int32($0) } }) }
}
func numberedCores() -> [Int] {
	((try? FileManager.default.contentsOfDirectory(atPath: "/sys/devices/system/cpu")) ?? []).compactMap { $0.hasPrefix("cpu") ? Int($0.dropFirst(3)) : nil }.sorted()
}
