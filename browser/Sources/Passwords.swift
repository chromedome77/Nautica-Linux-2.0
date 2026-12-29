// Passwords of websites. They lie in the keychain (the Secret Service), never in the browser's own files.
import AppKit
import CBrowser

struct Account { let name: String, password: String }
@MainActor enum Passwords {
	private final class Box<T> { let call: (T) -> Void; init(_ c: @escaping (T) -> Void) { call = c } }
	private static func pass<T>(_ c: @escaping (T) -> Void) -> UnsafeMutableRawPointer { Unmanaged.passRetained(Box(c)).toOpaque() }
	/// A test desktop has no keychain and would ask for a new one. There they are in memory only, unless a test brings a keychain.
	static let isSample = getenv("PACIFIC_TEST") != nil && getenv("PACIFIC_KEYCHAIN") == nil
	private static var samples: [String: [String: String]]? = isSample ? [:] : nil

	static func find(_ site: String, _ done: @escaping ([Account]) -> Void) {
		if let s = samples { done((s[site] ?? [:]).sorted { $0.key < $1.key }.map { Account(name: $0.key, password: $0.value) }); return }
		pb_keys_find(site, { d, t in
			let all = t.map { String(cString: $0) } ?? ""
			Unmanaged<Box<[Account]>>.fromOpaque(d!).takeRetainedValue().call(all.split(separator: "\n").map { l in let a = l.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false); return Account(name: String(a[0]), password: String(a.last ?? "")) })
		}, pass(done))
	}
	static func list(_ done: @escaping ([(site: String, name: String)]) -> Void) {
		if let s = samples { done(s.flatMap { site, all in all.keys.map { (site, $0) } }.sorted { $0.0 < $1.0 }); return }
		pb_keys_list({ d, t in
			let all = t.map { String(cString: $0) } ?? ""
			Unmanaged<Box<[(site: String, name: String)]>>.fromOpaque(d!).takeRetainedValue().call(all.split(separator: "\n").map { l in let a = l.split(separator: "\t", maxSplits: 1, omittingEmptySubsequences: false); return (String(a[0]), String(a.last ?? "")) }.sorted { $0.0 < $1.0 })
		}, pass(done))
	}
	static func keep(_ site: String, _ a: Account, _ done: @escaping (Bool) -> Void = { _ in }) {
		if samples != nil { samples![site, default: [:]][a.name] = a.password; done(true); return }
		pb_keys_keep(site, a.name, a.password, { d, ok in Unmanaged<Box<Bool>>.fromOpaque(d!).takeRetainedValue().call(ok) }, pass(done))
	}
	static func drop(_ site: String, _ name: String, _ done: @escaping (Bool) -> Void = { _ in }) {
		if samples != nil { samples![site]?[name] = nil; done(true); return }
		pb_keys_drop(site, name, { d, ok in Unmanaged<Box<Bool>>.fromOpaque(d!).takeRetainedValue().call(ok) }, pass(done))
	}
}
