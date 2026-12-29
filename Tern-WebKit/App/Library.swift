import Foundation
import Glibc

struct SavedPage: Codable {
    let url: URL
    let title: String
    let date: Date

    init(_ url: URL, _ title: String) {
        self.url = url
        self.title = String(title.prefix(160))
        date = Date()
    }
}

enum CollectionView: String {
    case bookmarks = "Bookmarks", history = "History"
}

struct Library: Codable {
    var bookmarks: [SavedPage] = []
    var history: [SavedPage] = []
    var mobile: Set<String> = []

    func entries(_ list: CollectionView, matching query: String) -> [SavedPage] {
        let entries = list == .history ? history : bookmarks
        guard !query.isEmpty else { return entries }
        return entries.filter { $0.title.localizedCaseInsensitiveContains(query) ||
            $0.url.absoluteString.localizedCaseInsensitiveContains(query) }
    }
    func saved(_ url: URL?) -> Bool { bookmarks.contains { $0.url == url } }
    func phone(_ url: URL?) -> Bool { mobile.contains(url?.host?.lowercased() ?? "") }

    mutating func add(_ page: SavedPage, to list: CollectionView) {
        remove(page.url, from: list)
        if list == .history {
            history.insert(page, at: 0)
            if history.count > 500 { history.removeLast() }
        } else { bookmarks.insert(page, at: 0) }
    }

    mutating func remove(_ url: URL, from list: CollectionView) {
        if list == .history { history.removeAll { $0.url == url } }
        else { bookmarks.removeAll { $0.url == url } }
    }

    // Links opened from another app can start another process with the same profile.
    static func access(in folder: URL, change: ((inout Library) -> Void)? = nil) throws -> Library {
        let fm = FileManager.default
        try fm.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let lock = open(folder.appendingPathComponent("library.lock").path, O_CREAT | O_RDWR | O_CLOEXEC | O_NOFOLLOW, 0o600)
        guard lock >= 0 else { throw CocoaError(.fileWriteNoPermission) }
        defer { close(lock) }
        guard flock(lock, LOCK_EX) == 0 else { throw CocoaError(.fileLocking) }
        let file = folder.appendingPathComponent("library.json")
        var value = fm.fileExists(atPath: file.path) ? try JSONDecoder().decode(Library.self, from: Data(contentsOf: file)) : Library()
        if let change {
            change(&value)
            try JSONEncoder().encode(value).write(to: file, options: .atomic)
        }
        return value
    }
}
