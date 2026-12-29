import Foundation
import Glibc

@main struct Flow {
    static let session = Session(delays: [0.04, 0.06, 0.08], stopTimeout: 0.5)
    static let home = FileManager.default.homeDirectoryForCurrentUser
    static func count(_ name: String) -> Int {
        Int((try? String(contentsOf: home.appendingPathComponent(name), encoding: .utf8)) ?? "") ?? 0
    }
    static var before = 0
    static var step = 0
    static var ticks = 0
    static func main() {
        let fm = FileManager.default
        let home = fm.homeDirectoryForCurrentUser
        guard home.path == ProcessInfo.processInfo.environment["TEST_HOME"],
              home.lastPathComponent.hasPrefix("pacific-codex-tests."),
              fm.isExecutableFile(atPath: home.appendingPathComponent(".local/lib/pacific-native/runtime/bin/codex").path)
        else { print("Isolated HOME setup required", home.path); exit(1) }
        session.connect()
        check()
        dispatchMain()
    }
    static func send(_ text: String) {
        session.draft = text
        precondition(session.canSend)
        session.submit()
    }
    static func check() {
        ticks += 1
        let s = session
        if ticks > 650 || (step < 12 && !s.problem.isEmpty) { fatalError("Step \(step) failed. \(s.problem)") }
        switch step {
        case 0 where s.chats.count == 1:
            s.draft = "Typed before choosing"
            precondition(s.hasMessage && !s.canSend)
            s.open(s.chats[0])
            step += 1
        case 1 where s.selectable:
            precondition(s.entries.count == 2 && !s.editing)
            precondition(s.draft == "Typed before choosing" && s.canSend)
            send("slow")
            s.draft = "Keep this draft"
            step += 1
        case 2 where s.working && s.entries.last?.text.hasPrefix("A native") == true:
            step += 1
        case 3 where !s.working:
            precondition(s.entries.count == 4 && s.entries.last!.text.contains("✓") && s.draft == "Keep this draft")
            send("approve")
            step += 1
        case 4 where s.approvals.count == 1:
            precondition(s.approvals[0].detail.contains("git status"))
            s.decide(false)
            step += 1
        case 5 where !s.working:
            precondition(s.entries.last!.text.hasSuffix("decline"))
            s.editing = true
            send("edit")
            step += 1
        case 6 where s.approvals.count == 1:
            precondition(s.approvals[0].detail.contains("+print(42)"))
            s.decide(true)
            step += 1
        case 7 where !s.working:
            precondition(s.entries.last!.text.hasSuffix("accept"))
            s.newChat(in: s.folder)
            precondition(!s.editing && s.thread.isEmpty)
            send("stop")
            step += 1
        case 8 where !s.turn.isEmpty:
            s.stop()
            step += 1
        case 9 where !s.working:
            precondition(s.approvals.isEmpty && s.status == "Ready")
            before = count("sends")
            s.newChat(in: s.folder)
            send("cancel before attach")
            s.stop()
            precondition(!s.working && s.draft == "cancel before attach")
            send("delayed")
            step += 1
        case 10 where s.status == "Working…" && s.turn.isEmpty:
            s.stop()
            s.stop()
            step += 1
        case 11 where !s.working:
            precondition(count("interrupts") == 2 && count("sends") == before + 1)
            send("disconnect")
            s.draft = "second draft"
            step += 1
        case 12 where s.selectable:
            precondition(s.draft == "disconnect\nsecond draft" && count("sends") == before + 2)
            precondition(s.problem.contains("Connection lost"))
            send("stuck")
            step += 1
        case 13 where !s.turn.isEmpty:
            s.stop()
            step += 1
        case 14 where s.selectable:
            precondition(s.problem.contains("not confirmed") && count("interrupts") == 3)
            s.problem = ""
            let folder = home.appendingPathComponent("Documents")
            let image = folder.appendingPathComponent("Screenshot 1.png")
            let doc = folder.appendingPathComponent("Report 01.pdf")
            try! Data([1,2,3]).write(to: image)
            try! Data([4]).write(to: doc)
            s.addFiles([folder])
            precondition(!s.problem.isEmpty && s.attachments.isEmpty)
            s.problem = ""
            s.draft = image.path.replacingOccurrences(of: " ", with: "\\ ")
            s.attachPath()
            precondition(s.draft.isEmpty && s.attachments.count == 1 && s.canSend)
            s.addFiles([image, doc, image])
            precondition(s.attachments.count == 2 && s.attachments.last!.bytes == 1)
            s.removeFile(s.attachments[1].id)
            precondition(s.attachments.count == 1 && s.attachments[0].kind == .image)
            s.newChat(in: s.folder)
            precondition(s.attachments.isEmpty)
            s.open(s.chats[0])
            step += 1
        case 15 where s.selectable:
            precondition(s.attachments.count == 1)
            s.addFiles([home.appendingPathComponent("Documents/Report 01.pdf")])
            s.pasteImage(Data([1,2,3]))
            send("Compare ✓")
            s.stop()
            precondition(s.attachments.count == 3 && s.draft == "Compare ✓")
            s.submit()
            precondition(s.attachments.isEmpty)
            step += 1
        case 16 where s.selectable:
            let message = s.entries[s.entries.count-2]
            precondition(message.text == "Compare ✓" && message.files.count == 3)
            precondition(message.files.contains { $0.name == "Report 01.pdf" && $0.kind == .file })
            precondition(message.files.contains { $0.inlineImage == Data([1,2,3]) })
            let image = home.appendingPathComponent("Documents/Screenshot 1.png")
            s.addFiles([image])
            precondition(s.canSend)
            s.submit()
            step += 1
        case 17 where s.selectable:
            let message = s.entries[s.entries.count-2]
            precondition(message.text.isEmpty && message.files.first?.name == "Screenshot 1.png")
            let doc = home.appendingPathComponent("Documents/Report 01.pdf")
            s.addFiles([doc])
            try! FileManager.default.removeItem(at: doc)
            s.submit()
            precondition(!s.working && !s.problem.isEmpty && s.attachments.count == 1)
            print("Passed attachment selection, deduplication, draft isolation, removal, missing files, cancellation, image-only send and mixed message round trip.")
            before = count("launches")
            try! Data().write(to: home.appendingPathComponent("fail-init"))
            s.connect()
            step += 1
        case 18 where s.status == "Disconnected":
            precondition(count("launches") == before + 4 && !s.online && !s.working)
            s.close()
            print("Passed history, resume, streaming, drafts, manual review, early Stop, delayed Stop, disconnect without replay, stop timeout and retry limit.")
            exit(0)
        default: break
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { check() }
    }
}
