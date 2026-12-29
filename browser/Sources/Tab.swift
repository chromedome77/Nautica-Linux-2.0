// One tab: its page, and everything that the window shows about it.
import AppKit
import PacificWeb
import CPacificWeb

/// Files that come with the browser.
enum Files {
	static let folder: String = {
		let own = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent().path
		return ProcessInfo.processInfo.environment["PACIFIC_BROWSER_DATA"] ?? (FileManager.default.fileExists(atPath: own + "/Data/page.js") ? own + "/Data" : "/usr/lib/pacific-browser/Data")
	}()
	static func text(_ name: String) -> String { (try? String(contentsOfFile: folder + "/" + name, encoding: .utf8)) ?? "" }
	static let page = text("page.js"), fill = text("fill.js"), reader = text("reader.js")
	/// Hides areas for advertisements that stay empty because their requests are kept away.
	@MainActor static let ads = "const trackers=\((try? JSONSerialization.data(withJSONObject: App.trackers)).map { String(decoding: $0, as: UTF8.self) } ?? "[]");\n" + text("ads.js")
}
/// Who sites take the browser for: 0 Safari on a Mac, 1 Safari on an iPhone, 2 what it is.
@MainActor enum Identities {
	static let names = ["Safari – Mac", "Safari – iPhone", "Chromium – Linux"]
	static func prepare() {
		let known = (try? JSONSerialization.jsonObject(with: Data(Files.text("agents.json").utf8))) as? [String: [String: Any]] ?? [:], script = Files.text("identity.js")
		for (n, k) in ["safari", "iphone"].enumerated() {
			guard let a = known[k], let agent = a["userAgent"] as? String, let json = try? JSONSerialization.data(withJSONObject: a) else { continue }
			if n == 0 { WebEngine.options.agent = agent }
			made.append(WebIdentity(number: n, agent: agent, script: "window[Symbol.for('pacific.identity')]=\(String(decoding: json, as: UTF8.self));\n" + script))
		}
	}
	private static var made: [WebIdentity] = []
	static func add() {
		for i in made { WebEngine.add(i) }
		let major = WebEngine.name.split(separator: " ").last?.split(separator: ".").first.map(String.init) ?? "158"
		WebEngine.add(WebIdentity(number: 2, agent: "Mozilla/5.0 (X11; Linux x86_64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/\(major).0.0.0 Safari/537.36"))
	}
}

/// Why a page isn't there, in words, and what can be done.
struct Problem {
	var title: String, text: String, button: String? = nil, act: ((Tab) -> Void)? = nil
	@MainActor static func of(_ e: WebError, _ url: URL?) -> Problem {
		let host = short(url?.host ?? ""), name = "Pacific Browser"
		if e.code == -106 || e.code == -21 { return Problem(title: "You Are Not Connected to the Internet", text: "This page can’t be shown because your computer is offline.") }
		if e.isUnknownHost { return Problem(title: "\(name) Can’t Find the Server", text: "It can’t open the page “\(url?.absoluteString ?? "")” because it can’t find the server “\(host)”.") }
		if e.code == -118 || e.code == -7 { return Problem(title: "The Server Doesn’t Answer", text: "It can’t open the page “\(url?.absoluteString ?? "")” because the server “\(host)” took too long.") }
		if e.code == -310 { return Problem(title: "Too Many Redirects", text: "“\(host)” sends the page around in a circle. Removing its cookies may help.") }
		if [-102, -100, -101, -104, -109].contains(e.code) { return Problem(title: "\(name) Can’t Connect to the Server", text: "It can’t open the page “\(url?.absoluteString ?? "")” because it can’t connect to the server “\(host)”.") }
		if e.code == -6 { return Problem(title: "The File Can’t Be Found", text: "There is no file at “\(url?.path ?? "")”.") }
		return Problem(title: "\(name) Can’t Open the Page", text: "“\(url?.absoluteString ?? "")” can’t be opened. (\(e.text.replacingOccurrences(of: "ERR_", with: "").replacingOccurrences(of: "_", with: " ").capitalized))")
	}
}

@MainActor final class Tab: NSObject, PacificWebViewDelegate {
	weak var owner: BrowserWindow?
	weak var opener: Tab?
	let space: WebSpace?
	var isPrivate: Bool { space?.isPrivate == true }
	private(set) var view: PacificWebView?
	private(set) var url: URL?, icon: NSImage?, edge: NSColor?, problem: Problem?
	private(set) var name = "", isLoading = false, progress = 0.0, canGoBack = false, canGoForward = false, readable = false, reading = false, about = ""
	private(set) var connection = PacificWebView.Connection.open
	var isPinned = false
	var isMuted = false { didSet { view?.isMuted = isMuted } }
	var identity: Int { didSet { view?.identity = identity; owner?.refresh(self) } }
	/// Nothing has been opened in it yet.
	var isEmpty: Bool { url == nil && view == nil }
	private(set) var lastSeen = Date()
	private var counted = 0
	/// Requests of trackers that were kept away, since the browser is used.
	private static var kept = 0
	static func writeCount() { if kept > 0 { Store.shared["blocked total"] = "\((Int(Store.shared["blocked total"] ?? "0") ?? 0) + kept)"; kept = 0 } }
	private var typed = false, guessed: URL?, upgraded: [String: Date] = [:], openly: Set<String> = [], shown: URL?, loginName = "", signed: (String, Account)?
	private(set) var accounts: [Account] = []

	init(_ w: BrowserWindow?, space s: WebSpace?) { owner = w; space = s; identity = Choice.identity; super.init() }
	/// A page that another page has opened.
	convenience init(_ w: BrowserWindow?, taking v: PacificWebView) { self.init(w, space: v.space); view = v; v.delegate = self; url = v.url }
	/// One from last time. It is loaded when somebody looks at it.
	convenience init(_ w: BrowserWindow?, later address: String, _ title: String) { self.init(w, space: nil); url = webURL(address); name = title; if let h = url?.host { icon = Tab.icon(h) } }

	private static var icons: [String: NSImage] = [:]
	static func icon(_ host: String) -> NSImage? {
		if let i = icons[host] { return i }
		let i = Store.shared.icon(host).flatMap { NSImage(data: $0) }
		if let i { if icons.count > 500 { icons = [:] }; icons[host] = i }
		return i
	}
	var title: String { problem != nil ? "Failed to Open Page" : !name.isEmpty ? name : url.map { $0.host.map(short) ?? $0.lastPathComponent } ?? "Start Page" }
	/// What stands in the address field while nobody types.
	var label: String {
		guard let u = url else { return "" }
		if u.scheme == "file" { return u.lastPathComponent }
		return u.host.map(short) ?? u.absoluteString
	}
	var isOpenConnection: Bool { url?.scheme == "http" && !Typed.isLocal(url?.host ?? "") || connection == .broken }

	// ---- its page
	private func make() -> PacificWebView {
		if let view { return view }
		var o = WebOptions()
		o.space = space; o.identity = identity
		o.scripts = [WebScript(Files.page)] + (Choice.blocks ? [WebScript(Files.ads)] : [])
		o.downloads = Choice.downloads.isEmpty ? nil : URL(fileURLWithPath: Choice.downloads)
		o.asksForEachDownload = Choice.asksDownloads
		let v = PacificWebView(options: o)
		v.delegate = self; v.isMuted = isMuted
		view = v
		return v
	}
	func go(_ t: Typed, typed byHand: Bool = true) {
		typed = byHand; problem = nil
		switch t {
		case .address(let u, let g): guessed = g ? u : nil; load(u)
		case .words(let w): if w.isEmpty { return }; guessed = nil; if let u = Search.chosen.url(w) { load(u) }
		}
	}
	func load(_ u: URL) {
		guard pw_can_navigate(u.absoluteString) else {
			view?.stopLoading()
			url = u; guessed = nil; name = ""; isLoading = false; progress = 0
			problem = Problem(title: "This Location Is Restricted", text: "Open a file in your Home folder. Use Terminal for system files.")
			owner?.refresh(self)
			return
		}
		problem = nil; url = u; isLoading = true; progress = 0.05; name = ""; edge = nil
		if let h = u.host, h != shown?.host { icon = Tab.icon(h) }
		make().load(u)
		owner?.refresh(self)
	}
	/// Loads what it had last time, now that somebody looks.
	func wake() { lastSeen = Date(); if view == nil, let u = url { load(u) } }
	func seen() { lastSeen = Date() }
	func reload(everything: Bool = false) {
		if problem != nil || view == nil { if let u = url { problem = nil; load(u) }; return }
		view?.reload(everything: everything)
	}
	func stop() { view?.stopLoading(); isLoading = false; owner?.refresh(self) }
	func back() { problem = nil; view?.goBack(); owner?.refresh(self) }
	func forward() { view?.goForward() }
	/// Ends it. The page may ask first.
	func close() { if let view, problem == nil { view.close() } else { owner?.removed(self) } }
	func let_go() { view?.delegate = nil; view?.removeFromSuperview(); view = nil }

	// ---- zoom, which belongs to the site
	private static let steps: [CGFloat] = [0.3, 0.5, 0.67, 0.8, 0.9, 1, 1.1, 1.25, 1.5, 1.75, 2, 2.5, 3, 4, 5]
	var zoom: CGFloat { view?.zoom ?? 1 }
	func zoom(_ way: Int) {
		guard let view else { return }
		let z = view.zoom, n = way == 0 ? 1 : way > 0 ? Tab.steps.first { $0 > z + 0.01 } ?? 5 : Tab.steps.last { $0 < z - 0.01 } ?? 0.3
		view.zoom = n
		if !isPrivate, let h = url?.host { var s = Store.shared.site(h); s.zoom = Double(n); Store.shared.keep(s, h) }
		owner?.refresh(self)
	}

	// ---- what the page tells
	func webViewDidChange(_ v: PacificWebView) {
		let u = v.url, t = v.title
		let b = v.blockedRequests; if b > counted { Tab.kept += b - counted }; counted = b
		canGoBack = v.canGoBack; canGoForward = v.canGoForward; isLoading = v.isLoading; progress = v.progress; connection = v.connection
		if problem == nil, let u, u.absoluteString != "about:blank" || url == nil { url = u }
		if t != name, !t.isEmpty, !t.hasPrefix("http") || t != u?.absoluteString { name = t; if !isPrivate, let u = shown { Store.shared.named(u, t) } }
		if identity != v.identity { identity = v.identity }
		if shown != nil, u != shown, !isLoading, u?.host == shown?.host, problem == nil { moved(u!) } // a page that changes its address by itself
		owner?.refresh(self)
	}
	func webView(_ v: PacificWebView, didStart u: URL?) {
		guard let u else { return }
		problem = nil; refusal = nil; readable = false; reading = false; accounts = []; owner?.hideLogins()
		// Without encryption: try it with encryption first, and ask before going on without.
		if u.scheme == "http", Choice.warnsOpen, let h = u.host, !Typed.isLocal(h), !openly.contains(h) {
			v.stopLoading()
			if let t = upgraded[h], Date().timeIntervalSince(t) < 15 { refuse(u) } else if var c = URLComponents(url: u, resolvingAgainstBaseURL: false) {
				upgraded[h] = Date(); c.scheme = "https"; if c.port == 80 { c.port = nil }
				if let s = c.url { guessed = s; DispatchQueue.main.async { [weak self] in self?.load(s) } }
			}
			return
		}
		url = u; isLoading = true
		owner?.refresh(self)
	}
	private func refuse(_ u: URL) {
		let h = u.host ?? ""
		url = u; isLoading = false
		problem = Problem(title: "This Connection Is Not Secure", text: "“\(short(h))” doesn’t offer an encrypted connection. Others on the network could read or change what you see and type.", button: "Continue Without Encryption") { t in t.openly.insert(h); t.load(u) }
		owner?.refresh(self)
	}
	func webView(_ v: PacificWebView, didShow u: URL?) {
		guard let u, u.absoluteString != "about:blank" else { return }
		let other = u.host != shown?.host
		url = u; shown = u; edge = nil
		if other { icon = u.host.flatMap { Tab.icon($0) }; let z = CGFloat(Store.shared.site(u.host ?? "").zoom); if abs(v.zoom - z) > 0.01 { v.zoom = z } }
		moved(u)
		typed = false
		if let (site, a) = signed { signed = nil; offer(site, a) }
		owner?.refresh(self)
	}
	private func moved(_ u: URL) { shown = u; if !isPrivate { Store.shared.visited(u, name, typed: typed); Store.shared.see(u.absoluteString) } }
	func webView(_ v: PacificWebView, didFinish u: URL?) { isLoading = false; if u?.host == guessed?.host { guessed = nil }; owner?.refresh(self) }
	func webView(_ v: PacificWebView, didFail u: URL?, with e: WebError) {
		isLoading = false
		// The encrypted address was only a guess. Maybe the site has none.
		if let g = guessed, let u, g.host == u.host, u.scheme == "https", !e.isUnknownHost, !e.isOffline, var c = URLComponents(url: g, resolvingAgainstBaseURL: false) {
			guessed = nil; c.scheme = "http"
			if let open = c.url { if Choice.warnsOpen { refuse(open) } else { load(open) }; return }
		}
		url = u ?? url; problem = Problem.of(e, u)
		owner?.refresh(self)
	}
	func webViewDidCrash(_ v: PacificWebView, text: String) {
		problem = Problem(title: "A Problem Occurred With This Page", text: "It stopped working. The other tabs are not affected.", button: "Reload Page") { $0.view?.reload() ; $0.problem = nil; $0.owner?.refresh($0) }
		isLoading = false; owner?.refresh(self)
	}
	func webView(_ v: PacificWebView, didFind i: NSImage?, data: Data?) {
		guard let i, let data, let h = url?.host else { return }
		icon = i; Tab.icons[h] = i
		if !isPrivate { Store.shared.keepIcon(data, h) }
		owner?.refresh(self)
	}
	func webView(_ v: PacificWebView, isOver link: URL?) { owner?.hovers(link, self) }
	func webView(_ v: PacificWebView, hasEdge c: NSColor?) { edge = c; owner?.refresh(self) }
	func webView(_ v: PacificWebView, open u: URL, in place: WebPlace) {
		switch place {
		case .here: load(u)
		case .tab: owner?.open(u, from: self, behind: false)
		case .tabBehind: owner?.open(u, from: self, behind: true)
		case .window: BrowserWindow(space: space).show(u)
		}
	}
	func webView(_ v: PacificWebView, opened page: PacificWebView, in place: WebPlace, size: NSSize?) -> Bool {
		if place == .window { let w = BrowserWindow(space: space, popUp: size); w.add(Tab(w, taking: page)); w.appear() } else if let owner { let t = Tab(owner, taking: page); t.opener = self; owner.add(t, after: self, behind: place == .tabBehind) }
		return true
	}
	private(set) var stopped: [URL] = []
	func webView(_ v: PacificWebView, stoppedPopUp u: URL?) {
		guard let h = url?.host, let u else { return }
		if Store.shared.site(h).popups == 1 { owner?.open(u, from: self, behind: false); return }
		if Store.shared.site(h).popups == 0 { owner?.say("“\(short(h))” wanted to open a window.", "Show") { [weak self] in if let self { self.owner?.open(u, from: self, behind: false) } } }
	}
	func webView(_ v: PacificWebView, openOutside u: URL) {
		let kinds = ["mailto": "Mail", "tel": "the phone app", "facetime": "the phone app", "magnet": "a download program"]
		v.ask("Do you want to allow this page to open \(kinds[u.scheme ?? ""].map { "“\($0)”" } ?? "another app")?", u.absoluteString, ["Allow", "Cancel"], careful: true) { n, _ in if n == 0 { NSWorkspace.shared.open(u) } }
	}
	func webViewDidClose(_ v: PacificWebView) { owner?.removed(self) }
	func webView(_ v: PacificWebView, menuFor m: WebMenu) -> NSMenu? {
		v.usualMenu(for: m) { menu in
			func add(_ t: String, _ act: @escaping () -> Void) { menu.addItem(NSMenuItem(title: t, action: Selector { act() }, keyEquivalent: "")) }
			if let l = m.link {
				add("Add Link to Bookmarks…") { [weak self] in self?.owner?.bookmark(l.absoluteString, m.selection.isEmpty ? l.absoluteString : m.selection) }
				add("Add Link to Reading List") { [weak self] in self?.owner?.readLater(l.absoluteString, l.host.map(short) ?? "", "") }
				menu.addItem(.separator())
			}
			if !m.selection.isEmpty {
				let w = m.selection.trimmingCharacters(in: .whitespacesAndNewlines)
				add("Search With \(Search.chosen.name)") { [weak self] in if let self, let u = Search.chosen.url(w) { self.owner?.open(u, from: self, behind: false) } }
				menu.addItem(.separator())
			}
			if m.flags.isDisjoint(with: [.link, .image, .media, .selection, .editable]) {
				add(reading ? "Hide Reader" : "Show Reader") { [weak self] in self?.toggleReader() }
				add("Save Page As PDF…") { [weak self] in self?.owner?.savePDF() }
				add("Print Page…") { [weak self] in self?.view?.printPage() }
				menu.addItem(.separator())
			}
			if Choice.showsDevelop { add("Inspect Element") { [weak self] in self?.view?.inspect(at: m.point) } }
		}
	}
	func webView(_ v: PacificWebView, mayUse what: WebPermission, site: String, answer: @escaping (Bool) -> Void) {
		// The engine can't tell where this computer is, and has no notifications yet. A question would promise something.
		if !what.isDisjoint(with: [.location, .notifications]) { answer(false); return }
		var s = Store.shared.site(site)
		let device = what.subtracting([.camera, .microphone]).isEmpty
		if device {
			let known = [what.contains(.camera) ? s.camera : 1, what.contains(.microphone) ? s.microphone : 1]
			if known.contains(-1) { answer(false); return }
			if !known.contains(0) { answer(true); return }
		}
		v.ask("Allow “\(short(site))” to \(what.sentence)?", "", ["Allow", "Don’t Allow"], careful: true) { [isPrivate] n, _ in
			if device, !isPrivate { if what.contains(.camera) { s.camera = n == 0 ? 1 : -1 }; if what.contains(.microphone) { s.microphone = n == 0 ? 1 : -1 }; Store.shared.keep(s, site) }
			answer(n == 0)
		}
	}
	func webView(_ v: PacificWebView, distrusts u: URL?, text: String, answer: @escaping (Bool) -> Void) {
		let h = short(u?.host ?? "")
		url = u; isLoading = false
		// Nobody visits by accident: the page stays away until somebody decides.
		problem = Problem(title: "This Connection Is Not Private", text: "This website may pretend to be “\(h)” to steal your personal information. You should go back. (\(text))", button: "Visit This Website Anyway") { t in
			t.view?.ask("Visit “\(h)” although it can’t be checked?", "Don’t enter passwords or payment details there.", ["Go Back", "Visit Website"]) { n, _ in if n == 1 { t.problem = nil; answer(true) } else { answer(false); t.back() }; t.owner?.refresh(t) }
		}
		refusal = { answer(false) }
		owner?.refresh(self)
	}
	private var refusal: (() -> Void)? { didSet { oldValue?() } } // only the first answer counts
	func webView(_ v: PacificWebView, download d: WebDownload) { Downloads.shared.hear(d, isPrivate: isPrivate, from: self) }
	func webView(_ v: PacificWebView, fillsScreen on: Bool) { owner?.fillScreen(on) }
	func webView(_ v: PacificWebView, found n: Int, current: Int) { owner?.found(n, current) }
	func webViewHangs(_ v: PacificWebView, end: @escaping (Bool) -> Void) { v.ask("“\(title)” isn’t responding", "You can wait for the page, or stop it.", ["Wait", "Stop Page"]) { n, _ in end(n == 1) } }

	// ---- scripts of the browser in the page
	func webView(_ v: PacificWebView, received what: String, value: Any, from site: String) {
		guard site == url?.host else { return }
		switch what {
		case "about":
			let d = value as? [String: Any] ?? [:]
			readable = d["readable"] as? Bool ?? false; about = d["description"] as? String ?? ""
			owner?.refresh(self)
		case "login":
			guard Choice.fills, let r = value as? [String: Any], let x = (r["x"] as? NSNumber)?.doubleValue, let y = (r["y"] as? NSNumber)?.doubleValue, let w = (r["w"] as? NSNumber)?.doubleValue, let h = (r["h"] as? NSNumber)?.doubleValue else { owner?.hideLogins(); return }
			// Never on a page that others could have changed on the way.
			guard url?.scheme == "https" && connection != .broken || Typed.isLocal(site) else { return }
			let z = v.zoom, place = NSRect(x: x * z, y: y * z, width: w * z, height: h * z)
			Passwords.find(site) { [weak self] all in if let self, self.url?.host == site, !all.isEmpty { self.accounts = all; self.owner?.showLogins(all, under: place, self) } }
		case "named": loginName = value as? String ?? ""
		case "signed":
			guard Choice.fills, !isPrivate, let d = value as? [String: Any], let p = d["password"] as? String, !p.isEmpty, p.count < 500 else { return }
			let n = (d["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? loginName, mine = Account(name: n, password: p)
			signed = (site, mine)
			// Most sites load another page now, which is the moment to ask. Others don't.
			DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in if let self, let (s, a) = self.signed, a.password == p { self.signed = nil; self.offer(s, a) } }
		default: break
		}
	}
	private func offer(_ site: String, _ a: Account) {
		if Store.shared["never " + site] != nil { return }
		Passwords.find(site) { [weak self] all in
			guard let self, let v = self.view, !all.contains(where: { $0.name == a.name && $0.password == a.password }) else { return }
			let known = all.contains { $0.name == a.name }
			v.ask(known ? "Update the saved password for “\(short(site))”?" : "Would you like to save this password?", (a.name.isEmpty ? "" : "“\(a.name)” on “\(short(site))”. ") + "It is kept in your keychain and filled in when you sign in again.", [known ? "Update Password" : "Save Password", "Never for This Website", "Not Now"]) { n, _ in
				if n == 0 { Passwords.keep(site, a) } else if n == 1 { Store.shared["never " + site] = "1" }
			}
		}
	}
	func fill(_ a: Account) {
		func js(_ s: String) -> String { (try? JSONSerialization.data(withJSONObject: s, options: [.fragmentsAllowed])).map { String(decoding: $0, as: UTF8.self) } ?? "\"\"" }
		view?.run("\(Files.fill)(\(js(a.name)),\(js(a.password)))")
	}
	func toggleReader() { let on = !reading; view?.run("\(Files.reader)(\(on))") { [weak self] v, _ in if let self { self.reading = on && v as? Bool == true; self.owner?.refresh(self) } } }
	/// The words of the article, for a summary.
	func words(_ done: @escaping (String) -> Void) { if let view { view.run("\(Files.reader)(null)") { v, _ in done(v as? String ?? "") } } else { done("") } }
}
