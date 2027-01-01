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
    var p: Palette { browser.palette }
    var s: Settings { browser.settings }
    var corner: CGFloat { CGFloat(s.corners) }
    var bar: CGFloat { s.compact ? 38 : 46 }

    func icon(_ symbol: String, _ hint: String, enabled: Bool = true, tint: Color? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 15, weight: .medium)).foregroundColor(tint ?? p.text).frame(width: 30, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).disabled(!enabled).opacity(enabled ? 1 : 0.35).help(hint)
    }

    var navigation: some View {
        let searching = browser.collection?.searchable == true
        return HStack(spacing: 3) {
            icon("chevron.left", "Back (⌘[)", enabled: browser.canBack) { browser.history(-1) }
            icon("chevron.right", "Forward (⌘])", enabled: browser.canForward) { browser.history(1) }
            icon(browser.loading ? "xmark" : "arrow.clockwise", browser.loading ? "Stop" : "Reload (⌘R)", enabled: !browser.start) { browser.reload() }
            if s.home { icon("house", "New tab page") { browser.newTab() } }
            HStack(spacing: 6) {
                if browser.start || searching || browser.collection != nil { Image(systemName: "magnifyingglass").foregroundColor(p.faint).font(.system(size: 14)).frame(width: 26) }
                else { icon("lock.fill", "This site: security, blocking and permissions", tint: p.faint) { browser.siteMenu() }.frame(width: 26) }
                AddressField(field: browser.field).frame(maxWidth: .infinity).frame(height: 24)
                if browser.current.windows, let build = browser.wineBuild, browser.collection == nil, !browser.reading {
                    Button(action: { browser.toggleWindows() }) { Text("Win 11").font(.system(size: 12, weight: .semibold)).foregroundColor(p.accent) }.buttonStyle(.plain).help("Windows build \(build) via Wine · Turn off Windows 11 for this tab")
                }
                if browser.collection == nil && !browser.start {
                    if browser.identity(browser.current, browser.current.address) == 1 && !browser.reading { Button(action: { browser.togglePhone() }) { Text("iPhone").font(.system(size: 12, weight: .medium)).foregroundColor(p.accent) }.buttonStyle(.plain).help("Use desktop site") }
                    if browser.canRead { icon(browser.reading ? "xmark" : "doc.text", browser.reading ? "Exit Reader" : "Reader (⇧⌘R)", tint: browser.reading ? p.accent : nil) { browser.toggleReader() } }
                    let saved = browser.library.saved(browser.current.address)
                    icon(saved ? "star.fill" : "star", saved ? "Remove bookmark (⌘D)" : "Add bookmark (⌘D)", tint: saved ? p.accent : nil) { browser.bookmark() }
                }
            }.padding(.leading, 8).padding(.trailing, 4).frame(height: s.compact ? 30 : 34).background(p.field).cornerRadius(min(corner * 1.7, s.compact ? 15 : 17)).padding(.horizontal, 6)
            if browser.current.space != nil { HStack(spacing: 6) { Image(systemName: "eyeglasses").font(.system(size: 13)); Text("Private").font(.system(size: 12, weight: .medium)) }.foregroundColor(p.accent).padding(.horizontal, 8) }
            icon("puzzlepiece.extension", "Extensions") { browser.part = .extensions; browser.panel(.settings) }
            icon("arrow.down.circle", "Downloads (⌘J)", tint: browser.visibleLoads.contains { $0.state == 0 } ? p.accent : nil) { browser.panel(.downloads) }
            icon("ellipsis", "Menu") { browser.pop(browser.menu) }
        }.padding(.horizontal, 8).frame(height: bar).background(p.toolbar)
    }

    var bookmarks: some View {
        HStack(spacing: 2) {
            ForEach(Array(browser.library.bookmarks.prefix(12)), id: \.url) { b in
                Button(action: { browser.visit(b.url) }) {
                    HStack(spacing: 6) { Image(systemName: "globe").font(.system(size: 11)).foregroundColor(p.faint); Text(verbatim: String(b.title.prefix(22))).font(.system(size: 12)).foregroundColor(p.text).lineLimit(1) }.padding(.horizontal, 8).frame(height: 26)
                }.buttonStyle(.plain).help(b.url.absoluteString)
            }
            Spacer(minLength: 0)
        }.padding(.horizontal, 10).frame(height: 30).frame(maxWidth: .infinity, alignment: .leading).clipped().background(p.toolbar)
    }

    var home: some View {
        let hidden = browser.current.space != nil, visits = hidden ? [] : browser.frequent
        return VStack(spacing: 24) {
            if hidden {
                Image(systemName: "eyeglasses").font(.system(size: 44)).foregroundColor(p.accent)
                Text("Private Tab").font(.system(size: 26, weight: .semibold)).foregroundColor(p.text)
                Text("Private tabs share cookies until the last one closes. Visits stay out of history and extensions are off. Bookmarks and downloaded files stay. Sites and your network can still see your activity.").font(.system(size: 13)).foregroundColor(p.faint).multilineTextAlignment(.center).frame(width: 430)
            } else { Text("Tern").font(.system(size: 54, weight: .semibold)).foregroundColor(p.text) }
            if let message = browser.engineIssue {
                VStack(spacing: 6) { Text("Full browsing needs Page sandbox").font(.headline); Text(message).font(.caption) }.foregroundColor(p.text)
            }
            Button(action: { browser.locate() }) {
                HStack(spacing: 12) { Image(systemName: "magnifyingglass").font(.system(size: 16)); Text("Search \(s.search == "Custom" ? "the web" : s.search) or type an address").font(.system(size: 14)); Spacer() }
                    .foregroundColor(p.faint).padding(.horizontal, 18).frame(width: 520, height: 46).background(p.toolbar).cornerRadius(min(23, corner * 2.3)).overlay(RoundedRectangle(cornerRadius: min(23, corner * 2.3)).stroke(p.field, lineWidth: 1))
            }.buttonStyle(.plain)
            if !hidden {
                let shown: [(String, URL)] = visits.isEmpty ? Address.shortcuts.compactMap { n, a in Address.parse(a).map { (n, $0) } } : visits.map { (($0.url.host ?? "").replacingOccurrences(of: "www.", with: ""), URL(string: "https://" + ($0.url.host ?? "")) ?? $0.url) }
                HStack(alignment: .top, spacing: 6) {
                    ForEach(shown, id: \.1) { name, url in
                        Button(action: { browser.visit(url) }) {
                            VStack(spacing: 8) {
                                Text(name.prefix(1).uppercased()).font(.system(size: 19, weight: .semibold)).foregroundColor(p.accent).frame(width: 46, height: 46).background(p.field).cornerRadius(23)
                                Text(name).font(.system(size: 11)).foregroundColor(p.text).lineLimit(1).frame(width: 74)
                            }.frame(width: 80, height: 80)
                        }.buttonStyle(.plain).help(url.absoluteString)
                    }
                }
            }
        }.padding(.bottom, 50).frame(maxWidth: .infinity, maxHeight: .infinity).background { backdrop }
            .overlay(alignment: .bottomTrailing) { icon("pencil", "Change theme and background") { browser.part = .appearance; browser.panel(.settings) }.background(p.toolbar).cornerRadius(15).padding(16) }
    }
    @ViewBuilder var backdrop: some View {
        if s.backdrop == "picture", browser.current.space == nil, let image = browser.backdropPicture { ZStack { Image(nsImage: image).resizable().scaledToFill(); p.page.opacity(0.55) }.clipped() }
        else if s.backdrop == "gradient" { LinearGradient(colors: [p.frame, p.page], startPoint: .top, endPoint: .bottom) }
        else { p.page }
    }

    var body: some View {
        VStack(spacing: 0) {
            if !browser.full {
                TabStrip(browser: browser, palette: p)
                navigation
                if s.bookmarkBar, !browser.library.bookmarks.isEmpty, browser.current.space == nil { bookmarks }
                if browser.finding {
                    HStack(spacing: 8) {
                        Spacer()
                        AddressField(field: browser.findField).frame(width: 220, height: 24)
                        Text(browser.findField.stringValue.isEmpty ? "" : "\(browser.found.now) of \(browser.found.count)").font(.system(size: 12)).foregroundColor(p.faint).frame(width: 74)
                        icon("chevron.left", "Previous (⇧⌘G)") { browser.find(false) }
                        icon("chevron.right", "Next (⌘G)") { browser.find(true) }
                        icon("xmark", "Close (Esc)") { browser.toggleFind(false) }
                    }.padding(.horizontal, 10).frame(height: 38).background(p.toolbar)
                }
                ForEach(browser.suggestions, id: \.url) { hit in
                    Button(action: { browser.visit(hit.url) }) {
                        HStack(spacing: 12) {
                            Image(systemName: browser.library.saved(hit.url) ? "star" : "clock").font(.system(size: 13)).foregroundColor(p.faint).frame(width: 20)
                            Text(verbatim: hit.title).font(.system(size: 13)).foregroundColor(p.text).lineLimit(1)
                            Text(verbatim: hit.url.host ?? "").font(.system(size: 12)).foregroundColor(p.accent).lineLimit(1)
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 22).frame(height: 32).contentShape(Rectangle()).background(p.toolbar)
                    }.buttonStyle(.plain)
                }
                if let notice = browser.current.notice {
                    HStack(spacing: 10) {
                        Text(notice).font(.system(size: 12)).foregroundColor(p.text).lineLimit(2)
                        Spacer()
                        if notice.hasPrefix("Downloading “") || notice.hasSuffix(" downloaded.") { Button(action: { browser.current.notice = nil; browser.panel(.downloads) }) { Text("Show").font(.system(size: 12, weight: .semibold)).foregroundColor(p.accent) }.buttonStyle(.plain) }
                        icon("xmark", "Dismiss") { browser.current.notice = nil; browser.refresh() }
                    }.padding(.horizontal, 14).frame(height: 36).background(p.field)
                }
                if let page = browser.page, page.isLoading, browser.collection == nil {
                    GeometryReader { g in p.accent.frame(width: g.size.width * min(1, max(0.05, page.progress)), height: 2) }.frame(height: 2).background(p.toolbar)
                } else { p.field.frame(height: 1) }
            }
            if let k = browser.picker { PickerView(browser: browser, picker: k, p: p) }
            else if let q = browser.question {
                VStack(alignment: .leading, spacing: 12) {
                    Text(q.title).font(.system(size: 16, weight: .semibold)).foregroundColor(p.text)
                    Text(q.text).font(.system(size: 13)).foregroundColor(p.faint).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) {
                        Spacer()
                        Button(action: { browser.answer(true) }) { Text(q.verb).font(.system(size: 13, weight: .semibold)).foregroundColor(.white).padding(.horizontal, 16).frame(height: 32).background(Color(red: 0.8, green: 0.16, blue: 0.16)).cornerRadius(8) }.buttonStyle(.plain)
                        Button(action: { browser.answer(false) }) { Text("Cancel").font(.system(size: 13, weight: .semibold)).foregroundColor(p.onAccent).padding(.horizontal, 20).frame(height: 32).background(p.accent).cornerRadius(8) }.buttonStyle(.plain)
                    }.padding(.top, 8)
                }.padding(24).frame(width: 440).background(p.toolbar).cornerRadius(14).overlay(RoundedRectangle(cornerRadius: 14).stroke(p.field, lineWidth: 1)).frame(maxWidth: .infinity, maxHeight: .infinity).background(p.page)
            } else if let list = browser.collection {
                switch list {
                case .settings: SettingsView(browser: browser)
                case .downloads: DownloadsView(browser: browser)
                default: LibraryView(browser: browser, list: list).id(list.rawValue).background(p.page)
                }
            } else if browser.start { home }
            else if browser.current.reader.busy {
                ProgressView("Opening in Reader…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let article = browser.current.reader.article {
                Reading(browser: browser, article: article).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let problem = browser.current.problem {
                VStack(spacing: 12) {
                    Image(systemName: "globe").font(.system(size: 40)).foregroundColor(p.faint)
                    Text("Can’t open this page").font(.title2).foregroundColor(p.text)
                    Text(problem).foregroundColor(p.faint)
                    Button(action: { if browser.engineIssue != nil { browser.toggleReader() } else { browser.reload() } }) {
                        Text(browser.engineIssue == nil ? "Try Again" : "Open in Reader").padding(.horizontal, 16).frame(height: 30).foregroundColor(p.onAccent).background(p.accent).cornerRadius(8)
                    }.buttonStyle(.plain)
                }.padding(20).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let page = browser.page {
                PageSurface(page: page).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { p.page }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(p.page).preferredColorScheme(s.mode == "auto" ? nil : p.dark ? .dark : .light)
    }
}
