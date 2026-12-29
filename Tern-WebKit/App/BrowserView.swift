import SwiftUI
import PacificWeb

// The two AppKit controls keep their native input focus and WebKit surface across SwiftUI updates.
private struct AddressField: NSViewRepresentable {
    let field: NSTextField
    func makeNSView(context: Context) -> NSTextField { field }
    func updateNSView(_ view: NSTextField, context: Context) {}
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSTextField, context: Context) -> CGSize? {
        CGSize(width: proposal.width ?? 145, height: 24)
    }
}

private final class PageSlot: NSView {
    override var isFlipped: Bool { true }
    override func layout() {
        if let view = subviews.first, view.frame != bounds { view.frame = bounds }
    }
}

private struct PageSurface: NSViewRepresentable {
    let page: PacificWebView
    func makeNSView(context: Context) -> PageSlot { PageSlot(frame: .zero) }
    func updateNSView(_ slot: PageSlot, context: Context) {
        if page.superview !== slot {
            for view in slot.subviews { view.removeFromSuperview() }
            slot.addSubview(page)
            slot.needsLayout = true
        }
    }
}

@MainActor struct BrowserView: View {
    unowned let browser: Browser
    @Environment(\.colorScheme) var scheme
    var dark: Bool { scheme == .dark }
    var paper: Color { dark ? Color(red: 0.12, green: 0.14, blue: 0.18) : .white }
    var strip: Color { dark ? Color(red: 0.085, green: 0.1, blue: 0.14) : Color(red: 0.91, green: 0.93, blue: 0.96) }

    func icon(_ symbol: String, _ hint: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).frame(width: 28, height: 28)
        }.buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35).help(hint)
    }

    var tabs: some View {
        GeometryReader { proxy in
            let total = browser.tabs.count
            let count = min(total, max(1, Int((proxy.size.width - 130) / 150)))
            let first = min(max(0, browser.index - count + 1), total - count)
            let span = min(216, (proxy.size.width - 112) / CGFloat(count) - 5)
            HStack(spacing: 5) {
                ForEach(first..<(first + count), id: \.self) { i in
                    let tab = browser.tabs[i]
                    let active = browser.index == i
                    HStack(spacing: 0) {
                        Button(action: { browser.select(i) }) {
                            HStack(spacing: 7) {
                                if let image = tab.icon { Image(nsImage: image).resizable().frame(width: 15, height: 15) }
                                else { Image(systemName: tab.address == nil ? "house" : "globe").font(.system(size: 13)) }
                                Text(verbatim: tab.name).font(.system(size: 12, weight: active ? .semibold : .regular)).lineLimit(1)
                                Spacer(minLength: 0)
                            }.padding(.leading, 10).frame(width: span - 30, height: 30)
                        }.buttonStyle(.plain)
                        Button(action: { browser.close(i) }) {
                            Image(systemName: "xmark").font(.system(size: 10)).frame(width: 26, height: 26)
                        }.buttonStyle(.plain).help("Close tab")
                    }.frame(width: span, height: 30).background(active ? paper : Color.clear).cornerRadius(8)
                }
                icon("plus", "New tab") { browser.newTab() }
                Spacer(minLength: 0)
                if total > count { icon("chevron.down", "All tabs") { browser.tabList() } }
                icon("ellipsis", "Browse") { browser.pop(browser.menu) }
            }.padding(.horizontal, 8).frame(height: 41)
        }.frame(height: 41).background(strip)
    }

    var navigation: some View {
        HStack(spacing: 6) {
            icon("chevron.left", "Back", enabled: browser.canBack) { browser.history(-1) }
            icon("chevron.right", "Forward", enabled: browser.canForward) { browser.history(1) }
            icon(browser.loading ? "xmark" : "arrow.clockwise", "Reload or stop", enabled: !browser.start) { browser.reload() }
            HStack(spacing: 9) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).font(.system(size: 14))
                AddressField(field: browser.field).frame(maxWidth: .infinity).frame(height: 24)
                if browser.collection == nil && !browser.start {
                    if browser.library.phone(browser.current.address) && !browser.reading {
                        Button(action: { browser.togglePhone() }) {
                            Text("iPhone").font(.system(size: 12, weight: .medium)).foregroundColor(.blue)
                        }.buttonStyle(.plain).help("Use desktop site")
                    }
                    if browser.canRead {
                        Button(action: { browser.toggleReader() }) {
                            if browser.reading { Text("Exit Reader").font(.system(size: 12, weight: .medium)).foregroundColor(.blue) }
                            else { Image(systemName: "doc.text").font(.system(size: 15)).frame(width: 22, height: 28) }
                        }.buttonStyle(.plain).help("Toggle Reader (⇧⌘R)")
                    }
                    let saved = browser.library.saved(browser.current.address)
                    Button(action: { browser.bookmark() }) {
                        Image(systemName: saved ? "star.fill" : "star").font(.system(size: 16))
                            .foregroundColor(saved ? .blue : .primary).frame(width: 22, height: 28)
                    }.buttonStyle(.plain).help(saved ? "Remove bookmark (⌘D)" : "Add bookmark (⌘D)")
                }
                Button(action: { browser.submit() }) {
                    Text(browser.collection == nil ? "Go" : "Open").font(.system(size: 13, weight: .semibold)).foregroundColor(.white)
                        .frame(width: 54, height: 28).background(Color.blue).cornerRadius(8)
                }.buttonStyle(.plain)
            }.padding(.leading, 12).padding(.trailing, 4).frame(height: 36)
                .background(Color.primary.opacity(0.065)).cornerRadius(11)
        }.padding(.horizontal, 12).frame(height: 52).background(paper)
    }

    var home: some View {
        let shortcuts = Address.shortcuts
        let symbols = ["magnifyingglass","envelope.fill","folder.fill","doc.text.fill","map.fill","play.fill"]
        let colors: [Color] = [.blue, .red, .green, .indigo, .orange, .red]
        return VStack(spacing: 17) {
            HStack(spacing: 9) {
                if let icon = NSImage(contentsOfFile: Bundle.main.bundlePath + "/Contents/Resources/AppIcon.png") {
                    Image(nsImage: icon).resizable().frame(width: 52, height: 52)
                }
                Text("Tern").font(.system(size: 38, weight: .semibold))
            }
            if let message = browser.engineIssue {
                VStack(spacing: 6) {
                    Text("Full browsing needs Page sandbox").font(.headline)
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Text("Search Google or enter an HTTPS address above").foregroundStyle(.secondary).font(.system(size: 14))
            }
            HStack(spacing: 8) {
                ForEach(0..<shortcuts.count, id: \.self) { n in
                    Button(action: {
                        if let url = Address.parse(shortcuts[n].1) { browser.visit(url) }
                    }) {
                        VStack(spacing: 8) {
                            Image(systemName: symbols[n]).font(.system(size: 21, weight: .medium))
                                .foregroundColor(colors[n]).frame(width: 46, height: 46).background(paper).cornerRadius(14)
                            Text(shortcuts[n].0).font(.system(size: 12)).lineLimit(1)
                        }.frame(width: 70, height: 80)
                    }.buttonStyle(.plain)
                }
            }.padding(.top, 9)
            HStack(spacing: 24) {
                Button(action: { browser.panel(.bookmarks) }) { Label("Bookmarks", systemImage: "star") }
                Button(action: { browser.panel(.history) }) { Label("History", systemImage: "clock") }
            }.buttonStyle(.plain).foregroundColor(.blue)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(LinearGradient(colors: [strip, paper], startPoint: .top, endPoint: .bottom))
    }

    var body: some View {
        VStack(spacing: 0) {
            tabs
            navigation
            if let notice = browser.current.notice {
                HStack {
                    Text(notice).font(.system(size: 12)).lineLimit(2)
                    Spacer()
                    icon("xmark", "Dismiss") { browser.current.notice = nil; browser.refresh() }
                }.padding(.horizontal, 14).frame(height: 36).background(strip)
            }
            if let page = browser.page, page.isLoading {
                GeometryReader { p in
                    Color.blue.frame(width: p.size.width * min(1, max(0.05, page.progress)), height: 2)
                }.frame(height: 2)
            } else { Divider() }
            if let list = browser.collection {
                LibraryView(browser: browser, list: list).id(list.rawValue)
            } else if browser.start { home }
            else if browser.current.reader.busy {
                ProgressView("Opening in Reader…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let article = browser.current.reader.article {
                Reading(browser: browser, article: article).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let problem = browser.current.problem {
                VStack(spacing: 12) {
                    Image(systemName: "globe").font(.system(size: 40)).foregroundStyle(.secondary)
                    Text("Can’t open this page").font(.title2)
                    Text(problem).foregroundStyle(.secondary)
                    Button(action: { if browser.engineIssue != nil { browser.toggleReader() } else { browser.reload() } }) {
                        Text(browser.engineIssue == nil ? "Try Again" : "Open in Reader")
                            .padding(.horizontal, 16).frame(height: 30).foregroundColor(.white).background(Color.blue).cornerRadius(8)
                    }.buttonStyle(.plain)
                }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let page = browser.page {
                PageSurface(page: page).frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(paper)
    }
}
