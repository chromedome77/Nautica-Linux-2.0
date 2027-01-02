/// Window identities must outlive the first PTY, whose slot is reusable after close.
public struct TerminalTabs {
    public private(set) var slots:[Int32],active:Int32
    public init(_ slot:Int32) {slots=[slot];active=slot}
    public mutating func add(_ slot:Int32) {slots.append(slot);active=slot}
    public mutating func select(_ slot:Int32) {if slots.contains(slot) {active=slot}}
    public mutating func cycle(_ step:Int) {
        active=slots[(slots.firstIndex(of:active)!+step+slots.count)%slots.count]
    }
    @discardableResult public mutating func take(_ slot:Int32)->Bool {
        guard slots.count>1,let i=slots.firstIndex(of:slot) else {return false}
        slots.remove(at:i)
        if active==slot {active=slots[min(i,slots.count-1)]}
        return true
    }
    public mutating func move(_ slot:Int32,to target:Int32) {
        guard let i=slots.firstIndex(of:slot),let j=slots.firstIndex(of:target) else {return}
        slots.insert(slots.remove(at:i),at:j)
    }
    public static let gutter=12,height=30
    public func layout(_ bar:Box)->[(slot:Int32,box:Box)] {
        let width=bar.w-(slots.count*92>bar.w-34 ? 64:34)
        let count=max(1,min(slots.count,width/92))
        let first=min(slots.count-count,max(0,slots.firstIndex(of:active)!-count/2))
        return (0..<count).map { i in
            let x=width*i/count
            return (slots[first+i],bar.child(x,0,width*(i+1)/count-x,bar.h))
        }
    }
}
