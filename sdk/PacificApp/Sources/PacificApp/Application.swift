@_exported import PacificAppCore
import AppKit
import SwiftUI
import Foundation

public struct AppIdentity {
    public let name: String, identifier: String, developer: String, version: String, build: Int
    public init(_ name: String, identifier: String, developer: String, version: String, build: Int) {
        self.name = name
        self.identifier = identifier
        self.developer = developer
        self.version = version
        self.build = build
    }

    public var bundleInfo: [String: String] {
        ["CFBundleName": name, "CFBundleIdentifier": identifier, "CFBundleDeveloperName": developer,
         "CFBundleShortVersionString": version, "CFBundleVersion": String(build)]
    }
}

@MainActor public protocol PacificWindowApplication {
    associatedtype Model: WindowCommands
    static var identity: AppIdentity { get }
    static var windowSize: CGSize { get }
    static var minimumSize: CGSize { get }
    static var credits: String { get }
    static var allowsNewWindows: Bool { get }
    static var quitsOnLastClose: Bool { get }
    static func launched(_ window: WindowSession<Model>)
    static func makeModel() -> Model
    static func makeContentView(_ window: WindowSession<Model>) -> NSView
    static func refresh(_ view: NSView, in window: WindowSession<Model>)
    static func opened(_ window: WindowSession<Model>)
    static func canClose(_ window: WindowSession<Model>) -> Bool
    static func closing(_ window: WindowSession<Model>)
}

@MainActor public protocol PacificApplication: PacificWindowApplication {
    associatedtype Content: View
    @ViewBuilder static func content(_ window: WindowSession<Model>) -> Content
}

extension PacificApplication {
    public static func makeContentView(_ window: WindowSession<Model>) -> NSView {
        NSHostingView(rootView: content(window))
    }
    public static func refresh(_ view: NSView, in window: WindowSession<Model>) {
        (view as? NSHostingView<Content>)?.rootView = content(window)
    }
}

extension PacificWindowApplication {
    public static var allowsNewWindows: Bool { true }
    public static var windowSize: CGSize { CGSize(width: 540, height: 340) }
    public static var minimumSize: CGSize { .zero }
    public static var credits: String { identity.developer }
    public static var quitsOnLastClose: Bool { false }
    public static func launched(_ window: WindowSession<Model>) {}
    public static func opened(_ window: WindowSession<Model>) {}
    public static func canClose(_ window: WindowSession<Model>) -> Bool { true }
    public static func closing(_ window: WindowSession<Model>) {}

    public static func showAbout() {
        let contents=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
        let info=try? Data(contentsOf:contents.appendingPathComponent("Info.plist"))
        let fields=info.flatMap { try? PropertyListSerialization.propertyList(from:$0,format:nil) as? [String:Any] }
        if let name=fields?["CFBundleIconFile"] as? String,!name.contains("/"),
           let image=NSImage(contentsOfFile:contents.appendingPathComponent("Resources").appendingPathComponent(name).path) {
            let panel=NSAlert()
            let badge=NSImageView(image:image)
            badge.frame=NSRect(x:0,y:0,width:80,height:80)
            panel.accessoryView=badge
            panel.messageText=identity.name
            panel.informativeText="Version \(identity.version) (Build \(identity.build))\n"+credits
            _=panel.runModal()
            return
        }
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: identity.name,
            .applicationVersion: "\(identity.version) (Build \(identity.build))",
            .credits: NSAttributedString(string: credits)])
    }

    public static func main() {
        if CommandLine.arguments.dropFirst().elementsEqual(["--pacific-app-info"]) {
            let encoder = PropertyListEncoder()
            encoder.outputFormat = .xml
            guard let data = try? encoder.encode(identity.bundleInfo) else { exit(1) }
            FileHandle.standardOutput.write(data)
            return
        }
        setenv("PACIFIC_APP_NAME", identity.name, 1)
        setenv("PACIFIC_APP_ID", identity.identifier, 1)
        do { _ = try ApplicationLibrary(identity.identifier) }
        catch { FileHandle.standardError.write(Data("Application Library unavailable.\n".utf8)) }
        let host = Host<Self>()
        NSApplication.shared.delegate = host
        withExtendedLifetime(host) { NSApplication.shared.run() }
    }
}

extension WindowSession {
    public func binding<Value>(_ field: WritableKeyPath<Model, Value>) -> Binding<Value> {
        Binding(get: { self.model[keyPath: field] }, set: { value in
            self.update { $0[keyPath: field] = value }
        })
    }

    /// Reconnect on each refresh, including when a previously valid command disappears.
    public func connect(_ button: NSButton, to action: Model.Action) {
        let stamp = revision
        button.isEnabled = command(action)?.enabled == true
        button.action = Selector { [weak self] in self?.send(action, at: stamp) }
    }

    @ViewBuilder public func button<Label: View>(_ action: Model.Action,
                                                 @ViewBuilder label: () -> Label) -> some View {
        if let item = command(action) {
            let stamp = revision
            Button(action: { self.send(action, at: stamp) }, label: label)
                .disabled(!item.enabled).accessibilityLabel(item.title)
        }
    }

    @ViewBuilder public func button(_ action: Model.Action) -> some View {
        if let item = command(action) {
            let stamp = revision
            let invoke: () -> Void = { self.send(action, at: stamp) }
            if item.primary {
                PrimaryButton(title: item.title, enabled: item.enabled, invoke: invoke)
                    .fixedSize().frame(minHeight: 28)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.blue.opacity(item.enabled ? 1 : 0.45)))
            } else {
                Button(item.title, action: invoke).disabled(!item.enabled)
            }
        }
    }
}

// Keep a named, focusable AppKit button even when the installed palette uses gray for the default action.
private struct PrimaryButton: NSViewRepresentable {
    let title: String, enabled: Bool, invoke: () -> Void

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: title, target: nil, action: nil)
        button.isBordered = false
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        button.title = title
        button.isEnabled = enabled
        button.action = Selector(invoke)
    }
}

@MainActor private final class Host<App: PacificWindowApplication>: NSObject, NSApplicationDelegate, NSWindowDelegate {
    typealias Session = WindowSession<App.Model>
    private var sessions: [ObjectIdentifier: Session] = [:]
    private let actions = NSMenu(title: "Actions")

    func applicationDidFinishLaunching(_ note: Notification) {
        let bar = NSMenu()
        func add(_ menu: NSMenu) {
            let top = NSMenuItem(title: menu.title, action: nil, keyEquivalent: "")
            top.submenu = menu
            bar.addItem(top)
        }
        let info = App.identity
        let app = NSMenu(title: info.name)
        app.addItem(withTitle: "About " + info.name, action: Selector { App.showAbout() }, keyEquivalent: "")
        app.addItem(withTitle: "Quit " + info.name, action: Selector { NSApp.terminate(nil) }, keyEquivalent: "q")
        add(app)
        let file = NSMenu(title: "File")
        if App.allowsNewWindows {
            file.addItem(withTitle: "New Window", action: Selector { [weak self] in self?.open() }, keyEquivalent: "n")
        }
        file.addItem(withTitle: "Close", action: Selector { NSApp.keyWindow?.performClose(nil) }, keyEquivalent: "w")
        add(file)
        let edit = NSMenu(title: "Edit")
        for (name, selector, key) in [("Undo","undo:","z"),("Cut","cut:","x"),("Copy","copy:","c"),
                                      ("Paste","paste:","v"),("Select All","selectAll:","a")] {
            edit.addItem(withTitle: name, action: Selector(selector), keyEquivalent: key)
        }
        add(edit)
        actions.autoenablesItems = false
        add(actions)
        NSApp.mainMenu = bar
        open(initial: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { App.quitsOnLastClose }

    private func open(initial: Bool = false) {
        let window = NSWindow(contentRect: CGRect(origin: .zero, size: App.windowSize),
                              styleMask: [.titled, .closable, .resizable, .miniaturizable],
                              backing: .buffered, defer: false)
        let id = ObjectIdentifier(window)
        let session = Session(App.makeModel()) { [weak self, weak window] in
            guard let self, let window, let session = self.sessions[id] else { return }
            if let view = window.contentView { App.refresh(view, in: session) }
            if window.isKeyWindow { self.installCommands(window, session) }
        }
        sessions[id] = session
        window.delegate = self
        if App.minimumSize != .zero { window.minSize = App.minimumSize }
        window.title = App.identity.name
        window.contentView = App.makeContentView(session)
        window.center()
        window.makeKeyAndOrderFront(nil)
        App.opened(session)
        if initial { App.launched(session) }
    }

    private func installCommands(_ window: NSWindow, _ session: Session) {
        let stamp = session.revision
        actions.items = session.commands.map { descriptor in
            let item = NSMenuItem(title: descriptor.title, action: Selector { [weak window, weak session] in
                guard let window, window.isKeyWindow else { return }
                session?.send(descriptor.id, at: stamp)
            }, keyEquivalent: descriptor.shortcut.map(String.init) ?? "")
            if descriptor.shifted { item.keyEquivalentModifierMask = [.command, .shift] }
            item.isEnabled = descriptor.enabled
            return item
        }
    }

    func windowDidBecomeKey(_ note: Notification) {
        guard let window = note.object as? NSWindow, let session = sessions[ObjectIdentifier(window)] else { return }
        installCommands(window, session)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sessions[ObjectIdentifier(sender)].map(App.canClose) ?? true
    }

    func windowWillClose(_ note: Notification) {
        guard let window = note.object as? NSWindow, let session = sessions.removeValue(forKey: ObjectIdentifier(window)) else { return }
        App.closing(session)
        session.close()
        if sessions.isEmpty { actions.removeAllItems() }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        sessions.values.allSatisfy(App.canClose) ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ note: Notification) {
        for session in sessions.values { App.closing(session); session.close() }
        sessions.removeAll()
    }
}
