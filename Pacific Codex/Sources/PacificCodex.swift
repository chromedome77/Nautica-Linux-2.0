import SwiftUI
import AppKit
import Foundation
import Glibc

@main struct PacificCodex: App {
    init() { signal(SIGPIPE, SIG_IGN) }
    var body: some Scene {
        Window("Pacific Codex", id: "main") { Workspace() }
            .defaultSize(width: 1080, height: 710)
    }
}

struct Workspace: View {
    @StateObject private var client = Session()
    @State private var search = ""
    @State private var showSidebar = true
    @State private var started = false
    @State private var dropping = false
    private var showCommands: Bool { client.showCommands }
    @State private var visibleCount = 24

    var body: some View {
        HStack(spacing: 0) {
            if showSidebar {
                sidebar.frame(width: 256).background(Color.gray.opacity(0.075))
                Divider()
            }
            VStack(spacing: 0) {
                header
                Divider()
                if client.entries.isEmpty { welcome }
                else { transcript }
                if let request = client.approvals.first {
                    approval(request)
                } else {
                    if !client.problem.isEmpty { problem }
                    composer
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 750, minHeight: 490)
        .onAppear {
            if !started { started = true; client.connect() }
        }
        .onDisappear { client.close() }
    }

    private func pick() {
        let dialog = NSOpenPanel()
        dialog.title = "Choose a Codex workspace"
        dialog.prompt = "Choose folder"
        dialog.canChooseDirectories = true
        dialog.canChooseFiles = false
        if !client.folder.isEmpty { dialog.directoryURL = URL(fileURLWithPath: client.folder) }
        if dialog.runModal() == .OK, let url = dialog.url {
            search = ""
            client.newChat(in: url.resolvingSymlinksInPath().path)
        }
    }

    private func send() {
        guard client.hasMessage else { return }
        if client.folder.isEmpty { pick() }
        client.submit()
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 13) {
            Button {
                if client.folder.isEmpty { pick() } else { client.newChat(in: client.folder) }
            } label: {
                HStack {
                    Image(systemName: "square.and.pencil")
                    Text("New chat").font(.headline)
                    Spacer()
                }.padding(10).background(Color.blue.opacity(0.13)).cornerRadius(9)
            }.buttonStyle(.plain).disabled(!client.selectable).keyboardShortcut("n")
            TextField("Search recent chats", text: $search).textFieldStyle(.roundedBorder)
            HStack {
                Text(client.folder.isEmpty ? "Recent chats" : "In this folder").font(.headline)
                Spacer()
                if !client.folder.isEmpty {
                    Button("Show all") { client.newChat(in: ""); search = "" }.disabled(!client.selectable)
                }
            }
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(client.chats.filter { search.isEmpty || $0.name.localizedCaseInsensitiveContains(search) }) { item in
                        Button {
                            client.open(item)
                        } label: {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(item.name).lineLimit(1)
                                Text(URL(fileURLWithPath: item.cwd).lastPathComponent)
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }.padding(9).frame(maxWidth: .infinity, alignment: .leading)
                             .background(Color.blue.opacity(client.thread == item.id ? 0.16 : 0)).cornerRadius(8)
                        }.buttonStyle(.plain).disabled(!client.selectable)
                    }
                    if client.fetching { Text("Loading…").foregroundStyle(.secondary) }
                    else if client.nextCursor != nil { Button("Load more") { client.refresh(more: true) } }
                    else if client.chats.isEmpty { Text("No chats yet").foregroundStyle(.secondary) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 8) {
                Circle().fill(client.online ? Color.green : Color.orange).frame(width: 9, height: 9)
                Text(client.status).font(.callout)
                Spacer()
                Button(client.online ? "Refresh" : "Reconnect") {
                    if client.online { client.refresh() } else { client.connect() }
                }.disabled(client.working || client.loading)
            }
        }.padding(15).frame(maxHeight: .infinity)
    }
    private var header: some View {
        HStack(spacing: 10) {
            Button { showSidebar.toggle() } label: { Image(systemName: "sidebar.left") }
            Text(client.loading ? "Loading chat…" : client.displayTitle).font(.headline).lineLimit(1)
            Spacer()
            if !showSidebar && !client.online {
                Button("Reconnect") { client.connect() }
            }
            if commandCount > 0 {
                Button(showCommands ? "Hide commands" : "Commands (\(commandCount))") {
                    client.showCommands.toggle()
                    visibleCount = 24
                }
            }
            Button { pick() } label: {
                Label(String(client.project.prefix(28)), systemImage: "folder")
            }.disabled(!client.selectable).keyboardShortcut("o")
        }.padding(.horizontal, 18).frame(height: 54)
    }
    private var welcome: some View {
        VStack(spacing: 15) {
            Spacer()
            Image(systemName: "terminal").font(.system(size: 45)).foregroundStyle(Color.blue)
            Text(client.folder.isEmpty ? "Where should we work?" : "What should we build?")
                .font(.system(size: 25, weight: .semibold))
            if client.folder.isEmpty {
                Text("Choose a project folder or open a recent chat.").foregroundStyle(.secondary)
                Button("Choose folder…") { pick() }.buttonStyle(.borderedProminent).disabled(!client.selectable)
            } else {
                Text(client.folder).foregroundStyle(.secondary).lineLimit(2)
                Button("Explain this project") { client.draft = "Explain how this project is structured and where to start." }
            }
            Spacer()
        }.padding(22).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var commandCount: Int { client.entries.filter { $0.label == "Command" }.count }
    private var transcript: some View {
        let rows = client.entries.filter { showCommands || $0.label != "Command" }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if rows.count > visibleCount {
                    Button("Show earlier messages (\(rows.count - visibleCount))") { visibleCount += 24 }
                }
                ForEach(Array(rows.suffix(visibleCount))) { entry in MessageRow(entry: entry) }
                if client.working {
                    Text(client.status)
                        .font(.callout).foregroundStyle(.secondary)
                } else if rows.isEmpty && commandCount > 0 {
                    Button("Show command history") { client.showCommands = true }
                }
            }.padding(18).frame(maxWidth: .infinity, alignment: .leading)
        }.defaultScrollAnchor(.bottom).id(client.thread)
         .onChange(of: client.thread) { _ in visibleCount = 24 }
         .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var problem: some View {
        HStack {
            Text(client.problem).font(.callout).lineLimit(4)
            Spacer()
            if !client.online && !client.working { Button("Reconnect") { client.connect() } }
            Button("Dismiss") { client.problem = "" }
        }.padding(10).background(Color.orange.opacity(0.13)).cornerRadius(8).padding(.horizontal, 18)
    }
    private func chooseFiles() {
        let dialog = NSOpenPanel()
        dialog.title = "Attach files"
        dialog.prompt = "Attach"
        dialog.allowsMultipleSelection = true
        if !client.folder.isEmpty { dialog.directoryURL = URL(fileURLWithPath: client.folder) }
        if dialog.runModal() == .OK { client.addFiles(dialog.urls) }
    }
    private var composer: some View {
        VStack(spacing: 10) {
            if !client.attachments.isEmpty {
                AttachmentStrip(files: client.attachments, remove: client.removeFile)
            }
            TextEditor(text: Binding(get: { client.draft }, set: { client.draft = $0 }))
                .font(.system(size: 15)).frame(height: 73)
                .onKeyPress(.return, phases: [.down, .repeat]) { press in
                    guard press.modifiers.isEmpty else { return .ignored }
                    if press.phase == .down { send() }
                    return .handled
                }
                .onPasteCommand(of: [.fileURL, .png]) { items in
                    let urls = items.compactMap(\._url).filter(\.isFileURL)
                    if !urls.isEmpty { client.addFiles(urls) }
                    else if let png = items.first?._object as? Data { client.pasteImage(png) }
                }
            HStack(spacing: 10) {
                Button { chooseFiles() } label: {
                    Label("Attach", systemImage: "paperclip")
                }.help("Attach images or local files")
                if client.pathSuggestion != nil {
                    Button("Attach path") { client.attachPath() }
                }
                Toggle("Edit workspace", isOn: $client.editing).toggleStyle(CheckBox()).disabled(client.working || client.loading)
                if client.pathSuggestion == nil {
                    Text(client.editing ? "Project files" : "Read only").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if client.working {
                    Button(client.stopping ? "Stopping…" : "Stop") { client.stop() }.disabled(client.stopping)
                } else {
                    Text("⇧Return for a new line").font(.caption).foregroundStyle(.secondary)
                    Button("Send") { send() }.keyboardShortcut(.return, modifiers: .command)
                        .buttonStyle(.borderedProminent).disabled(!client.hasMessage)
                }
            }
        }.padding(12).background(dropping ? Color.blue.opacity(0.16) : Color.gray.opacity(0.075))
         .cornerRadius(14)
         .dropDestination(for: URL.self, action: { urls, _ in
             let local = urls.filter(\.isFileURL)
             if local.isEmpty { return false }
             client.addFiles(local)
             return true
         }, isTargeted: { dropping = $0 })
         .padding(18)
    }
    private func approval(_ request: Approval) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(request.title).font(.headline)
            ScrollView {
                Text(request.detail).font(.system(size: 13, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            }.frame(height: 112)
            HStack {
                Button("Stop") { client.stop() }
                Spacer()
                Button("Decline") { client.decide(false) }
                Button("Allow once") { client.decide(true) }
            }
        }.padding(16).background(Color.orange.opacity(0.13)).cornerRadius(12).padding(16)
    }
}

/// Pacific Swift 0.1.2 loses clicks on the square of its own check box. Only its label works.
struct CheckBox: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 6) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .foregroundStyle(configuration.isOn ? Color.blue : Color.secondary)
                configuration.label
            }
        }.buttonStyle(.plain)
    }
}

struct MessageRow: View {
    let entry: Entry
    @State private var expanded = false
    private var isCommand: Bool { entry.label.hasPrefix("Command") }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(entry.label).font(.headline)
                    .foregroundStyle(entry.label == "Codex" ? Color.blue : Color.primary)
                Spacer()
                if isCommand && entry.text.contains("\n") {
                    Button(expanded ? "Hide output" : "Show output") { expanded.toggle() }
                }
                if !entry.text.isEmpty {
                    Button("Copy") {
                        let clipboard = NSPasteboard.general
                        clipboard.clearContents()
                        clipboard.setString(entry.text, forType: .string)
                    }.buttonStyle(.plain).foregroundStyle(.secondary)
                }
            }
            if !entry.files.isEmpty { AttachmentStrip(files: entry.files) }
            if !entry.text.isEmpty {
                Text(verbatim: isCommand && !expanded ? String(entry.text.prefix(while: { $0 != "\n" })) : entry.text)
                    .font(entry.label.hasPrefix("Command") ? .system(size: 13, design: .monospaced) : .system(size: 15))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }.padding(12).background(Color.gray.opacity(entry.label == "Codex" ? 0 : 0.08)).cornerRadius(12)
    }
}
