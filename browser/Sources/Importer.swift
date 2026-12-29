// Bookmarks and history of other browsers on this computer, and files with bookmarks or passwords.
import AppKit
import PacificWeb

@MainActor enum Importer {
	struct Source { let name: String, folder: URL, isFirefox: Bool }
	/// Profiles that are there now.
	static var sources: [Source] {
		let home = NSHomeDirectory(), f = FileManager.default
		var all: [Source] = []
		for (name, path) in [("the Earlier Pacific Browser", home + "/.local/share/pacific-browser-chromium"), ("Chromium", home + "/.config/chromium"), ("Google Chrome", home + "/.config/google-chrome"), ("Brave", home + "/.config/BraveSoftware/Brave-Browser"), ("Microsoft Edge", home + "/.config/microsoft-edge"), ("Vivaldi", home + "/.config/vivaldi")] {
			let p = path + "/Default"
			if f.fileExists(atPath: p + "/History") || f.fileExists(atPath: p + "/Bookmarks") { all.append(Source(name: name, folder: URL(fileURLWithPath: p), isFirefox: false)) }
		}
		for base in [home + "/.mozilla/firefox", home + "/.config/mozilla/firefox"] {
			let profiles = ((try? f.contentsOfDirectory(atPath: base)) ?? []).map { base + "/" + $0 + "/places.sqlite" }.filter { f.fileExists(atPath: $0) }
			// The one that was used last.
			func time(_ p: String) -> Date { (try? f.attributesOfItem(atPath: p))?[.modificationDate] as? Date ?? .distantPast }
			if let p = profiles.max(by: { time($0) < time($1) }) { all.append(Source(name: "Firefox", folder: URL(fileURLWithPath: p).deletingLastPathComponent(), isFirefox: true)); break }
		}
		return all
	}
	struct Found { var favorites: [Node] = [], other: [Node] = [], pages: [(url: String, title: String, visits: Int, last: Double)] = [] }
	indirect enum Node { case page(String, String), folder(String, [Node]) }

	/// Reads copies of its files, so the other browser may be open. Nothing of it is changed.
	nonisolated private static func read(_ s: Source) -> Found {
		var out = Found()
		let f = FileManager.default, temp = f.temporaryDirectory.appendingPathComponent("import-" + UUID().uuidString)
		try? f.createDirectory(at: temp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		defer { try? f.removeItem(at: temp) }
		func copy(_ name: String) -> String? {
			for more in ["", "-wal"] { try? f.copyItem(at: s.folder.appendingPathComponent(name + more), to: temp.appendingPathComponent(name + more)) }
			let p = temp.appendingPathComponent(name).path
			return f.fileExists(atPath: p) ? p : nil
		}
		if s.isFirefox {
			guard let p = copy("places.sqlite"), let db = Database(p) else { return out }
			out.pages = db.rows("SELECT url, coalesce(title, ''), visit_count, last_visit_date / 1000000.0 FROM moz_places WHERE visit_count > 0 AND hidden = 0 AND url LIKE 'http%' ORDER BY last_visit_date DESC LIMIT 5000") { ($0.text(0), $0.text(1), $0.int(2), $0.double(3)) }
			func below(_ id: Int, _ depth: Int) -> [Node] {
				depth > 12 ? [] : db.rows("SELECT b.id, b.type, coalesce(b.title, ''), coalesce(p.url, '') FROM moz_bookmarks b LEFT JOIN moz_places p ON p.id = b.fk WHERE b.parent = ? ORDER BY b.position", id) { ($0.int(0), $0.int(1), $0.text(2), $0.text(3)) }
					.compactMap { (i, kind, title, url) in kind == 2 ? .folder(title, below(i, depth + 1)) : url.hasPrefix("http") ? .page(title, url) : nil }
			}
			func root(_ guid: String) -> [Node] { db.rows("SELECT id FROM moz_bookmarks WHERE guid = ?", guid) { $0.int(0) }.first.map { below($0, 0) } ?? [] }
			out.favorites = root("toolbar_____"); out.other = root("menu________") + root("unfiled_____")
			return out
		}
		if let p = copy("History"), let db = Database(p) { // its clock counts from 1601
			out.pages = db.rows("SELECT url, title, visit_count, last_visit_time / 1000000.0 - 11644473600.0 FROM urls WHERE visit_count > 0 AND hidden = 0 AND url LIKE 'http%' ORDER BY last_visit_time DESC LIMIT 5000") { ($0.text(0), $0.text(1), $0.int(2), $0.double(3)) }
		}
		if let d = try? Data(contentsOf: s.folder.appendingPathComponent("Bookmarks")), let roots = ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["roots"] as? [String: Any] {
			func nodes(_ a: Any?, _ depth: Int = 0) -> [Node] {
				depth > 12 ? [] : ((a as? [String: Any])?["children"] as? [[String: Any]] ?? []).compactMap { c in
					let name = c["name"] as? String ?? ""
					if c["type"] as? String == "folder" { return .folder(name, nodes(c, depth + 1)) }
					return (c["url"] as? String).flatMap { $0.hasPrefix("http") ? .page(name, $0) : nil }
				}
			}
			out.favorites = nodes(roots["bookmark_bar"]); out.other = nodes(roots["other"]) + nodes(roots["synced"])
		}
		return out
	}
	/// What is there already isn't added twice. Returns how many bookmarks and pages are new.
	private static func add(_ f: Found) -> (Int, Int) {
		let s = Store.shared
		var marks = 0, pages = 0
		func put(_ all: [Node], _ folder: Int) {
			let there = s.marks(in: folder)
			for n in all {
				switch n {
				case .page(let t, let u): if !there.contains(where: { $0.url == u }) { s.add(t.isEmpty ? u : t, u, to: folder, quietly: true); marks += 1 }
				case .folder(let t, let more): if !more.isEmpty { put(more, there.first { $0.isFolder && $0.title == t }?.id ?? s.add(t.isEmpty ? "Folder" : t, "", to: folder, isFolder: true, quietly: true)) }
				}
			}
		}
		s.db.together {
			put(f.favorites, Store.favorites); put(f.other, Store.other)
			for p in f.pages where s.db.rows("SELECT 1 FROM pages WHERE url = ?", p.url, make: { $0.int(0) }).isEmpty {
				guard let host = webURL(p.url)?.host else { continue }
				let id = s.db.run("INSERT INTO pages(url, title, host, visits, last) VALUES (?, ?, ?, ?, ?)", p.url, p.title, host, p.visits, p.last)
				s.db.run("INSERT INTO visits(page, time) VALUES (?, ?)", id, p.last); pages += 1
			}
		}
		s.told(); NotificationCenter.default.post(name: Store.historyChanged, object: nil)
		return (marks, pages)
	}
	static func bring(_ s: Source, _ w: BrowserWindow?) {
		DispatchQueue.global(qos: .userInitiated).async {
			let f = read(s)
			DispatchQueue.main.async {
				let (marks, pages) = add(f)
				w?.say(marks + pages == 0 ? "There was nothing new to import." : "Imported \(marks) \(marks == 1 ? "bookmark" : "bookmarks") and \(pages) \(pages == 1 ? "page" : "pages") of the history.", "OK") {}
			}
		}
	}

	// ---- files
	static func choose(_ w: BrowserWindow?) {
		let p = NSOpenPanel(); p.title = "Import Bookmarks"; p.canChooseFiles = true; p.canChooseDirectories = false
		guard p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u) else { return }
		let (n, _) = add(html(String(decoding: d, as: UTF8.self)))
		w?.say(n == 0 ? "There were no new bookmarks in “\(u.lastPathComponent)”." : "Imported \(n) \(n == 1 ? "bookmark" : "bookmarks").", "OK") {}
	}
	/// The format that all browsers write: <DT><H3>Folder</H3><DL>…</DL> and <DT><A HREF="…">Name</A>.
	static func html(_ t: String) -> Found {
		func plain(_ s: String) -> String { var o = s; for (a, b) in [("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&amp;", "&")] { o = o.replacingOccurrences(of: a, with: b) }; return o }
		var stack: [(String, Bool, [Node])] = [("", false, [])], pending: (String, Bool)?, out = Found()
		guard let r = try? NSRegularExpression(pattern: "<H3([^>]*)>(.*?)</H3>|<A[^>]*HREF=\"([^\"]*)\"[^>]*>(.*?)</A>|<DL>|</DL>", options: [.caseInsensitive, .dotMatchesLineSeparators]) else { return out }
		let n = t as NSString
		for m in r.matches(in: t, range: NSRange(location: 0, length: n.length)) {
			func part(_ i: Int) -> String? { m.range(at: i).location == NSNotFound ? nil : n.substring(with: m.range(at: i)) }
			if let name = part(2) { pending = (plain(name), part(1)?.uppercased().contains("PERSONAL_TOOLBAR_FOLDER") == true) } else if let u = part(3) { let a = plain(u); if a.hasPrefix("http") { stack[stack.count - 1].2.append(.page(plain(part(4) ?? ""), a)) } } else if n.substring(with: m.range).hasPrefix("</") {
				if stack.count > 1 { let (name, bar, list) = stack.removeLast(); if bar { out.favorites += list } else if name.isEmpty { stack[stack.count - 1].2 += list } else { stack[stack.count - 1].2.append(.folder(name, list)) } }
			} else { stack.append((pending?.0 ?? "", pending?.1 ?? false, [])); pending = nil }
		}
		while stack.count > 1 { let l = stack.removeLast(); stack[stack.count - 1].2 += l.2 }
		out.other = stack[0].2
		return out
	}
	static func export(_ w: BrowserWindow?) {
		let p = NSSavePanel(); p.title = "Export Bookmarks"; p.nameFieldStringValue = "Bookmarks.html"
		guard p.runModal() == .OK, let u = p.url else { return }
		func safe(_ s: String) -> String { s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;").replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\"", with: "&quot;") }
		func list(_ id: Int, _ depth: Int) -> String {
			let pad = String(repeating: "    ", count: depth)
			return Store.shared.marks(in: id).map { k in k.isFolder ? "\(pad)<DT><H3>\(safe(k.title))</H3>\n\(pad)<DL><p>\n\(list(k.id, depth + 1))\(pad)</DL><p>\n" : "\(pad)<DT><A HREF=\"\(safe(k.url))\" ADD_DATE=\"\(Int(k.added))\">\(safe(k.title))</A>\n" }.joined()
		}
		let t = "<!DOCTYPE NETSCAPE-Bookmark-file-1>\n<META HTTP-EQUIV=\"Content-Type\" CONTENT=\"text/html; charset=UTF-8\">\n<TITLE>Bookmarks</TITLE>\n<H1>Bookmarks</H1>\n<DL><p>\n    <DT><H3 PERSONAL_TOOLBAR_FOLDER=\"true\">Favorites</H3>\n    <DL><p>\n\(list(Store.favorites, 2))    </DL><p>\n\(list(Store.other, 1))</DL><p>\n"
		do { try t.write(to: u, atomically: true, encoding: .utf8); w?.say("Saved “\(u.lastPathComponent)”.", "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) } } catch { w?.say("The bookmarks couldn’t be saved there.", "OK") {} }
	}
	/// As Chrome, Firefox and Safari export them: a first line with the names of the columns.
	static func csv(_ t: String) -> [[String: String]] {
		var rows: [[String]] = [], row: [String] = [], cell = "", quoted = false
		var i = t.makeIterator(), next = i.next()
		while let c = next {
			next = i.next()
			if quoted { if c == "\"" { if next == "\"" { cell.append(c); next = i.next() } else { quoted = false } } else { cell.append(c) } } else if c == "\"" { quoted = true } else if c == "," { row.append(cell); cell = "" } else if c == "\n" || c == "\r\n" { row.append(cell); cell = ""; rows.append(row); row = [] } else if c != "\r" { cell.append(c) }
		}
		if !cell.isEmpty || !row.isEmpty { row.append(cell); rows.append(row) }
		guard let head = rows.first?.map({ $0.lowercased() }) else { return [] }
		return rows.dropFirst().map { r in Dictionary(zip(head, r), uniquingKeysWith: { a, _ in a }) }
	}
	static func choosePasswords(_ w: BrowserWindow?) {
		let p = NSOpenPanel(); p.title = "Import Passwords"; p.canChooseFiles = true; p.canChooseDirectories = false
		guard p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u) else { return }
		let all = csv(String(decoding: d, as: UTF8.self)).compactMap { r -> (String, Account)? in
			guard let h = r["url"].flatMap({ webURL($0) })?.host, let pass = r["password"], !pass.isEmpty else { return nil }
			return (h, Account(name: r["username"] ?? "", password: pass))
		}
		if all.isEmpty { w?.say("There were no passwords in “\(u.lastPathComponent)”.", "OK") {}; return }
		var left = all.count, kept = 0
		for (h, a) in all { Passwords.keep(h, a) { ok in left -= 1; if ok { kept += 1 }; if left == 0 { w?.say("\(kept) of \(all.count) passwords are in your keychain now. The file isn’t protected, so delete it.", "Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([u]) } } } }
	}
}
