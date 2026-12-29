// What the engine tells, and what the app shows. Both are built with this file.
import Foundation

enum Mode: String, Codable, CaseIterable, Identifiable {
	case observe, manual, conservative, balanced, performance
	var id: String { rawValue }
	var title: String { switch self { case .observe: "Observation Only"; case .manual: "Manual Approval"; case .conservative: "Conservative"; case .balanced: "Balanced"; case .performance: "Performance" } }
	var explains: String {
		switch self {
		case .observe: "Measures and reports. Nothing is changed."
		case .manual: "Suggests changes that were proved on this computer. Each one waits for your approval."
		case .conservative: "Makes proved, reversible changes after ten seconds of heavy load."
		case .balanced: "Makes proved, reversible changes after three seconds of heavy load."
		case .performance: "Like Balanced, and asks for the Performance power profile during long work, if that was proved to help."
		}
	}
	var changesByItself: Bool { self == .conservative || self == .balanced || self == .performance }
	/// Seconds of heavy load before something is changed.
	var patience: Double { self == .conservative ? 10 : 3 }
}

struct Capability: Codable, Identifiable, Equatable {
	enum Can: String, Codable { case yes, partly, no }
	var name: String, can: Can, detail: String
	var id: String { name }
}
struct Reading: Codable, Equatable {
	var time = 0.0, cpu = 0.0, waiting = 0.0, cpuTemp: Double?, gpu: Double?, gpuTemp: Double?, gpuPower: Double?, gpuMemory: Double?, gpuMemoryTotal: Double?, memory = 0.0
	var throttled = 0 // how often the processor slowed itself down because of heat, since the computer started
}
struct Finding: Codable, Identifiable, Equatable {
	enum Level: Int, Codable { case note, notice, problem }
	var id: String, level: Level, title: String, detail: String, advice: String, since: Double
}
/// Something that the engine may change by itself. All of it is of low risk: for this session only, and taken back at the end.
enum Policy: String, Codable, CaseIterable, Identifiable {
	case reserve, power
	var id: String { rawValue }
	var title: String { self == .reserve ? "Keep fast cores free" : "Performance power profile" }
	var explains: String {
		self == .reserve ? "While background work without a window keeps the whole processor busy, it leaves two fast cores to everything else, or one if the processor is small. Then apps still open quickly, and the desktop stays smooth."
			: "Holds the power profile “Performance” during long work. It goes back by itself, also if the engine fails."
	}
}
struct Trial: Codable, Identifiable, Equatable {
	enum Verdict: String, Codable { case proved, noGain, worse, tooCostly, stopped }
	var policy: Policy, date: Double, system: String, unit: String, what: String
	var without: [Double], with: [Double], calm: Double?
	var slowWithout: Double?, slowWith: Double? // the slowest of each eight, in the middle
	var lateWithout: Double?, lateWith: Double? // the share of pictures that a desktop with 120 in a second would show late
	var gain = 0.0, low = 0.0, high = 0.0, needed = 0.0, cost = 0.0, verdict = Verdict.stopped, conditions = ""
	var id: String { "\(policy.rawValue)-\(date)" }
}
struct Change: Codable, Identifiable, Equatable {
	var id: String, policy: Policy, title: String, detail: String, since: Double, before: Double?, after: Double?
}
/// One line of the journal. It is only ever added to.
struct Entry: Codable, Identifiable, Equatable {
	var time: Double, what: String, id: String, policy: Policy?, detail: String?, by: String?, before: Double?, after: Double?, threads: Int?
	var ident: String { "\(time)-\(what)-\(id)" }
}
struct Grower: Codable, Identifiable, Equatable {
	enum Kind: String, Codable { case leak, cache, steady }
	var id: String, name: String, pid: Int32, kind: Kind, first: Double, now: Double, perHour: Double, hours: Double, graphics: Bool, shared: Double?
}
struct Guardian: Codable, Equatable { var time: Double, level: String, available: Double, total: Double, watched: Int, paused: [String] } // what the watchdog writes
struct ShaderCache: Codable, Identifiable, Equatable {
	var name: String, folder: String, bytes: Double, files: Int, old: Double, fresh: Int
	var id: String { folder }
}
struct Baseline: Codable, Equatable { var date: Double, system: String, middle: [String: Double], spread: [String: Double] }

struct Status: Codable {
	var version = 1, time = 0.0, started = 0.0, mode = Mode.observe, doing = "", system = ""
	var readings: [Reading] = [], findings: [Finding] = [], changes: [Change] = [], trials: [Trial] = [], approved: [Policy] = [], paused: [Policy] = []
	var capabilities: [Capability] = [], growers: [Grower] = [], shaders: [ShaderCache] = [], baseline: Baseline?, earlier: Baseline?
	var ownCPU = 0.0, ownMemory = 0.0, watched = 0
}

/// Where the engine keeps its things, and where it says how it is.
enum Place {
	static let home: String = ProcessInfo.processInfo.environment["PACIFIC_ADAPTIVE_HOME"].flatMap { $0.hasPrefix("/") ? $0 : nil } ?? NSHomeDirectory() + "/.local/state/pacific-adaptive"
	static let live: String = ProcessInfo.processInfo.environment["PACIFIC_ADAPTIVE_HOME"].flatMap { $0.hasPrefix("/") ? $0 + "/live" : nil } ?? (ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] ?? "/run/user/\(getuid())") + "/pacific-adaptive"
	static var state: String { live + "/state.json" }
	static var settings: String { home + "/settings.json" }
	static var journal: String { home + "/journal.jsonl" }
	static var open: String { home + "/open" }
	static var leaks: String { home + "/leaks" }
	static var guardian: String { live + "/guard.json" }
	static func read<T: Decodable>(_ type: T.Type, _ path: String) -> T? { FileManager.default.contents(atPath: path).flatMap { try? JSONDecoder().decode(type, from: $0) } }
	static func entries(_ most: Int) -> [Entry] {
		guard let d = FileManager.default.contents(atPath: journal) else { return [] }
		return d.split(separator: 10).suffix(most).compactMap { try? JSONDecoder().decode(Entry.self, from: Data($0)) }
	}
}
/// What the user chose. The app and the command line write it, and the engine follows.
struct Settings: Codable, Equatable { var mode = Mode.observe, approved: [Policy] = [], ask: String?, asked = 0.0, shaderBudget = 1_073_741_824.0 }
