import Foundation

for input in ["", "?", "https://", "http://example.org", "file:///etc/passwd", "data:text/plain,Hi",
              "javascript:alert(1)", "example.org:0", "example.org:65536", "example.org:abc",
              "https://me@example.org", "https://me:pw@example.org", "https://@example.org", "//example.org",
              "example.org\nfile", "mailto:user@example.org", "https://example.org\\@elsewhere.net",
              "view-source:https://example.org", "https://bad host.test", "file name@example.org", "/home/user", "~/secrets", "example.org/private notes", "custom:abc", "data:text/plain,Hi there", "https://%65xample.org",
              "https://example.org\u{202E}danger", "https://..example.com", "chrome://settings"] {
    precondition(Address.parse(input) == nil, "Should reject \(input)")
}
for (input, host) in [("example.org", "example.org"), ("HTTPS://example.org:443/path?q=ok#go", "example.org"),
                      ("localhost:9888", "localhost"), ("127.0.0.1:8888", "127.0.0.1")] {
    let url = Address.parse(input)
    precondition(url?.scheme == "https" && url?.host == host, "Should accept \(input)")
}
for input in ["swift", "C++ & boats", "東京 weather", "what is 5 + 2?", "how to use site:google.com", "swift?", "C# tutorial"] {
    for typed in [input, "? " + input] {
        let url = Address.parse(typed)!
        let parts = URLComponents(url: url, resolvingAgainstBaseURL: false)!
        precondition(parts.scheme == "https" && parts.host == "www.google.com" && parts.path == "/search")
        precondition(parts.queryItems == [URLQueryItem(name:"q", value:input)] && !url.absoluteString.contains("+"))
    }
}
for (_, host) in Address.shortcuts { precondition(Address.parse(host)?.host == host) }
precondition(Address.parse("https://www.google.com/search?q=a%2Bb&num=5")?.absoluteString == "https://www.google.com/search?q=a%2Bb&num=5")
print("HTTPS and Google address policy passed")
precondition(Core.tabs(.state)?.state.ids == [1])
precondition(Core.tabs(.add)?.state.active == 1)
precondition(Core.tabs(.background)?.state.active == 1)
precondition(Core.tabs(.select, id: 3)?.state.active == 2)
precondition(Core.tabs(.close, id: 3, last: "https://example.org")?.state.active == 1)
precondition(Core.tabs(.reopen)?.restored?.host == "example.org")
precondition(Core.tabs(.close, id: 3) == nil)
print("Rust tab state and reopen bridge passed")
precondition(Address.parse("swift programming", reader: true)?.host == "html.duckduckgo.com")
precondition(Address.parse("user:password@example.org", reader: true) == nil)
for (_, site) in Address.readerShortcuts { precondition(Address.parse(site, reader: true)?.scheme == "https") }
let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
defer { try? FileManager.default.removeItem(at: directory) }
let chosen = Address.parse("https://example.org/story")!
let story = SavedPage(chosen, "Ocean charts")
let first = try Library.access(in: directory) {
    $0.add(story, to: .bookmarks)
    $0.add(story, to: .history)
    $0.mobile.insert("example.org")
}
precondition(first.phone(chosen) && !first.phone(Address.parse("other.example.org")))
let again = try Library.access(in: directory) {
    $0.add(story, to: .bookmarks)
    $0.add(story, to: .history)
}
precondition(again.history.count == 1 && again.bookmarks.count == 1)
precondition(again.entries(.history, matching: "OCEAN").count == 1)
precondition(again.entries(.bookmarks, matching: "story").count == 1)
let many = try Library.access(in: directory) {
    for i in 0...500 { $0.add(SavedPage(URL(string: "https://example.org/\(i)")!, "Article"), to: .history) }
}
precondition(many.history.count == 500 && many.history.first?.url.lastPathComponent == "500")
let cleared = try Library.access(in: directory) { $0.history.removeAll() }
precondition(cleared.history.isEmpty && cleared.saved(chosen))
let removed = try Library.access(in: directory) { $0.remove(chosen, from: .bookmarks) }
precondition(!removed.saved(chosen))
print("Saved pages, filtering, history limit, independent clearing and exact site preferences passed")
