import SwiftUI

@MainActor struct LibraryView: View {
    unowned let browser: Browser
    let list: CollectionView
    @State private var confirming = false
    @State private var limit = 40

    var body: some View {
        let pages = browser.library.entries(list, matching: browser.filter)
        VStack(spacing: 14) {
            HStack {
                Image(systemName: list == .bookmarks ? "bookmark" : "clock").foregroundColor(.blue)
                Text(list.rawValue).font(.title2)
                Spacer()
                if list == .history && !browser.library.history.isEmpty {
                    if confirming {
                        Button("Cancel") { confirming = false }
                        Button(action: { browser.save { $0.history.removeAll() }; confirming = false }) {
                            Text("Clear All History").foregroundColor(.red)
                        }.buttonStyle(.plain)
                    } else {
                        Button("Clear History…") { confirming = true }
                    }
                }
                Button("Done") { browser.panel(nil) }
            }
            Divider()
            if pages.isEmpty {
                Spacer()
                Text(!browser.filter.isEmpty ? "No matches" : list == .history ? "No history yet" : "No bookmarks yet").font(.headline)
                Text(!browser.filter.isEmpty ? "Try a different title or address." : list == .history ?
                     "The last 500 pages you visit appear here." : "Use the star or press ⌘D to save a page.").foregroundStyle(.secondary)
                Spacer()
            } else {
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(pages.prefix(limit)), id: \.url) { entry in
                            HStack(spacing: 12) {
                                Button(action: { browser.visit(entry.url) }) {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(verbatim: entry.title).font(.system(size: 14, weight: .medium)).lineLimit(1)
                                        Text(verbatim: entry.url.absoluteString).font(.system(size: 12)).foregroundStyle(.secondary).lineLimit(1)
                                    }.frame(maxWidth: .infinity, alignment: .leading)
                                }.buttonStyle(.plain).help(entry.url.absoluteString)
                                if list == .history {
                                    Text(verbatim: DateFormatter.localizedString(from: entry.date, dateStyle: .short, timeStyle: .short))
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Button(action: { browser.save { $0.remove(entry.url, from: list) } }) {
                                    Image(systemName: "xmark").frame(width: 24, height: 26).foregroundStyle(.secondary)
                                }.buttonStyle(.plain).help(list == .history ? "Remove from history" : "Remove bookmark")
                            }.frame(height: 58)
                            Divider()
                        }
                        if pages.count > limit { Button("Show More") { limit += 40 }.padding(12) }
                    }
                }
            }
        }.padding(20).frame(maxWidth: 800, maxHeight: .infinity).frame(maxWidth: .infinity)
    }
}
