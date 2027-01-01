import SwiftUI

// Only the fill extends past the tab. The shoulders never steal a neighbour's clicks.
private struct SelectedTab: Shape {
    let radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let r = radius, foot = min(r, 8)
        let left = rect.minX, right = rect.maxX, top = rect.minY, bottom = rect.maxY
        var path = Path()
        path.addArc(center: CGPoint(x: left - foot, y: bottom - foot), radius: foot, startAngle: .degrees(90), endAngle: .degrees(0), clockwise: true)
        path.addArc(center: CGPoint(x: left + r, y: top + r), radius: r, startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false)
        path.addArc(center: CGPoint(x: right - r, y: top + r), radius: r, startAngle: .degrees(-90), endAngle: .degrees(0), clockwise: false)
        path.addArc(center: CGPoint(x: right + foot, y: bottom - foot), radius: foot, startAngle: .degrees(180), endAngle: .degrees(90), clockwise: true)
        path.closeSubpath()
        return path
    }
}

@MainActor private struct StripButton: View {
    let symbol: String, hint: String, ink: Color, action: () -> Void
    @State private var over = false
    var body: some View {
        let close = symbol == "xmark", size: CGFloat = close ? 22 : 30
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: close ? 10 : 14, weight: .medium))
                .foregroundColor(ink.opacity(over ? 1 : 0.8)).frame(width: size, height: size)
                .background(Circle().fill(ink.opacity(over ? 0.12 : 0)))
                .frame(width: close ? 26 : 32, height: 34).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.help(hint)
    }
}

@MainActor struct TabStrip: View {
    unowned let browser: Browser
    let palette: Palette
    @State private var hovered: Int?
    @State private var dragged: UInt64?
    @State private var shift: CGFloat = 0
    private static let mark = NSImage(contentsOfFile: Bundle.main.bundlePath + "/Contents/Resources/AppIcon.png")

    @ViewBuilder private func favicon(_ tab: Tab) -> some View {
        if tab.space == nil, let image = tab.icon ?? (tab.address == nil ? Self.mark : nil) {
            Image(nsImage: image).resizable().frame(width: 16, height: 16)
        } else {
            Image(systemName: tab.space == nil ? "globe" : "eyeglasses")
                .font(.system(size: 14)).foregroundColor(palette.faint).frame(width: 16, height: 16)
        }
    }

    private func tab(_ i: Int, width: CGFloat, last: Int) -> some View {
        let tab = browser.tabs[i], active = browser.index == i, over = hovered == i
        let radius: CGFloat = browser.settings.squareTabs ? 2 : min(CGFloat(browser.settings.corners), 15)
        let divider = i < last && !active && i + 1 != browser.index && !over && hovered != i + 1
        let compact = width < 136, showClose = !compact || active || over
        let trailing: CGFloat = compact ? 2 : 7
        return HStack(spacing: 0) {
            HStack(spacing: compact ? 5 : 9) {
                favicon(tab)
                Text(verbatim: tab.name).font(.system(size: compact ? 12 : 13, weight: active ? .medium : .regular))
                    .foregroundColor(palette.text).opacity(tab.sleepName != nil ? 0.6 : active ? 1 : 0.8).lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }.padding(.leading, compact ? 8 : 13).padding(.trailing, showClose ? 0 : 8)
                .frame(width: showClose ? width - 26 - trailing : width, height: 36).contentShape(Rectangle())
                .help(tab.name)
                .gesture(DragGesture(minimumDistance: 6).onChanged { dragged = tab.id; shift = $0.translation.width }.onEnded { g in
                    let to = min(browser.tabs.count - 1, max(0, i + Int((g.translation.width / width).rounded())))
                    dragged = nil; shift = 0
                    if to != i { browser.move(tab, to: to) }
                })
            if showClose {
                StripButton(symbol: "xmark", hint: "Close tab (⌘W)", ink: palette.text) { browser.close(i) }
                    .padding(.trailing, trailing)
            }
        }.frame(width: width, height: 36).contentShape(Rectangle())
            .onTapGesture { browser.select(i) }
            .background {
                if active { SelectedTab(radius: radius).fill(palette.toolbar) }
                else if over {
                    RoundedRectangle(cornerRadius: radius).fill(palette.toolbar.opacity(0.62)).padding(.horizontal, 2).padding(.vertical, 3)
                }
            }
            .overlay(alignment: .trailing) { if divider { palette.text.opacity(0.21).frame(width: 1, height: 17) } }
            .onHover { inside in
                if inside { hovered = i } else if hovered == i { hovered = nil }
            }
            .offset(x: dragged == tab.id ? shift : 0)
            .zIndex(dragged == tab.id ? 2 : active ? 1 : 0)
    }

    var body: some View {
        GeometryReader { proxy in
            let total = browser.tabs.count, available = proxy.size.width - 90
            let count = min(total, max(1, Int(available / 96)))
            let first = min(max(0, browser.index - count + 1), total - count)
            let width = min(224, max(96, floor(available / CGFloat(count))))
            HStack(alignment: .center, spacing: 0) {
                ForEach(first..<(first + count), id: \.self) { i in tab(i, width: width, last: first + count - 1) }
                StripButton(symbol: "plus", hint: browser.current.space == nil ? "New tab (⌘T)" : "New private tab (⌘T)", ink: palette.text) { browser.newTab() }
                    .id(width * CGFloat(count)).padding(.leading, 6)
                Spacer(minLength: 0)
                StripButton(symbol: "chevron.down", hint: "Search tabs", ink: palette.text) { browser.tabList() }
            }.padding(.horizontal, 10).frame(height: 42, alignment: .bottom)
        }.frame(height: 42).background(palette.frame)
    }
}
