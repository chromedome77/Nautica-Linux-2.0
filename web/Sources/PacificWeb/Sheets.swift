// Questions over the window that a page is in. They don't hold up anything else, not even the other pages.
import AppKit

public struct WebField {
	public var hint = "", text = "", secret = false
	public init(hint: String = "", text: String = "", secret: Bool = false) { self.hint = hint; self.text = text; self.secret = secret }
}
@MainActor private final class Page: NSView { override var isFlipped: Bool { true } }
@MainActor private final class Question: NSObject {
	let window: NSWindow, fields: [NSTextField], done: (Int, [String]) -> Void
	private weak var over: NSWindow?
	private static var open: Set<Question> = []
	init(_ over: NSWindow, _ title: String, _ words: String, _ buttons: [String], _ ask: [WebField], careful: Bool, _ done: @escaping (Int, [String]) -> Void) {
		let wide: CGFloat = 300, page = Page(frame: .zero), inner = wide - 40
		var y: CGFloat = 20
		func say(_ s: String, _ f: NSFont, _ c: NSColor) {
			if s.isEmpty { return }
			let t = NSTextField(wrappingLabelWithString: s), h = min(260, ceil(NSAttributedString(string: s, attributes: [.font: f]).boundingRect(with: NSSize(width: inner, height: 4000), options: .usesLineFragmentOrigin).height) + 2)
			t.font = f; t.textColor = c; t.alignment = .center; t.frame = NSRect(x: 20, y: y, width: inner, height: h)
			page.addSubview(t); y += h + 8
		}
		say(title, .boldSystemFont(ofSize: 13), .labelColor); say(words, .systemFont(ofSize: 11), .labelColor)
		fields = ask.map { a in
			let f = a.secret ? NSSecureTextField(frame: .zero) : NSTextField(frame: .zero)
			f.placeholderString = a.hint; f.stringValue = a.text; f.frame = NSRect(x: 20, y: y + 2, width: inner, height: 26)
			page.addSubview(f); y += 34
			return f
		}
		y += 6
		window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
		self.over = over; self.done = done
		super.init()
		let views = buttons.enumerated().map { n, t in
			let b = NSButton(title: t, target: self, action: Selector { [weak self] in self?.end(n) })
			if n == 0, !careful { b.keyEquivalent = "\r" }
			return b
		}
		if views.count == 2 { // side by side, the first on the right
			let each = (inner - 8) / 2
			for (n, b) in views.enumerated() { b.frame = NSRect(x: n == 0 ? 20 + each + 8 : 20, y: y, width: each, height: 28); page.addSubview(b) }
			y += 28
		} else { for b in views { b.frame = NSRect(x: 20, y: y, width: inner, height: 28); page.addSubview(b); y += 34 }; y -= 6 }
		for f in fields { f.target = self; f.action = Selector { [weak self] in self?.end(0) } }
		window.contentView = page; window.setContentSize(NSSize(width: wide, height: y + 20)); window._mayClose = false
		window._keys = { [weak self] e in
			if e.characters == "\u{1b}" { self?.end(buttons.count - 1); return true }
			if e.characters == "\r", !careful { self?.end(0); return true }
			return false
		}
		Question.open.insert(self)
		over.beginSheet(window)
		if let f = fields.first { DispatchQueue.main.async { [weak self] in self?.window._focus(f) } }
	}
	func end(_ n: Int) {
		guard Question.open.remove(self) != nil else { return }
		let given = fields.map(\.stringValue)
		window._mayClose = true
		if let over { over.endSheet(window) } else { window.close() }
		done(n, given)
	}
}
extension PacificWebView {
	/// Asks in a sheet over the page's window. done gets the number of the button and what is in the fields. The last button is also Escape.
	/// careful: Return does nothing, so that nobody agrees by accident.
	public func ask(_ title: String, _ words: String, _ buttons: [String], fields: [WebField] = [], careful: Bool = false, done: @escaping (Int, [String]) -> Void) {
		guard let w = window ?? NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first, w._handle != nil else { done(buttons.count - 1, fields.map(\.text)); return }
		_ = Question(w, title, words, buttons, fields, careful: careful, done)
	}
	/// A plain page that says what went wrong.
	public func showProblem(_ title: String, _ words: String) {
		func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;") }
		load(html: "<!DOCTYPE html><meta name=color-scheme content='light dark'><title>\(safe(title))</title><style>body{font:15px/1.5 Inter,system-ui,sans-serif;display:grid;place-content:center;height:90vh;margin:0;text-align:center;color:GrayText}h1{font-size:24px;font-weight:600;margin:0 0 6px;color:CanvasText}p{margin:0;max-width:34em}</style><h1>\(safe(title))</h1><p>\(safe(words))</p>", base: url)
	}
}
/// A window for a page that a page has opened, in programs that have no place of their own for it.
@MainActor final class WebPopUp: NSObject, NSWindowDelegate, PacificWebViewDelegate {
	private static var all: Set<WebPopUp> = []
	let window: NSWindow, view: PacificWebView
	private init(_ v: PacificWebView, _ s: NSSize?) {
		view = v
		window = NSWindow(contentRect: NSRect(origin: .zero, size: s ?? NSSize(width: 900, height: 640)), styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
		super.init()
		window.delegate = self; view.delegate = self; window.contentView = view
		window.makeKeyAndOrderFront(nil)
	}
	static func show(_ v: PacificWebView, _ s: NSSize?) { all.insert(WebPopUp(v, s)) }
	func webViewDidChange(_ v: PacificWebView) { window.title = v.title.isEmpty ? v.url?.host ?? "" : v.title }
	func windowWillClose(_ n: Notification) { WebPopUp.all.remove(self) }
}
