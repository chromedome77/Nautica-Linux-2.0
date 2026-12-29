// What the browser remembers: one SQLite file in ~/.local/share/pacific-browser.
import CBrowser
import Foundation

/// A small door to SQLite. Values go in as ?, never as text of the question.
final class Database {
	private var handle: OpaquePointer?
	private var ready: [String: OpaquePointer] = [:]
	private static let copied = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
	struct Row {
		fileprivate let s: OpaquePointer
		func int(_ n: Int32) -> Int { Int(sqlite3_column_int64(s, n)) }
		func double(_ n: Int32) -> Double { sqlite3_column_double(s, n) }
		func text(_ n: Int32) -> String { sqlite3_column_text(s, n).map { String(cString: $0) } ?? "" }
		func data(_ n: Int32) -> Data? { sqlite3_column_blob(s, n).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(s, n))) } }
	}
	init?(_ path: String, readOnly: Bool = false) {
		guard sqlite3_open_v2(path, &handle, readOnly ? SQLITE_OPEN_READONLY | SQLITE_OPEN_URI : SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else { sqlite3_close(handle); return nil }
		sqlite3_busy_timeout(handle, 2000)
		if !readOnly { chmod(path, 0o600); all("PRAGMA journal_mode=WAL; PRAGMA synchronous=NORMAL; PRAGMA foreign_keys=ON") }
	}
	deinit { for s in ready.values { sqlite3_finalize(s) }; sqlite3_close(handle) }
	/// Several statements without values.
	@discardableResult func all(_ sql: String) -> Bool { sqlite3_exec(handle, sql, nil, nil, nil) == SQLITE_OK }
	private func step(_ sql: String, _ values: [Any?], _ each: ((Row) -> Void)?) -> Bool {
		var s = ready[sql]
		if s == nil {
			guard sqlite3_prepare_v2(handle, sql, -1, &s, nil) == SQLITE_OK, s != nil else { FileHandle.standardError.write(Data("database: \(String(cString: sqlite3_errmsg(handle)))\n".utf8)); return false }
			ready[sql] = s
		}
		defer { sqlite3_reset(s); sqlite3_clear_bindings(s) }
		for (n, v) in values.enumerated() {
			let at = Int32(n + 1)
			switch v {
			case let v as Int: sqlite3_bind_int64(s, at, Int64(v))
			case let v as Bool: sqlite3_bind_int64(s, at, v ? 1 : 0)
			case let v as Double: sqlite3_bind_double(s, at, v)
			case let v as String: sqlite3_bind_text(s, at, v, -1, Database.copied)
			case let v as Data: _ = v.withUnsafeBytes { sqlite3_bind_blob(s, at, $0.baseAddress, Int32($0.count), Database.copied) }
			default: sqlite3_bind_null(s, at)
			}
		}
		while true {
			switch sqlite3_step(s) {
			case SQLITE_ROW: each?(Row(s: s!))
			case SQLITE_DONE: return true
			default: FileHandle.standardError.write(Data("database: \(String(cString: sqlite3_errmsg(handle)))\n".utf8)); return false
			}
		}
	}
	@discardableResult func run(_ sql: String, _ values: Any?...) -> Int { _ = step(sql, values, nil); return Int(sqlite3_last_insert_rowid(handle)) }
	func rows<T>(_ sql: String, _ values: Any?..., make: @escaping (Row) -> T) -> [T] { var out: [T] = []; _ = step(sql, values) { out.append(make($0)) }; return out }
	/// Either everything in it happens, or nothing.
	func together(_ work: () -> Void) { all("BEGIN"); work(); all("COMMIT") }
}

struct Page { var url: String, title: String, host: String, visits = 0, last = 0.0 }
struct Visit { let id: Int, url: String, title: String, host: String, time: Double }
struct Mark: Equatable { let id: Int, parent: Int, isFolder: Bool, title: String, url: String, added: Double, seen: Bool, preview: String }
struct Site { var zoom = 1.0, camera = 0, microphone = 0, popups = 0, blocking = 0 } // 0 ask, 1 yes, -1 no
struct Fetched { let id: Int, url: String, path: String, total: Int, time: Double }

@MainActor final class Store {
	static let shared = Store()
	static let folder: URL = {
		let base = ProcessInfo.processInfo.environment["XDG_DATA_HOME"] ?? NSHomeDirectory() + "/.local/share"
		let f = URL(fileURLWithPath: base + "/pacific-browser")
		try? FileManager.default.createDirectory(at: f, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
		return f
	}()
	/// Folders that are always there.
	static let favorites = 1, other = 2, reading = 3
	static let marksChanged = Notification.Name("marks"), historyChanged = Notification.Name("history")
	let db: Database
	private init() {
		let path = Store.folder.path + "/browser.db"
		// A file that can't be read is put aside, not thrown away, and the browser starts with a new one.
		if let d = Database(path), d.all("SELECT count(*) FROM sqlite_master") { db = d } else {
			try? FileManager.default.moveItem(atPath: path, toPath: path + ".unreadable-\(Int(Date().timeIntervalSince1970))")
			db = Database(path) ?? Database(":memory:")!
		}
		db.all("""
		CREATE TABLE IF NOT EXISTS pages(id INTEGER PRIMARY KEY, url TEXT UNIQUE NOT NULL, title TEXT NOT NULL DEFAULT '', host TEXT NOT NULL, visits INTEGER NOT NULL DEFAULT 0, typed INTEGER NOT NULL DEFAULT 0, last REAL NOT NULL);
		CREATE INDEX IF NOT EXISTS pages_last ON pages(last); CREATE INDEX IF NOT EXISTS pages_host ON pages(host);
		CREATE TABLE IF NOT EXISTS visits(id INTEGER PRIMARY KEY, page INTEGER NOT NULL REFERENCES pages(id) ON DELETE CASCADE, time REAL NOT NULL);
		CREATE INDEX IF NOT EXISTS visits_time ON visits(time); CREATE INDEX IF NOT EXISTS visits_page ON visits(page);
		CREATE TABLE IF NOT EXISTS icons(host TEXT PRIMARY KEY, png BLOB NOT NULL, time REAL NOT NULL);
		CREATE TABLE IF NOT EXISTS marks(id INTEGER PRIMARY KEY, parent INTEGER REFERENCES marks(id) ON DELETE CASCADE, place REAL NOT NULL, folder INTEGER NOT NULL, title TEXT NOT NULL, url TEXT NOT NULL DEFAULT '', added REAL NOT NULL, seen INTEGER NOT NULL DEFAULT 0, preview TEXT NOT NULL DEFAULT '');
		CREATE INDEX IF NOT EXISTS marks_parent ON marks(parent, place); CREATE INDEX IF NOT EXISTS marks_url ON marks(url);
		CREATE TABLE IF NOT EXISTS sites(host TEXT PRIMARY KEY, zoom REAL NOT NULL DEFAULT 1, camera INTEGER NOT NULL DEFAULT 0, microphone INTEGER NOT NULL DEFAULT 0, popups INTEGER NOT NULL DEFAULT 0, blocking INTEGER NOT NULL DEFAULT 0);
		CREATE TABLE IF NOT EXISTS downloads(id INTEGER PRIMARY KEY, url TEXT NOT NULL, path TEXT NOT NULL, total INTEGER NOT NULL, time REAL NOT NULL);
		CREATE TABLE IF NOT EXISTS kept(name TEXT PRIMARY KEY, value TEXT NOT NULL);
		INSERT OR IGNORE INTO marks(id, parent, place, folder, title, added) VALUES (1, NULL, 1, 1, 'Favorites', 0), (2, NULL, 2, 1, 'Bookmarks', 0), (3, NULL, 3, 1, 'Reading List', 0);
		""")
		forgetOld()
	}
	private var now: Double { Date().timeIntervalSince1970 }
	private func tell(_ n: Notification.Name) { NotificationCenter.default.post(name: n, object: nil) }

	// ---- where somebody has been
	func visited(_ url: URL, _ title: String, typed: Bool) {
		guard let host = url.host, ["http", "https"].contains(url.scheme ?? "") else { return }
		let address = url.absoluteString
		db.run("INSERT INTO pages(url, title, host, visits, typed, last) VALUES (?, ?, ?, 1, ?, ?) ON CONFLICT(url) DO UPDATE SET visits = visits + 1, typed = typed + excluded.typed, last = excluded.last, title = CASE WHEN excluded.title = '' THEN title ELSE excluded.title END", address, title, host, typed, now)
		db.run("INSERT INTO visits(page, time) SELECT id, ? FROM pages WHERE url = ?", now, address)
		tell(Store.historyChanged)
	}
	func named(_ url: URL, _ title: String) { if !title.isEmpty { db.run("UPDATE pages SET title = ? WHERE url = ?", title, url.absoluteString) } }
	private func page(_ r: Database.Row) -> Page { Page(url: r.text(0), title: r.text(1), host: r.text(2), visits: r.int(3), last: r.double(4)) }
	private static func like(_ s: String) -> String { "%" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "%", with: "\\%").replacingOccurrences(of: "_", with: "\\_") + "%" }
	/// Pages that fit what is being typed: each word is in the title or the address. Those typed, visited often and lately come first.
	func matching(_ words: String, limit: Int = 30) -> [Page] {
		let all = words.split(separator: " ").prefix(6).map { Store.like(String($0)) }
		if all.isEmpty { return [] }
		let w = all + Array(repeating: "%", count: 6 - all.count)
		return db.rows("SELECT url, title, host, visits, last FROM pages WHERE (title LIKE ?1 ESCAPE '\\' OR url LIKE ?1 ESCAPE '\\') AND (title LIKE ?2 ESCAPE '\\' OR url LIKE ?2 ESCAPE '\\') AND (title LIKE ?3 ESCAPE '\\' OR url LIKE ?3 ESCAPE '\\') AND (title LIKE ?4 ESCAPE '\\' OR url LIKE ?4 ESCAPE '\\') AND (title LIKE ?5 ESCAPE '\\' OR url LIKE ?5 ESCAPE '\\') AND (title LIKE ?6 ESCAPE '\\' OR url LIKE ?6 ESCAPE '\\') ORDER BY (visits + typed * 4.0) / (1 + (?7 - last) / 604800.0) DESC LIMIT ?8",
		               w[0], w[1], w[2], w[3], w[4], w[5], now, limit, make: page)
	}
	func frequent(_ limit: Int) -> [Page] {
		// One for each site: the page of it that is visited most.
		db.rows("SELECT url, title, host, sum(visits) AS n, max(last) FROM (SELECT * FROM pages ORDER BY visits) WHERE last > ? AND host NOT IN (SELECT DISTINCT substr(url, instr(url, '//') + 2, length(host)) FROM marks WHERE parent = 1) GROUP BY host HAVING n > 2 ORDER BY n DESC LIMIT ?", now - 60 * 86400, limit, make: page)
	}
	func visits(_ words: String = "", before: Double = .infinity, limit: Int = 400) -> [Visit] {
		db.rows("SELECT v.id, p.url, p.title, p.host, v.time FROM visits v JOIN pages p ON p.id = v.page WHERE v.time < ?1 AND (p.title LIKE ?2 ESCAPE '\\' OR p.url LIKE ?2 ESCAPE '\\') ORDER BY v.time DESC LIMIT ?3", min(before, 1e12), Store.like(words), limit) { Visit(id: $0.int(0), url: $0.text(1), title: $0.text(2), host: $0.text(3), time: $0.double(4)) }
	}
	func forget(visit id: Int) { db.run("DELETE FROM visits WHERE id = ?", id); db.run("DELETE FROM pages WHERE id NOT IN (SELECT page FROM visits)"); tell(Store.historyChanged) }
	/// since nil: everything.
	func forget(since t: Double?) {
		db.together {
			db.run("DELETE FROM visits WHERE time >= ?", t ?? 0)
			db.run("DELETE FROM pages WHERE id NOT IN (SELECT page FROM visits)")
			db.run("DELETE FROM icons WHERE host NOT IN (SELECT host FROM pages) AND NOT EXISTS (SELECT 1 FROM marks WHERE instr(url, host) > 0)")
			if t == nil { db.run("DELETE FROM downloads") }
		}
		tell(Store.historyChanged)
	}
	private func forgetOld() { let days = Choice.historyDays; if days > 0 { db.run("DELETE FROM visits WHERE time < ?", now - Double(days) * 86400); db.run("DELETE FROM pages WHERE id NOT IN (SELECT page FROM visits)") } }

	// ---- small pictures of sites
	func keepIcon(_ png: Data, _ host: String) { db.run("INSERT OR REPLACE INTO icons(host, png, time) VALUES (?, ?, ?)", host, png, now) }
	func icon(_ host: String) -> Data? { db.rows("SELECT png FROM icons WHERE host = ?", host) { $0.data(0) }.first ?? nil }

	// ---- bookmarks
	private func mark(_ r: Database.Row) -> Mark { Mark(id: r.int(0), parent: r.int(1), isFolder: r.int(2) != 0, title: r.text(3), url: r.text(4), added: r.double(5), seen: r.int(6) != 0, preview: r.text(7)) }
	private static let columns = "id, parent, folder, title, url, added, seen, preview"
	func marks(in folder: Int) -> [Mark] { db.rows("SELECT \(Store.columns) FROM marks WHERE parent = ? ORDER BY place", folder, make: mark) }
	func mark(_ id: Int) -> Mark? { db.rows("SELECT \(Store.columns) FROM marks WHERE id = ?", id, make: mark).first }
	func marks(of url: String) -> [Mark] { db.rows("SELECT \(Store.columns) FROM marks WHERE url = ? AND parent != 3", url, make: mark) }
	func marks(matching words: String, limit: Int = 30) -> [Mark] { let w = Store.like(words); return db.rows("SELECT \(Store.columns) FROM marks WHERE folder = 0 AND (title LIKE ?1 ESCAPE '\\' OR url LIKE ?1 ESCAPE '\\') ORDER BY parent, place LIMIT ?2", w, limit, make: mark) }
	var folders: [(Mark, Int)] {
		func below(_ m: Mark, _ depth: Int) -> [(Mark, Int)] { [(m, depth)] + marks(in: m.id).filter(\.isFolder).flatMap { below($0, depth + 1) } }
		return [Store.favorites, Store.other].compactMap { mark($0) }.flatMap { below($0, 0) }
	}
	@discardableResult func add(_ title: String, _ url: String, to folder: Int, isFolder: Bool = false, preview: String = "", quietly: Bool = false) -> Int {
		// The reading list has its newest first.
		let id = db.run("INSERT INTO marks(parent, place, folder, title, url, added, preview) VALUES (?1, (SELECT \(folder == Store.reading ? "coalesce(min(place), 1) - 1" : "coalesce(max(place), 0) + 1") FROM marks WHERE parent = ?1), ?2, ?3, ?4, ?5, ?6)", folder, isFolder, title, url, now, preview)
		if !quietly { tell(Store.marksChanged) }
		return id
	}
	func rename(_ id: Int, _ title: String, _ url: String? = nil) { if let url { db.run("UPDATE marks SET title = ?, url = ? WHERE id = ?", title, url, id) } else { db.run("UPDATE marks SET title = ? WHERE id = ?", title, id) }; tell(Store.marksChanged) }
	/// Puts it before another one, or at the end.
	func move(_ id: Int, to folder: Int, before other: Int? = nil) {
		var up: Int? = folder
		while let u = up { if u == id { return }; up = mark(u).flatMap { $0.parent == 0 ? nil : $0.parent } } // not into itself
		var all = marks(in: folder).map(\.id).filter { $0 != id }
		all.insert(id, at: other.flatMap { all.firstIndex(of: $0) } ?? all.count)
		db.together { db.run("UPDATE marks SET parent = ? WHERE id = ?", folder, id); for (n, one) in all.enumerated() { db.run("UPDATE marks SET place = ? WHERE id = ?", n + 1, one) } }
		tell(Store.marksChanged)
	}
	func remove(_ id: Int) { if id > 3 { db.run("DELETE FROM marks WHERE id = ?", id); tell(Store.marksChanged) } }
	func mark(_ id: Int, seen: Bool) { db.run("UPDATE marks SET seen = ? WHERE id = ?", seen, id); tell(Store.marksChanged) }
	func see(_ url: String) { db.run("UPDATE marks SET seen = 1 WHERE parent = 3 AND url = ? AND seen = 0", url) }
	func told() { tell(Store.marksChanged) }

	// ---- sites
	func site(_ host: String) -> Site { db.rows("SELECT zoom, camera, microphone, popups, blocking FROM sites WHERE host = ?", host) { Site(zoom: $0.double(0), camera: $0.int(1), microphone: $0.int(2), popups: $0.int(3), blocking: $0.int(4)) }.first ?? Site() }
	func keep(_ s: Site, _ host: String) {
		if host.isEmpty { return }
		if s.zoom == 1, s.camera == 0, s.microphone == 0, s.popups == 0, s.blocking == 0 { db.run("DELETE FROM sites WHERE host = ?", host); return }
		db.run("INSERT OR REPLACE INTO sites(host, zoom, camera, microphone, popups, blocking) VALUES (?, ?, ?, ?, ?, ?)", host, s.zoom, s.camera, s.microphone, s.popups, s.blocking)
	}
	var sites: [(String, Site)] { db.rows("SELECT host, zoom, camera, microphone, popups, blocking FROM sites ORDER BY host") { ($0.text(0), Site(zoom: $0.double(1), camera: $0.int(2), microphone: $0.int(3), popups: $0.int(4), blocking: $0.int(5))) } }

	// ---- downloads, and what was open
	func fetched(_ url: String, _ path: String, _ total: Int) { db.run("INSERT INTO downloads(url, path, total, time) VALUES (?, ?, ?, ?)", url, path, total, now) }
	var downloads: [Fetched] { db.rows("SELECT id, url, path, total, time FROM downloads ORDER BY time DESC LIMIT 50") { Fetched(id: $0.int(0), url: $0.text(1), path: $0.text(2), total: $0.int(3), time: $0.double(4)) } }
	func forget(download id: Int?) { if let id { db.run("DELETE FROM downloads WHERE id = ?", id) } else { db.run("DELETE FROM downloads") } }
	subscript(name: String) -> String? {
		get { db.rows("SELECT value FROM kept WHERE name = ?", name) { $0.text(0) }.first }
		set { if let newValue { db.run("INSERT OR REPLACE INTO kept(name, value) VALUES (?, ?)", name, newValue) } else { db.run("DELETE FROM kept WHERE name = ?", name) } }
	}
}

/// What the person has chosen in the settings.
@MainActor enum Choice {
	private static let d = UserDefaults.standard
	private static func flag(_ k: String, _ usual: Bool) -> Bool { d.object(forKey: k) == nil ? usual : d.bool(forKey: k) }
	static var historyDays: Int { get { d.object(forKey: "HistoryDays") == nil ? 365 : d.integer(forKey: "HistoryDays") } set { d.set(newValue, forKey: "HistoryDays") } }
	static var restores: Bool { get { flag("Restores", true) } set { d.set(newValue, forKey: "Restores") } }
	static var homepage: String { get { d.string(forKey: "Homepage") ?? "" } set { d.set(newValue, forKey: "Homepage") } }
	static var search: Int { get { min(max(0, d.integer(forKey: "Search")), Search.all.count - 1) } set { d.set(newValue, forKey: "Search") } }
	static var suggests: Bool { get { flag("Suggests", true) } set { d.set(newValue, forKey: "Suggests") } }
	static var blocks: Bool { get { flag("Blocks", true) } set { d.set(newValue, forKey: "Blocks") } }
	static var warnsOpen: Bool { get { flag("WarnsOpen", true) } set { d.set(newValue, forKey: "WarnsOpen") } }
	static var showsFavorites: Bool { get { flag("ShowsFavorites", false) } set { d.set(newValue, forKey: "ShowsFavorites") } }
	static var showsSidebar: Bool { get { flag("ShowsSidebar", false) } set { d.set(newValue, forKey: "ShowsSidebar") } }
	static var showsStatus: Bool { get { flag("ShowsStatus", false) } set { d.set(newValue, forKey: "ShowsStatus") } }
	static var tints: Bool { get { flag("Tints", true) } set { d.set(newValue, forKey: "Tints") } }
	static var fills: Bool { get { flag("Fills", true) } set { d.set(newValue, forKey: "Fills") } }
	static var showsDevelop: Bool { get { flag("ShowsDevelop", true) } set { d.set(newValue, forKey: "ShowsDevelop") } }
	static var asksDownloads: Bool { get { flag("AsksDownloads", false) } set { d.set(newValue, forKey: "AsksDownloads") } }
	static var downloads: String { get { d.string(forKey: "Downloads") ?? "" } set { d.set(newValue, forKey: "Downloads") } }
	static var identity: Int { get { d.integer(forKey: "Identity") } set { d.set(newValue, forKey: "Identity") } }
	static var model: String { get { d.string(forKey: "Model") ?? "" } set { d.set(newValue, forKey: "Model") } }
	static var sidebarWidth: Double { get { let w = d.double(forKey: "SidebarWidth"); return w < 180 ? 240 : min(w, 420) } set { d.set(newValue, forKey: "SidebarWidth") } }
}
struct Search {
	let name: String, page: String, suggestions: String
	static let all = [Search(name: "Google", page: "https://www.google.com/search?q=%s", suggestions: "https://suggestqueries.google.com/complete/search?client=firefox&q=%s"),
	                  Search(name: "DuckDuckGo", page: "https://duckduckgo.com/?q=%s", suggestions: "https://duckduckgo.com/ac/?type=list&q=%s"),
	                  Search(name: "Bing", page: "https://www.bing.com/search?q=%s", suggestions: "https://api.bing.com/osjson.aspx?query=%s"),
	                  Search(name: "Ecosia", page: "https://www.ecosia.org/search?q=%s", suggestions: "https://ac.ecosia.org/autocomplete?type=list&q=%s"),
	                  Search(name: "Yahoo", page: "https://search.yahoo.com/search?p=%s", suggestions: "")]
	@MainActor static var chosen: Search { all[Choice.search] }
	static func fill(_ t: String, _ words: String) -> URL? {
		var ok = CharacterSet.alphanumerics; ok.insert(charactersIn: "-._~")
		return words.addingPercentEncoding(withAllowedCharacters: ok).flatMap { URL(string: t.replacingOccurrences(of: "%s", with: $0)) }
	}
	func url(_ words: String) -> URL? { Search.fill(page, words) }
}
/// What was typed: an address, or words to search for.
enum Typed {
	case address(URL, guessed: Bool) // guessed: nobody wrote https
	case words(String)
	static func read(_ raw: String) -> Typed {
		let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
		if let r = s.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) {
			let scheme = s[r].dropLast().lowercased(), rest = s[r.upperBound...]
			let port = rest.first?.isNumber == true && !scheme.contains("+") && ["localhost"].contains(scheme) || scheme.contains(".") // localhost:8000, example.com:8080
			if !port, ["http", "https", "file", "about", "data", "blob", "view-source", "chrome", "mailto"].contains(scheme), let u = URL(string: s) ?? s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap({ URL(string: $0) }) { return .address(u, guessed: false) }
		}
		if s.lowercased().hasPrefix("file:") || s.lowercased().hasPrefix("view-source:file:") {
			// An invalid local URL cannot be sent to a search engine either.
			return .address(URL(fileURLWithPath: "/", isDirectory: true), guessed: false)
		}
		// A path which does not exist is still private. Never turn it into search terms.
		if s.hasPrefix("/") || s.hasPrefix("~/") {
			let path = s.hasPrefix("~/") ? NSHomeDirectory() + String(s.dropFirst()) : s
			return .address(URL(fileURLWithPath: path, isDirectory: false), guessed: false)
		}
		if s.isEmpty || s.contains(" ") && !s.contains("/") { return .words(s) }
		let host = String(s.prefix { $0 != "/" && $0 != "?" && $0 != "#" }), bare = host.replacingOccurrences(of: ":[0-9]+$", with: "", options: .regularExpression)
		let isLocal = Typed.isLocal(bare)
		let last = bare.split(separator: ".").last.map(String.init) ?? ""
		let looks = isLocal || bare.contains(".") && !bare.hasPrefix(".") && !bare.contains(" ") && !bare.contains("..") && last.count > 1 && last.allSatisfy { $0.isLetter || $0 == "-" || $0.isNumber } && !last.allSatisfy(\.isNumber)
		if looks, let u = webAddress((isLocal ? "http://" : "https://") + s) { return .address(u, guessed: !isLocal) }
		return .words(s)
	}
	static func webAddress(_ s: String) -> URL? { URL(string: s) ?? s.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap { URL(string: $0) } }
	/// This computer, and the network at home. Those have no certificates.
	static func isLocal(_ host: String) -> Bool {
		if host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local") || host == "[::1]" { return true }
		let n = host.split(separator: ".").compactMap { Int($0) }
		return n.count == 4 && host.split(separator: ".").count == 4 && (n[0] == 127 || n[0] == 10 || n[0] == 192 && n[1] == 168 || n[0] == 172 && (16...31).contains(n[1]))
	}
}
/// "www." says nothing.
func short(_ host: String) -> String { host.hasPrefix("www.") ? String(host.dropFirst(4)) : host }
