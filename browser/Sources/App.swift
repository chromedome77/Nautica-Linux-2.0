// The start of the browser. A second start hands its addresses to the one that runs.
import AppKit
import CBrowser
import PacificWeb

@main struct Main {
	static func main() {
		let words = Array(CommandLine.arguments.dropFirst()) // before anything changes the environment, where Swift looks for them
		// Foundation looks the home folder up by the person's name and ignores HOME, which tests and sandboxes set.
		if let h = getenv("HOME") { setenv("CFFIXED_USER_HOME", h, 0) }
		setenv("PACIFIC_APP_ID", "org.pacific.WebBrowser", 1); setenv("PACIFIC_APP_NAME", "Pacific Browser", 1)
		if words.contains("--version") { print("Pacific Browser 3.0, \(WebEngine.name)"); return }
		let here = FileManager.default.currentDirectoryPath, e = ProcessInfo.processInfo.environment
		let ask: [String: Any] = ["words": words, "folder": here, "token": e["XDG_ACTIVATION_TOKEN"] ?? e["DESKTOP_STARTUP_ID"] ?? ""]
		if Door.knock(ask) { return }
		let d = App(ask)
		NSApplication.shared.delegate = d
		withExtendedLifetime(d) { NSApplication.shared.run() }
	}
}

/// A socket in the person's own runtime folder, which only they can open.
enum Door {
	private static let path: String = {
		let e = ProcessInfo.processInfo.environment, base = e["XDG_RUNTIME_DIR"] ?? "/tmp"
		// One for each folder with data, so that a test has its own.
		var n: UInt64 = 14695981039346656037
		for b in ((e["XDG_DATA_HOME"] ?? NSHomeDirectory()) + (e["WAYLAND_DISPLAY"] ?? "")).utf8 { n = (n ^ UInt64(b)) &* 1099511628211 }
		return base + "/pacific-browser-" + String(n, radix: 36)
	}()
	nonisolated(unsafe) private static var lock: Int32 = -1
	nonisolated(unsafe) private static var source: DispatchSourceRead?
	private static func address<T>(_ f: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
		var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
		withUnsafeMutableBytes(of: &a.sun_path) { p in for (n, b) in path.utf8.prefix(p.count - 1).enumerated() { p[n] = b } }
		return withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { f($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
	}
	/// True if another one runs and has taken it.
	static func knock(_ ask: [String: Any]) -> Bool {
		lock = open(path + ".lock", O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
		if lock < 0 || flock(lock, LOCK_EX | LOCK_NB) == 0 { return false }
		guard let d = try? JSONSerialization.data(withJSONObject: ask) else { return false }
		for _ in 0..<50 { // it may be starting or ending right now
			let s = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue) | Int32(SOCK_CLOEXEC.rawValue), 0)
			defer { close(s) }
			if address({ connect(s, $0, $1) }) == 0 { return d.withUnsafeBytes { send(s, $0.baseAddress, $0.count, Int32(MSG_NOSIGNAL)) } == d.count }
			usleep(100_000)
			if flock(lock, LOCK_EX | LOCK_NB) == 0 { return false }
		}
		return false
	}
	static func listen(_ heard: @escaping @MainActor ([String: Any]) -> Void) {
		unlink(path)
		let s = socket(AF_UNIX, Int32(SOCK_STREAM.rawValue) | Int32(SOCK_CLOEXEC.rawValue), 0)
		let old = umask(0o077); defer { umask(old) }
		guard s >= 0, address({ bind(s, $0, $1) }) == 0, Glibc.listen(s, 8) == 0 else { return }
		let r = DispatchSource.makeReadSource(fileDescriptor: s, queue: .global())
		r.setEventHandler {
			let c = accept(s, nil, nil)
			if c < 0 { return }
			defer { close(c) }
			var t = timeval(tv_sec: 2, tv_usec: 0), all = Data(), part = [UInt8](repeating: 0, count: 65536)
			setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
			while all.count < 1 << 20 { let n = recv(c, &part, part.count, 0); if n <= 0 { break }; all.append(contentsOf: part[0..<n]) }
			if let d = (try? JSONSerialization.jsonObject(with: all)) as? [String: Any] { DispatchQueue.main.async { heard(d) } }
		}
		r.resume(); source = r
	}
	static func shut() { if source != nil { unlink(path) } }
}

@MainActor final class App: NSObject, NSApplicationDelegate {
	private let first: [String: Any]
	/// What was open last time, as long as it isn't open again.
	static var before: [[String: Any]] = []
	init(_ a: [String: Any]) { first = a; super.init() }

	func applicationDidFinishLaunching(_ n: Notification) {
		WebEngine.options.folder = Store.folder.appendingPathComponent("engine")
		if Passwords.isSample { WebEngine.options.withoutKeychain = true }
		Identities.prepare()
		WebEngine.start()
		Identities.add(); App.block()
		Door.listen { [weak self] in self?.take($0) }
		App.before = Session.last
		let words = first["words"] as? [String] ?? []
		if Choice.restores, !words.contains("--new-window"), !words.contains("--incognito"), Session.restore(App.before) { App.before = []; if !App.addresses(first).isEmpty { take(first) } } else { take(first) }
		Menus.install()
		pb_action("close-tab") { MainActor.assumeIsolated { Menus.closeTab() } }
		if Store.shared["started"] == nil {
			Store.shared["started"] = "1"
			if let s = Importer.sources.first(where: { $0.name.contains("Pacific") }) { BrowserWindow.front?.say("Bring over bookmarks and history from the earlier Pacific Browser?", "Import", stays: true) { Importer.bring(s, BrowserWindow.front) } }
		}
	}
	private static func addresses(_ d: [String: Any]) -> [URL] {
		let folder = d["folder"] as? String ?? "/"
		return (d["words"] as? [String] ?? []).filter { !$0.hasPrefix("-") }.compactMap { w in
			let file = w.hasPrefix("/") ? w : folder + "/" + w
			if !w.contains("://"), FileManager.default.fileExists(atPath: file) { return URL(fileURLWithPath: file).standardizedFileURL }
			// Other programs open addresses here. They get no more than a link on a page could do.
			if case .address(let u, _) = Typed.read(w), ["http", "https", "file"].contains(u.scheme ?? "") || u.absoluteString == "about:blank" { return u }
			return nil
		}
	}
	/// From the command line, the Dock, or another program.
	private func take(_ d: [String: Any]) {
		if let f = d["say"] as? String { if getenv("PACIFIC_TEST") != nil { App.say(f) }; return }
		if let n = d["identity"] as? Int { if getenv("PACIFIC_TEST") != nil { BrowserWindow.front?.current?.identity = n }; return }
		let words = d["words"] as? [String] ?? [], urls = App.addresses(d), token = d["token"] as? String ?? ""
		if words.contains("--incognito") || words.contains("--private-window") { let w = BrowserWindow(space: WebSpace.privately()); w.show(urls.first); for u in urls.dropFirst() { w.open(u, from: nil, behind: true) }; w.front(token); return }
		let w = words.contains("--new-window") ? nil : [BrowserWindow.front].compactMap { $0 }.first { !$0.isPrivate && !$0.isPopUp } ?? BrowserWindow.all.last { !$0.isPrivate && !$0.isPopUp }
		if let w {
			if urls.isEmpty, BrowserWindow.all.count > 0, d["folder"] as? String != first["folder"] as? String || NSApp.isRunning { w.front(token); return }
			for u in urls { if w.current?.isEmpty == true { w.current?.load(u); w.refresh(w.current!) } else { w.open(u, from: nil, behind: false) } }
			w.front(token)
		} else { let n = BrowserWindow(); n.show(urls.first); for u in urls.dropFirst() { n.open(u, from: nil, behind: true) }; n.front(token) }
	}
	func application(_ application: NSApplication, open urls: [URL]) { take(["words": urls.map(\.absoluteString)]) }
	func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
		if Downloads.shared.progress != nil, !ends, let w = BrowserWindow.front {
			Sheet.show(over: w.window, "Files are still downloading", "If you quit now, they stop.", [], ["Quit", "Don’t Quit"], careful: true) { n in if n == 0 { self.ends = true; NSApp.terminate(nil) } }
			return .terminateCancel
		}
		return .terminateNow
	}
	private var ends = false
	func applicationWillTerminate(_ n: Notification) { Session.save(); Door.shut() }

	static let trackers: [String] = Files.text("trackers.txt").split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty && !$0.hasPrefix("#") }
	static func block() { WebEngine.block(Choice.blocks ? trackers : []) }
	static func about() { NSApp.orderFrontStandardAboutPanel(options: [.applicationName: "Pacific Browser", .applicationVersion: "3.0", .credits: NSAttributedString(string: WebEngine.name)]) }
	/// What can be seen right now, for the tests. Only on a test desktop.
	private static func say(_ file: String) {
		let all: [String: Any] = ["windows": BrowserWindow.all.map(\.news), "front": BrowserWindow.all.firstIndex { $0 === BrowserWindow.front } ?? -1, "downloads": Downloads.shared.going.map { ["name": $0.d.name, "path": $0.d.path, "done": $0.d.state == .done] as [String: Any] }]
		if let d = try? JSONSerialization.data(withJSONObject: all) { try? d.write(to: URL(fileURLWithPath: file), options: .atomic) }
	}
	static func help() { let f = Files.folder + "/help.html"; if FileManager.default.fileExists(atPath: f) { let u = URL(fileURLWithPath: f); if let w = BrowserWindow.front { w.open(u, from: nil, behind: false) } else { BrowserWindow().show(u) } } }
	static func openFile() {
		let p = NSOpenPanel(); p.canChooseFiles = true; p.canChooseDirectories = false
		if p.runModal() == .OK, let u = p.url { if let w = BrowserWindow.front { w.open(u, from: nil, behind: false) } else { BrowserWindow().show(u) } }
	}
	// ---- the default browser
	private static func xdg(_ words: [String]) -> String {
		let p = Process(), o = Pipe()
		p.executableURL = URL(fileURLWithPath: "/usr/bin/xdg-mime"); p.arguments = words; p.standardOutput = o; p.standardError = FileHandle.nullDevice
		guard (try? p.run()) != nil else { return "" }
		let d = o.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
		return String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
	}
	static var isDefault: Bool { xdg(["query", "default", "x-scheme-handler/https"]) == "org.pacific.WebBrowser.desktop" }
	static func becomeDefault() { _ = xdg(["default", "org.pacific.WebBrowser.desktop", "x-scheme-handler/http", "x-scheme-handler/https", "text/html"]) }
}
