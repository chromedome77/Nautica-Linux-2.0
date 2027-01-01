import Foundation
import PacificWeb
import Glibc

/// What the engine of Tern's own understands beyond PacificWeb: tern.cc.
@MainActor enum Engine {
    /// Inside the walls, pages and downloads ask for files in Tern's window.
    @MainActor static weak var window: Browser?
    private typealias Give = @convention(c) (OpaquePointer, Bool, UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Void
    private typealias Asker = @convention(c) (Int32, UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafePointer<CChar>?, OpaquePointer?) -> Void
    @MainActor static func askHere(_ b: Browser) {
        window = b
        find("tern_files", (@convention(c) (Asker?) -> Void).self)?({ kind, title, name, types, a in
            guard let a else { return }
            func text(_ c: UnsafePointer<CChar>?) -> String { c.map { String(cString: $0) } ?? "" }
            let t = text(title), n = text(name), list = text(types).split(separator: "\n").map(String.init)
            // Endings are only for lists that hold nothing else. With kinds such as image/* every file is offered.
            let ends = list.allSatisfy { $0.hasPrefix(".") } ? list.map { $0.dropFirst().lowercased() } : []
            MainActor.assumeIsolated {
                let give = { (u: [URL]) in let p = u.map(\.path).filter { !$0.contains("\n") }; Engine.find("pw_answer_give", Give.self)?(a, !p.isEmpty, p.joined(separator: "\n"), nil) }
                guard let w = Engine.window else { return give([]) }
                w.pick(t.isEmpty ? "Choose a File for This Website" : t, kind == 3 ? .save : kind == 2 ? .folder : kind == 1 ? .files : .file, ends: ends, name: n, from: kind == 3 ? w.settings.folder : nil, then: give)
            }
        })
    }
    private static func find<T>(_ name: String, _ type: T.Type) -> T? { dlsym(nil, name).map { unsafeBitCast($0, to: type) } }
    static func set(_ key: String, _ value: String) { find("tern_set", (@convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>) -> Void).self)?(key, value) }
    static func set(_ key: String, _ on: Bool) { set(key, on ? "1" : "0") }
    static func playing(_ u: URL?) -> Bool { u.flatMap { u in find("tern_playing", (@convention(c) (UnsafePointer<CChar>) -> Bool).self)?(u.absoluteString) } ?? false }
    static func stop(_ n: UInt32) { find("pw_download_do", (@convention(c) (UInt32, UnsafePointer<CChar>) -> Void).self)?(n, "stop") }
    static func dark(_ on: Bool) { find("pw_dark", (@convention(c) (Bool) -> Void).self)?(on) }
    static func use(_ list: [Extension]) {
        typealias Add = @convention(c) (UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>, UnsafePointer<CChar>, Bool) -> Void
        find("tern_extensions_begin", (@convention(c) () -> Void).self)?()
        for x in list { find("tern_extension", Add.self)?(x.id, x.sites.joined(separator: "\n"), x.script, x.style, x.early) }
        find("tern_extensions_end", (@convention(c) () -> Void).self)?()
    }
}

struct SearchEngine { let name: String, address: String // %s: the words
    static let all = [Self(name: "Google", address: "https://www.google.com/search?q=%s"), Self(name: "DuckDuckGo", address: "https://duckduckgo.com/?q=%s"),
        Self(name: "Bing", address: "https://www.bing.com/search?q=%s"), Self(name: "Brave Search", address: "https://search.brave.com/search?q=%s"),
        Self(name: "Startpage", address: "https://www.startpage.com/do/search?q=%s"), Self(name: "Ecosia", address: "https://www.ecosia.org/search?q=%s")]
}

struct Settings: Codable, Equatable {
    // privacy and security
    var blocks = true, freeSites: [String] = [], tracking = true, thirdParty = false, permissions: [String: Bool] = [:], camera = true, location = true, calls = true, javascript = true, images = true
    // performance
    var memory = "low", graphics = true, strong = true, autoplay = false
    // appearance
    var mode = "auto", theme = "Classic", custom = "3A6EA5", corners = 10.0, compact = false, bookmarkBar = true, home = false, zoom = 1.0, font = 16, backdrop = "plain", squareTabs = false
    // the rest
    var search = "Google", ownSearch = "", suggestions = true, startup = "new", startPage = "", languages: [String] = [], spelling = true, downloads = "", asks = false, showsDownloads = true, extensions: [String] = [], proxy = "", inspector = false

    /// Keys that are missing in the file keep their usual value, so that an older file stays good.
    static func read(_ file: URL) -> Settings {
        guard let data = try? Data(contentsOf: file) else { return Settings() }
        if let have = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
           let usual = try? PropertyListEncoder().encode(Settings()), var all = try? PropertyListSerialization.propertyList(from: usual, options: [], format: nil) as? [String: Any] {
            for (k, v) in have { all[k] = v }
            if let whole = try? PropertyListSerialization.data(fromPropertyList: all, format: .xml, options: 0), let s = try? PropertyListDecoder().decode(Settings.self, from: whole) { return s.checked }
        }
        // A file that can't be read is kept beside the new one.
        try? FileManager.default.copyItem(at: file, to: file.appendingPathExtension("damaged"))
        return Settings()
    }
    func write(_ file: URL) throws {
        let e = PropertyListEncoder(); e.outputFormat = .xml
        try e.encode(self).write(to: file, options: .atomic); chmod(file.path, 0o600)
    }
    var checked: Settings {
        var s = self
        s.zoom = min(3, max(0.5, zoom)); s.corners = min(18, max(0, corners)); s.font = min(28, max(10, font))
        if search != "Custom", !SearchEngine.all.contains(where: { $0.name == search }) { s.search = "Google" }
        return s
    }
    var searchAddress: String { search == "Custom" && Settings.good(search: ownSearch) ? ownSearch : (SearchEngine.all.first { $0.name == search } ?? SearchEngine.all[0]).address }
    static func good(search: String) -> Bool { search.hasPrefix("https://") && search.contains("%s") && URL(string: search.replacingOccurrences(of: "%s", with: "a"))?.host?.contains(".") == true }
    static func good(proxy: String) -> Bool { proxy.isEmpty || proxy == "none" || ["http://", "https://", "socks5://"].contains { proxy.hasPrefix($0) } && URL(string: proxy)?.host != nil }
    var folder: String {
        if !downloads.isEmpty { return downloads }
        return FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first?.path ?? NSHomeDirectory() + "/Downloads"
    }
    @MainActor func apply(_ extensions: [Extension], trackers: [String]) {
        for (k, v) in [("tracking", tracking), ("thirdparty", thirdParty), ("calls", calls), ("javascript", javascript), ("images", images), ("graphics", graphics), ("strong", strong),
                       ("autoplay", autoplay), ("spelling", spelling), ("ask", asks), ("inspector", inspector)] { Engine.set(k, v) }
        Engine.set("font", "\(font)"); Engine.set("downloads", folder); Engine.set("languages", languages.joined(separator: "\n")); Engine.set("proxy", Settings.good(proxy: proxy) ? proxy : "")
        Core.search(searchAddress)
        let on = extensions.filter { self.extensions.contains($0.id) }
        Engine.use(on)
        let hosts = (blocks ? trackers : []) + on.flatMap(\.blocks)
        Engine.set("private-blocks", blocks ? trackers.joined(separator: "\n") : "")
        WebEngine.block(hosts.isEmpty ? [] : hosts + freeSites.map { "!" + $0 })
    }
}

/// An extension of Tern's own: a folder NAME.ternextension with Extension.plist, and the script, style sheet and hosts it names.
struct Extension: Identifiable, Equatable {
    let id: String, name: String, version: String, developer: String, summary: String, sites: [String], blocks: [String], script: String, style: String, early: Bool, folder: URL, builtIn: Bool
    struct Problem: Error { let text: String }

    static func host(_ s: String) -> Bool { s.contains(".") && s.count < 254 && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") } && !s.hasPrefix(".") && !s.hasSuffix(".") && s == s.lowercased() }
    init(_ folder: URL, builtIn: Bool = false) throws {
        guard let a = try? FileManager.default.attributesOfItem(atPath: folder.path), a[.type] as? FileAttributeType == .typeDirectory else { throw Problem(text: "Choose an ordinary extension folder.") }
        func text(_ name: String?) throws -> String {
            guard let name else { return "" }
            guard !name.contains("/"), !name.contains("\0"), !name.hasPrefix(".") else { throw Problem(text: "“\(name)” must lie in the extension’s own folder.") }
            let file = folder.appendingPathComponent(name)
            guard let a = try? FileManager.default.attributesOfItem(atPath: file.path), a[.type] as? FileAttributeType == .typeRegular else { throw Problem(text: "“\(name)” is missing or isn’t an ordinary file.") }
            guard (a[.size] as? NSNumber)?.intValue ?? 0 <= 1 << 20, let s = try? String(contentsOf: file, encoding: .utf8) else { throw Problem(text: "“\(name)” is larger than 1 MB or isn’t text.") }
            return s
        }
        let info = try text("Extension.plist")
        guard let d = try? PropertyListSerialization.propertyList(from: Data(info.utf8), options: [], format: nil) as? [String: Any], let id = d["Identifier"] as? String, let name = d["Name"] as? String, !name.isEmpty else { throw Problem(text: "Extension.plist needs a Name and an Identifier.") }
        guard !id.isEmpty, id.count < 80, id.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }) else { throw Problem(text: "The Identifier may only have letters, digits, dots and dashes.") }
        sites = d["Sites"] as? [String] ?? []; blocks = d["Block"] as? [String] ?? []
        for s in sites where s != "*" && !Extension.host(s) { throw Problem(text: "“\(s)” isn’t a site’s name, such as example.com.") }
        for s in blocks where !Extension.host(s) { throw Problem(text: "“\(s)” isn’t a host’s name.") }
        script = try text(d["Script"] as? String); style = try text(d["Style"] as? String)
        guard !(script + style).isEmpty || !blocks.isEmpty else { throw Problem(text: "It has no Script, Style or Block.") }
        guard (script + style).isEmpty || !sites.isEmpty else { throw Problem(text: "Sites must name where the script or style runs. “*” means everywhere.") }
        self.id = id; self.name = String(name.prefix(60)); version = d["Version"] as? String ?? "1.0"; developer = d["Developer"] as? String ?? "Unknown"; summary = String((d["Summary"] as? String ?? "").prefix(200))
        early = d["RunAt"] as? String == "start"; self.folder = folder; self.builtIn = builtIn
    }
    /// What it may do, in plain words.
    var reach: String {
        var all: [String] = []
        let place = sites.contains("*") ? "every website" : sites.prefix(3).joined(separator: ", ") + (sites.count > 3 ? " and \(sites.count - 3) more" : "")
        if !script.isEmpty { all.append("Can read and change what you see and type on \(place)") } else if !style.isEmpty { all.append("Changes the look of \(place)") }
        if !blocks.isEmpty { all.append("Blocks \(blocks.count) address\(blocks.count == 1 ? "" : "es")") }
        return all.joined(separator: " · ")
    }
    static func all(own: URL) -> [Extension] {
        func list(_ u: URL, _ builtIn: Bool) -> [Extension] { ((try? FileManager.default.contentsOfDirectory(at: u, includingPropertiesForKeys: nil)) ?? []).filter { $0.pathExtension == "ternextension" }.sorted { $0.path < $1.path }.compactMap { try? Extension($0, builtIn: builtIn) } }
        var ids = Set<String>()
        return (list(resources, true) + list(own, false)).filter { ids.insert($0.id).inserted }
    }
}

struct Loaded: Codable, Identifiable { var id: UInt32, name: String, path: String, address: String, state: Int32, done: Int64, total: Int64, speed: Int64, date: Date }
