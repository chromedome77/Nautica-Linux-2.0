import Foundation
/// One cassette or disc in the drawer: a folder of music, a single track, or what was dropped together. `start` is where it begins in `files`: the loose tracks of a folder are one list, so that the music goes on with the next.
struct Album: Equatable, Sendable { let title, note: String, files: [URL], start: Int, home: URL?; var dropped = false
    /// The same music, whether it lies in the Music folder or was dropped.
    func same(_ o: Album) -> Bool { files == o.files && start == o.start }
    /// Always the same colour for the same title.
    func colour(of n: Int) -> Int { Int(title.utf8.reduce(UInt64(14695981039346656037)) { ($0 ^ UInt64($1)) &* 1099511628211 } >> 40 % UInt64(max(1, n))) }
    static func single(_ list: [URL], _ i: Int) -> Album { let name = list[i].deletingPathExtension().lastPathComponent, cut = name.range(of: " - "); return Album(title: cut.map { String(name[$0.upperBound...]) } ?? name, note: cut.map { String(name[..<$0.lowerBound]) } ?? "Single", files: list, start: i, home: nil) }
    static func whole(_ list: [URL], _ title: String, _ home: URL?) -> Album { Album(title: title, note: "\(list.count) track" + (list.count == 1 ? "" : "s"), files: list, start: 0, home: home) }
}
/// Everything there is to put in: ~/Music with its folders, and what was dropped before. Only places are kept, nothing is copied.
@MainActor final class Shelf {
    private(set) var albums: [Album] = [], version = 0, saved = true
    /// One entry for each cassette or disc that was dropped, newest first: its folder, or its files. So one can go without touching another that shares a track.
    private var drops: [[String]]
    private var turn = 0
    private static var file: URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/\(identity("CFBundleIdentifier"))/Shelf.plist") }
    init() { drops = (try? Data(contentsOf: Shelf.file)).flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) as? [[String]] } ?? [] }
    /// The stations of a tuner: each list once.
    var lists: [[URL]] { var o: [[URL]] = []; for a in albums where !o.contains(a.files) { o.append(a.files) }; return o }
    /// Looks through the folders beside the interface: a large collection, or a disk that has to wake up, takes a while.
    func scan(_ done: @escaping @MainActor () -> Void = {}) { turn += 1; let t = turn, d = drops, m = Mixtape().tracks, music = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Music")
        Task.detached { let found = Shelf.read(music, d, m); await MainActor.run { guard t == self.turn else { return }; if found != self.albums { self.albums = found; self.version += 1 }; done() } } }
    nonisolated static func read(_ music: URL, _ drops: [[String]], _ mix: [URL]) -> [Album] { let there = inside(music); var o = mix.isEmpty ? [] : [Album.whole(mix, "Mixtape", nil)]
        for d in drops { if var a = kept(d), !(there + o).contains(where: a.same) { a.dropped = true; o.append(a) } }; return o + there }
    /// What an entry is now; nothing while its disk is away.
    nonisolated private static func kept(_ d: [String]) -> Album? { let u = d.map { URL(fileURLWithPath: $0) }, t = Player.music(in: u); var dir: ObjCBool = false; guard !t.isEmpty else { return nil }; return u.count == 1 && FileManager.default.fileExists(atPath: d[0], isDirectory: &dir) && dir.boolValue ? .whole(t, u[0].lastPathComponent, u[0]) : these(t).first }
    /// Loose tracks one by one, then each folder that has music in it.
    nonisolated static func inside(_ folder: URL) -> [Album] { let loose = Player.music(in: [folder]); return loose.indices.prefix(400).map { Album.single(loose, $0) } + deeper(folder, 3) }
    /// At most `depth` folders down and 400 of them, so that a link that leads back can't go on for ever.
    nonisolated private static func deeper(_ folder: URL, _ depth: Int) -> [Album] { guard depth > 0 else { return [] }; var o: [Album] = []
        let dirs = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []).filter { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0.path, isDirectory: &d) && d.boolValue }.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
        for d in dirs where o.count < 400 { let t = Player.music(in: [d]); if !t.isEmpty { o.append(.whole(t, d.lastPathComponent, d)) }; o += deeper(d, depth - 1) }; return Array(o.prefix(400)) }
    /// Files that come together are one cassette or disc, each folder is its own.
    nonisolated static func these(_ urls: [URL]) -> [Album] { let folders = urls.filter { var d: ObjCBool = false; return FileManager.default.fileExists(atPath: $0.path, isDirectory: &d) && d.boolValue }, loose = Player.music(in: urls.filter { !folders.contains($0) })
        return (loose.isEmpty ? [] : loose.count == 1 ? [.single(loose, 0)] : [.whole(loose, loose[0].deletingLastPathComponent().lastPathComponent, nil)]) + folders.flatMap { f -> [Album] in let t = Player.music(in: [f]); return (t.isEmpty ? [] : [.whole(t, f.lastPathComponent, f)]) + deeper(f, 2) } }
    /// Puts something new in front. What is there already isn't added twice. Returns what it was, empty without music.
    func add(_ urls: [URL]) -> [Album] { let new = Shelf.these(urls); guard !new.isEmpty else { return [] }; let known = new.map { n in albums.first(where: n.same) ?? n }, fresh = new.filter { n in !albums.contains(where: n.same) }.map { a in var a = a; a.dropped = true; return a }
        if !fresh.isEmpty { turn += 1; drops.insert(contentsOf: fresh.map { a in a.home.map { [$0.path] } ?? a.files.map(\.path) }, at: 0); albums.insert(contentsOf: fresh, at: 0); version += 1; keep() }; return known }
    /// Takes something dropped out of the drawer. The files stay where they are.
    func remove(_ a: Album) { guard a.dropped else { return }; turn += 1; albums.removeAll { $0.dropped && $0.same(a) }; drops.removeAll { Shelf.kept($0)?.same(a) == true }; version += 1; keep() }
    private func keep() { do { try FileManager.default.createDirectory(at: Shelf.file.deletingLastPathComponent(), withIntermediateDirectories: true); try PropertyListSerialization.data(fromPropertyList: drops, format: .xml, options: 0).write(to: Shelf.file, options: .atomic); saved = true } catch { saved = false } }
}
