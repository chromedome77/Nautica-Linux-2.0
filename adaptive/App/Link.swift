// The connection to the engine: it reads the file that the engine writes, and writes the file with the user's choices.
import SwiftUI
import AppKit

struct Pictures: Codable, Identifiable, Equatable { // how this window's pictures reached the screen
	var date: Double, system: String, shown: Int, seconds: Double, middle: Double, most: Double, worst: Double, hertz: Double?, gpu: Double?
	var id: Double { date }
	var rate: Double { Double(shown) / max(0.1, seconds) }
	var missed: Double? { hertz.map { max(0, 1 - rate / $0) * 100 } }
}

@MainActor final class EngineLink: ObservableObject {
	@Published var state = Status()
	@Published var on = false
	@Published var working = false
	@Published var problem: String?
	@Published var entries: [Entry] = []
	@Published var settings = Settings()
	@Published var measured: [Pictures] = []
	@Published var measuring = false
	@Published var guardian: Guardian?
	@Published var reports: [Report] = []
	struct Report: Identifiable, Equatable { let name: String, date: Date, text: String, change: Bool; var id: String { name } }
	var guarded: Bool { guardian.map { Date().timeIntervalSince1970 - $0.time < 40 } ?? false }
	var doing: Bool { on && !state.doing.isEmpty }
	private var timer: Timer?, seen: (Date?, Date?)
	private static let helpers = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Helpers").path
	private static let folder = NSHomeDirectory() + "/.local/lib/pacific-adaptive", units = NSHomeDirectory() + "/.config/systemd/user"
	// Native gives a window a private runtime directory even in Account mode.
    static let isolated = ProcessInfo.processInfo.environment["HOME"] == "/home/app" && ProcessInfo.processInfo.environment["XDG_RUNTIME_DIR"] == "/run/app"
    static let runtime: String = {
        let e = ProcessInfo.processInfo.environment, user = "/run/user/\(getuid())"
        if e["PACIFIC_ADAPTIVE_HOME"] == nil && e["DBUS_SESSION_BUS_ADDRESS"] == "unix:path="+user+"/bus" && e["PIPEWIRE_RUNTIME_DIR"] == user {
            return user+"/pacific-adaptive"
        }
        return Place.live
    }()
    private var picturesFile: String { Place.home + "/pictures.json" }

	init() {
		guard !Self.isolated else { return }
		measured = Place.read([Pictures].self, picturesFile) ?? []
		look()
		timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in Task { @MainActor in self.look() } }
	}
	private func changed(_ path: String) -> Date? { (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date }
	func look() {
		let a = changed(Self.runtime+"/state.json"), b = changed(Place.journal), age = a.map { Date().timeIntervalSince($0) } ?? 1e9
		if a != seen.0, let s = Place.read(Status.self, Self.runtime+"/state.json") { state = s }
		if b != seen.1 { entries = Place.entries(200).reversed() }
		seen = (a, b)
		let now = age < 45 || (a != nil && !state.doing.isEmpty && age < 400)
		if now != on { on = now }
		let s = Place.read(Settings.self, Place.settings) ?? Settings(); if s != settings { settings = s }
		read()
	}

	func choose(_ what: (inout Settings) -> Void) {
		var s = settings; what(&s); problem = nil
		try? FileManager.default.createDirectory(atPath: Place.home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		guard let d = try? JSONEncoder().encode(s), (try? d.write(to: URL(fileURLWithPath: Place.settings), options: .atomic)) != nil else { problem = "Your choice could not be saved."; return }
		settings = s
	}
	func ask(_ what: String) { choose { $0.ask = what; $0.asked = Date().timeIntervalSince1970 } }

	/// Puts the engine into this account and starts it, or stops it. systemd keeps it running, and starts it at each login.
	func turn(_ start: Bool) {
		working = true; problem = nil
		let helpers = Self.helpers
		Task.detached {
			var failed: String?
			do {
				let f = FileManager.default
				if start {
					try f.createDirectory(atPath: Self.folder, withIntermediateDirectories: true); try f.createDirectory(atPath: Self.units, withIntermediateDirectories: true)
					try Self.put(helpers)
					try Self.systemctl(["daemon-reload"]); try Self.systemctl(["enable", "pacific-adaptive-recover.service"]); try Self.systemctl(["enable", "--now", "pacific-adaptive.service"])
				} else { try Self.systemctl(["disable", "--now", "pacific-adaptive.service"]) }
			} catch { failed = "The engine could not be \(start ? "started" : "stopped"). \((error as NSError).localizedDescription)" }
			let why = failed
			await MainActor.run { self.working = false; self.problem = why; self.look() }
		}
	}
	nonisolated private static func put(_ helpers: String) throws {
		let f = FileManager.default
		for (from, to) in ["", "-recover", "-guard", "-tell", "-review"].map({ ("pacific-adaptive\($0)", folder) }) + ["", "-recover", "-guard", "-review@"].map({ ("units/pacific-adaptive\($0).service", units) }) {
			let name = (from as NSString).lastPathComponent, new = "\(to)/.\(name).new"
			try? f.removeItem(atPath: new); try f.copyItem(atPath: "\(helpers)/\(from)", toPath: new)
			if rename(new, "\(to)/\(name)") != 0 { throw CocoaError(.fileWriteUnknown) }
		}
	}
	/// The watchdog is a service of its own. It also works while the engine is off.
	func guards(_ start: Bool) {
		working = true; problem = nil
		let helpers = Self.helpers
		Task.detached {
			var failed: String?
			do {
				if start {
					for x in [Self.folder, Self.units] { try FileManager.default.createDirectory(atPath: x, withIntermediateDirectories: true) }
					try Self.put(helpers); try Self.systemctl(["daemon-reload"]); try Self.systemctl(["enable", "--now", "pacific-adaptive-guard.service"])
				} else { try Self.systemctl(["disable", "--now", "pacific-adaptive-guard.service"]); try? FileManager.default.removeItem(atPath: Self.runtime+"/guard.json") }
			} catch { failed = "The watchdog could not be \(start ? "started" : "stopped"). \((error as NSError).localizedDescription)" }
			let why = failed
			try? await Task.sleep(nanoseconds: 700_000_000)
			await MainActor.run { self.working = false; self.problem = why; self.look() }
		}
	}
	private func read() {
		let g = Place.read(Guardian.self, Self.runtime+"/guard.json"); if g != guardian { guardian = g }
		let f = FileManager.default, names = ((try? f.contentsOfDirectory(atPath: Place.leaks)) ?? []).filter { $0.hasSuffix(".txt") }
		let r = names.compactMap { n -> Report? in
			guard let d = changed("\(Place.leaks)/\(n)"), let t = f.contents(atPath: "\(Place.leaks)/\(n)") else { return nil }
			let name = String(n.dropLast(4)); return Report(name: name, date: d, text: String(decoding: t.prefix(40_000), as: UTF8.self), change: f.fileExists(atPath: "\(Place.leaks)/\(name).diff"))
		}.sorted { $0.date > $1.date }
		if r != reports { reports = r }
	}
	nonisolated private static func systemctl(_ words: [String]) throws {
		let p = Process(), e = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/systemctl"); p.arguments = ["--user"] + words; p.standardError = e; p.standardOutput = FileHandle.nullDevice
		try p.run()
		let said = String(decoding: e.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
		if p.terminationStatus != 0 { throw NSError(domain: "Engine", code: 1, userInfo: [NSLocalizedDescriptionKey: said.trimmingCharacters(in: .whitespacesAndNewlines)]) }
	}

	/// Draws this window anew for each refresh of the screen, for two seconds. The compositor says when each picture was shown.
	func pictures() {
		guard !measuring, let w = NSApp.windows.first(where: { $0.isVisible }) else { return }
		measuring = true
		let hertz = Self.hertz()
		_ = w._presentation(reset: true)
		let began = Date()
		w._animate(2) {
			let took = Date().timeIntervalSince(began); self.measuring = false
			guard let p = w._presentation(), p.shown > 5 else { self.problem = "The desktop didn’t tell when the pictures were shown."; return }
			self.measured.insert(Pictures(date: Date().timeIntervalSince1970, system: self.state.system, shown: p.shown, seconds: took, middle: p.middle, most: p.most, worst: p.worst, hertz: hertz, gpu: self.state.readings.last?.gpu), at: 0)
			self.measured = Array(self.measured.prefix(20))
			try? FileManager.default.createDirectory(atPath: Place.home, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
			if let d = try? JSONEncoder().encode(self.measured) { try? d.write(to: URL(fileURLWithPath: self.picturesFile), options: .atomic) }
		}
	}
	/// nil if there are several screens with different rates.
	private static func hertz() -> Double? {
		let p = Process(), out = Pipe(); p.executableURL = URL(fileURLWithPath: "/usr/bin/wayland-info"); p.standardOutput = out; p.standardError = FileHandle.nullDevice
		guard (try? p.run()) != nil else { return nil }
		let lines = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self).components(separatedBy: "\n"); p.waitUntilExit()
		var found = Set<Double>()
		for (n, l) in lines.enumerated() where l.contains("refresh: ") && n + 1 < lines.count && lines[n + 1].contains("current") { if let v = l.components(separatedBy: "refresh: ").last?.split(separator: " ").first, let h = Double(v), h > 1 { found.insert(h) } }
		return found.count == 1 ? found.first : nil
	}
}
