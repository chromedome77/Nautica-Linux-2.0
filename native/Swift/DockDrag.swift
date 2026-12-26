import PacificNativeKit

/// A Dock icon that is held. It opens on release, as on a Mac, unless it was moved. In the Dock it takes a new place, a running
/// app that is put among the others stays there, and one that is pulled out is removed. Finder always comes first.
private struct DockHold {let id:String,x:Int,y:Int,open:()->Void;var moving=false,slot:Int?}
private var hold:DockHold?
private var bounces=[String:Double]()

func dockPress(_ id:String,_ open:@escaping ()->Void) {hold=DockHold(id:id,x:pointerX,y:pointerY,open:open)}
/// The icon that is being moved.
var movedIcon:String? {hold?.moving==true ? hold?.id:nil}
/// The kept icons while one of them is moved. Its place stays empty.
func dockPins(_ kept:[String],folders:Bool=false)->[String] {
    guard let h=hold,h.moving,(dockFolderPath(h.id) != nil)==folders else {return kept}
    return DockIcons.placed(kept,h.id,at:h.slot)
}
func dockMotion(_ x:Int,_ y:Int)->Bool {
    guard var h=hold else {return false}
    if !h.moving {
        guard h.id != "files",abs(x-h.x)+abs(y-h.y)>6 else {return true}
        h.moving=true
    }
    let folder=dockFolderPath(h.id) != nil
    let others=dockItems.filter{(folder ? dockFolderPath($0.1) != nil:pins.contains($0.1)) && $0.1 != h.id}
    h.slot=dockEdge.distance(x,y,in:full)<Metric.dockFloor+dockHeight+24 ? DockIcons.slot(x:dockEdge.axis(x,y),centers:others.map{dockEdge.axis($0.0.cx,$0.0.cy)},fixed:others.first?.1=="files" ? 1:0):nil
    hold=h;dirty();return true
}
private func leavesDock(_ h:DockHold)->Bool {h.moving && h.slot==nil && h.id != "launcher" && (pins.contains(h.id) || dockFolderPath(h.id) != nil)}
func dockLift() {
    guard let h=hold else {return}
    hold=nil;dirty()
    if !h.moving {h.open();return}
    if let path=dockFolderPath(h.id) {
        if let slot=h.slot {pinFolders([path],at:slot)} else {unpinFolder(path)}
        return
    }
    if let slot=h.slot {
        // Kept apps that aren't shown now, because the host hasn't named them yet, keep their places before the next one shown.
        let shown=dockItems.map(\.1).filter{pins.contains($0) && $0 != h.id}
        var next=pins.filter{$0 != h.id}
        let at=slot<shown.count ? next.firstIndex(of:shown[slot]) ?? next.count:next.count
        next.insert(h.id,at:at);pins=next
    } else if leavesDock(h) {pins.removeAll{$0==h.id};hear(.poof)}
}
func cancelDockDrag()->Bool {
    guard hold != nil else {return false}
    hold=nil;dirty();return true
}
/// Drawn after everything else in the Dock.
func drawMovedIcon(_ size:Int) {
    guard let h=hold,h.moving else {return}
    let icon=h.id=="launcher" ? launcher.icon:app(h.id).icon
    if let path=dockFolderPath(h.id) {drawDockFolder(path,Box(pointerX-size/2,pointerY-size/2,size,size))}
    else {gpu.icon(icon,pointerX,pointerY,size)}
    guard leavesDock(h) else {return}
    let label="Remove",w=gpu.measure(label,13)+24
    let hint=Box(pointerX-w/2,pointerY-size/2-35,w,27)
    card(hint,7,tile,stroke);gpu.text(label,hint.cx,hint.cy,13,ink,center:true)
}

/// Called when an app that isn't open yet was asked for.
func startBounce(_ id:String) {
    if !on("reduceMotion") && bounces[id]==nil {bounces[id]=frame_time();dirty()}
}
func bounceHeight(_ id:String,_ size:Int,open:Bool)->Int {
    guard let began=bounces[id] else {return 0}
    guard let part=DockIcons.bounce(frame_time()-began,open:open) else {bounces[id]=nil;return 0}
    dirty();return Int((part*Double(size)*0.6).rounded())
}
