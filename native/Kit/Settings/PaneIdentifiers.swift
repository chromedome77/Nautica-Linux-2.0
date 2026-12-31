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

/// One painted region. The server uses these exact clips for both composition and pointer input.
public struct Pane {
    public let id:Int,box:Box,radius:Int
    public init(id:Int,box:Box,radius:Int) {self.id=id;self.box=box;self.radius=radius}

    /// What a full-screen window of another app leaves free, as in windowserver/include/panes.h.
    public static func keeping(bar:Int,slim:Int,edge:DockEdge)->Int {
        (edge == .bottom ? 0:edge == .left ? 1:2)<<2 | min(255,max(0,slim))<<8 | min(255,max(0,bar))<<16
    }
    /// Reserve the overlay and front windows first. Send complete windows in paint order.
    /// A bounding rectangle around unrelated controls would intercept clicks in the gaps.
    public static func layout(_ panes:[Pane],screen:Box,grab:Bool,desktop:Bool=false,keeping:Int=0,serial:Int,raised:Int)->String {
        let flags=(grab ? 1:0) | (desktop ? 2:0) | keeping
        let head="panes \(screen.w) \(screen.h) \(flags) \(serial) \(min(80,raised))"
        var bytes=head.utf8.count,boxes=0,windows=0,parts=[String]()
        var end=panes.count
        while end>0 {
            let id=panes[end-1].id
            var start=end-1
            while start>0 && panes[start-1].id==id {start-=1}
            let group=panes[start..<end].suffix(24)
            end=start
            if id != 0 && windows==80 {break}
            var part="",count=0
            for p in group {
                let b=p.box.intersection(screen)
                guard b.w>0 && b.h>0 else {continue}
                part+="|\(id),\(b.x),\(b.y),\(b.w),\(b.h),\(min(40,max(0,p.radius)))"
                count+=1
            }
            guard count>0 else {continue}
            bytes+=part.utf8.count;boxes+=count
            if bytes>3900 || boxes>160 {break}
            parts.append(part)
            if id != 0 {windows+=1}
        }
        return head+parts.reversed().joined()
    }
}
