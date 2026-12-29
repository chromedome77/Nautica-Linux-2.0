// The service: it sleeps until the kernel says that programs have to wait, or until it is time for a look.
import CPacific
import Foundation

final class Engine {
	private let machine = Machine(), sampler = SystemSampler(), memory = MemoryInspector(), leaks = Leaks()
	private var state = Status(), settings = Settings(), reserve: Reserve?, trials: [Trial], power: UInt32 = 0, ending = false
	private var busySince: Double?, quietSince: Double?, nextMemory = 0.0, nextSlow = 0.0, blocked: [Policy: Double] = [:]
	private var measured: Double?, checkAt: Double?, idleSince: Double?, ownTime = 0.0, ownSince = 0.0, throttled: Int?, hotSince: Double?, handled = 0.0
	/// Trials that began and did not end. They are counted on the disk before they begin, so one that ends the engine is not repeated for ever.
	private var begun: [String: Int] = [:]
	static let tries = 2
	/// When the kernel said that programs have to wait. The first look after it only sees the average of the calm time before, so more follow at once.
	private var alarm = 0.0
	static let awake = 6.0
	static let quiet: Int32 = 10_000, active: Int32 = 1_000
	nonisolated(unsafe) static var stop = false

	init() { trials = (Place.read([Trial].self, Place.home + "/trials.json") ?? []); reserve = Reserve(machine); begun = Place.read([String: Int].self, Place.home + "/begun.json") ?? [:] }

	func run() -> Int32 {
		guard Store.prepare() else { print("The folders of the engine can't be written."); return 1 }
		guard Store.lock() else { print("Another engine is running already."); return 0 }
		for s in [SIGTERM, SIGINT, SIGHUP] { signal(s) { _ in Engine.stop = true } }
		pae_calm()
		if let left = try? FileManager.default.contentsOfDirectory(atPath: Place.open), !left.isEmpty { recover("The engine ended before it could take these back.") }
		state.started = now(); state.system = machine.system; state.capabilities = machine.capabilities()
		state.baseline = Place.read(Baseline.self, Place.home + "/baseline.json"); state.earlier = Place.read(Baseline.self, Place.home + "/baseline-before.json")
		handled = Store.settings.asked
		Store.log("started", "engine", nil, machine.system)
		var waits: [Int32] = [pae_watch(Place.home)]
		let pressure = [pae_pressure("cpu", 400_000, 2_000_000), pae_pressure("memory", 100_000, 2_000_000)].filter { $0 >= 0 }
		waits += pressure
		_ = sampler.sample(); _ = machine.reading()
		look(); pae_tell("READY=1")
		while !Engine.stop {
			let busy = busySince != nil || reserve?.open != nil || power != 0 || now() - alarm < Self.awake
			// During heavy work the kernel would wake the engine up all the time. Then its own clock is enough.
			if pae_wait(busy ? Array(waits.prefix(1)) : waits, Int32(busy ? 1 : waits.count), busy ? Self.active : Self.quiet) > 1 { alarm = now() }
			if Engine.stop { break }
			let early = 0.9 - (now() - state.time) // whatever wakes it up: never more than about one look in a second
			if early > 0 { usleep(UInt32(min(early, 0.9) * 1e6)) }
			look(); pae_tell("WATCHDOG=1")
		}
		pae_tell("STOPPING=1"); end("The engine was stopped.")
		Store.log("stopped", "engine"); unlink(Place.state)
		return 0
	}

	private func recover(_ why: String) {
		Store.log("recovering", "engine", nil, why); _ = command([Place.recovery], bound: false)
	}

	// ---- one look
	private func look() {
		let r = machine.reading(), before = settings
		settings = Store.settings; state.mode = settings.mode; state.approved = settings.approved
		if settings.mode != before.mode && state.time > 0 { Store.log("mode", settings.mode.rawValue); blocked = [:]; begun = [:]; count() }
		if state.readings.last.map({ r.time - $0.time > 0.8 }) ?? true { state.readings.append(r); if state.readings.count > 180 { state.readings.removeFirst() } }
		if settings.asked > handled { handled = settings.asked; asked(settings.ask ?? "") }

		let heavy = r.cpu > 85
		if heavy { busySince = busySince ?? (r.time - alarm < Self.awake ? alarm : r.time); quietSince = nil } else if r.cpu < 60 { quietSince = quietSince ?? r.time; if r.time - quietSince! > 4 { busySince = nil } }
		if r.cpu < 15 && (r.gpu ?? 0) < 15 { idleSince = idleSince ?? r.time } else { idleSince = nil }
		var sample: SystemSample?
		if busySince != nil || reserve?.open != nil { sample = sampler.sample() }
		if let sample { adapt(r, sample) } else if reserve?.open != nil || power != 0 { end("The heavy work is over.") }
		if r.time >= nextMemory { let s = sample ?? sampler.sample(); memory.add(s); state.growers = Array(memory.growers.prefix(40)); leaks.look(state.growers, memory.series); state.watched = s.processes.count; nextMemory = r.time + MemoryInspector.step; idle(s, r) }
		if r.time >= nextSlow { state.shaders = Shaders.look(machine); nextSlow = r.time + 3600 }
		prove(r); findings(r); cost(r.time)
		state.trials = trials; state.paused = Policy.allCases.filter { (blocked[$0] ?? 0) > r.time }; state.time = r.time
		Store.save(state, Place.state)
	}

	// ---- what may be changed, and when
	private func proved(_ p: Policy) -> Trial? { trials.last { $0.policy == p && $0.system == machine.system && $0.verdict != .stopped } }
	private func allowed(_ p: Policy, _ time: Double) -> Bool {
		guard proved(p)?.verdict == .proved, (blocked[p] ?? 0) < time else { return false }
		return settings.mode == .manual ? settings.approved.contains(p) : settings.mode.changesByItself && (p != .power || settings.mode == .performance)
	}
	private func adapt(_ r: Reading, _ s: SystemSample) {
		guard let reserve else { return }
		let jobs = s.interval > 0.3 ? reserve.jobs(s) : [], long = r.time - (busySince ?? r.time) >= settings.mode.patience
		if reserve.open != nil {
			if !allowed(.reserve, r.time) { end("It is no longer allowed."); return }
			if !jobs.isEmpty { reserve.keep(jobs); quietSince = nil } else if r.cpu < 60 || quietSince != nil { quietSince = quietSince ?? r.time; if r.time - quietSince! >= 3 { end("The heavy work is over."); return } }
			if let at = checkAt, r.time >= at, let was = measured, let id = reserve.open?.id { // did it really help here?
				checkAt = nil
				let after = Statistics.middle((0..<3).map { _ in pae_probe(40) })
				if let i = state.changes.firstIndex(where: { $0.id == id }) { state.changes[i].after = after }
				if after > was * 1.3 && after > was + 0.5 { blocked[.reserve] = r.time + 3600; Store.log("regression", id, .reserve, "Small steps became slower. It pauses for an hour.", before: was, after: after); end("It made things slower."); return }
				Store.log("checked", id, .reserve, nil, before: was, after: after)
			}
		} else if long, !jobs.isEmpty, allowed(.reserve, r.time) {
			let was = Statistics.middle((0..<3).map { _ in pae_probe(40) }), n = reserve.apply(jobs)
			guard n > 0, let id = reserve.open?.id else { if n == 0 { reserve.undo() }; blocked[.reserve] = r.time + 60; return }
			let names = jobs.map(\.name).joined(separator: ", ")
			measured = was; checkAt = r.time + 2; quietSince = nil
			state.changes.append(Change(id: id, policy: .reserve, title: Policy.reserve.title, detail: "\(names) leaves \(reserve.free.count == 1 ? "core" : "cores") \(reserve.free.map(String.init).joined(separator: " and ")) free", since: r.time, before: was, after: nil))
			Store.log("applied", id, .reserve, names, before: was, threads: n)
		}
		if power == 0, long, r.time - (busySince ?? r.time) >= 10, allowed(.power, r.time) {
			power = pae_power_hold("performance")
			if power == 0 { blocked[.power] = r.time + 3600 } else { state.changes.append(Change(id: "power", policy: .power, title: Policy.power.title, detail: "Held until the work is over", since: r.time, before: nil, after: nil)); Store.log("applied", "power", .power) }
		}
	}
	/// Takes everything back.
	private func end(_ why: String) {
		if let o = reserve?.open { let n = reserve!.undo(); Store.log("undone", o.id, .reserve, why, threads: n) }
		if power != 0 { pae_power_release(power); power = 0; Store.log("undone", "power", .power, why) }
		state.changes = []; checkAt = nil; measured = nil
	}
	private func asked(_ what: String) {
		let w = what.split(separator: " ").map(String.init)
		switch w.first {
		case "undo": end("You took it back."); for p in Policy.allCases { blocked[p] = now() + 3600 }
		case "resume": blocked = [:]
		case "trial": if let p = w.dropFirst().first.flatMap(Policy.init) { begun[key(p)] = nil; attempt(p) }
		case "baseline": baseline()
		case "leak": // somebody asks about one program, whether or not it looks like a leak
			guard let g = memory.growers.first(where: { String($0.pid) == w.dropFirst().first && !$0.graphics }) else { return }
			if w.last == "ask" { Leaks.ask(g, memory.series[g.id]) } else { _ = Leaks.tell(g, memory.series[g.id]) }
		default: break
		}
	}

	// ---- proof
	private func say(_ doing: String) { state.doing = doing; Store.save(state, Place.state) }
	private func attempt(_ p: Policy) {
		end("A trial begins."); begun[key(p), default: 0] += 1; count(); say("Trying: \(p.title)")
		let t = Trials(machine, alive: { pae_tell("WATCHDOG=1") }).run(p)
		trials.removeAll { $0.policy == p && $0.system == t.system && (t.verdict != .stopped || $0.verdict == .stopped) }
		trials.append(t); if trials.count > 40 { trials.removeFirst() }
		Store.save(trials, Place.home + "/trials.json"); Store.log("trial", p.rawValue, p, "\(t.verdict.rawValue), gain \(short(t.gain * 100)) %, cost \(short(t.cost * 100)) %")
		if t.verdict != .stopped { begun[key(p)] = nil } else if Engine.stop { begun[key(p)]! -= 1 } // to be stopped is no failure
		count(); state.doing = ""; busySince = nil; idleSince = nil; _ = machine.reading()
	}
	private func key(_ p: Policy) -> String { p.rawValue + " " + machine.system }
	private func count() { Store.save(begun, Place.home + "/begun.json") }
	private func gaveUp(_ p: Policy) -> Bool { proved(p) == nil && begun[key(p), default: 0] >= Self.tries }
	/// Before a mode may change something, it has to be proved here. That makes the processor busy for half a minute, so it waits until nobody needs it.
	private func prove(_ r: Reading) {
		guard settings.mode != .observe, let i = idleSince, r.time - i >= 20 else { return }
		for p in Policy.allCases where proved(p) == nil && !gaveUp(p) && (p == .reserve || settings.mode == .performance) { attempt(p); return }
	}
	private func baseline() {
		say("Measuring the speed with PacificBench")
		if let b = Baselines.measure(machine, alive: { pae_tell("WATCHDOG=1") }) {
			if let old = state.baseline, old.system != b.system { state.earlier = old; Store.save(old, Place.home + "/baseline-before.json") }
			state.baseline = b; Store.save(b, Place.home + "/baseline.json"); Store.log("baseline", "engine", nil, "\(b.middle.count) tasks")
		} else { Store.log("failed", "baseline", nil, "PacificBench is not in your Applications, or it gave no results.") }
		state.doing = ""; busySince = nil; idleSince = nil; _ = machine.reading()
	}

	// ---- what stands out
	private var keep: [String: Double] = [:], lazy: [(SystemProcess, Double)] = []
	private func idle(_ s: SystemSample, _ r: Reading) { // memory on the graphics card that a program of the desktop holds while the card has nothing to do
		lazy = (r.gpu ?? 100) < 5 ? s.processes.filter { $0.uid == geteuid() && ($0.gpuMemory ?? 0) > 200_000_000 && $0.gpu < 1 }.map { ($0, Double($0.gpuMemory ?? 0)) } : []
	}
	private func findings(_ r: Reading) {
		var f: [(String, Finding.Level, String, String, String)] = []
		if let t = throttled, r.throttled > t { hotSince = r.time }
		throttled = r.throttled
		if let h = hotSince, r.time - h < 86_400 { f.append(("heat", .problem, "The processor becomes too hot", "It slowed itself down because of heat\(r.time - h < 60 ? " just now" : " within the last day").", "Faster fans, better cooling or a lower power limit help. All of them need an administrator.")) }
		if busySince != nil, r.time - busySince! > 3 { f.append(("busy", .notice, "The whole processor is busy", "For \(Int(r.time - busySince!)) seconds. Programs wait for it \(short(r.waiting, 0)) % of the time.", reserve?.open != nil ? "Fast cores are kept free for everything else." : settings.mode == .observe ? "In another mode, background work would leave one fast core free." : "")) }
		if let u = r.gpuMemory, let t = r.gpuMemoryTotal, t > 0, u / t > 0.9 { f.append(("gpu-memory", .problem, "The memory of the graphics card is nearly full", "\(size(u)) of \(size(t)) are in use.", "Close a program that needs much of it. Pictures may stutter otherwise.")) }
		if let g = r.gpu, g > 95 { f.append(("gpu", .notice, "The graphics card is fully busy", "The desktop has to share it, and shows fewer pictures at a high refresh rate.", "The driver lets nobody but administrators divide its time.")) }
		for g in state.growers where g.kind == .leak { f.append(("leak-\(g.id)", .problem, "\(g.name) needs more and more \(g.graphics ? "graphics memory" : "memory")", "From \(size(g.first)) to \(size(g.now)) in \(short(g.hours)) hours, about \(size(g.perHour)) for each hour of work, and it doesn’t stop.", g.name == "labwc" ? "Probably a leak. This is the window manager: logging out frees it. Codex can look at it: see Memory." : "Probably a leak. Save your work there and open it again. Codex can look at it: see Memory.")) }
		for (p, m) in lazy { f.append(("lazy-\(p.pid)", .note, "\(p.app ?? p.name) keeps \(size(m)) on the graphics card", "The card has nothing to do at the moment (process \(p.pid)).", "This is normal for apps with much to draw. A helper without a window could give it back.")) }
		let shaders = state.shaders.reduce(0) { $0 + $1.bytes }
		if shaders > settings.shaderBudget { f.append(("shaders", .notice, "The shader caches are large", "\(size(shaders)), and your limit is \(size(settings.shaderBudget)).", "They can be deleted. Apps then start more slowly once.")) }
		if let b = state.baseline, let a = state.earlier { let s = Baselines.slower(b, than: a); if let worst = s.first { f.append(("slower", .problem, "Slower than before the last update of the system", "\(s.count) of \(b.middle.count) tasks. The most: \(worst.0), \(short(worst.1 * 100, 0)) %.", "Before: \(a.system). Now: \(b.system).")) } }
		if let b = state.baseline, b.system != machine.system { f.append(("baseline", .note, "The system has changed", "The speed was measured with another kernel, scheduler or driver.", "Measure it again, to see whether something became slower.")) }
		if settings.mode != .observe { for p in Policy.allCases where gaveUp(p) { f.append(("trial-\(p.rawValue)", .problem, "“\(p.title)” could not be tried", "The trial broke off \(Self.tries) times, so nothing is changed by it.", "Try it again here, or read the journal: it tells when.")) } }
		keep = keep.filter { k, _ in f.contains { $0.0 == k } }
		state.findings = f.map { x in let since = keep[x.0] ?? r.time; keep[x.0] = since; return Finding(id: x.0, level: x.1, title: x.2, detail: x.3, advice: x.4, since: since) }.sorted { $0.level.rawValue > $1.level.rawValue }
	}
	private func cost(_ time: Double) {
		var u = rusage(); getrusage(__rusage_who_t(RUSAGE_SELF.rawValue), &u)
		let t = Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
		if ownSince == 0 { ownSince = time; ownTime = t } else if time - ownSince >= 60 { state.ownCPU = (t - ownTime) / (time - ownSince) * 100; ownSince = time; ownTime = t }
		state.ownMemory = (text("/proc/self/status")?.split(separator: "\n").first { $0.hasPrefix("RssAnon:") }?.split(separator: " ").dropFirst().first.flatMap { Double($0) } ?? 0) * 1024
	}
}
