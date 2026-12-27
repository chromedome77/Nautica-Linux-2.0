/// The compositor protocol reserves zero for overlays and accepts at most six digits.
/// Don't immediately reuse a closed window's number. A capture can still refer to it.
public struct PaneIdentifiers {
    private var numbers=[String:Int](),last=0
    public init() {}
    public mutating func number(_ window:String)->Int {
        if window.isEmpty {return 0}
        if let n=numbers[window] {return n}
        repeat {last=last%999999+1} while numbers.values.contains(last)
        numbers[window]=last
        return last
    }
    public func window(_ number:Int)->String? {numbers.first{$0.value==number}?.key}
    public mutating func forget(_ window:String) {numbers[window]=nil}
}
