/// What a hot corner of the screen does.
public enum CornerAction:String,CaseIterable {
    case none,windows,app,desktop,notifications,launcher,controls,note
    public var title:String {
        switch self {
        case .none:return "–"
        case .windows:return "Show All Windows"
        case .app:return "Application Windows"
        case .desktop:return "Show Desktop"
        case .notifications:return "Notification Center"
        case .launcher:return "Applications"
        case .controls:return "Control Center"
        case .note:return "New Note"
        }
    }
}
/// Finds the moment when the pointer reaches a corner. It must leave the corner before the corner acts again.
public struct HotCorners {
    public static let keys=["corner_top_left","corner_top_right","corner_bottom_left","corner_bottom_right"]
    public static let titles=["Upper left","Upper right","Lower left","Lower right"]
    public static let usual:[CornerAction]=[.none,.none,.windows,.desktop]
    public static let reach=2,leave=24
    private var inside:Int?
    public init() {}
    public static func at(_ x:Int,_ y:Int,_ w:Int,_ h:Int,_ reach:Int)->Int? {
        guard x>=0,y>=0,x<w,y<h,x<reach || x>=w-reach,y<reach || y>=h-reach else {return nil}
        return (y<reach ? 0:2)+(x<reach ? 0:1)
    }
    /// A corner that is reached while busy, such as during a drag, stays quiet until the pointer comes back.
    public mutating func move(_ x:Int,_ y:Int,_ w:Int,_ h:Int,busy:Bool)->Int? {
        if let old=inside {
            if HotCorners.at(x,y,w,h,HotCorners.leave)==old {return nil}
            inside=nil
        }
        guard let now=HotCorners.at(x,y,w,h,HotCorners.reach) else {return nil}
        inside=now
        return busy ? nil:now
    }
}
/// Places windows side by side, all at one scale and near to where they were.
public struct OverviewLayout {
    public static let gap=30,caption=30
    public let places:[Box],scale:Double
    public init(_ windows:[Box],in area:Box) {
        guard !windows.isEmpty else {places=[];scale=1;return}
        let gap=OverviewLayout.gap,caption=OverviewLayout.caption
        let down=windows.indices.sorted{(windows[$0].cy,windows[$0].cx,$0)<(windows[$1].cy,windows[$1].cx,$1)}
        var best=(0.0,[[Int]]())
        for count in 1...windows.count {
            var rows=[[Int]](),at=0
            for i in 0..<count {
                let n=(windows.count-at+count-i-1)/(count-i)
                rows.append(down[at..<at+n].sorted{(windows[$0].cx,$0)<(windows[$1].cx,$1)});at+=n
            }
            let tall=rows.reduce(0){$0+$1.map{windows[$0].h}.max()!}
            var s=min(0.92,Double(area.h-gap*(count-1)-caption*count)/Double(max(1,tall)))
            for row in rows {s=min(s,Double(area.w-gap*(row.count-1))/Double(max(1,row.reduce(0){$0+windows[$1].w})))}
            if s>best.0 {best=(s,rows)}
        }
        let s=max(0.02,best.0),rows=best.1.isEmpty ? [down]:best.1
        func size(_ i:Int)->(Int,Int) {(max(1,Int(Double(windows[i].w)*s)),max(1,Int(Double(windows[i].h)*s)))}
        let heights=rows.map{$0.map{size($0).1}.max()!}
        var result=windows,y=area.y+(area.h-heights.reduce(0,+)-gap*(rows.count-1)-caption*rows.count)/2
        for (row,h) in zip(rows,heights) {
            var x=area.x+(area.w-row.reduce(0){$0+size($1).0}-gap*(row.count-1))/2
            for i in row {
                let (w,own)=size(i)
                result[i]=Box(x,y+(h-own)/2,w,own);x+=w+gap
            }
            y+=h+caption+gap
        }
        places=result;scale=s
    }
}
