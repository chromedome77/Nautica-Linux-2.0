// What a tab shows when it is not a page of the web: the start page, what went wrong, and all tabs at once.
import AppKit

@MainActor final class StartPage: Flipped {
	unowned let owner: BrowserWindow
	private let scroll = NSScrollView(frame: .zero), page: Tiles
	init(_ w: BrowserWindow) { owner = w; page = Tiles(w); super.init(frame: .zero); scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.documentView = page; addSubview(scroll) }
	required init?(coder: NSCoder) { return nil }
	func fill() { page.fill(); needsLayout = true }
	override func layout() { scroll.frame = bounds; page.fit(scroll.contentSize) }
	override func draw(_ r: NSRect) { NSGraphicsContext.current?.cgContext._fill(bounds, NSApp._isDark ? NSColor(0x1f1f21) : NSColor(0xf5f5f7)) }

	@MainActor final class Tiles: Flipped {
		private struct Tile { let rect: NSRect, title: String, host: String, sub: String, act: (Bool) -> Void, mark: Mark?, wide: Bool }
		unowned let owner: BrowserWindow
		private var heads: [(String, CGFloat)] = [], tiles: [Tile] = [], over = -1, down = -1, high: CGFloat = 0, all = false
		private var favorites: [Mark] = [], often: [Page] = [], reading: [Mark] = [], blocked = 0, room: CGFloat = 0, note: (String, String, CGFloat)?, box: NSRect?
		init(_ w: BrowserWindow) { owner = w; super.init(frame: .zero) }
		required init?(coder: NSCoder) { return nil }
		func fill() {
			let s = Store.shared
			favorites = s.marks(in: Store.favorites).filter { !$0.isFolder }; often = owner.isPrivate ? [] : s.frequent(12); reading = s.marks(in: Store.reading).filter { !$0.seen }
			blocked = Int(s["blocked total"] ?? "0") ?? 0
			place()
		}
		func fit(_ s: NSSize) { if room != s.width { room = s.width; place() }; let f = NSSize(width: s.width, height: max(s.height, high)); if frame.size != f { frame.size = f } }
		private func place() {
			heads = []; tiles = []; note = nil; box = nil
			let wide = min(room - 48, 780), columns = max(2, Int(wide / 108)), step = wide / CGFloat(columns), left = (room - wide) / 2
			var y: CGFloat = 44
			if owner.isPrivate { note = ("Private Browsing", "Pages that you visit here are not remembered: no history, no cookies, no suggestions.", y); y += 92 }
			func grid(_ name: String, _ list: [(String, String, String, Mark?)], rows: Int) {
				if list.isEmpty { return }
				heads.append((name, y)); y += 38
				for (n, t) in list.prefix(columns * rows).enumerated() {
					if n > 0, n % columns == 0 { y += 112 }
					tiles.append(Tile(rect: NSRect(x: left + CGFloat(n % columns) * step, y: y, width: step, height: 104), title: t.0, host: t.2, sub: "", act: { [weak self] b in self?.owner.visit(t.1, behind: b) }, mark: t.3, wide: false))
				}
				y += 128
			}
			grid("Favorites", favorites.map { ($0.title, $0.url, URL(string: $0.url)?.host ?? "", $0) }, rows: 3)
			grid("Frequently Visited", often.map { (siteName($0.host, $0.title), $0.url, $0.host, nil) }, rows: 1)
			if !owner.isPrivate { heads.append(("Privacy Report", y)); y += 36; box = NSRect(x: left + 4, y: y, width: wide - 8, height: 58); y += 86 }
			if !reading.isEmpty {
				heads.append(("Reading List", y)); y += 36
				let per = max(1, Int(wide / 250)), w = wide / CGFloat(per)
				for (n, m) in reading.prefix(per * 2).enumerated() { if n > 0, n % per == 0 { y += 78 }; tiles.append(Tile(rect: NSRect(x: left + CGFloat(n % per) * w + 4, y: y, width: w - 8, height: 70), title: m.title, host: URL(string: m.url)?.host ?? "", sub: m.preview.isEmpty ? short(URL(string: m.url)?.host ?? "") : m.preview, act: { [weak self] b in self?.owner.visit(m.url, behind: b) }, mark: m, wide: true)) }
				y += 96
			}
			if favorites.isEmpty, often.isEmpty, !owner.isPrivate { note = ("Start Page", "Your favorites and the sites that you visit often will be here. Press ⌘D on a page to keep it.", 30); let d: CGFloat = 80; heads = heads.map { ($0.0, $0.1 + d) }; box = box?.offsetBy(dx: 0, dy: d); tiles = tiles.map { Tile(rect: $0.rect.offsetBy(dx: 0, dy: d), title: $0.title, host: $0.host, sub: $0.sub, act: $0.act, mark: $0.mark, wide: $0.wide) }; y += d }
			high = y + 20; needsDisplay = true
		}
		override func draw(_ r: NSRect) {
			guard let c = NSGraphicsContext.current?.cgContext else { return }
			let dark = NSApp._isDark, card = dark ? NSColor(0x2e2e31) : NSColor(0xffffff), left = (room - min(room - 48, 780)) / 2
			if let n = note { c.line(n.0, .systemFont(ofSize: 22, weight: .semibold), .labelColor, x: room / 2, middle: n.2 + 14, align: .center); c.line(n.1, .systemFont(ofSize: 13), .secondaryLabelColor, x: room / 2, middle: n.2 + 44, width: room - 40, align: .center) }
			for (t, y) in heads { c.line(t, .systemFont(ofSize: 17, weight: .semibold), .labelColor, x: left + 6, middle: y + 12) }
			if let b = box {
				c._fill(b, card, radius: 14); c.symbol("shield.lefthalf.filled", in: NSRect(x: b.minX + 14, y: b.midY - 12, width: 24, height: 24), size: 22, .labelColor)
				c.line(blocked == 0 ? "No trackers have been kept away yet." : "\(blocked) \(blocked == 1 ? "request of a tracker has" : "requests of trackers have") been kept away from you.", .systemFont(ofSize: 13), .labelColor, x: b.minX + 52, middle: b.midY, width: b.width - 66)
			}
			for (n, t) in tiles.enumerated() {
				let icon = Tab.icon(t.host)
				if t.wide {
					c._fill(t.rect, card, radius: 14); if n == over { c._fill(t.rect, NSColor.labelColor.withAlphaComponent(0.05), radius: 14) }
					drawIcon(c, icon, short(t.host), NSRect(x: t.rect.minX + 14, y: t.rect.midY - 14, width: 28, height: 28), radius: 6)
					c.line(t.title, .systemFont(ofSize: 13, weight: .medium), .labelColor, x: t.rect.minX + 54, middle: t.rect.midY - 9, width: t.rect.width - 66); c.line(t.sub, .systemFont(ofSize: 11), .secondaryLabelColor, x: t.rect.minX + 54, middle: t.rect.midY + 10, width: t.rect.width - 66)
					continue
				}
				let b = NSRect(x: t.rect.midX - 32, y: t.rect.minY + 2, width: 64, height: 64)
				c._fill(b.offsetBy(dx: 0, dy: 1).insetBy(dx: -0.5, dy: -0.5), NSColor(0, dark ? 0.2 : 0.07), radius: 15.5)
				c._fill(b, card, radius: 15)
				if let icon { c.picture(icon, in: b.insetBy(dx: 16, dy: 16), radius: 5) } else { drawIcon(c, nil, short(t.host), b, radius: 15) }
				if n == over || n == down { c._fill(b, NSColor(0, n == down ? 0.18 : 0.06), radius: 15) }
				c.line(t.title, .systemFont(ofSize: 12), .labelColor, x: t.rect.midX, middle: t.rect.minY + 82, width: t.rect.width - 8, align: .center)
			}
		}
		private func at(_ e: NSEvent) -> Int { let p = convert(e.locationInWindow, from: nil); return tiles.firstIndex { $0.rect.contains(p) } ?? -1 }
		override func mouseMoved(with e: NSEvent) { let n = at(e); if n != over { over = n; needsDisplay = true } }
		override func mouseExited(with e: NSEvent) { over = -1; needsDisplay = true; window?._help(nil) }
		override func mouseDown(with e: NSEvent) { down = at(e); needsDisplay = true; owner.address.end(keyboard: false) }
		override func mouseUp(with e: NSEvent) { let n = down; down = -1; needsDisplay = true; if n >= 0, n == at(e) { tiles[n].act(e.modifierFlags.contains(.command)) } }
		override func rightMouseDown(with e: NSEvent) { let n = at(e), p = convert(e.locationInWindow, from: nil); if n >= 0, let m = tiles[n].mark { MenuMaker.make { Menus.forMark($0, m, owner) }._popUp(under: NSRect(x: p.x, y: p.y, width: 1, height: 1), of: self) } }
	}
}

/// "YouTube" for www.youtube.com: the site's own spelling, if its title has it.
func siteName(_ host: String, _ title: String) -> String {
	let parts = short(host).split(separator: ".").map(String.init), second = parts.count > 2 && parts[parts.count - 2].count < 4 ? parts.count - 3 : parts.count - 2 // example.co.uk
	guard parts.count > 1, second >= 0 else { return host }
	let name = parts[second]
	if let r = title.range(of: name, options: .caseInsensitive), title[r].contains(where: \.isUppercase) { return String(title[r]) }
	return name.prefix(1).uppercased() + name.dropFirst()
}

@MainActor final class ProblemView: Flipped {
	private var p: Problem?, button: Push?
	func show(_ n: Problem, _ t: Tab) {
		button?.removeFromSuperview(); button = nil
		p = n
		if let b = n.button, let act = n.act { button = Push(b) { [weak t] in if let t { act(t) } }; addSubview(button!) }
		needsLayout = true; needsDisplay = true
	}
	private var text: (NSAttributedString, CGFloat) {
		let f = NSFont.systemFont(ofSize: 13), k = NSMutableParagraphStyle(); k.alignment = .center
		let s = NSAttributedString(string: p?.text ?? "", attributes: [.font: f, .foregroundColor: NSColor.secondaryLabelColor, .paragraphStyle: k])
		return (s, ceil(s.boundingRect(with: NSSize(width: min(460, frame.width - 40), height: 1000), options: .usesLineFragmentOrigin).height))
	}
	override func layout() { let y = frame.height * 0.38 + 24 + text.1 + 22; if let b = button { b.frame = NSRect(x: (frame.width - b.wanted) / 2, y: y, width: b.wanted, height: 28) } }
	override func draw(_ r: NSRect) {
		guard let c = NSGraphicsContext.current?.cgContext, let p else { return }
		c._fill(bounds, NSApp._isDark ? NSColor(0x1f1f21) : NSColor(0xf5f5f7))
		let y = frame.height * 0.38, w = min(460, frame.width - 40), (s, h) = text
		c.line(p.title, .systemFont(ofSize: 20, weight: .semibold), .secondaryLabelColor, x: frame.width / 2, middle: y, width: frame.width - 30, align: .center)
		s.draw(in: NSRect(x: (frame.width - w) / 2, y: y + 24, width: w, height: h + 4))
	}
}

/// All tabs as small pictures.
@MainActor final class Overview: Flipped {
	unowned let owner: BrowserWindow
	private let scroll = NSScrollView(frame: .zero), page: Cards
	init(_ w: BrowserWindow) { owner = w; page = Cards(w); super.init(frame: .zero); scroll.hasVerticalScroller = true; scroll.drawsBackground = false; scroll.documentView = page; addSubview(scroll) }
	required init?(coder: NSCoder) { return nil }
	override func layout() { scroll.frame = bounds; page.fit(scroll.contentSize) }
	override func draw(_ r: NSRect) { NSGraphicsContext.current?.cgContext._fill(bounds, NSApp._isDark ? NSColor(0x1f1f21) : NSColor(0xe9e9ec)) }
	@MainActor final class Cards: Flipped {
		unowned let owner: BrowserWindow
		private static var pictures: [ObjectIdentifier: NSImage] = [:]
		private var over = -1, onClose = false, room = NSSize.zero
		init(_ w: BrowserWindow) {
			owner = w
			super.init(frame: .zero)
			let there = Set(BrowserWindow.all.flatMap(\.tabs).map { ObjectIdentifier($0) })
			Cards.pictures = Cards.pictures.filter { there.contains($0.key) }
			for t in w.tabs { t.view?.picture(width: 640) { [weak self, weak t] i in if let i, let t { Cards.pictures[ObjectIdentifier(t)] = NSImage(cgImage: i, size: NSSize(width: i.width, height: i.height)); self?.needsDisplay = true } } }
		}
		required init?(coder: NSCoder) { return nil }
		private var columns: Int { max(1, min(owner.tabs.count, max(1, Int(room.width / 270)))) }
		private func rect(_ n: Int) -> NSRect { let k = columns, w = min(340, (room.width - 40) / CGFloat(k)), h = w * 0.66 + 34, left = (room.width - w * CGFloat(k)) / 2; return NSRect(x: left + CGFloat(n % k) * w + 10, y: 20 + CGFloat(n / k) * h, width: w - 20, height: h - 14) }
		func fit(_ s: NSSize) { room = s; let f = NSSize(width: s.width, height: max(s.height, owner.tabs.isEmpty ? 0 : rect(owner.tabs.count - 1).maxY + 20)); if frame.size != f { frame.size = f }; needsDisplay = true }
		private func cross(_ r: NSRect) -> NSRect { NSRect(x: r.minX + 6, y: r.minY + 6, width: 20, height: 20) }
		override func draw(_ r: NSRect) {
			guard let c = NSGraphicsContext.current?.cgContext else { return }
			for (n, t) in owner.tabs.enumerated() {
				let p = rect(n), shot = NSRect(x: p.minX, y: p.minY, width: p.width, height: p.height - 26), on = t === owner.current
				c._fill(shot.insetBy(dx: -1, dy: -1).offsetBy(dx: 0, dy: 1.5), NSColor(0, 0.16), radius: 12)
				if on { c._fill(shot.insetBy(dx: -3, dy: -3), .controlAccentColor, radius: 13) }
				c._fill(shot, .controlBackgroundColor, radius: 10)
				if let i = Cards.pictures[ObjectIdentifier(t)] {
					c.saveGState(); c.addPath(CGPath(roundedRect: shot, cornerWidth: 10, cornerHeight: 10, transform: nil)); c.clip()
					let k = max(shot.width / max(1, i.size.width), shot.height / max(1, i.size.height)), wide = i.size.width * k
					i._draw(NSRect(x: shot.midX - wide / 2, y: shot.minY, width: wide, height: i.size.height * k), nil); c.restoreGState()
				} else if t.isEmpty { c.symbol("star.fill", in: shot, size: 34, .tertiaryLabelColor) } else { drawIcon(c, t.icon, t.label, NSRect(x: shot.midX - 20, y: shot.midY - 20, width: 40, height: 40), radius: 9) }
				let f = NSFont.systemFont(ofSize: 12, weight: on ? .semibold : .regular), w = min(p.width - 30, f._width(t.title)), x = p.midX - (w + 20) / 2
				drawIcon(c, t.icon, t.label, NSRect(x: x, y: p.maxY - 19, width: 15, height: 15)); c.line(t.title, f, .labelColor, x: x + 20, middle: p.maxY - 11.5, width: w)
				if n == over { let k = cross(shot); c._fill(k, NSColor(0, onClose ? 0.75 : 0.5), radius: 10); c.symbol("xmark", in: k, size: 10, NSColor(0xffffff)) }
			}
		}
		private func at(_ p: CGPoint) -> Int { owner.tabs.indices.first { rect($0).contains(p) } ?? -1 }
		override func mouseMoved(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil), n = at(p), x = n >= 0 && cross(rect(n)).contains(p); if n != over || x != onClose { over = n; onClose = x; needsDisplay = true } }
		override func mouseExited(with e: NSEvent) { over = -1; needsDisplay = true; window?._help(nil) }
		override func mouseUp(with e: NSEvent) { let p = convert(e.locationInWindow, from: nil), n = at(p); if n < 0 { owner.endOverview() } else if cross(rect(n)).contains(p) { owner.tabs[n].close(); over = -1; fit(room) } else { owner.select(owner.tabs[n]) } }
	}
}
