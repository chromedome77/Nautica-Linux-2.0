// Runs the engine, reads its lines as they come, measures how the desktop itself responds, and keeps the last results.
import SwiftUI
import AppKit
import PacificApp

/// One line of the engine: about the computer, one task, a score, or one second under load.
struct Line: Codable, Hashable {
	var part: String
	var group: String?, mode: String?, id: String?, name: String?, kind: String?, unit: String?
	var rate: Double?, points: Double?, valid: Bool?
	var cpu: String?, gpu: String?, fast: Int?, efficient: Int?, fastClock: Double?, efficientClock: Double?, memory: Int?, vulkan: Bool?
	var second: Int?, cpuRate: Double?, gpuRate: Double?, cpuTemp: Double?, gpuTemp: Double?, gpuPower: Double?, gpuClock: Double?
}

/// How long a picture of this window takes to the screen, as the desktop reports it.
struct Response: Codable, Hashable {
	var shown: Int, dropped: Int, middle: Double, most: Double, seconds: Double?, hertz: Double?
	var rate: Double { Double(shown) / max(seconds ?? 1, 0.1) }
	/// Refreshes of the screen without a new picture, in percent. The window draws as often as the desktop lets it. The desktop’s own “dropped” counts only pictures that were drawn in vain, and would look too good.
	var missed: Double? { hertz.map { max(0, 1 - rate / $0) * 100 } }
	var short: String { missed.map { "\(whole(hertz ?? 0)) Hz · \(one($0)) % dropped" } ?? "\(whole(rate)) pictures/s" }

	/// How often the screen refreshes, as the desktop tells every program. nil if there are several screens with different rates, or if it can’t be read.
	nonisolated static func hertzOfScreen() -> Double? {
		let ask = Process(), pipe = Pipe(); ask.executableURL = URL(fileURLWithPath: "/usr/bin/wayland-info"); ask.standardOutput = pipe; ask.standardError = Pipe()
		guard (try? ask.run()) != nil else { return nil }
		let text = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); ask.waitUntilExit()
		let lines = text.components(separatedBy: "\n"); var found = Set<Double>()
		for (n, l) in lines.enumerated() where l.contains("refresh: ") && n + 1 < lines.count && lines[n + 1].contains("current") { if let v = l.components(separatedBy: "refresh: ").last?.split(separator: " ").first, let h = Double(v), h > 1 { found.insert(h) } }
		return found.count == 1 ? found.first : nil
	}
}

struct Saved: Codable { var date: Date, lines: [Line], calm: Response?, load: [Line]?, loadDate: Date?, loaded: Response? }

/// A kind of work with a score of its own.
struct Group_: Identifiable { let id: String, title: String, symbol: String, note: String
	static let all = [Group_(id: "single", title: "Single-Core", symbol: "cpu", note: "one fast core"), Group_(id: "multi", title: "Multi-Core", symbol: "square.grid.2x2", note: "all cores together"), Group_(id: "opencl", title: "OpenCL", symbol: "function", note: "graphics card, computing"), Group_(id: "vulkan", title: "Vulkan", symbol: "bolt", note: "graphics card, computing"),
	                  Group_(id: "photo", title: "Photography", symbol: "camera", note: "RAW and image processing"), Group_(id: "video", title: "Videography", symbol: "film", note: "encoding and effects"), Group_(id: "model", title: "3D & Animation", symbol: "cube", note: "meshes, bones and cloth"), Group_(id: "desktop", title: "2D Desktop", symbol: "macwindow", note: "drawing on one core"),
	                  Group_(id: "gaming", title: "Gaming", symbol: "gamecontroller", note: "real-time 3D pictures"), Group_(id: "memory", title: "Memory", symbol: "memorychip", note: "bandwidth and latency"), Group_(id: "storage", title: "Storage", symbol: "internaldrive", note: "reading and writing files")] }

@MainActor final class Bench: ObservableObject {
	@Published private(set) var lines: [Line] = []
	@Published private(set) var date: Date?
	@Published private(set) var calm: Response?
	@Published private(set) var load: [Line] = []
	@Published private(set) var loadDate: Date?
	@Published private(set) var loaded: Response?
	@Published private(set) var running = false
	@Published private(set) var loading = 0                     // seconds of the load test that runs now
	@Published private(set) var watching = false
	@Published private(set) var scenes: [URL] = []
	@Published var problem: String?
	@Published var message: String?
	weak var session: WindowSession<Bench>?
	@Published var page = Page(rawValue: ProcessInfo.processInfo.environment["PACIFIC_BENCH_PAGE"] ?? "") ?? .results
	@Published var seconds = 60
	private var process: Process?
	private var helpers = [String:Process]()
	private var closed = false
	private var generation = 0
	private(set) var failureStatus = "Benchmark failed"
	private func refresh() { session?.invalidate() }
	func shutdown() {
		closed = true; generation += 1; todo.removeAll()
		for child in [process].compactMap({ $0 }) + Array(helpers.values) where child.isRunning { child.terminate() }
	}
	private var before: Saved?
	private var stopped = false
	private var wanted = false                                 // a report waits for the scenes
	var busy: Bool { running || loading > 0 || watching || !helpers.isEmpty }

	private static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("PacificBench")
	private static let file = support.appendingPathComponent("Last Results.json")
	static let pictures = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("PacificBench Scenes")
	private static var program: URL {
		if let path = ProcessInfo.processInfo.environment["PACIFIC_BENCH"] { return URL(fileURLWithPath: path) }
		return Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/bench")
	}

	init() {
		if let data = try? Data(contentsOf: Self.file), let s = try? JSONDecoder().decode(Saved.self, from: data) { take(s) }
		if info == nil { launch(["info"]) }
	}
	private var now: Saved { Saved(date: date ?? Date(), lines: lines, calm: calm, load: load, loadDate: loadDate, loaded: loaded) }
	private func take(_ s: Saved) { lines = s.lines; date = s.lines.contains { $0.part == "score" } ? s.date : nil; calm = s.calm; load = s.load ?? []; loadDate = s.loadDate; loaded = s.loaded }
	private func keep() { try? FileManager.default.createDirectory(at: Self.support, withIntermediateDirectories: true); try? JSONEncoder().encode(now).write(to: Self.file, options: .atomic) }

	var info: Line? { lines.first { $0.part == "info" } }
	var tasks: [Line] { lines.filter { $0.part == "result" } }
	var scores: [String: Double] { Dictionary(lines.filter { $0.part == "score" }.map { ($0.mode ?? "", $0.points ?? 0) }, uniquingKeysWith: { $1 }) }
	var wrong: [Line] { tasks.filter { $0.valid == false } }
	/// Vulkan has four of OpenCL’s eight tasks, so only these four can be compared.
	func note(_ g: Group_) -> String {
		let both = ["stars", "matrix", "heat", "photo"].compactMap { id -> Double? in guard let v = task(id, "vulkan")?.rate, let o = task(id, "opencl")?.rate, o > 0 else { return nil }; return log(v / o) }
		return g.id == "vulkan" && both.count == 4 ? "\(whole(exp(both.reduce(0, +) / 4) * 100)) % of OpenCL, same tasks" : g.note
	}
	func task(_ id: String, _ mode: String) -> Line? { tasks.first { $0.id == id && $0.mode == mode } }
	/// The tasks of a group in their order, each once.
	func names(_ group: String) -> [Line] { var seen = Set<String>(); return tasks.filter { $0.group == group && $0.mode != "transfer" && seen.insert($0.id ?? "").inserted } }
	/// A score, or what is known of it while the tasks still run.
	func score(_ mode: String) -> Double? {
		if let s = scores[mode] { return s }
		let p = tasks.filter { $0.mode == mode }.compactMap(\.points).filter { $0 > 0 }
		return p.isEmpty ? nil : exp(p.map { log($0) }.reduce(0, +) / Double(p.count))
	}

	var processor: String { Self.plain(info?.cpu ?? "") }
	var graphics: String { Self.plain(info?.gpu ?? "") }
	static func plain(_ name: String) -> String { ["(R)", "(TM)", "(tm)", " CPU"].reduce(name) { $0.replacingOccurrences(of: $1, with: "") }.trimmingCharacters(in: .whitespaces) }

	/// 13 processor tasks in two or three ways, 37 others on the processor and the disk, 8 + 3 with OpenCL, 4 + 6 with Vulkan.
	private var total: Int { 13 * ((info?.efficient ?? 0) > 0 ? 3 : 2) + 37 + (graphics.isEmpty ? 0 : 11) + (info?.vulkan == true ? 10 : 0) }
	var progress: Double { min(1, Double(tasks.count) / Double(max(total, 1))) }
	var doing: String { guard let last = tasks.last else { return watching ? "Measuring how this window responds…" : "Looking at this computer…" }; return "Measuring: \(Group_.all.first { $0.id == last.mode || $0.id == last.group }?.title ?? "Processor")…" }

	// MARK: the desktop's own response
	/// Draws a new picture for every refresh of the screen, for some seconds, and asks the desktop when each was shown.
	private func respond(_ seconds: Double, then: @escaping (Response?) -> Void) {
		guard let window = NSApp.windows.first(where: { $0.isVisible }) else { return then(nil) }
		let hertz = Response.hertzOfScreen()
		_ = window._presentation(reset: true)
		let began = Date()
		window._animate(seconds) { let took = Date().timeIntervalSince(began), p = window._presentation(); then(p.flatMap { $0.shown > 5 ? Response(shown: $0.shown, dropped: $0.dropped, middle: $0.middle, most: $0.most, seconds: took, hertz: hertz) : nil }) }
	}

	// MARK: running
	func start() {
		guard !closed, !busy else { return }
		generation += 1; let stamp = generation; failureStatus = "Benchmark failed"
		before = now; lines = lines.filter { $0.part == "info" }; date = nil; problem = nil; message = nil; watching = true; running = true
		refresh()
		respond(2) { r in guard self.generation == stamp else { return }; self.calm = r; self.watching = false; if self.running { self.lines = []; self.launch(["all"]) } else { self.restore() } }
	}
	/// Processor and graphics card work as hard as they can, while this window measures itself.
	func sustain(_ seconds: Int) {
		guard !closed, !busy else { return }
		generation += 1; let stamp = generation; failureStatus = "Benchmark failed"
		before = now; load = []; loaded = nil; problem = nil; message = nil; loading = seconds
		launch(["sustain", String(seconds)])
		DispatchQueue.main.asyncAfter(deadline: .now() + 4) { if self.generation == stamp, self.loading > 0 { self.respond(5) { r in if self.generation == stamp, self.loading > 0 { self.loaded = r } } } }
	}
	func stop() {
		stopped = true; todo.removeAll()
		if let process { if process.isRunning { process.terminate() } }
		else { generation += 1; running = false; loading = 0; watching = false; restore(); refresh() }
	}
	func draw() {
		let names = ["Architecture", "Particles", "Photo", "Desktop"].map { Self.pictures.appendingPathComponent($0 + ".png") }, there = names.filter { FileManager.default.fileExists(atPath: $0.path) }
		if there.count == 4 { scenes = there } else { try? FileManager.default.createDirectory(at: Self.pictures, withIntermediateDirectories: true); launch(["scenes", Self.pictures.path]) }
	}

	private func launch(_ words: [String]) {
		let kind = words[0]
		guard !closed, helpers[kind] == nil else { return }
		defer { refresh() }
		let work = Process(), pipe = Pipe(), errors = Pipe()
		work.executableURL = Self.program; work.arguments = words; work.standardOutput = pipe; work.standardError = errors
		stopped = false
		do { try work.run() } catch {
			if kind == "all" || kind == "sustain" { restore() }
			wanted = false; running = false; loading = 0; todo.removeAll()
			failureStatus = "The measurement engine could not be started."
			problem = failureStatus
			return
		}
		if kind == "all" || kind == "sustain" { process = work } else { helpers[kind] = work }
		// The engine may fill stderr while the score pipe is open. Drain both concurrently.
		let diagnostic = Task.detached {
			var first = Data()
			while true {
				let bytes = errors.fileHandleForReading.availableData
				if bytes.isEmpty { break }
				first.append(bytes.prefix(1024 - first.count))
			}
			return String(decoding: first, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
		}
		Task.detached {
			var rest = Data(), malformed = false
			while true {
				let some = pipe.fileHandleForReading.availableData
				if some.isEmpty { break }
				rest.append(some)
				while let end = rest.firstIndex(of: 10) {
					let line = try? JSONDecoder().decode(Line.self, from: rest[rest.startIndex..<end])
					rest = Data(rest[rest.index(after: end)...])
					if let line { await self.add(line) } else { malformed = true }
				}
			}
			work.waitUntilExit()
			let complete = work.terminationStatus == 0 && !malformed && rest.isEmpty
			await self.finished(kind, complete, diagnostic.value)
		}
	}
	private func add(_ line: Line) {
		guard !closed else { return }
		if line.part == "sustain" { load.append(line) } else { lines.append(line) }
		if line.part == "score" || line.part == "sustain" || line.part == "result" { refresh() }
	}
	private func restore() { if let before { take(before) } }
	private func finished(_ what: String, _ complete: Bool, _ diagnostic: String) {
		guard !closed else { return }
		defer { refresh() }
		if helpers.removeValue(forKey: what) != nil {
			if what == "scenes" {
				if complete { draw_again() }
				else { wanted = false; message = nil; problem = "Could not draw the scenes." }
			}
			if !todo.isEmpty { later() }
			return
		}
		let expected = loading
		process = nil; running = false; loading = 0
		if stopped { restore(); return }
		// A worker may already have emitted valid scores before being killed.
		let valid = what == "sustain" ? load.count == expected && load.last?.second == expected
			: !scores.isEmpty && wrong.isEmpty
		guard complete && valid else {
			let failed = wrong.compactMap(\.name).joined(separator: ", ")
			let detail = failed.isEmpty ? diagnostic : "Invalid results for " + failed
			restore(); todo.removeAll()
			failureStatus = "Measurement failed. Previous results preserved."
			problem = detail.isEmpty ? failureStatus : failureStatus + " " + detail
			return
		}
		if what == "sustain" { loadDate = Date() } else { date = Date() }
		keep(); later()
	}
	private func later() { DispatchQueue.main.asyncAfter(deadline: .now() + 3) { self.next() } }
	private func draw_again() { scenes = ["Architecture", "Particles", "Photo", "Desktop"].map { Self.pictures.appendingPathComponent($0 + ".png") }.filter { FileManager.default.fileExists(atPath: $0.path) }; if wanted { wanted = false; save() } }

	// MARK: under load
	/// The speed of each second as a part of the best five seconds at the beginning, in percent.
	func kept(_ value: (Line) -> Double?) -> [(Int, Double)] { let all = load.compactMap { l in value(l).map { (l.second ?? 0, $0) } }, first = all.prefix(8).map(\.1).sorted().suffix(4), best = first.reduce(0, +) / Double(max(first.count, 1)); return best > 0 ? all.map { ($0.0, $0.1 / best * 100) } : [] }
	func left(_ value: (Line) -> Double?) -> Double? { let k = kept(value).suffix(10).map(\.1); return k.isEmpty ? nil : k.reduce(0, +) / Double(k.count) }

	/// Says so when the processor became too hot. From 100 °C on, today’s processors slow themselves down.
	var hot: String? { guard let most = load.compactMap(\.cpuTemp).max(), most >= 100, let kept = left(\.cpuRate), kept < 97 else { return nil }; return "The processor became too hot: at \(whole(most)) °C it slowed itself down and lost \(whole(100 - kept)) % of its speed. Better cooling or a lower power limit could help." }
	/// Says so when many refreshes showed no new picture while everything worked at once.
	var stutter: String? { guard let l = loaded, let missed = l.missed, let hertz = l.hertz, missed > 10 else { return nil }; return "Under this load only \(whole(l.rate)) of \(whole(hertz)) refreshes a second showed a new picture. At \(whole(hertz)) Hz each has \(one(1000 / hertz)) ms, and the load takes a share of that time." }

	// MARK: by itself
	/// PACIFIC_BENCH_DO=run,load:180,report does these one after the other, without a click.
	private var todo = (ProcessInfo.processInfo.environment["PACIFIC_BENCH_DO"] ?? "").split(separator: ",").map(String.init)
	func next() {
		guard !closed, !busy, !todo.isEmpty else { return }
		let what = todo.removeFirst().split(separator: ":")
		switch what[0] { case "run": start(); case "load": sustain(what.count > 1 ? min(max(Int(what[1]) ?? 60, 10), 600) : 60); case "calm": watching = true; refresh(); respond(2) { r in guard !self.closed else { return }; self.calm = r ?? self.calm; self.watching = false; self.refresh(); self.keep(); self.later() }
		case "report": report(); next(); default: next() }
	}

	// MARK: giving the results away
	func copy() {
		var text = "PacificBench\n\(processor)\n\(graphics)\n\n"
		for g in Group_.all { if let p = scores[g.id] { text += "\(g.title): \(whole(p)) points\n" } }
		text += "\n"
		for t in tasks { text += "\(t.name ?? "") (\(t.mode ?? "")): \(speed(t))\n" }
		NSPasteboard.general.clearContents(); NSPasteboard.general.setString(text, forType: .string); message = "The results are on the clipboard."
	}
	func report() { draw(); if scenes.count == 4 { save() } else if helpers["scenes"] != nil { wanted = true; message = "Drawing the scenes for the report…" } }
	private func save() {
		let folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0], day = (date ?? Date()).formatted(.iso8601.year().month().day()), file = folder.appendingPathComponent("PacificBench Report \(day).html")
		do { try Report(bench: self).html().write(to: file, atomically: true, encoding: .utf8); message = "Saved in Documents: \(file.lastPathComponent)"; if ProcessInfo.processInfo.environment["PACIFIC_BENCH_QUIET"] == nil { NSWorkspace.shared.activateFileViewerSelecting([file]) } } catch { problem = "The report could not be saved: \(error.localizedDescription)" }
	}
}

func whole(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(0))) }
func one(_ v: Double) -> String { v.formatted(.number.precision(.fractionLength(1))) }
/// Three or four digits and a fitting unit: 315,551 MB/s is 316 GB/s.
func speed(_ line: Line) -> String {
	var v = line.rate ?? 0, unit = line.unit ?? ""
	if line.id == "latency" || line.id == "cache", v > 0 { return (1000 / v).formatted(.number.precision(.fractionLength(1))) + " ns" }
	let larger = ["MB/s": "GB/s", "GFLOPS": "TFLOPS", "Mpixels/s": "Gpixels/s", "Mcells/s": "Gcells/s", "Mcrossings/s": "Gcrossings/s", "Mnumbers/s": "Gnumbers/s", "Gpairs/s": "Tpairs/s", "Kblocks/s": "Mblocks/s", "Kletters/s": "Mletters/s", "Kfiles/s": "Mfiles/s", "Mpoints/s": "Gpoints/s", "Mfaces/s": "Gfaces/s", "Karms/s": "Marms/s"]
	if v >= 1000, let next = larger[unit] { v /= 1000; unit = next }
	return v.formatted(.number.precision(.fractionLength(v < 10 ? 2 : v < 100 ? 1 : 0))) + " " + unit
}
