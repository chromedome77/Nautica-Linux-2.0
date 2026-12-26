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

/// Measure from the resting slots. The zoomed plate can extend over an unrelated window.
public struct DockZoom {
    public private(set) var item:Int?
    public private(set) var extra=0
    private var amount=0.0
    public init() {}
    @discardableResult public mutating func update(axis:Int,depth:Int,plate:Int,size:Int,divider:Int,count:Int,limit:Int,dt:Double)->Bool {
        let step=size+Metric.dockGap,split=divider*step
        let along=axis<split ? axis:axis-Metric.dockDivider
        let slot=along/step+(axis<split ? 0:1)
        var goal=0.0
        if limit>0,axis>=0,axis<split || axis>=split+Metric.dockDivider,slot<count,
           depth>=0,depth<plate+(slot==item ? extra:0) {
            // Ease through the seam so adjacent icons never share the magnification.
            let offset=along%step
            let t=min(1,Double(min(offset,step-offset))*4/Double(step))
            goal=Double(limit)*t*t*(3-2*t)
            if item != slot {item=slot;amount=0}
        }
        let delta=Double(max(extra,limit))*dt*7
        amount+=max(-delta,min(delta,goal-amount))
        extra=Int(amount.rounded())
        if extra==0 && goal==0 {item=nil;amount=0}
        return amount != goal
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
