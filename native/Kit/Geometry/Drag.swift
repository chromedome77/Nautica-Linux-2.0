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

public struct DesktopWidgets {
    public private(set) var entries=[(widget:Widget,x:Int,y:Int)]()
    public init(_ saved:String="") {
        for record in saved.split(separator:"|").prefix(32) {
            let fields=record.split(separator:",")
            guard fields.count==3,let widget=Widget(rawValue:String(fields[0])),widget.works,
                  let x=Int(fields[1]),let y=Int(fields[2]),(0...65535).contains(x),(0...65535).contains(y) else {continue}
            place(widget,x,y)
        }
    }
    public var saved:String {entries.map{$0.widget.rawValue+","+String($0.x)+","+String($0.y)}.joined(separator:"|")}
    public func contains(_ w:Widget)->Bool {entries.contains{$0.widget==w}}
    public mutating func remove(_ w:Widget) {entries.removeAll{$0.widget==w}}
    public mutating func place(_ w:Widget,_ x:Int,_ y:Int) {remove(w);entries.append((w,x,y))}
    public static func box(_ widget:Widget,_ x:Int,_ y:Int,in work:Box)->Box {
        let b=WidgetLayout(widget,x:x,y:y).bounds
        return Box(max(work.x+6,min(work.right-b.w-6,x)),max(work.y+6,min(work.bottom-b.h-6,y)),b.w,b.h)
    }
}
