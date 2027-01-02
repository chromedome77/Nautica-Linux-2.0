import PacificNativeKit

/// A Dock icon that is held. It opens on release, as on a Mac, unless it was moved. In the Dock it takes a new place, a running
/// app that is put among the others stays there, and one that is pulled out is removed. Finder and Applications cannot be unpinned.
private struct DockHold {let id:String,fromApps:Bool,stamp:String?,open:()->Void;var moving=false,slot:Int?}
private var hold:DockHold?
private var bounces=[String:Double]()

func dockPress(_ id:String,fromApps:Bool=false,_ open:@escaping ()->Void) {
    hold=DockHold(id:id,fromApps:fromApps,stamp:bundleStamp(id),open:open)
    beginDrag(move:{dockMotion(pointerX,pointerY)},click:dockLift,drop:dockLift,cancel:{hold=nil})
}
/// The icon that is being moved.
var movedIcon:String? {hold?.moving==true ? hold?.id:nil}
/// The kept icons while one of them is moved. Its place stays empty.
func dockPins(_ kept:[String],folders:Bool=false)->[String] {
    guard let h=hold,h.moving,(dockFolderPath(h.id) != nil)==folders else {return kept}
    return DockIcons.placed(kept,h.id,at:h.slot)
}
/// The Trash in the Dock removes an app that comes from Finder or Applications. A Dock icon only leaves the Dock there.
private var overTrash:Bool {showDock && dockItems.last{$0.0.has(pointerX,pointerY)}?.1=="trash"}
/// Folders and the Trash lie behind the apps. Over them no gap opens for an app, or the Trash would move away from the pointer.
private var pastApps:Bool {
    let first=dockItems.filter{$0.1=="trash" || dockFolderPath($0.1) != nil}.map{dockEdge.axis($0.0.x,$0.0.y)}.min()
    return first.map{dockEdge.axis(pointerX,pointerY)>=$0} ?? false
}
private func trashes(_ h:DockHold)->Bool {h.moving && h.fromApps && dockFolderPath(h.id)==nil && canRemoveApp(h.id) && overTrash}
private func dockMotion(_ x:Int,_ y:Int) {
    guard var h=hold else {return}
    if !h.moving && h.fromApps && overlay=="launcher" {overlay="";clearInput()}
    h.moving=true
    let folder=dockFolderPath(h.id) != nil
    let others=dockItems.filter{(folder ? dockFolderPath($0.1) != nil:pins.contains($0.1)) && $0.1 != h.id}
    h.slot = !overTrash && (folder || !pastApps) && dockBox.inset(-22).has(x,y) && dockEdge.distance(x,y,in:full)<Metric.dockFloor+dockHeight+24 ? DockIcons.slot(x:dockEdge.axis(x,y),centers:others.map{dockEdge.axis($0.0.cx,$0.0.cy)}):nil
    hold=h
}
private func leavesDock(_ h:DockHold)->Bool {h.moving && !h.fromApps && h.slot==nil && h.id != "files" && h.id != "launcher" && (pins.contains(h.id) || dockFolderPath(h.id) != nil)}
private func terminalTarget(_ h:DockHold)->DropArea? {
    guard h.slot==nil,let stamp=h.stamp,
          let id=shownStack.reversed().first(where:{windowBox($0)?.has(pointerX,pointerY)==true}) else {return nil}
    return terminalBundleDrop(id,h.id,stamp)
}
func dockLift() {
    guard hold != nil else {return}
    if hold!.moving {dockMotion(pointerX,pointerY)}
    let h=hold!
    hold=nil;dirty()
    if !h.moving {h.open();return}
    if let take=terminalTarget(h)?.take {take();return}
    if h.fromApps && overTrash {removeApp(h.id);return}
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
/// Drawn after everything else in the Dock.
func drawMovedIcon(_ size:Int) {
    guard let h=hold,h.moving else {return}
    let icon=h.id=="launcher" ? launcher.icon:app(h.id).icon
    if let path=dockFolderPath(h.id) {drawDockFolder(path,Box(pointerX-size/2,pointerY-size/2,size,size))}
    else {gpu.icon(icon,pointerX,pointerY,size)}
    let target=terminalTarget(h)
    guard target != nil || leavesDock(h) || trashes(h) else {return}
    if let target {gpu.outline(target.box,target.radius,tint,0.9)}
    let label=target != nil ? "Insert Path":trashes(h) ? (isOwnApp(h.id) || isWindowsApp(h.id) ? "Move to Trash":"Uninstall"):"Remove",w=gpu.measure(label,13)+24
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
