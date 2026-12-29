// pacific-adaptive: the engine, and the commands for it.
import CPacific
import Foundation

let help = """
pacific-adaptive status                how the computer is doing, and what the engine changed
pacific-adaptive mode [NAME]           observe, manual, conservative, balanced or performance
pacific-adaptive capabilities          what can be measured and changed on this computer
pacific-adaptive approve | withdraw POLICY    for manual approval: reserve or power
pacific-adaptive trial POLICY          tries a change, with and without in turns (about 30 seconds of full load)
pacific-adaptive baseline              measures the speed with PacificBench, to compare it after updates
pacific-adaptive compare COMMAND_A COMMAND_B [ROUNDS]    which of two programs is faster, with the same output?
pacific-adaptive leak PID [ask]        writes down how the memory of a program grew, and tells it. ask: Codex looks at it at once
pacific-adaptive undo                  takes back every change, and pauses for an hour. resume ends the pause
pacific-adaptive journal               everything that was changed, tried and taken back
pacific-adaptive run                   the service itself
"""
func fail(_ s: String) -> Never { fputs(s + "\n", stderr); exit(1) }
var running: Status? { Place.read(Status.self, Place.state).flatMap { now() - $0.time < 90 || !$0.doing.isEmpty ? $0 : nil } }
func change(_ what: (inout Settings) -> Void) { guard Store.prepare() else { fail("The folder \(Place.home) can't be written.") }; var s = Store.settings; what(&s); if !Store.save(s, Place.settings) { fail("The settings could not be saved.") } }
func show(_ t: Trial) {
	print("\(t.policy.title): \(["proved": "it helps", "noGain": "no gain beyond noise", "worse": "it makes things worse", "tooCostly": "it helps, but costs too much", "stopped": "the trial could not be finished"][t.verdict.rawValue]!)")
	guard t.verdict != .stopped else { return }
	print("  \(t.what): \(short(Statistics.middle(t.without))) → \(short(Statistics.middle(t.with))) \(t.unit)\(t.calm.map { ", \(short($0)) \(t.unit) on a calm computer" } ?? "")")
	if let a = t.slowWithout, let b = t.slowWith { print("  The slowest of each eight: \(short(a)) → \(short(b)) \(t.unit)") }
	if let a = t.lateWithout, let b = t.lateWith { print("  Pictures that came late: \(short(a * 100)) → \(short(b * 100)) %") }
	print("  Gain \(short(t.gain * 100)) %, in 95 of 100 cases between \(short(t.low * 100)) and \(short(t.high * 100)) %. At least \(short(t.needed * 100)) % was needed. The background work lost \(short(t.cost * 100)) %.")
}

let words = Array(CommandLine.arguments.dropFirst())
switch words.first ?? "status" {
case "run": exit(Engine().run())
case "pictures": exit(pae_pictures())
case "work": exit(pae_work(Int32(words.dropFirst().first ?? "") ?? 1))
case "status":
	guard let s = running else { print("The engine is not running. Mode: \(Store.settings.mode.title)."); exit(3) }
	if words.contains("--json") { print(text(Place.state) ?? ""); exit(0) }
	print("Mode: \(s.mode.title)\(s.doing.isEmpty ? "" : ". \(s.doing)")\n\(s.system)")
	if let r = s.readings.last { print("Processor \(short(r.cpu, 0)) %\(r.cpuTemp.map { ", \(short($0, 0)) °C" } ?? ""). Graphics card \(r.gpu.map { short($0, 0) + " %" } ?? "–")\(r.gpuTemp.map { ", \(short($0, 0)) °C" } ?? ""). Memory \(short(r.memory, 0)) %.") }
	print("The engine itself: \(short(s.ownCPU, 2)) % of one core, \(size(s.ownMemory))")
	for c in s.changes { print("Changed: \(c.title). \(c.detail)") }
	for f in s.findings { print("\(["·", "–", "!"][f.level.rawValue]) \(f.title). \(f.detail) \(f.advice)") }
case "mode":
	if let w = words.dropFirst().first { guard let m = Mode(rawValue: w) else { fail("There is no mode “\(w)”.\n" + help) }; change { $0.mode = m } }
	print("\(Store.settings.mode.title): \(Store.settings.mode.explains)")
case "capabilities": for c in Machine().capabilities() { print("\(["yes": "✓", "partly": "~", "no": "✗"][c.can.rawValue]!) \(c.name): \(c.detail)") }
case "approve", "withdraw":
	guard let p = words.dropFirst().first.flatMap(Policy.init) else { fail(help) }
	change { $0.approved.removeAll { $0 == p }; if words[0] == "approve" { $0.approved.append(p) } }
	print("\(p.title): \(words[0] == "approve" ? "approved. It is used in the mode “Manual Approval”." : "no longer approved")")
case "trial":
	guard let p = words.dropFirst().first.flatMap(Policy.init) else { fail(help) }
	if running != nil { change { $0.ask = "trial \(p.rawValue)"; $0.asked = now() }; print("The engine tries it now. See: pacific-adaptive status"); exit(0) }
	guard Store.prepare(), Store.lock() else { fail("Another engine is running.") }
	let t = Trials(Machine(), alive: {}).run(p); show(t)
	var all = (Place.read([Trial].self, Place.home + "/trials.json") ?? []).filter { $0.policy != p || $0.system != t.system }; all.append(t); Store.save(all, Place.home + "/trials.json")
	exit(t.verdict == .stopped ? 1 : 0)
case "trials": for t in Place.read([Trial].self, Place.home + "/trials.json") ?? [] { show(t) }
case "baseline":
	if running != nil { change { $0.ask = "baseline"; $0.asked = now() }; print("The engine measures it now."); exit(0) }
	guard Store.prepare(), let b = Baselines.measure(Machine(), alive: {}) else { fail("PacificBench is not in your Applications, or it gave no results.") }
	Store.save(b, Place.home + "/baseline.json"); print("\(b.middle.count) tasks, spread \(short(Statistics.middle(Array(b.spread.values)) * 100)) % in the middle")
case "compare": // the gate for changed source code: the same output, and faster beyond noise
	guard words.count >= 3 else { fail(help) }
	let rounds = min(100, max(5, Int(words.dropFirst(3).first ?? "") ?? 12)); var times: [[Double]] = [[], []], output: String?
	for r in 0..<rounds { for n in r % 2 == 0 ? [0, 1] : [1, 0] {
		let a = DispatchTime.now().uptimeNanoseconds
		guard let o = command(["/bin/sh", "-c", words[1 + n]], most: 120) else { fail("“\(words[1 + n])” failed.") }
		times[n].append(Double(DispatchTime.now().uptimeNanoseconds - a) / 1e6)
		if let output, output != o { fail("Rejected: the two don't give the same output.") }; output = o
	} }
	let g = Statistics.gain(without: times[0], with: times[1]), v = Statistics.judge(gain: g.gain, low: g.low, high: g.high, needed: max(0.02, Statistics.spread(times[0])), cost: 0, most: 1)
	print("\(short(Statistics.middle(times[0]))) → \(short(Statistics.middle(times[1]))) ms, gain \(short(g.gain * 100)) % (\(short(g.low * 100)) to \(short(g.high * 100)) %): \(v == .proved ? "faster" : v == .worse ? "slower" : "no difference beyond noise")")
	exit(v == .proved ? 0 : 2)
case "leak":
	guard let pid = words.dropFirst().first.flatMap({ Int32($0) }), Store.prepare() else { fail(help) }
	let m = MemoryInspector()
	guard let g = m.growers.first(where: { $0.pid == pid && !$0.graphics && $0.id == "\(pid)-\(pae_started(pid))" }) else { fail("The engine has no readings of process \(pid). It looks every five minutes, at programs with more than 50 MB.") }
	let ask = words.contains("ask")
	// The engine itself does it if it runs: it sees more of a program than a command in a sealed terminal
	if running != nil { change { $0.ask = "leak \(pid)" + (ask ? " ask" : ""); $0.asked = now() } }
	else if !(ask ? Leaks.ask(g, m.series[g.id]) : Leaks.tell(g, m.series[g.id])) { fail("It could not be started.") }
	print("\(g.name): \(size(g.first)) → \(size(g.now)). " + (ask ? "Codex looks at it now. A notification tells when it is done." : "It is written down and told."))
case "undo":
	if running != nil { change { $0.ask = "undo"; $0.asked = now() }; print("Every change is taken back.") }
	else { print(command([Place.recovery], bound: false) ?? "Nothing to take back.") }
case "resume": change { $0.ask = "resume"; $0.asked = now() }
case "journal":
	let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
	for e in Place.entries(200) { print("\(f.string(from: Date(timeIntervalSince1970: e.time)))  \(e.what) \(e.id)\(e.detail.map { ": " + $0 } ?? "")\(e.before.map { " · before \(short($0, 2)) ms" } ?? "")\(e.after.map { " · after \(short($0, 2)) ms" } ?? "")") }
default: print(help); exit(words[0] == "help" || words[0] == "--help" ? 0 : 1)
}
