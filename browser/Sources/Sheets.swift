// Questions with more than a text field: where a bookmark goes, and what a website may do.
import AppKit
import PacificWeb

@MainActor final class Sheet: NSObject {
	private static var open: Set<Sheet> = []
	let window: NSWindow
	private weak var over: NSWindow?
	private var done: ((Int) -> Void)?
	private init(_ over: NSWindow) { self.over = over; window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false) }
	static func show(over: NSWindow, _ title: String, _ words: String, _ rows: [(String, NSView)], _ buttons: [String], careful: Bool = false, _ done: @escaping (Int) -> Void) {
		let s = Sheet(over), page = Flipped(frame: .zero), wide: CGFloat = 400, small = NSFont.systemFont(ofSize: 11), usual = NSFont.systemFont(ofSize: 13)
		var y: CGFloat = 20
		func label(_ t: String, _ f: NSFont, _ r: NSRect, _ a: NSTextAlignment = .left) { let l = NSTextField(wrappingLabelWithString: t); l.font = f; l.alignment = a; l.frame = r; page.addSubview(l) }
		label(title, .boldSystemFont(ofSize: 13), NSRect(x: 20, y: y, width: wide - 40, height: 18)); y += 24
		if !words.isEmpty { let h = ceil(NSAttributedString(string: words, attributes: [.font: small]).boundingRect(with: NSSize(width: wide - 40, height: 1000), options: .usesLineFragmentOrigin).height) + 2; label(words, small, NSRect(x: 20, y: y, width: wide - 40, height: h)); y += h + 10 }
		let left = rows.map { usual._width($0.0) }.max() ?? 0
		for (n, v) in rows { label(n, usual, NSRect(x: 20, y: y + 5, width: left + 4, height: 18), .right); v.frame = NSRect(x: 20 + left + 12, y: y, width: wide - 52 - left, height: 28); page.addSubview(v); y += 36 }
		y += 8
		var x = wide - 20
		for (n, t) in buttons.enumerated() {
			let b = NSButton(title: t, target: s, action: Selector { [weak s] in s?.end(n) }), w = max(80, usual._width(t) + 28)
			if n == 0, !careful { b.keyEquivalent = "\r" }
			x -= w; b.frame = NSRect(x: x, y: y, width: w, height: 28); x -= 8; page.addSubview(b)
		}
		s.done = done
		s.window.contentView = page; s.window.setContentSize(NSSize(width: wide, height: y + 48)); s.window._mayClose = false
		s.window._keys = { [weak s] e in
			if e.characters == "\u{1b}" { s?.end(buttons.count - 1); return true }
			if e.characters == "\r", !careful { s?.end(0); return true }
			return false
		}
		open.insert(s)
		over.beginSheet(s.window)
		if let f = rows.first(where: { $0.1 is NSTextField })?.1 { DispatchQueue.main.async { s.window._focus(f); DispatchQueue.main.async { _ = s.window._edit("select all") } } }
	}
	private func end(_ n: Int) {
		guard Sheet.open.remove(self) != nil else { return }
		window._mayClose = true
		if let over { over.endSheet(window) } else { window.close() }
		done?(n); done = nil
	}
}
@MainActor enum Ask {
	static func name(over w: NSWindow, _ title: String, _ text: String, _ button: String, _ done: @escaping (String) -> Void) {
		let f = NSTextField(frame: .zero); f.stringValue = text; f.placeholderString = "Name"
		Sheet.show(over: w, title, "", [("Name:", f)], [button, "Cancel"]) { n in let t = f.stringValue.trimmingCharacters(in: .whitespaces); if n == 0, !t.isEmpty { done(t) } }
	}
}
/// Adds a bookmark, or changes one.
@MainActor final class MarkSheet {
	private let w: BrowserWindow, title: String, url: String, old: Mark?
	private static var last = Store.favorites
	init(_ w: BrowserWindow, _ t: String, _ u: String, _ m: Mark? = nil) { self.w = w; title = t; url = u; old = m }
	func show() {
		let s = Store.shared, name = NSTextField(frame: .zero), address = NSTextField(frame: .zero), place = NSPopUpButton(frame: .zero), folders = s.folders
		name.stringValue = title; address.stringValue = url
		place.addItems(withTitles: folders.map { String(repeating: "    ", count: $0.1) + $0.0.title })
		let wanted = old?.parent ?? MarkSheet.last
		place.selectItem(at: folders.firstIndex { $0.0.id == wanted } ?? 0)
		let old = old, url = url
		Sheet.show(over: w.window, old == nil ? "Add this page to:" : "Edit Bookmark", "", [("Folder:", place), ("Name:", name)] + (old == nil ? [] : [("Address:", address)]), [old == nil ? "Add" : "Done", "Cancel"]) { n in
			guard n == 0, let f = folders[safe: place.indexOfSelectedItem]?.0.id else { return }
			let t = name.stringValue.trimmingCharacters(in: .whitespaces)
			if let old { s.rename(old.id, t.isEmpty ? old.title : t, address.stringValue); if f != old.parent { s.move(old.id, to: f) } } else { MarkSheet.last = f; s.add(t.isEmpty ? url : t, url, to: f) }
		}
	}
}
/// What one website may do.
@MainActor final class SiteSheet {
	private let w: BrowserWindow?, over: NSWindow, host: String
	init(_ w: BrowserWindow, _ h: String) { self.w = w; over = w.window; host = h }
	init(over: NSWindow, _ h: String) { w = nil; self.over = over; host = h }
	static let zooms = [0.5, 0.67, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3]
	func show(_ changed: @escaping () -> Void = {}) {
		var s = Store.shared.site(host)
		func pick(_ names: [String], _ n: Int) -> NSPopUpButton { let p = NSPopUpButton(frame: .zero); p.addItems(withTitles: names); p.selectItem(at: n); return p }
		let answers = [0, 1, -1]
		let z = pick(SiteSheet.zooms.map { "\(Int(($0 * 100).rounded())) %" }, SiteSheet.zooms.indices.min { abs(SiteSheet.zooms[$0] - s.zoom) < abs(SiteSheet.zooms[$1] - s.zoom) } ?? 4)
		let c = pick(["Ask", "Allow", "Deny"], answers.firstIndex(of: s.camera) ?? 0), m = pick(["Ask", "Allow", "Deny"], answers.firstIndex(of: s.microphone) ?? 0)
		let p = pick(["Block and Notify", "Allow", "Block"], answers.firstIndex(of: s.popups) ?? 0)
		let host = host, w = w, over = over
		Sheet.show(over: over, "When visiting “\(short(host))”", "", [("Page Zoom:", z), ("Camera:", c), ("Microphone:", m), ("Pop-up Windows:", p)], ["Done", "Remove Website Data…", "Cancel"]) { n in
			if n == 1 { Sheet.show(over: over, "Remove what “\(short(host))” has stored?", "Its cookies are removed, and you will be signed out there.", [], ["Remove", "Cancel"], careful: true) { k in if k == 0 { WebSpace.standard.clear(.cookies, site: host) { w?.current?.reload() } } } }
			if n != 0 { return }
			s.zoom = SiteSheet.zooms[max(0, z.indexOfSelectedItem)]; s.camera = answers[max(0, c.indexOfSelectedItem)]; s.microphone = answers[max(0, m.indexOfSelectedItem)]; s.popups = answers[max(0, p.indexOfSelectedItem)]
			Store.shared.keep(s, host)
			for t in BrowserWindow.all.flatMap(\.tabs) where t.url?.host == host { t.view?.zoom = CGFloat(s.zoom) }
			changed()
		}
	}
}
