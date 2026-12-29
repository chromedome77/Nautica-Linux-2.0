// What was open when the browser ended, so that it is there again the next time.
import AppKit
import PacificWeb

@MainActor enum Session {
	private static var waits = false, held = Date.distantPast, before: (time: Date, all: [[String: Any]]) = (.distantPast, [])
	/// The windows that were closed while others stayed open, newest last.
	static var closed: [[String: Any]] = []

	private static func of(_ w: BrowserWindow) -> [String: Any]? {
		let tabs = w.tabs.compactMap { t in t.url.map { ["url": $0.absoluteString, "title": t.name.isEmpty ? t.title : t.name, "pinned": t.isPinned] as [String: Any] } }
		if w.isPrivate || w.isPopUp || tabs.isEmpty { return nil }
		return ["tabs": tabs, "at": w.tabs.filter { $0.url != nil }.firstIndex { $0 === w.current } ?? 0]
	}
	/// Something has changed. It is written once, when it is quiet.
	static func later() {
		if waits { return }
		waits = true
		DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { waits = false; save() }
	}
	static func save() { Tab.writeCount(); if Date() >= held { write(now) } }
	/// The window in front is the last one, so it is in front again afterwards.
	private static var now: [[String: Any]] { BrowserWindow.all.sorted { $0.used < $1.used }.compactMap(of) }
	private static func write(_ all: [[String: Any]]) {
		// Without a window there is nothing new to say: the last one stays what it was.
		if !all.isEmpty, let d = try? JSONSerialization.data(withJSONObject: all) { Store.shared["session"] = String(decoding: d, as: UTF8.self) }
	}
	/// Its tabs end one after another now, and that is not what should come back.
	static func windowCloses(_ w: BrowserWindow) {
		guard let one = of(w) else { return }
		// ⌘Q of the desktop closes every window, one right after the other. Then all of them come back, as they were before the first one.
		if Date().timeIntervalSince(before.time) > 2 { before = (Date(), now) }
		write(before.all)
		w.leaves = Date()
		if BrowserWindow.all.contains(where: { $0.leaves.timeIntervalSinceNow < -2 && of($0) != nil }) { closed.append(one); if closed.count > 10 { closed.removeFirst() } } else { held = Date().addingTimeInterval(4) }
	}
	private static func open(_ d: [String: Any]) { if let tabs = d["tabs"] as? [[String: Any]], !tabs.isEmpty { BrowserWindow().restore(tabs, (d["at"] as? NSNumber)?.intValue ?? 0) } }
	static var last: [[String: Any]] { (Store.shared["session"]?.data(using: .utf8)).flatMap { try? JSONSerialization.jsonObject(with: $0) } as? [[String: Any]] ?? [] }
	/// Whether there was something to bring back.
	static func restore(_ list: [[String: Any]]) -> Bool { for d in list { open(d) }; return !BrowserWindow.all.isEmpty }
	static func reopenWindow() { if let d = closed.popLast() { open(d) } }
}
