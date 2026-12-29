import AppKit
import SwiftUI

@main
struct CitrixDesk: App {
    @StateObject var desk = Desk()
    var body: some Scene {
        WindowGroup("Citrix Desk") { Home(desk: desk) }
            .windowResizability(.contentSize)
            .commands {
                CommandGroup(replacing: .appInfo) {
                    Button("About Citrix Desk") {
                        let info = Bundle.main.infoDictionary ?? [:]
                        let alert = NSAlert()
                        alert.messageText = "Citrix Desk"
                        alert.informativeText = "Version \(info["CFBundleShortVersionString"] as? String ?? "") (build \(info["CFBundleVersion"] as? String ?? ""))\n\(info["CFBundleDeveloperName"] as? String ?? "")"
                        alert.addButton(withTitle: "OK")
                        _ = alert.runModal()
                    }
                }
                CommandMenu("Workspace") {
                    Button("Add Workspace…") { desk.navigate(.setup) }.keyboardShortcut("n", modifiers: [.command, .shift])
                    Button("Refresh") { desk.reload() }.keyboardShortcut("r").disabled(desk.waiting)
                    if desk.gateway != nil {
                        Button("Sign In to Saved Gateway") { desk.signIn() }.disabled(desk.waiting)
                    }
                    Divider()
                    Button("Open ICA File…") { desk.chooseFile() }.keyboardShortcut("o").disabled(desk.waiting)
                    Button("Open Citrix Workspace") { desk.handOff() }.keyboardShortcut("w", modifiers: [.command, .shift])
                }
            }
    }
}

private func asset(_ name: String) -> NSImage? {
    guard let executable = Bundle.main.executableURL else { return nil }
    let contents = executable.deletingLastPathComponent().deletingLastPathComponent()
    let file = contents.appendingPathComponent("Resources/" + name + ".png")
    if let image = NSImage(contentsOf: file) { return image }
    let folder = name == "AppIcon" ? "AppIcon.appiconset" : "Coast.imageset"
    return NSImage(contentsOf: contents.appendingPathComponent("Assets/" + folder + "/" + name + ".png"))
}

let coast = asset("Coast")
let mark = asset("AppIcon")

struct Home: View {
    @ObservedObject var desk: Desk
    @Environment(\.colorScheme) var scheme
    private var dark: Bool { scheme == .dark }
    private var link: Color { dark ? Color(red: 0.47, green: 0.74, blue: 1) : Color(red: 0.12, green: 0.34, blue: 0.8) }
    private var ink: Color { dark ? Color.white : Color(red: 0.075, green: 0.118, blue: 0.24) }
    private var paper: Color { dark ? Color(red: 0.113, green: 0.124, blue: 0.16) : Color.white }
    private var blue: Color { Color(red: 0.15, green: 0.345, blue: 0.895) }
    var body: some View {
        HStack(spacing: 0) {
            if let coast { Image(nsImage: coast).resizable().frame(width: 300, height: 480) }
            VStack(spacing: 0) {
                page.frame(width: 362, height: 414)
                Divider().frame(width: 362)
                footer.frame(width: 362, height: 65)
            }.frame(width: 444, height: 480).background(paper)
        }
        .frame(width: 744, height: 480)
        .onAppear { desk.start() }
        .dropDestination(for: URL.self) { list, _ in desk.drop(list) }
    }

    @ViewBuilder var page: some View {
        switch desk.screen {
        case .setup: setup
        case .stores: workspaces
        case let .apps(url): catalog(url)
        case let .confirm(url): confirm(url)
        }
    }

    func header(_ text: String) -> some View {
        Text(text).font(.system(size: 26, weight: .bold)).foregroundStyle(ink).lineLimit(1)
    }

    func info(_ fallback: String) -> some View {
        Text(desk.waiting ? desk.busy : desk.note.isEmpty ? fallback : desk.note)
            .font(.system(size: 14)).foregroundStyle(desk.failed ? (dark ? Color(red: 1, green: 0.58, blue: 0.54) : Color(red: 0.72, green: 0.13, blue: 0.15)) : ink.opacity(0.68))
            .lineLimit(2).frame(width: 362, height: 43, alignment: .leading)
    }

    func primary(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.white)
                .frame(width: 362, height: 41)
                .background(RoundedRectangle(cornerRadius: 10).fill(blue))
        }.buttonStyle(.plain)
    }

    func textLink(_ title: String, symbol: String = "", action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if !symbol.isEmpty { Image(systemName: symbol).font(.system(size: 15)) }
                Text(title).font(.system(size: 13, weight: .medium))
            }.foregroundStyle(link).frame(height: 28)
        }.buttonStyle(.plain)
    }

    var setup: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                if let mark { Image(nsImage: mark).resizable().frame(width: 60, height: 60) }
                Spacer()
                if !desk.stores.isEmpty { textLink("Workspaces", symbol: "chevron.left") { desk.navigate(.stores) } }
            }.frame(width: 362, height: 64)
            header("Connect to Citrix").padding(.top, 14)
            info(desk.setupHint).padding(.top, 4)
            HStack(spacing: 0) {
                Text(desk.emailSelected ? "Work email" : "Workspace address").font(.system(size: 13, weight: .semibold)).foregroundStyle(ink)
                Spacer()
                if let gateway = desk.gateway, !desk.parentSelected {
                    textLink(desk.savedSelected ? "Clear" : "Use saved gateway") {
                        desk.input = desk.savedSelected ? "" : gateway
                    }.disabled(desk.waiting)
                }
            }.frame(width: 362, height: 28).padding(.top, 7)
            TextField("Workspace address or work email", text: $desk.input)
                .textFieldStyle(.roundedBorder).controlSize(.large)
                .onSubmit { desk.submit() }
                .onChange(of: desk.input) { if !desk.waiting { desk.message() } }
                .disabled(desk.waiting)
                .frame(width: 362, height: 40).padding(.top, 4)
            if desk.waiting {
                Button("Cancel") { desk.cancel() }.controlSize(.large).frame(width: 362, height: 41).padding(.top, 12)
            } else {
                primary(desk.primaryTitle) {
                    desk.submit()
                }.padding(.top, 12)
            }
            HStack(spacing: 0) {
                if desk.emailSelected {
                    textLink("Use workspace address") { desk.input = "" }
                    Spacer()
                } else {
                    textLink("Use work email") { desk.handOff() }
                    Spacer()
                    if desk.savedSelected {
                        textLink("Connect in app", symbol: "desktopcomputer") { desk.connect() }
                    } else {
                        textLink("Open in browser", symbol: "arrow.up.right") { desk.website() }
                    }
                }
            }.frame(width: 362, height: 34).padding(.top, 10).disabled(desk.waiting)
        }.frame(width: 362, height: 414)
    }

    @ViewBuilder var footer: some View {
        if case .confirm = desk.screen {
            textLink("Cancel") { desk.navigate(desk.previous) }
        } else {
            HStack(spacing: 0) {
                textLink("Open ICA File…", symbol: "folder") { desk.chooseFile() }.disabled(desk.waiting)
                Spacer()
                if desk.waiting {
                    if desk.screen != .setup { textLink("Cancel") { desk.cancel() } }
                } else {
                    textLink("Refresh", symbol: "arrow.clockwise") { desk.reload() }
                }
            }
        }
    }

    func row(_ title: String, detail: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: "desktopcomputer").font(.system(size: 17)).foregroundStyle(link)
                    .frame(width: 36, height: 36).background(RoundedRectangle(cornerRadius: 9).fill(link.opacity(0.1)))
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 14, weight: .semibold)).foregroundStyle(ink).lineLimit(1)
                    if !detail.isEmpty { Text(detail).font(.system(size: 12)).foregroundStyle(ink.opacity(0.64)).lineLimit(1) }
                }.frame(width: 257, alignment: .leading)
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(link)
            }.frame(width: 337, height: 56)
        }.buttonStyle(.plain).disabled(desk.waiting)
    }

    var workspaces: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                header("Workspaces")
                Spacer()
                textLink("Add", symbol: "plus") { desk.navigate(.setup) }.disabled(desk.waiting)
            }.frame(width: 362, height: 36)
            info("Choose a workspace to see its apps and desktops.")
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(desk.stores, id: \.self) { url in
                        row(URL(string: url)?.host ?? url, detail: URL(string: url)?.path ?? "") { desk.browse(url) }
                        Divider().frame(width: 337)
                    }
                }.frame(width: 362)
            }.frame(width: 362, height: 251)
            HStack {
                textLink("Open Citrix Workspace", symbol: "arrow.up.right") { desk.handOff() }
                Spacer()
                if desk.gateway != nil { textLink("Web sign-in") { desk.signIn() } }
            }.frame(width: 362)
        }.frame(width: 362, height: 414)
    }

    func catalog(_ url: String) -> some View {
        let visible = desk.items.filter { $0.matches(desk.search) }
        let status = desk.items.isEmpty ? "No items available. Refresh to check again." : visible.isEmpty ? "No matches. Try a different search." : URL(string: url)?.host ?? url
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                textLink("Workspaces", symbol: "chevron.left") { desk.navigate(.stores) }
                Spacer()
                textLink("Open Citrix Workspace") { desk.handOff() }
            }.frame(width: 362, height: 30)
            header("Apps and desktops")
            info(status)
            TextField("Search apps and desktops", text: $desk.search)
                .textFieldStyle(.roundedBorder).controlSize(.large).frame(width: 362, height: 36)
                .onChange(of: desk.search) { if !desk.waiting { desk.message() } }
                .onSubmit { if visible.count == 1 { desk.launch(visible[0]) } }
            ScrollView {
                VStack(spacing: 1) {
                    ForEach(visible) { item in
                        row(item.name, detail: item.folder) { desk.launch(item) }
                        Divider().frame(width: 337)
                    }
                }.frame(width: 362)
            }.frame(width: 362, height: 225)
        }.frame(width: 362, height: 414)
    }

    func confirm(_ url: URL) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            header("Open this ICA file?")
            Text(url.lastPathComponent).font(.headline).lineLimit(2)
            info("Only open files from a workspace you trust. Citrix will start the connection.")
            primary("Open in Citrix") { desk.navigate(desk.previous); desk.handOff(url) }
        }
    }
}
