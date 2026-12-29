// Files, the journal, and small helpers.
import CPacific
import Foundation

func now() -> Double { Date().timeIntervalSince1970 }
func text(_ path: String) -> String? {
	guard let f = fopen(path, "re") else { return nil } // files in /proc and /sys have no size, so they are read until they end
	defer { fclose(f) }
	var out = [UInt8](), part = [UInt8](repeating: 0, count: 8192)
	while true { let n = fread(&part, 1, part.count, f); if n == 0 { break }; out += part[0..<n] }
	return String(decoding: out, as: UTF8.self)
}
func line(_ path: String) -> String? { text(path)?.trimmingCharacters(in: .whitespacesAndNewlines) }
func short(_ v: Double, _ digits: Int = 1) -> String { String(format: "%.\(digits)f", v) }
func size(_ bytes: Double) -> String { bytes >= 1e9 ? short(bytes / 1e9) + " GB" : bytes >= 1e6 ? short(bytes / 1e6, 0) + " MB" : short(bytes / 1e3, 0) + " KB" }

enum Store {
	static func prepare() -> Bool {
		for folder in [Place.home, Place.open, Place.live] { try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
		return FileManager.default.isWritableFile(atPath: Place.home) && FileManager.default.isWritableFile(atPath: Place.live)
	}
	@discardableResult static func save<T: Encodable>(_ value: T, _ path: String) -> Bool {
		let e = JSONEncoder(); e.outputFormatting = [.sortedKeys]
		guard let d = try? e.encode(value) else { return false }
		return pae_save(path, String(decoding: d, as: UTF8.self))
	}
	static func log(_ what: String, _ id: String, _ policy: Policy? = nil, _ detail: String? = nil, before: Double? = nil, after: Double? = nil, threads: Int? = nil) {
		let e = Entry(time: now(), what: what, id: id, policy: policy, detail: detail, by: nil, before: before, after: after, threads: threads)
		if let d = try? JSONEncoder().encode(e) { _ = pae_append(Place.journal, String(decoding: d, as: UTF8.self) + "\n") }
		print("\(what) \(id)\(detail.map { ": " + $0 } ?? "")"); fflush(stdout)
	}
	static var settings: Settings { Place.read(Settings.self, Place.settings) ?? Settings() }
	/// Only one engine at a time. The lock goes away with the program.
	static func lock() -> Bool { let f = Foundation.open(Place.home + "/lock", O_RDWR | O_CREAT | O_CLOEXEC, 0o600); return f >= 0 && flock(f, LOCK_EX | LOCK_NB) == 0 }
}

extension Place {
	/// Where this program lies, also after an update put a new one in its place.
	static let engine: String = { let p = (try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe")) ?? CommandLine.arguments[0]; return p.hasSuffix(" (deleted)") ? String(p.dropLast(10)) : p }()
	static let recovery: String = (engine as NSString).deletingLastPathComponent + "/pacific-adaptive-recover"
}

/// A program that the engine started. It never waits for one without an end.
struct Program {
	let pid: Int32, output: Int32
	init?(_ words: [String], folder: String? = nil, bound: Bool = true) {
		var o: Int32 = -1
		let c = words.map { strdup($0) }
		defer { c.forEach { free($0) } }
		var p: [UnsafePointer<CChar>?] = c.map { UnsafePointer($0) }; p.append(nil)
		pid = pae_start(&p, folder, bound, &o); output = o
		if pid < 0 { return nil }
	}
	/// What it said, and how it ended. nil if the time was over: then it was ended, with all that it started.
	func finish(_ most: Double) -> (text: String, status: Int32)? {
		var status: Int32 = -1
		let t = pae_finish(pid, output, Int32(most * 1000), &status)
		defer { pk_free(t) }
		return status < 0 ? nil : (t.map { String(cString: $0) } ?? "", status)
	}
}
/// Runs a program to its end. nil if it couldn't start or failed.
func command(_ words: [String], folder: String? = nil, most: Double = 60, bound: Bool = true) -> String? {
	guard let r = Program(words, folder: folder, bound: bound)?.finish(most), r.status == 0 else { return nil }
	return r.text
}
