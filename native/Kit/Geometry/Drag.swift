/// A primary pointer press has exactly one owner until release or cancellation.
public struct DragGesture {
    let x:Int,y:Int
    public private(set) var moving=false
    public init(_ x:Int,_ y:Int) {self.x=x;self.y=y}
    public mutating func update(_ x:Int,_ y:Int)->Bool {
        if max(abs(self.x-x),abs(self.y-y))>4 {moving=true}
        return moving
    }
}

public enum DesktopWidgetSize:String,CaseIterable {
    case small="S",medium="M",large="L"
    public var scale:Double {self == .large ? 1.25:1}
    public func frame(_ widget:Widget,x:Int,y:Int)->Box {
        let side=154
        if self == .small {return Box(x,y,side,side)}
        if self == .medium && widget == .weather {return Box(x,y,2*side+12,side)}
        return WidgetLayout(widget,x:x,y:y,scale:scale).bounds
    }
}
public struct DesktopWidgets {
    public private(set) var entries=[(widget:Widget,x:Int,y:Int,size:DesktopWidgetSize)]()
    public init(_ saved:String="") {
        for record in saved.split(separator:"|").prefix(32) {
            let fields=record.split(separator:",")
            guard (3...4).contains(fields.count),
                  let size=DesktopWidgetSize(rawValue:fields.count==4 ? String(fields[3]):"M"),let widget=Widget(rawValue:String(fields[0])),widget.works,
                  let x=Int(fields[1]),let y=Int(fields[2]),(0...65535).contains(x),(0...65535).contains(y) else {continue}
            place(widget,x,y,size:size)
        }
    }
    public var saved:String {entries.map{entry in
        let record="\(entry.widget.rawValue),\(entry.x),\(entry.y)"
        return entry.size == .medium ? record:record+","+entry.size.rawValue
    }.joined(separator:"|")}
    public func size(of w:Widget)->DesktopWidgetSize {entries.first{$0.widget==w}?.size ?? .medium}
    public func contains(_ w:Widget)->Bool {entries.contains{$0.widget==w}}
    public mutating func remove(_ w:Widget) {entries.removeAll{$0.widget==w}}
    public mutating func place(_ w:Widget,_ x:Int,_ y:Int,size:DesktopWidgetSize?=nil) {
        let style=size ?? self.size(of:w)
        remove(w);entries.append((w,x,y,style))
    }
    public static func box(_ widget:Widget,_ x:Int,_ y:Int,in work:Box,size:DesktopWidgetSize = .medium)->Box {
        let b=size.frame(widget,x:x,y:y)
        return Box(max(work.x+6,min(work.right-b.w-6,x)),max(work.y+6,min(work.bottom-b.h-6,y)),b.w,b.h)
    }
}

/// The point picked up on a scaled preview stays under the pointer at desktop size.
public struct WidgetDrag {
    public let widget:Widget,size:DesktopWidgetSize
    private let dx,dy:Int
    public init(_ widget:Widget,from source:Box?,at x:Int,_ y:Int,size:DesktopWidgetSize = .medium) {
        self.widget=widget;self.size=size
        let b=size.frame(widget,x:0,y:0)
        if let s=source,s.has(x,y) {
            dx=((x-s.x)*b.w+s.w/2)/s.w
            dy=((y-s.y)*b.h+s.h/2)/s.h
        } else {dx=b.w/2;dy=b.h/2}
    }
    public func frame(_ x:Int,_ y:Int,in work:Box)->Box {
        DesktopWidgets.box(widget,x-dx,y-dy,in:work,size:size)
    }
}

public struct WidgetPlacement {
    private let work:Box,neighbors:[Box],icons:[Box]
    public init(in work:Box,widgets:DesktopWidgets,excluding widget:Widget,icons:[Box]) {
        self.work=work
        self.icons=icons
        neighbors=widgets.entries.compactMap{$0.widget==widget ? nil:DesktopWidgets.box($0.widget,$0.x,$0.y,in:work,size:$0.size)}
    }
    private func fits(_ b:Box)->Bool {
        func overlaps(_ obstacle:Box)->Bool {
            let p=b.inset(-5).intersection(obstacle)
            return p.w>0 && p.h>0
        }
        return b.intersection(work.inset(6))==b && !neighbors.contains(where:overlaps) && !icons.contains(where:overlaps)
    }
    public func resized(_ widget:Widget,from frame:Box,size:DesktopWidgetSize)->Box? {
        let b=DesktopWidgets.box(widget,frame.x,frame.y,in:work,size:size)
        return fits(b) ? b:nil
    }
    public func automatic(_ widget:Widget)->Box? {
        let obstacles=neighbors+icons
        let xs=Set([work.x+16]+obstacles.map{$0.right+12}).sorted()
        let ys=Set([work.y+16]+obstacles.map{$0.bottom+12}).sorted()
        for x in xs {
            for y in ys {
                let b=DesktopWidgets.box(widget,x,y,in:work)
                if fits(b) {return b}
            }
        }
        return nil
    }
    /// Free placement until an edge approaches a neighboring widget. Try the
    /// closest aligned position first, without pushing a third item aside.
    public func target(_ drag:WidgetDrag,_ x:Int,_ y:Int,dock:Box)->Box? {
        guard work.has(x,y),!dock.has(x,y) else {return nil}
        let b=drag.frame(x,y,in:work)
        var snapped:Box?,distance=Int.max
        func offer(_ left:Int,_ top:Int) {
            let dx=abs(b.x-left),dy=abs(b.y-top)
            if max(dx,dy)>20 || dx+dy>=distance {return}
            let candidate=Box(left,top,b.w,b.h)
            if fits(candidate) {snapped=candidate;distance=dx+dy}
        }
        for n in neighbors {
            for left in [n.x,n.right-b.w] {
                offer(left,n.bottom+12);offer(left,n.y-b.h-12)
            }
            for top in [n.y,n.bottom-b.h] {
                offer(n.right+12,top);offer(n.x-b.w-12,top)
            }
        }
        return snapped ?? (fits(b) ? b:nil)
    }
}
