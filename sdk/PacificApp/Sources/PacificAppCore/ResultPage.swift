/// A query and its page move together. Changing the filter always returns to the first match.
public struct ResultPage: Equatable {
    public var query = "" { didSet { if oldValue != query { index = 0 } } }
    public private(set) var index = 0
    public let size: Int

    public init(size: Int) {
        precondition(size > 0)
        self.size = size
    }

    public func last(_ count: Int) -> Int { count > 0 ? (count - 1) / size : 0 }

    public mutating func move(forward: Bool, count: Int) {
        let end = last(count)
        index = min(end, index)
        if forward && index < end { index += 1 }
        else if !forward && index > 0 { index -= 1 }
    }

    public func slice<Item>(_ items: [Item]) -> ArraySlice<Item> {
        items.dropFirst(min(index, last(items.count)) * size).prefix(size)
    }
}
