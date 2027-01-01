import SwiftUI
import AppKit

@MainActor
final class Desk: ObservableObject {
    enum Screen: Equatable { case setup, stores, apps(String), confirm(URL) }
    @Published var screen = Screen.setup
    @Published var input = ""
    @Published var search = ""
    @Published var stores = [String]()
    @Published var items = [Resource]()
    @Published var busy = ""
    @Published var note = ""
    @Published var failed = false

    let client: Client
    let gateway: String?
    var emailSelected: Bool { Catalog.workEmail(input) }
    var primaryTitle: String {
        if emailSelected { return "Use work email" }
        if savedSelected { return "Sign in with Firefox" }
        return parentSelected ? "Use saved gateway" : "Connect"
    }
    var savedSelected: Bool { gateway != nil && Catalog.origin(input) == gateway }
    var parentSelected: Bool { Catalog.isParentSite(input, gateway: gateway) }
    var setupHint: String {
        if emailSelected { return "Enter this email again in Citrix Workspace to find your organization." }
        if savedSelected { return "Sign in at your saved Citrix gateway, then choose an app or desktop in Firefox." }
        if parentSelected { return "This is the main website. Use your saved gateway for Citrix sign-in." }
        return "Enter your workspace address to access your company’s apps and desktops."
    }
    init(client: Client = Client()) {
        self.client = client
        self.gateway = client.gateway
        self.input = self.gateway ?? ""
    }

    func submit() {
        guard !waiting else { return }
        if emailSelected { handOff(); return }
        if parentSelected { input = gateway ?? ""; return }
        if savedSelected { signIn(); return }
        connect()
    }

    func signIn() {
        guard !waiting, let gateway else { return }
        do {
            try client.openPortal(gateway)
            message("Continue in Firefox. If a file downloads, choose Open ICA File below.")
        } catch {
            if let url = URL(string: gateway), NSWorkspace.shared.open(url) {
                message("Continue in your browser, then choose an app or desktop.")
            } else {
                message("Couldn’t open the gateway. Check your browser.", error: true)
            }
        }
    }
    var previous = Screen.setup
    var started = false
    var work: Task<Void, Never>?
    private var sequence = 0
    var waiting: Bool { !busy.isEmpty }

    func message(_ text: String = "", error: Bool = false) {
        failed = error
        note = text
    }

    func navigate(_ next: Screen) {
        cancel()
        message()
        screen = next
        if case .apps = next { return }
        search = ""
    }

    func cancel() {
        sequence += 1
        work?.cancel()
        work = nil
        busy = ""
    }

    func run<T: Sendable>(_ request: Request, _ label: String, decode: @escaping (String) throws -> T, done: @escaping (T) -> Void) {
        guard !waiting else { return }
        message()
        busy = label
        sequence += 1
        let current = sequence
        let client = self.client
        let worker = Task.detached {
            try decode(client.query(request))
        }
        work = Task {
            do {
                let result = try await withTaskCancellationHandler(operation: {
                    try await worker.value
                }, onCancel: { worker.cancel() })
                guard current == self.sequence else { return }
                self.busy = ""
                done(result)
            } catch {
                guard current == self.sequence else { return }
                self.busy = ""
                self.message((error as? DeskError)?.message ?? "Couldn’t start Citrix. Check your installation.", error: true)
            }
        }
    }

    func start() {
        guard !started else { return }
        started = true
        reload(initial: true)
    }

    func reload(initial: Bool = false) {
        guard !waiting else { return }
        if case .apps(let store) = screen { browse(store); return }
        if case .confirm = screen { return }
        run(.stores, "Checking workspaces…", decode: Catalog.stores) { stores in
            self.stores = stores
            if self.stores.isEmpty {
                self.screen = .setup
                if !initial { self.message("No saved workspaces yet. Add one below.") }
            } else {
                self.navigate(.stores)
            }
        }
    }

    func connect() {
        guard !waiting else { return }
        do {
            let address = try Catalog.address(input)
            if stores.contains(address) { browse(address); return }
            run(.add(address), "Adding workspace…", decode: Catalog.stores) { added in
                guard !added.isEmpty else { self.reload(); return }
                self.input = ""
                var known = Set(self.stores)
                self.stores += added.filter { known.insert($0).inserted }
                self.navigate(.stores)
                if added.count == 1 { self.browse(added[0]) }
            }
        } catch let error as DeskError { message(error.message, error: true) }
        catch { message("Check the workspace address.", error: true) }
    }

    func browse(_ url: String) {
        guard !waiting else { return }
        if screen != .apps(url) {
            items = []
            search = ""
        }
        screen = .apps(url)
        run(.browse(url), "Finish signing in through Citrix…", decode: Catalog.resources) { items in
            self.items = items
        }
    }

    func launch(_ item: Resource) {
        guard case .apps(let url) = screen else { return }
        run(.launch(item.id, url), "Opening in Citrix…", decode: { _ in () }) {
            self.message("Launch request sent to Citrix.")
        }
    }

    func website() {
        do {
            let url = try Catalog.address(input)
            if let destination = URL(string: url), NSWorkspace.shared.open(destination) {
                message("Use Open ICA File for a download from your portal.")
            } else { message("Couldn’t open your browser.", error: true) }
        } catch { message("Enter your organization’s HTTPS portal address.", error: true) }
    }

    func handOff(_ file: URL? = nil) {
        guard !waiting else { return }
        do {
            let task = try file.map { try client.ica($0) } ?? client.workspace()
            sequence += 1
            let current = sequence
            task.terminationHandler = { [weak self] process in
                guard process.terminationStatus != 0 else { return }
                Task { @MainActor in
                    if let self, self.sequence == current {
                        self.message(file == nil ? "Couldn’t open Citrix Workspace." : "Citrix couldn’t open that file. Try a fresh download.", error: true)
                    }
                }
            }
            try task.run()
            message(file == nil ? "Finish setup in Citrix Workspace, then click Refresh here." : "Sent the file to Citrix Workspace.")
        } catch {
            message((error as? DeskError)?.message ?? "Couldn’t launch Citrix Workspace.", error: true)
        }
    }

    func chooseFile() {
        guard !waiting else { return }
        if case .confirm = screen { return }
        let panel = NSOpenPanel()
        panel.title = "Open a Citrix ICA file"
        panel.allowedFileTypes = ["ica", "ICA"]
        panel.directoryURL = client.downloads
        panel.prompt = "Open"
        if panel.runModal() == .OK, let url = panel.url { handOff(url) }
        else { message("No file selected. You can also drop an ICA file here.") }
    }

    func drop(_ urls: [URL]) -> Bool {
        guard !waiting, urls.count == 1, let url = urls.first, url.isFileURL, url.pathExtension.lowercased() == "ica" else {
            if !waiting { message("Drop a single .ica file from your organization.", error: true) }
            return false
        }
        if case .confirm = screen { return false }
        previous = screen
        cancel()
        message()
        screen = .confirm(url)
        return true
    }
}
