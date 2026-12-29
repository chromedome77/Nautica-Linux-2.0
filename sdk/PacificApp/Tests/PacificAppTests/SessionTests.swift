import Testing
import PacificAppCore

private struct Model: WindowModel {
    enum Action { case append, reset, other }
    var items = 0
    var collision = false
    var commands: [AppCommand<Action>] {
        var list: [AppCommand<Action>] = [
            .init(.append, "Add", shortcut: "i", primary: true),
            .init(.reset, "Clear", shortcut: "r", enabled: items > 0)]
        if collision {
            list += [.init(.other, "Also add", shortcut: "I", primary: true), .init(.reset, "Duplicate")]
        }
        return list
    }
    mutating func perform(_ action: Action) {
        switch action {
        case .append: items += 1
        case .reset: items = 0
        case .other: items += 2
        }
    }
}

private actor Gate {
    private var continuation: CheckedContinuation<Int, Never>?
    func pause() async -> Int { await withCheckedContinuation { continuation = $0 } }
    func waitForStart() async { while continuation == nil { await Task.yield() } }
    func finish(_ value: Int) { continuation?.resume(returning: value); continuation = nil }
}

struct SessionTests {
    @Test @MainActor func streamedModelChanges() {
        final class Stream: WindowCommands {
            var ready = false
            var commands: [AppCommand<Int>] { [AppCommand(0,"Save",enabled:ready)] }
            @MainActor static func dispatch(_ action: Int, in window: WindowSession<Stream>) {}
        }
        let session = WindowSession(Stream())
        let initial = session.revision
        session.model.ready = true
        session.invalidate()
        #expect(!session.send(0, at: initial))
        #expect(session.send(0))
        session.close()
        session.invalidate()
        #expect(session.commands.isEmpty)
    }

    @Test @MainActor func shiftedCommands() {
        struct Keys: WindowCommands {
            let commands = [AppCommand(0,"Stop",shortcut:"."),
                            AppCommand(1,"Copy Results",shortcut:"c",shifted:true),
                            AppCommand(2,"Reserved",shortcut:"c"),
                            AppCommand(3,"Save",shortcut:"s"),
                            AppCommand(4,"Save As",shortcut:"s",shifted:true)]
            @MainActor static func dispatch(_ action: Int, in window: WindowSession<Keys>) {}
        }
        let window = WindowSession(Keys())
        #expect(window.commands.map(\.shortcut) == [".", "c", nil, "s", "s"])
        #expect(window.commands.map(\.shifted) == [false,true,false,false,true])
    }

    @Test @MainActor func testCommandValidationAndIndependentWindows() async {
        var draws = 0
        let a = WindowSession(Model()) { draws += 1 }, b = WindowSession(Model())
        let initial = a.revision
        #expect(!a.send(.other))
        #expect(!a.send(.reset))
        #expect(a.send(.append, at: initial))
        #expect(!a.send(.append, at: initial))
        #expect(draws == 1)
        #expect(a.model.items == 1)
        #expect(b.model.items == 0)
        #expect(a.send(.reset))
        #expect(a.model.items == 0)
        a.close()
        #expect(!a.send(.append))
        a.update { $0.items = 7 }
        #expect(draws == 2)
        #expect(b.send(.append))
    }

    @Test @MainActor func testAmbiguousCommandsAndShortcuts() async {
        let window = WindowSession(Model(collision: true))
        #expect(window.command(.reset) == nil)
        #expect(!window.send(.reset))
        #expect(window.commands.allSatisfy { $0.shortcut == nil })
        #expect(window.commands.filter(\.primary).count == 1)
        window.update { $0.collision = false }
        #expect(window.command(.append)?.shortcut == "i")
    }

    @Test @MainActor func testSupersededWorkerCannotReplaceNewerResult() async {
        let window = WindowSession(Model()), gate = Gate()
        let stale = window.load("file", work: { await gate.pause() }) { $0.items = $1 }
        await gate.waitForStart()
        let fresh = window.load("file", work: { 42 }) { $0.items = $1 }
        await fresh?.value
        await gate.finish(10)
        await stale?.value
        #expect(window.model.items == 42)
        #expect(window.revision == 1)
    }

    @Test @MainActor func testCancellationAndClosureDiscardLateWork() async {
        for close in [false, true] {
            let window = WindowSession(Model()), gate = Gate()
            let delayed = window.load("preview", work: { await gate.pause() }) { $0.items = $1 }
            await gate.waitForStart()
            if close { window.close() } else { window.cancel("preview") }
            await gate.finish(12)
            await delayed?.value
            #expect(window.revision == 0)
            #expect(window.model.items == 0)
            #expect(window.send(.append) == !close)
        }
    }
}

@Test func filteredPages() {
    var page = ResultPage(size: 2)
    let rows = Array(1...5)
    for _ in 0..<5 { page.move(forward: true, count: rows.count) }
    #expect(Array(page.slice(rows)) == [5])
    #expect(page.slice([Int]()).isEmpty)
    #expect(Array(page.slice([1])) == [1])
    page.move(forward: false, count: rows.count)
    #expect(Array(page.slice(rows)) == [3,4])
    page.query = "a"
    #expect(page.index == 0)
    page.move(forward: false, count: 0)
    #expect(page.index == 0)
}
