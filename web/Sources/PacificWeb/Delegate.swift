// What a page wants from the program around it. Everything has an answer already, so a program says only what it wants to do differently.
import AppKit
import CPacific
import CPacificWeb

public enum WebPlace: Int32, Sendable { case here, tab, tabBehind, window }
public struct WebError: Error, LocalizedError, Sendable {
	public let code: Int, text: String
	public var errorDescription: String? { text }
	/// The address has no server, the computer has no network, or nobody answered.
	public var isOffline: Bool { code == -106 || code == -21 }
	public var isUnknownHost: Bool { code == -105 || code == -137 }
	public var isCertificate: Bool { (-299 ... -200).contains(code) }
}
/// What is under the pointer when a menu is asked for.
public struct WebMenu {
	public struct Flags: OptionSet, Sendable {
		public let rawValue: UInt32
		public init(rawValue: UInt32) { self.rawValue = rawValue }
		public static let link = Self(rawValue: 1), image = Self(rawValue: 2), media = Self(rawValue: 4), selection = Self(rawValue: 8), editable = Self(rawValue: 16), frame = Self(rawValue: 32)
		public static let canUndo = Self(rawValue: 64), canRedo = Self(rawValue: 128), canCut = Self(rawValue: 256), canCopy = Self(rawValue: 512), canPaste = Self(rawValue: 1024)
	}
	public let flags: Flags, point: CGPoint, link: URL?, source: URL?, selection: String, misspelled: String, guesses: [String]
}
public struct WebDownload: Sendable {
	public enum State: Int32, Sendable { case going, done, stopped, failed, paused }
	public let number: UInt32, state: State, address: String, path: String, name: String, type: String
	/// Bytes. total is 0 when nobody knows.
	public let done: Int64, total: Int64, speed: Int64
	public func stop() { pw_download_do(number, "stop") }
	public func pause() { pw_download_do(number, "pause") }
	public func resume() { pw_download_do(number, "resume") }
}
public struct WebPermission: OptionSet, Sendable {
	public let rawValue: UInt32
	public init(rawValue: UInt32) { self.rawValue = rawValue }
	public static let camera = Self(rawValue: 1), microphone = Self(rawValue: 2), location = Self(rawValue: 4), notifications = Self(rawValue: 8), screen = Self(rawValue: 16), clipboard = Self(rawValue: 32), downloads = Self(rawValue: 64), other = Self(rawValue: 128)
	/// "use your camera and microphone"
	public var sentence: String {
		var all: [String] = []
		if contains(.camera) || contains(.microphone) { all.append("use your " + [contains(.camera) ? "camera" : nil, contains(.microphone) ? "microphone" : nil].compactMap { $0 }.joined(separator: " and ")) }
		if contains(.location) { all.append("use your current location") }
		if contains(.notifications) { all.append("send you notifications") }
		if contains(.screen) { all.append("see what is on your screen") }
		if contains(.clipboard) { all.append("read what you copied") }
		if contains(.downloads) { all.append("download several files") }
		if contains(.other) { all.append("use more of this computer") }
		return all.joined(separator: ", and ")
	}
}
public enum WebDialog: Int32, Sendable { case alert, confirm, prompt, leave }

@MainActor public protocol PacificWebViewDelegate: AnyObject {
	/// Title, address, progress, or what can be done has changed.
	func webViewDidChange(_ view: PacificWebView)
	func webView(_ view: PacificWebView, didStart url: URL?)
	func webView(_ view: PacificWebView, didShow url: URL?)
	func webView(_ view: PacificWebView, didFinish url: URL?)
	func webView(_ view: PacificWebView, didFail url: URL?, with error: WebError)
	func webViewDidCrash(_ view: PacificWebView, text: String)
	/// The site's small picture. data is the PNG.
	func webView(_ view: PacificWebView, didFind icon: NSImage?, data: Data?)
	/// The link under the pointer, or nil.
	func webView(_ view: PacificWebView, isOver link: URL?)
	/// The colour along the page's upper edge, if it has one.
	func webView(_ view: PacificWebView, hasEdge color: NSColor?)
	/// A link should open elsewhere.
	func webView(_ view: PacificWebView, open url: URL, in place: WebPlace)
	/// The page opened a page of its own, which can talk to it. Show it, or it is closed.
	func webView(_ view: PacificWebView, opened page: PacificWebView, in place: WebPlace, size: NSSize?) -> Bool
	func webView(_ view: PacificWebView, stoppedPopUp url: URL?)
	/// An address for another program, such as mailto:.
	func webView(_ view: PacificWebView, openOutside url: URL)
	func webViewDidClose(_ view: PacificWebView)
	/// nil: the usual menu.
	func webView(_ view: PacificWebView, menuFor menu: WebMenu) -> NSMenu?
	func webView(_ view: PacificWebView, dialog: WebDialog, text: String, start: String, site: String, answer: @escaping (Bool, String) -> Void)
	func webView(_ view: PacificWebView, mayUse what: WebPermission, site: String, answer: @escaping (Bool) -> Void)
	/// nil: the person doesn't want to sign in.
	func webView(_ view: PacificWebView, signInTo host: String, realm: String, answer: @escaping ((name: String, password: String)?) -> Void)
	func webView(_ view: PacificWebView, distrusts url: URL?, text: String, answer: @escaping (Bool) -> Void)
	func webView(_ view: PacificWebView, download: WebDownload)
	func webView(_ view: PacificWebView, fillsScreen: Bool)
	func webView(_ view: PacificWebView, found count: Int, current: Int)
	/// A script of the program, or a page, sent something. value is what JSON makes of it.
	func webView(_ view: PacificWebView, received name: String, value: Any, from site: String)
	/// The page doesn't answer. yes ends it, no waits on.
	func webViewHangs(_ view: PacificWebView, end: @escaping (Bool) -> Void)
}
extension PacificWebViewDelegate {
	public func webViewDidChange(_ view: PacificWebView) {}
	public func webView(_ view: PacificWebView, didStart url: URL?) {}
	public func webView(_ view: PacificWebView, didShow url: URL?) {}
	public func webView(_ view: PacificWebView, didFinish url: URL?) {}
	public func webView(_ view: PacificWebView, didFail url: URL?, with error: WebError) { view.showProblem("This page can’t be opened", error.text) }
	public func webViewDidCrash(_ view: PacificWebView, text: String) { view.showProblem("This page stopped working", "Load it again to continue.") }
	public func webView(_ view: PacificWebView, didFind icon: NSImage?, data: Data?) {}
	public func webView(_ view: PacificWebView, isOver link: URL?) {}
	public func webView(_ view: PacificWebView, hasEdge color: NSColor?) {}
	public func webView(_ view: PacificWebView, open url: URL, in place: WebPlace) { if place == .here { view.load(url) } else { NSWorkspace.shared.open(url) } }
	public func webView(_ view: PacificWebView, opened page: PacificWebView, in place: WebPlace, size: NSSize?) -> Bool { WebPopUp.show(page, size); return true }
	public func webView(_ view: PacificWebView, stoppedPopUp url: URL?) {}
	public func webView(_ view: PacificWebView, openOutside url: URL) {
		view.ask("Open this link in another app?", url.absoluteString, ["Open", "Cancel"]) { n, _ in if n == 0 { NSWorkspace.shared.open(url) } }
	}
	public func webViewDidClose(_ view: PacificWebView) { if view.window?.contentView === view { view.window?.close() } }
	public func webView(_ view: PacificWebView, menuFor menu: WebMenu) -> NSMenu? { nil }
	public func webView(_ view: PacificWebView, dialog: WebDialog, text: String, start: String, site: String, answer: @escaping (Bool, String) -> Void) {
		switch dialog {
		case .leave: view.ask("Are you sure you want to leave this page?", "What you entered on it will be lost.", ["Leave Page", "Stay on Page"]) { n, _ in answer(n == 0, "") }
		case .alert: view.ask(site.isEmpty ? "This page says:" : "“\(site)” says:", text, ["Close"]) { _, _ in answer(true, "") }
		case .confirm: view.ask(site.isEmpty ? "This page says:" : "“\(site)” says:", text, ["OK", "Cancel"]) { n, _ in answer(n == 0, "") }
		case .prompt: view.ask(site.isEmpty ? "This page asks:" : "“\(site)” asks:", text, ["OK", "Cancel"], fields: [.init(text: start)]) { n, t in answer(n == 0, t.first ?? "") }
		}
	}
	public func webView(_ view: PacificWebView, mayUse what: WebPermission, site: String, answer: @escaping (Bool) -> Void) {
		view.ask("Allow “\(site)” to \(what.sentence)?", "", ["Allow", "Don’t Allow"], careful: true) { n, _ in answer(n == 0) }
	}
	public func webView(_ view: PacificWebView, signInTo host: String, realm: String, answer: @escaping ((name: String, password: String)?) -> Void) {
		view.ask("Sign in to \(host)", realm.isEmpty ? "" : "“\(realm)”", ["Sign In", "Cancel"], fields: [.init(hint: "User Name"), .init(hint: "Password", secret: true)]) { n, t in answer(n == 0 ? (t[0], t[1]) : nil) }
	}
	public func webView(_ view: PacificWebView, distrusts url: URL?, text: String, answer: @escaping (Bool) -> Void) {
		view.ask("This connection is not private", "“\(url?.host ?? "")” can’t show who it is, so somebody may be reading along. \(text)", ["Go Back", "Visit Website"], careful: false) { n, _ in answer(n == 1) }
	}
	public func webView(_ view: PacificWebView, download: WebDownload) {}
	public func webView(_ view: PacificWebView, fillsScreen: Bool) { if let w = view.window, w.styleMask.contains(.resizable), w._isFull != fillsScreen { w.toggleFullScreen(nil) } }
	public func webView(_ view: PacificWebView, found count: Int, current: Int) {}
	public func webView(_ view: PacificWebView, received name: String, value: Any, from site: String) {}
	public func webViewHangs(_ view: PacificWebView, end: @escaping (Bool) -> Void) {
		view.ask("This page doesn’t respond", "You can wait for it, or stop it.", ["Wait", "Stop Page"]) { n, _ in end(n == 1) }
	}
}
extension NSWindow { public var _isFull: Bool { _handle.map { pk_window_state($0) & UInt32(PK_FULL) != 0 } ?? false } }
