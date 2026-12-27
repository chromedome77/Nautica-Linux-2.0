/// Moving icons in a Dock, and the hop of an app that opens. Shared by everything that draws a Dock.
public enum DockIcons {
    /// Where an icon held at `x` goes: before the first icon whose middle is further right. The first `fixed` keep their places.
    public static func slot(x:Int, centers:[Int], fixed:Int=0)->Int {
        max(min(fixed,centers.count),centers.firstIndex{x<$0} ?? centers.count)
    }
    /// The icons with `id` at that place, or without it.
    public static func placed(_ icons:[String], _ id:String, at slot:Int?)->[String] {
        var next=icons.filter{$0 != id}
        if let slot=slot {next.insert(id,at:max(0,min(slot,next.count)))}
        return next
    }
    public static let hop=0.62, longest=12.0
    /// How high the icon of an opening app is after `time` seconds, from 0 to 1. Nil: it has come to rest. It always finishes
    /// a hop, and goes on until the app is open, but not for ever.
    public static func bounce(_ time:Double, open:Bool)->Double? {
        guard time>=0,time<longest else {return nil}
        if open && time>=hop {return nil}
        let part=time.truncatingRemainder(dividingBy:hop)/hop
        return 4*part*(1-part)
    }
}

/// Move shared slot edges, keeping the point beneath the cursor fixed. The divider has no width
/// in the lens, so its two edges always move together and it remains a usable resize handle.
public struct DockZoom {
    public private(set) var item:Int?
    public private(set) var extra=0
    private var phase=0.0,focus=0.0,spread=0.0
    private var split=0
    public init() {}

    // Integral of a bell with zero slope at either end. Beyond two slots the whole row translates.
    private static func curve(_ t:Double)->Double {
        if t <= -1 {return -1}
        if t >= 1 {return 1}
        let s=t*t
        return t*(15+s*(3*s-10))/8
    }
    private func displacement(_ boundary:Int)->Double {
        let u=boundary>split ? boundary-1:boundary
        return spread*Self.curve((Double(u)-focus)*0.5)
    }
    public func offset(_ boundary:Int)->Int {Int(displacement(boundary).rounded())}
    public func growth(_ index:Int)->Int {
        Int((displacement(index+1)-displacement(index)).rounded())
    }

    @discardableResult public mutating func update(axis:Int,depth:Int,plate:Int,size:Int,divider:Int,count:Int,limit:Int,dt:Double,room:Int = .max)->Bool {
        guard limit>0,room>0 else {self=DockZoom();return false}
        let step=size+Metric.dockGap,bar=divider*step,length=(count-1)*step+Metric.dockDivider
        let along=axis-min(Metric.dockDivider,max(0,axis-bar))
        let slot=axis<bar ? along/step:axis<bar+Metric.dockDivider ? nil:along/step+1
        // An enlarged icon may extend over a window. Only stay there while still over the same icon.
        let overTip=slot==item && item != nil && depth<plate+extra
        let active=axis>=0 && axis<length && depth>=0 && (depth<plate || overTip)
        if active {
            focus=Double(along)/Double(step)
            item=slot
        }
        split=divider
        phase=active ? min(1,phase+dt/0.14):max(0,phase-dt/0.18)
        if phase==0 {self=DockZoom();return false}
        let maximum=min(Double(room),Double(limit)/(2*Self.curve(0.25)))
        spread=maximum*phase*phase*(3-2*phase)
        extra=growth(item ?? (divider+1))
        return !active || phase<1
    }
}

public enum StackSort:String,CaseIterable,Codable {
    case added="Date Added",modified="Date Modified",name="Name",kind="Kind",size="Size"
}
public struct DockFolder:Codable,Equatable {
    public var path:String,style:StackStyle,sort:StackSort,stack:Bool
    public init(_ path:String,style:StackStyle = .automatic) {
        self.path=path;self.style=style;sort = .added;stack=true
    }
    public static func valid(_ path:String)->Bool {
        let parts=(OtherPlace.has(path) ? OtherPlace.inner(path):path).split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        guard let first=parts.first,NativeVolume.roots.contains(first),first != "Trash" else {return false}
        return parts.count<=NativeVolume.levels && parts.allSatisfy(NativeVolume.valid)
    }
    public static func unique(_ folders:[DockFolder])->[DockFolder] {
        var seen=Set<String>()
        return folders.filter{valid($0.path) && seen.insert($0.path).inserted}
    }
}
