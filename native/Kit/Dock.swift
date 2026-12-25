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
