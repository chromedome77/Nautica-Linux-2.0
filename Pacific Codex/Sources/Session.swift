import Foundation
import Combine

struct Chat: Identifiable {
    let id, name, cwd: String
    init?(_ json: JSON) {
        guard let key = json["id"] as? String, let path = json["cwd"] as? String else { return nil }
        id = key
        cwd = path
        let text = (json["name"] as? String ?? json["preview"] as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        name = text.isEmpty ? "New chat" : String(text.prefix(100)).replacingOccurrences(of: "\n", with: " ")
    }
}

struct Entry: Identifiable {
    let id: String
    let label: String
    var text: String
    let files: [Attachment]
    init(_ id: String, _ label: String, _ text: String, files: [Attachment] = []) {
        self.id = id
        self.label = label
        self.text = text
        self.files = files
    }
    static func parse(_ item: JSON) -> Entry? {
        guard let id = item["id"] as? String else { return nil }
        switch item["type"] as? String {
        case "userMessage":
            let content = item["content"] as? [JSON] ?? []
            let message = Draft(content: content)
            return Entry(id, "You", message.text, files: message.files)
        case "agentMessage", "plan":
            return Entry(id, "Codex", item["text"] as? String ?? "")
        case "commandExecution":
            let status = item["status"] as? String ?? ""
            let command = item["command"] as? String ?? ""
            let output = item["aggregatedOutput"] as? String ?? ""
            let tail = output.isEmpty ? "" : "\n" + String(output.suffix(1800))
            return Entry(id, status == "failed" ? "Command failed" : "Command", command + tail)
        case "fileChange":
            let files = item["changes"] as? [JSON] ?? []
            return Entry(id, "File changes", files.compactMap { $0["path"] as? String }.joined(separator: "\n"))
        default: return nil
        }
    }
}

struct Approval {
    let rpcID: Any
    let title, detail: String
}

final class Session: ObservableObject {
    @Published var online = false
    @Published var status = "Connecting…"
    @Published var problem = ""
    @Published var chats = [Chat]()
    @Published var folder = ""
    @Published var thread = ""
    // The native text editor already draws each keystroke. Only invalidate the
    // transcript when the enabled state of Send actually changes.
    private var draftText = ""
    @Published private var hasDraft = false
    @Published private(set) var attachments = [Attachment]()
    @Published private(set) var pathSuggestion: URL?
    var draft: String {
        get { draftText }
        set {
            draftText = newValue
            let hasText = newValue.contains { !$0.isWhitespace }
            if hasText != hasDraft { hasDraft = hasText }
            let candidate = Attachment.pathInText(newValue)
            if candidate != pathSuggestion { pathSuggestion = candidate }
        }
    }
    func addFiles(_ urls: [URL]) {
        for url in urls {
            guard let file = Attachment.local(url) else {
                problem = "Cannot attach \(url.lastPathComponent). Choose a readable local file."
                continue
            }
            if !attachments.contains(where: { $0.path == file.path }) { attachments.append(file) }
        }
    }
    func attachPath() {
        guard let url = pathSuggestion else { return }
        addFiles([url])
        if attachments.contains(where: { $0.path == url.resolvingSymlinksInPath().path }) { draft = "" }
    }
    func pasteImage(_ png: Data) {
        if !png.isEmpty { attachments.append(.pasted(png)) }
    }
    func removeFile(_ id: UUID) { attachments.removeAll { $0.id == id } }
    @Published var editing = false
    @Published var showCommands = UserDefaults.standard.bool(forKey: "PacificCodex.showCommands") {
        didSet { UserDefaults.standard.set(showCommands, forKey: "PacificCodex.showCommands") }
    }
    @Published var entries = [Entry]()
    @Published var working = false
    @Published private(set) var stopping = false
    @Published var turn = ""
    @Published var approvals = [Approval]()
    @Published var loading = false
    @Published var nextCursor: String?
    @Published var fetching = false
    private var server = AppServer()
    private var attached = false
    private var changes = [String: String]()
    private var pendingText = [String: String]()
    private var drafts = [String: Draft]()
    private var requestGeneration = 0
    private var modeAtAttach: Bool?
    private var unsent: Draft?
    private var attempt = 0
    private var connection = 0
    private var submission = 0
    private var interruptSent = false
    private var awaitingAttachment = false
    private var retry: DispatchWorkItem?
    private let delays: [TimeInterval]
    private let stopTimeout: TimeInterval
    init(delays: [TimeInterval] = [1, 3, 10], stopTimeout: TimeInterval = 10) {
        self.delays = delays
        self.stopTimeout = stopTimeout
    }
    var selectable: Bool { online && !working && !loading }
    var hasMessage: Bool { selectable && (hasDraft || !attachments.isEmpty) }
    var canSend: Bool { hasMessage && !folder.isEmpty }
    var project: String { folder.isEmpty ? "Choose folder" : URL(fileURLWithPath: folder).lastPathComponent }
    var displayTitle: String { chats.first { $0.id == thread }?.name ?? "New chat" }

    func connect() {
        guard !working else { return }
        attempt = 0
        problem = ""
        launch()
    }
    private func launch() {
        close()
        server = AppServer()
        attached = false
        online = false
        loading = false
        fetching = false
        status = "Connecting…"
        server.disconnected = { [weak self] reason in self?.lost(reason) }
        server.event = { [weak self] method, params, id in self?.receive(method, params, id) }
        do { try server.start() } catch {
            problem = "Could not launch Codex. Check the Pacific runtime or install the Codex CLI."
            status = "Disconnected"
        }
    }
    func close() {
        connection += 1
        submission += 1
        retry?.cancel()
        retry = nil
        server.close()
    }

    private func lost(_ reason: String) {
        let interrupted = working
        let message = interrupted ? "Connection lost during a request. Check the chat before resending. Nothing was retried." : reason
        if let text = unsent {
            entries.removeAll { $0.id == "pending" }
            restore(text, message)
        } else {
            finish(interrupted ? message : nil)
        }
        close()
        online = false
        attached = false
        loading = false
        fetching = false
        guard attempt < delays.count else {
            status = "Disconnected"
            if problem.isEmpty { problem = reason }
            return
        }
        let delay = delays[attempt]
        attempt += 1
        status = "Retry \(attempt) of \(delays.count)"
        let generation = connection
        let task = DispatchWorkItem { [weak self] in
            guard let self, self.connection == generation else { return }
            self.launch()
        }
        retry = task
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: task)
    }

    func refresh(more: Bool = false) {
        guard online else { return }
        requestGeneration += 1
        let generation = requestGeneration
        fetching = true
        var args: JSON = ["limit": 30, "currentAccountOnly": true, "archived": false]
        if !folder.isEmpty { args["cwd"] = folder }
        if more, let cursor = nextCursor { args["cursor"] = cursor }
        server.call("thread/list", args) { [weak self] result, error in
            guard let self, self.requestGeneration == generation else { return }
            self.fetching = false
            if let error { self.problem = error; return }
            let items = (result?["data"] as? [JSON] ?? []).compactMap(Chat.init)
            let old = more ? self.chats : []
            let known = Set(old.map(\.id))
            self.chats = old + items.filter { !known.contains($0.id) }
            self.nextCursor = result?["nextCursor"] as? String
        }
    }
    private func change(_ path: String, _ id: String) {
        let current = Draft(text: draft, files: attachments)
        var saved = drafts.removeValue(forKey: path + "\n" + id) ?? Draft()
        // Text typed before a folder was chosen belongs to the chat it was typed for.
        if folder.isEmpty && !path.isEmpty && saved.text.isEmpty && saved.files.isEmpty { saved = current }
        else { drafts[folder + "\n" + thread] = current }
        draft = saved.text
        attachments = saved.files
        if path != folder { chats = []; nextCursor = nil }
        folder = path
        thread = id
        attached = false
        entries = []
        editing = false
        problem = ""
        changes.removeAll()
        pendingText.removeAll()
    }
    func newChat(in path: String) {
        guard selectable else { return }
        change(path, "")
        refresh()
    }
    func open(_ chat: Chat) {
        guard selectable else { return }
        loading = true
        problem = ""
        server.call("thread/read", ["threadId": chat.id, "includeTurns": true]) { [weak self] value, error in
            guard let self else { return }
            self.loading = false
            guard let record = value?["thread"] as? JSON, let result = Chat(record) else {
                self.problem = error ?? "This chat could not be opened."; return
            }
            self.change(result.cwd, result.id)
            self.history(record)
            self.refresh()
        }
    }
    private func history(_ record: JSON) {
        let turns = record["turns"] as? [JSON] ?? []
        let rendered = turns.suffix(60).flatMap { ($0["items"] as? [JSON] ?? []).compactMap(Entry.parse) }
        entries = Array(rendered.suffix(160))
        if turns.count > 60 || rendered.count > 160 {
            entries.insert(Entry("history-limit", "History", "Showing the latest part of this chat."), at: 0)
        }
    }

    func submit() {
        guard canSend else { return }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: folder, isDirectory: &isDirectory), isDirectory.boolValue else {
            problem = "Choose an available project folder."; return
        }
        for file in attachments {
            if let path = file.path, Attachment.size(at: path) == nil {
                problem = "\(file.name) is no longer available. Remove it or choose the file again."
                return
            }
        }
        let message = Draft(text: draft, files: attachments)
        submission += 1
        let token = submission
        unsent = message
        working = true
        problem = ""
        draft = ""
        attachments = []
        status = "Starting…"
        if attached && modeAtAttach == editing { startTurn(message); return }
        awaitingAttachment = true
        var args: JSON = ["cwd": folder, "sandbox": editing ? "workspace-write" : "read-only",
                          "approvalPolicy": "on-request", "approvalsReviewer": "user"]
        if !thread.isEmpty {
            args["threadId"] = thread
            // A thread that is still loaded ignores a new sandbox. Release it first.
            // The reply to thread/resume below still has to confirm the access level.
            server.call("thread/unsubscribe", ["threadId": thread]) { _, _ in }
        }
        server.call(thread.isEmpty ? "thread/start" : "thread/resume", args) { [weak self] result, error in
            guard let self, self.submission == token, self.working else { return }
            self.awaitingAttachment = false
            guard let record = result?["thread"] as? JSON, let key = record["id"] as? String else {
                self.restore(message, error ?? "Could not start this request."); return
            }
            let actual = (result?["sandbox"] as? JSON)?["type"] as? String
            let expected = self.editing ? "workspaceWrite" : "readOnly"
            guard actual == expected, result?["approvalsReviewer"] as? String == "user",
                  result?["approvalPolicy"] as? String == "on-request" else {
                self.attached = false
                self.restore(message, "Codex could not apply the selected access level and manual review. No prompt was sent.")
                return
            }
            if self.thread.isEmpty { self.drafts[self.folder + "\n"] = nil }
            self.thread = key
            self.attached = true
            self.modeAtAttach = self.editing
            self.startTurn(message)
        }
    }
    private func restore(_ message: Draft, _ error: String?) {
        if !message.text.isEmpty { draft = message.text + (draft.isEmpty ? "" : "\n" + draft) }
        let paths = Set(message.files.compactMap(\.path))
        attachments = message.files + attachments.filter { !paths.contains($0.path ?? "") }
        finish(error)
    }
    private func startTurn(_ message: Draft) {
        status = "Working…"
        let token = submission
        entries.append(Entry("pending", "You", message.text, files: message.files))
        server.call("turn/start", ["threadId": thread, "input": message.input]) { [weak self] value, error in
            guard let self, self.working, self.submission == token else { return }
            guard let info = value?["turn"] as? JSON, let id = info["id"] as? String else {
                self.entries.removeAll { $0.id == "pending" }
                self.restore(message, error ?? "Could not start this request.")
                return
            }
            self.started(id)
        }
    }
    private func started(_ id: String) {
        unsent = nil
        if turn != id { turn = id }
        if stopping { interrupt() }
    }
    func stop() {
        guard working, !stopping else { return }
        if awaitingAttachment, let message = unsent {
            submission += 1
            restore(message, nil)
            return
        }
        stopping = true
        status = "Stopping…"
        while !approvals.isEmpty { decide(false) }
        interrupt()
        let token = submission
        DispatchQueue.main.asyncAfter(deadline: .now() + stopTimeout) { [weak self] in
            guard let self, self.stopping, self.submission == token else { return }
            self.lost("Stop was not confirmed.")
            self.problem = "Stop was not confirmed. The local connection was closed. Check the chat before sending again."
        }
    }
    private func interrupt() {
        guard !turn.isEmpty, !interruptSent else { return }
        interruptSent = true
        let token = submission
        server.call("turn/interrupt", ["threadId": thread, "turnId": turn]) { [weak self] _, error in
            guard let self, self.submission == token, self.stopping else { return }
            if let error { self.problem = error }
        }
    }
    private func finish(_ error: String?) {
        flush()
        unsent = nil
        approvals = []
        changes.removeAll()
        working = false
        awaitingAttachment = false
        stopping = false
        interruptSent = false
        turn = ""
        status = "Ready"
        if let error { problem = error }
    }
    private func update(_ row: Entry) {
        if let i = entries.lastIndex(where: { $0.id == row.id }) { entries[i] = row }
        else {
            entries.append(row)
            if entries.count > 160 { entries.removeFirst(entries.count - 160) }
        }
    }
    private func flush() {
        for (key, text) in pendingText {
            if let i = entries.lastIndex(where: { $0.id == key }) { entries[i].text += text }
            else { update(Entry(key, "Codex", text)) }
        }
        pendingText.removeAll()
    }

    private func receive(_ method: String, _ p: JSON, _ request: Any?) {
        if method == "ready" {
            online = true
            // A peer that disconnects immediately after every handshake must
            // not keep resetting its own retry budget.
            let generation = connection
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { [weak self] in
                guard let self, self.connection == generation, self.online else { return }
                self.attempt = 0
            }
            status = "Ready"
            refresh()
            server.call("account/read", ["refreshToken": false]) { [weak self] result, _ in
                if result?["account"] is NSNull, result?["requiresOpenaiAuth"] as? Bool == true {
                    self?.problem = "Run codex login in Terminal, then reconnect here."
                }
            }
            return
        }
        if let request { handleRequest(method, p, request); return }
        guard !thread.isEmpty, p["threadId"] as? String == thread, working else { return }
        let info = p["turn"] as? JSON
        if let id = p["turnId"] as? String ?? info?["id"] as? String, !turn.isEmpty && turn != id { return }
        switch method {
        case "turn/started":
            if let id = info?["id"] as? String { started(id) }
        case "turn/completed":
            let failure = (info?["error"] as? JSON)?["message"] as? String
            finish(failure)
            refresh()
        case "item/started", "item/completed":
            guard let item = p["item"] as? JSON, let row = Entry.parse(item) else { return }
            if row.label == "You" { unsent = nil; entries.removeAll { $0.id == "pending" } }
            if let changes = item["changes"] as? [JSON] {
                self.changes[row.id] = changes.map {
                    ($0["path"] as? String ?? "") + "\n" + ($0["diff"] as? String ?? "")
                }.joined(separator: "\n")
            }
            pendingText[row.id] = nil
            update(row)
        case "item/agentMessage/delta", "item/plan/delta":
            guard let id = p["itemId"] as? String, let text = p["delta"] as? String else { return }
            if pendingText.isEmpty {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) { [weak self] in self?.flush() }
            }
            pendingText[id, default: ""] += text
        case "serverRequest/resolved":
            if let id = p["requestId"] { approvals.removeAll { String(describing: $0.rpcID) == String(describing: id) } }
        case "error":
            if p["willRetry"] as? Bool != true { problem = (p["error"] as? JSON)?["message"] as? String ?? "Codex reported an error." }
        default: break
        }
    }
    private func handleRequest(_ method: String, _ p: JSON, _ id: Any) {
        let current = working && !stopping && !thread.isEmpty && p["threadId"] as? String == thread &&
            (turn.isEmpty || p["turnId"] as? String == turn)
        let reason = p["reason"] as? String ?? ""
        var title = "", body = ""
        switch method {
        case "item/commandExecution/requestApproval":
            title = "Allow this command once?"
            if let command = p["command"] as? String, !command.isEmpty {
                body = (p["cwd"] as? String ?? folder) + "\n" + command
            }
        case "item/fileChange/requestApproval":
            title = "Allow this file change once?"
            body = changes[p["itemId"] as? String ?? ""] ?? ""
            if p["grantRoot"] as? String != nil {
                server.write(["id": id, "result": ["decision": "decline"]])
                if current { problem = "Additional workspace access declined. Review this change in the Codex CLI." }
                return
            }
        case "item/permissions/requestApproval":
            server.write(["id": id, "result": ["permissions": JSON(), "scope": "turn"] as JSON])
            if current { problem = "Extra permissions declined. Review the request in the Codex CLI." }
            return
        default:
            server.write(["id": id, "error": ["code": -32601, "message": "Unsupported client request"] as JSON])
            if current { problem = "This request needs the official Codex client." }
            return
        }
        guard current && !body.isEmpty else {
            server.write(["id": id, "result": ["decision": "decline"]])
            return
        }
        approvals.append(Approval(rpcID: id, title: title, detail: reason.isEmpty ? body : reason + "\n" + body))
    }
    func decide(_ allow: Bool) {
        guard !approvals.isEmpty else { return }
        let item = approvals.removeFirst()
        server.write(["id": item.rpcID, "result": ["decision": allow ? "accept" : "decline"]])
    }
}
