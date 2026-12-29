/// A window's command list is a projection of its current model. Keep IDs independent of visible titles.
public struct AppCommand<ID: Hashable> {
    public let id: ID
    public let title: String
    public let shortcut: Character?
    public let shifted: Bool
    public let enabled: Bool
    public let primary: Bool

    public init(_ id: ID, _ title: String, shortcut: Character? = nil, shifted: Bool = false, enabled: Bool = true, primary: Bool = false) {
        self.id = id
        self.title = title
        self.shortcut = shortcut
        self.shifted = shifted
        self.enabled = enabled
        self.primary = primary
    }
}

public protocol WindowCommands {
    associatedtype Action: Hashable
    var commands: [AppCommand<Action>] { get }
    @MainActor static func dispatch(_ action: Action, in window: WindowSession<Self>)
}

public protocol WindowModel: WindowCommands {
    mutating func perform(_ action: Action)
}

extension WindowModel {
    @MainActor public static func dispatch(_ action: Action, in window: WindowSession<Self>) {
        window.update { $0.perform(action) }
    }
}

/// A session belongs to one window. Views, menu items and shortcuts share this dispatch path.
@MainActor public final class WindowSession<Model: WindowCommands> {
    public private(set) var model: Model
    public private(set) var revision: UInt64 = 0
    public private(set) var closed = false
    public private(set) var commands: [AppCommand<Model.Action>] = []
    private var serial: UInt64 = 0
    private var requests: [String: (serial: UInt64, task: Task<Void, Never>)] = [:]
    private var refresh: (() -> Void)?

    public init(_ model: Model, onChange: (() -> Void)? = nil) {
        self.refresh = onChange
        self.model = model
        resolveCommands()
    }

    private func resolveCommands() {
        let declared = model.commands
        let ids = Dictionary(grouping: declared, by: \.id)
        func chord(_ item: AppCommand<Model.Action>) -> String? {
            item.shortcut.map { (item.shifted ? "shift+" : "") + $0.lowercased() }
        }
        let keys = Dictionary(grouping: declared.compactMap(chord), by: { $0 })
        var primary = false
        commands = declared.compactMap { item -> AppCommand<Model.Action>? in
            guard ids[item.id]?.count == 1 else { return nil }
            let prominent = item.primary && !primary
            primary = primary || prominent
            let key = item.shortcut.flatMap { c -> Character? in
                let k = c.lowercased()
                guard c.isASCII, c.isLetter || c.isNumber || c == ".",
                      let id = chord(item), keys[id]?.count == 1,
                      item.shifted || !"nqwxcavz".contains(Character(k)) else { return nil }
                return Character(k)
            }
            return AppCommand(item.id, item.title, shortcut: key, shifted: item.shifted, enabled: item.enabled, primary: prominent)
        }
    }

    public func command(_ id: Model.Action) -> AppCommand<Model.Action>? {
        commands.first { $0.id == id }
    }

    @discardableResult public func send(_ action: Model.Action, at expected: UInt64? = nil) -> Bool {
        guard !closed, expected == nil || expected == revision, command(action)?.enabled == true else { return false }
        Model.dispatch(action, in: self)
        return true
    }

    public func update(_ change: (inout Model) -> Void) {
        guard !closed else { return }
        change(&model)
        invalidate()
    }

    /// A reference model can change outside update, for example when a worker emits a result.
    public func invalidate() {
        guard !closed else { return }
        revision += 1
        resolveCommands()
        refresh?()
    }

    /// Superseding a request also invalidates a completion from a worker that ignores cancellation.
    @discardableResult public func load<Value: Sendable>(
        _ key: String, work: @escaping @Sendable () async -> Value,
        apply: @escaping (inout Model, Value) -> Void
    ) -> Task<Void, Never>? {
        guard !closed else { return nil }
        cancel(key)
        serial += 1
        let ticket = serial
        let task = Task { [weak self] in
            guard !Task.isCancelled else { return }
            let value = await work()
            guard let self, !self.closed, self.requests[key]?.serial == ticket else { return }
            self.requests[key] = nil
            guard !Task.isCancelled else { return }
            self.update { apply(&$0, value) }
        }
        requests[key] = (ticket, task)
        return task
    }

    public func cancel(_ key: String) {
        requests.removeValue(forKey: key)?.task.cancel()
    }

    public func close() {
        closed = true
        refresh = nil
        commands.removeAll()
        for request in requests.values { request.task.cancel() }
        requests.removeAll()
    }

    deinit { for request in requests.values { request.task.cancel() } }
}
