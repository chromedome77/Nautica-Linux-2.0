// The engine behind every PacificWebView of a program: Chromium, in processes and a sandbox of its own.
@_exported import AppKit
import CPacificWeb

/// Where cookies and what sites store are kept.
@MainActor public final class WebSpace {
	let handle: OpaquePointer?
	/// Whether something stays on the disk.
	public let isPrivate: Bool
	/// The program's usual one.
	public static let standard = WebSpace(nil, WebEngine.options.folder == nil)
	private init(_ h: OpaquePointer?, _ p: Bool) { handle = h; isPrivate = p }
	/// Another one on the disk, for example for a second profile.
	public convenience init(folder: URL) { WebEngine.start(); self.init(pw_space_new(folder.path), false) }
	/// Keeps everything in memory. It is gone with its last page.
	public static func privately() -> WebSpace { WebEngine.start(); return WebSpace(pw_space_new(nil), true) }
	deinit { if let handle { pw_space_free(handle) } }

	public struct Things: OptionSet, Sendable {
		public let rawValue: UInt32
		public init(rawValue: UInt32) { self.rawValue = rawValue }
		public static let cookies = Self(rawValue: UInt32(PW_COOKIES)), cache = Self(rawValue: UInt32(PW_CACHE)), storage = Self(rawValue: UInt32(PW_STORAGE)), all: Self = [.cookies, .cache, .storage]
	}
	/// Forgets what sites have stored. Cookies of one site only with its name, such as "example.com".
	public func clear(_ what: Things, site: String? = nil, done: @escaping () -> Void = {}) {
		WebEngine.start()
		pw_space_clear(handle, what.rawValue, site, { Unmanaged<Held<() -> Void>>.fromOpaque($0!).takeRetainedValue().it() }, Unmanaged.passRetained(Held(done)).toOpaque())
	}
}

/// Who sites take the program for. The script runs in every frame before the page's own.
public struct WebIdentity: Sendable {
	public let number: Int, agent: String, script: String
	public init(number: Int, agent: String, script: String = "") { self.number = number; self.agent = agent; self.script = script }
}

@MainActor public enum WebEngine {
	/// Set these before the first view.
	public struct Options {
		/// For cookies and what sites store. nil keeps nothing.
		public var folder: URL? = WebEngine.usualFolder
		/// What the program calls itself. nil: as the engine does.
		public var agent: String?
		/// Such as "en-US,en". nil: the desktop's.
		public var languages: String?
		/// Don't ask the keychain for the key that protects cookies. For tests.
		public var withoutKeychain = ProcessInfo.processInfo.environment["PACIFICWEB_QUIET"] != nil
	}
	public static var options = Options()
	public private(set) static var isRunning = false
	/// Such as "Chromium 158.0.8127.108".
	public static var name: String { String(cString: pw_engine()) }

	nonisolated static var usualFolder: URL? {
		let e = ProcessInfo.processInfo.environment, base = e["XDG_DATA_HOME"] ?? (e["HOME"] ?? NSHomeDirectory()) + "/.local/share"
		let name = Bundle.main.bundleIdentifier ?? e["PACIFIC_APP_ID"] ?? ProcessInfo.processInfo.processName
		return URL(fileURLWithPath: base + "/pacific-web/" + name.replacingOccurrences(of: "/", with: "-") + ".engine")
	}
	private static var lock: Int32 = -1

	/// Starts the engine, if it doesn't run yet. The first view does it by itself.
	public static func start() {
		if isRunning { return }
		isRunning = true
		NSApplication.shared.finishLaunching()
		// A folder belongs to one running program. A second copy of it keeps nothing, instead of damaging what the first one has.
		if let f = options.folder {
			try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
			lock = open(f.path + "/in-use", O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
			if lock < 0 || flock(lock, LOCK_EX | LOCK_NB) != 0 { options.folder = nil }
		}
		let words = [options.folder?.path, options.agent, options.languages].map { $0.map { strdup($0)! } }
		defer { for w in words { free(w) } }
		var o = pw_options()
		o.size = MemoryLayout<pw_options>.size
		o.folder = UnsafePointer(words[0]); o.agent = UnsafePointer(words[1]); o.languages = UnsafePointer(words[2]); o.quiet_keyring = options.withoutKeychain
		if !pw_start(&o) { FileHandle.standardError.write(Data("PacificWeb: the engine didn't start.\n".utf8)) }
		pw_dark(NSApplication.shared._isDark)
		_ = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: nil) { _ in MainActor.assumeIsolated { stop() } }
	}
	/// Closes every page and writes what is left. Quitting the program does it by itself.
	public static func stop() { if isRunning, !stopped { stopped = true; pw_stop() } }
	private static var stopped = false
	static func look() { if isRunning, !stopped { pw_dark(NSApplication.shared._isDark) } }

	/// Hosts whose requests are dropped, with their subdomains. A site may still ask its own.
	public static func block(_ hosts: [String]) { start(); pw_block(hosts.isEmpty ? nil : hosts.joined(separator: "\n")) }
	public static func add(_ i: WebIdentity) { start(); pw_identity(Int32(i.number), i.agent, i.script) }
}

/// Carries something of Swift's through C.
final class Held<T> { let it: T; init(_ i: T) { it = i } }
func text(_ c: UnsafePointer<CChar>?) -> String { c.map { String(cString: $0) } ?? "" }
func lines(_ c: UnsafePointer<CChar>?) -> [String] { text(c).split(separator: "\n").map(String.init) }
/// An address as sites and people write it, also with letters that URL doesn't take as they are.
public func webURL(_ s: String) -> URL? { s.isEmpty ? nil : URL(string: s) ?? s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap { URL(string: $0) } }
