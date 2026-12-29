// Checks of what decides: is a gain real, is growth a leak, which work is background work, and does everything go back?
import CPacific
import Foundation

var bad = 0, all = 0
func check(_ what: String, _ good: Bool, _ more: String = "") { all += 1; if !good { bad += 1 }; print("\(good ? "ok  " : "BAD ") \(what)\(more.isEmpty ? "" : "  (\(more))")") }
if CommandLine.arguments.dropFirst().first == "pictures" { exit(pae_pictures()) }
if CommandLine.arguments.dropFirst().first == "work" { exit(pae_work(Int32(CommandLine.arguments[2]) ?? 1)) }

guard ProcessInfo.processInfo.environment["PACIFIC_ADAPTIVE_HOME"] != nil else { print("Set PACIFIC_ADAPTIVE_HOME to an empty folder first. The checks write there, not into the history of the real engine."); exit(2) }
_ = Store.prepare()
// ---- statistics
var seed: UInt64 = 7
func noise() -> Double { seed = seed &* 6364136223846793005 &+ 1442695040888963407; return Double(seed >> 33) / Double(1 << 31) - 0.5 }
func values(_ n: Int, _ m: Double, _ s: Double) -> [Double] { (0..<n).map { _ in m * (1 + s * noise() * 2) } }
func verdict(_ a: [Double], _ b: [Double], cost: Double = 0) -> Trial.Verdict { let g = Statistics.gain(without: a, with: b); return Statistics.judge(gain: g.gain, low: g.low, high: g.high, needed: 0.03, cost: cost, most: 0.1) }
check("a large gain is proved", verdict(values(9, 200, 0.2), values(9, 80, 0.05)) == .proved)
check("a loss is seen", verdict(values(9, 100, 0.02), values(9, 120, 0.02)) == .worse)
check("a gain that costs too much is refused", verdict(values(9, 200, 0.1), values(9, 80, 0.05), cost: 0.2) == .tooCostly)
var false_ = 0; for _ in 0..<400 { if verdict(values(9, 100, 0.1), values(9, 100, 0.1)) == .proved { false_ += 1 } }
check("the same thing twice is almost never a gain", false_ <= 16, "\(false_) of 400")
check("too few rounds prove nothing", verdict([9, 9, 9], [1, 1, 1]) != .proved)
check("impossible values prove nothing", verdict([0, 1, 1, 1, 1], [1, 1, 1, 1, 1]) != .proved && verdict([.nan, 1, 1, 1, 1], [1, 1, 1, 1, 1]) != .proved)

// ---- growth of memory
let mb = 1e6
check("steady growth is a leak", Statistics.growth((0..<48).map { 300 * mb + Double($0) * 10 * mb + noise() * 5 * mb }).kind == .leak)
check("growth that ends is a cache", Statistics.growth((0..<48).map { 300 * mb + min(Double($0), 14) * 40 * mb + noise() * 5 * mb }).kind == .cache)
check("a cache that is emptied now and then is no leak", Statistics.growth((0..<48).map { 300 * mb + Double($0 % 12) * 40 * mb + Double($0) * 5 * mb }).kind != .leak)
check("a constant size is steady", Statistics.growth((0..<48).map { _ in 900 * mb + noise() * 20 * mb }).kind == .steady)
check("a program that does nothing rests", MemoryInspector.rests(0.001, 0.08, known: 10) && !MemoryInspector.rests(0.05, 0.08, known: 10) && !MemoryInspector.rests(0, 0, known: 10) && !MemoryInspector.rests(0.001, 0.08, known: 2))
let mine = Leaks.kinds(getpid())
check("whose memory it is", (mine["heap"] ?? 0) + (mine["without a name"] ?? 0) > 0 && mine["libraries"] != nil)
let odd = Grower(id: "x", name: "../a b$(x)", pid: 7, kind: .leak, first: 0, now: 0, perHour: 0, hours: 0, graphics: false, shared: nil)
check("the name of a report is safe", Leaks.key(odd) == "___a_b__x_-7")
let own = Grower(id: "y", name: "checks", pid: getpid(), kind: .leak, first: 1, now: 2, perHour: 1, hours: 3, graphics: false, shared: nil)
check("the evidence has sizes and no words", Leaks.write(own, nil) && (text("\(Place.leaks)/\(Leaks.key(own)).json") ?? "").contains("\"kinds\"") && !(text("\(Place.leaks)/\(Leaks.key(own)).json") ?? "").contains(NSHomeDirectory()))
check("one jump is no leak", Statistics.growth((0..<48).map { $0 < 20 ? 300 * mb : 900 * mb }).kind != .leak)
check("small growth is not reported", Statistics.growth((0..<48).map { 60 * mb + Double($0) * mb }).kind == .steady)
check("too little time gives no verdict", Statistics.growth((0..<10).map { 300 * mb + Double($0) * 50 * mb }).kind == .steady)

// ---- other programs: the engine must learn how each one ended, and never wait without an end
func timed<T>(_ f: () -> T) -> (T, Double) { let a = DispatchTime.now().uptimeNanoseconds; let v = f(); return (v, Double(DispatchTime.now().uptimeNanoseconds - a) / 1e9) }
check("the output of a program arrives", command(["/bin/echo", "yes"]) == "yes\n")
check("a large output arrives whole", command(["/bin/sh", "-c", "head -c 3000000 /dev/zero | tr '\\0' x"])?.count == 3_000_000)
check("a failure is seen", command(["/bin/false"]) == nil && Program(["/bin/sh", "-c", "exit 7"])?.finish(5)?.status == 7)
check("a program that was ended is seen", Program(["/bin/sh", "-c", "kill -9 $$"])?.finish(5)?.status == 137)
check("a program that doesn't exist is seen at once", { let r = timed { command(["/nowhere/at-all"]) }; return r.0 == nil && r.1 < 1 }())
let slow = timed { command(["/bin/sh", "-c", "sleep 31.7 & sleep 31.7"], most: 0.6) }
check("one that takes too long is ended with all that it started", slow.0 == nil && slow.1 < 2 && command(["/usr/bin/pgrep", "-f", "sleep 31.7"]) == nil, "\(short(slow.1)) s")
let left = timed { command(["/bin/sh", "-c", "sleep 3 & echo done"], most: 10) }
check("a helper that is left behind holds nothing up", left.0 == "done\n" && left.1 < 1.5, "\(short(left.1)) s")
signal(SIGCHLD, SIG_IGN); check("also when ends of programs were ignored", command(["/bin/echo", "yes"]) == "yes\n"); signal(SIGCHLD, SIG_DFL)
let before_ = (try? FileManager.default.contentsOfDirectory(atPath: "/proc/self/fd").count) ?? 0
for _ in 0..<200 { _ = command(["/bin/true"]) }
check("nothing stays open", ((try? FileManager.default.contentsOfDirectory(atPath: "/proc/self/fd").count) ?? 0) == before_ && waitpid(-1, nil, WNOHANG) == -1)
pae_calm(); check("programs are not woken up late as the engine is", command(["/usr/bin/python3", "-I", "-c", "import ctypes; print(ctypes.CDLL(None).prctl(30))"]) == "50000\n")

if let w = Worker(4) { w.mark(); usleep(300_000); w.mark(); w.mark(); usleep(200_000); w.mark(); let r = w.stop()
	check("the engine's own work counts what it did between marks", r.map { $0.rate > 0 && $0.parts.count == 2 && $0.parts.allSatisfy { p in p > 0 } } == true, "\(r?.parts.count ?? 0) parts") }

if let p = Program([Place.engine, "pictures"]) { usleep(250_000); let real = timed { pae_mark(p.pid); usleep(500_000); pae_mark(p.pid) }.1 * 120; kill(p.pid, SIGTERM); let v = p.finish(2)?.text.split(whereSeparator: \.isWhitespace).compactMap { Double($0) } ?? []
	check("the pictures of a desktop are counted between marks", v.count == 6 && abs(v[4] - v[2] - real) < 3 && v[5] - v[3] < 3, "\(v), expected \(short(real))") }

// ---- masks and the background work
let m = Machine()
let quiet = [pae_watch(Place.home), pae_pressure("cpu", 400_000, 2_000_000), pae_pressure("memory", 100_000, 2_000_000)].filter { $0 >= 0 }, slept = DispatchTime.now().uptimeNanoseconds
for _ in 0..<3 { _ = pae_wait(quiet, Int32(quiet.count), 400) }
check("the engine sleeps while nothing happens", DispatchTime.now().uptimeNanoseconds - slept > 700_000_000)
let g = m.reading(); if m.card != nil { check("graphics memory has a sensible size", (g.gpuMemoryTotal ?? 0) > 5e8 && (g.gpuMemory ?? 0) < (g.gpuMemoryTotal ?? 0), size(g.gpuMemory ?? 0)) }
guard let r = Reserve(m) else { print("This computer has too few cores for the rest."); exit(bad == 0 ? 0 : 1) }
check("two fast cores are left out, or one of a small processor", r.free.count == (m.cores.count >= 12 ? 2 : 1) && r.free.allSatisfy(m.fast.contains) && Mask(m.cores.filter { !r.free.contains($0) }) == r.less, "\(r.free)")
check("the mask is written with 256 digits", r.whole.digits.count == 256 && Mask([0, 65]).digits.hasSuffix("0000000000000002" + "0000000000000001"))

func start(_ words: [String], group: Bool = true) -> Int32 { // in a group of its own, as a shell does it for each command
	var a = posix_spawnattr_t(), pid: pid_t = 0; posix_spawnattr_init(&a); if group { posix_spawnattr_setflags(&a, Int16(POSIX_SPAWN_SETPGROUP)); posix_spawnattr_setpgroup(&a, 0) }
	var c = words.map { strdup($0) }; c.append(nil); posix_spawn(&pid, words[0], nil, &a, c, environ); return pid
}
let me = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? "", half = String(max(2, m.cores.count * 3 / 4))
do { // a compiler: many programs of some hundredths of a second, of which hardly one is seen twice
	let many = start(["/bin/sh", "-c", "yes | head -100000 | xargs -P \(m.cores.count * 2) -I{} /bin/sh -c 'i=0; while [ $i -lt 30000 ]; do i=$((i+1)); done'"]), s = SystemSampler()
	_ = r.jobs(s.sample()); usleep(900_000); _ = r.jobs(s.sample()); usleep(900_000)
	let found = r.jobs(s.sample()).first { $0.group == many }
	check("many short programs are found as one piece of work", found.map { $0.cores > Double(m.cores.count) * 0.6 && $0.cores < Double(m.cores.count) * 1.1 } == true, found.map { "\(short($0.cores)) cores" } ?? "nothing")
	kill(-many, SIGKILL); var st: Int32 = 0; waitpid(many, &st, 0)
	let shell = start(["/bin/sh", "-c", "setsid '\(me)' work \(half) >/dev/null & p=$!; sleep 2; kill $p; wait; sleep 9"])
	usleep(1_700_000); _ = r.jobs(s.sample()); usleep(800_000)
	check("a shell whose long command has just ended is not work itself", !r.jobs(s.sample()).contains { $0.group == shell })
	kill(-shell, SIGKILL); waitpid(shell, &st, 0)
}
let hog = start(["/bin/sh", "-c", "'\(me)' work \(half) >/dev/null & sleep 1.6; '\(me)' work 2 >/dev/null & wait"]), sampler = SystemSampler()
_ = sampler.sample(); usleep(700_000)
let jobs = r.jobs(sampler.sample()), job = jobs.first { $0.group == hog }
check("heavy background work is found", job != nil, "\(jobs.map { "\($0.name) \(short($0.cores)) cores" })")
check("a program with a window is not background work", { let gui = start(["/usr/bin/python3", "-I", "-c", "import gi; gi.require_version('Gtk','4.0'); from gi.repository import Gtk\nimport time; time.sleep(3)"]); usleep(600_000)
	var s = SystemSample(); var p = SystemProcess(pid: gui); p.uid = geteuid(); p.cpu = Double(m.cores.count) * 100; s.processes = [p]; let none = r.jobs(s).isEmpty; kill(gui, SIGKILL); var st: Int32 = 0; waitpid(gui, &st, 0); return none }())
if let job {
	let n = r.apply([job]), id = r.open?.id ?? ""
	check("its threads leave the core", n > 0 && job.pids.filter { pae_started($0) > 0 }.allSatisfy { Mask(of: $0) == r.less }, "\(n) threads")
	check("the change is on the disk before", FileManager.default.fileExists(atPath: Place.open + "/" + id))
	usleep(1_300_000)
	let children = Reserve.mine().filter { pae_group($0) == hog }
	check("a program that starts later follows", children.count > job.pids.filter { pae_started($0) > 0 }.count - 1 && children.allSatisfy { Mask(of: $0) == r.less }, "\(children.count) programs")
	check("others are not touched", Mask(of: getpid()) == r.whole)
	r.undo()
	check("everything goes back", Reserve.mine().filter { pae_group($0) == hog }.allSatisfy { Mask(of: $0) == r.whole } && !FileManager.default.fileExists(atPath: Place.open + "/" + id))
	// a program that had chosen these cores itself keeps them
	let own = start(["/bin/sleep", "20"]); _ = pae_affinity_set(own, r.whole.words, r.less.words)
	_ = r.apply([job]); r.undo()
	check("a program that had chosen the same cores keeps them", Mask(of: own) == r.less)
	// the engine fails: the other program takes it back
	_ = r.apply([job]); let held = r.open?.id ?? ""
	let out = command([Place.recovery], bound: false)
	check("the recovery program takes it back without the engine", out?.contains("taken back") == true && Reserve.mine().filter { pae_group($0) == hog }.allSatisfy { Mask(of: $0) == r.whole } && !FileManager.default.fileExists(atPath: Place.open + "/" + held))
	check("and leaves alone what was not changed", Mask(of: own) == r.less)
	_ = pae_save(Place.open + "/broken", "affinity\nnonsense\n")
	check("a damaged file changes nothing and is put aside", command([Place.recovery]) != nil && FileManager.default.fileExists(atPath: Place.home + "/unreadable-broken") && Mask(of: own) == r.less)
	kill(own, SIGKILL)
}
kill(-hog, SIGTERM)
print("\(all - bad) of \(all) checks are right"); exit(bad == 0 ? 0 : 1)
