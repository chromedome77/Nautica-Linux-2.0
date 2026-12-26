import PacificNativeKit
import Dispatch

private var heldApp="",began=0.0,items=[String](),selected=0,shown=false
private var area=Box(0,0,0,0)
private func dismiss() {heldApp="";shown=false;items=[]}
private func choose(_ i:Int) {
    guard items.indices.contains(i) else {return}
    let id=items[i]
    dismiss()
    if isOutsideTile(id) {showTile(id)} else {activateWindow(id)}
}
func dockChooserKey(_ key:Int32)->Bool {
    guard shown,overlay.isEmpty,!items.isEmpty else {return false}
    switch key {
    case 0xff1b:dismiss()
    case 0xff51,0xff52:selected=(selected+items.count-1)%items.count
    case 0xff53,0xff54:selected=(selected+1)%items.count
    case 0xff0d:choose(selected)
    default:return false
    }
    dirty();return true
}
func dockChooser() {
    guard on("dockPreviews"),overlay.isEmpty,pending==nil,!pointerDown,!alerting,!asking,fullScreenWindow==nil,showDock else {dismiss();return}
    if let (_,id)=dockItems.first(where:{$0.0.has(pointerX,pointerY)}) {
        if id != heldApp {
            dismiss()
            let ids=Array(windowsOf(id).reversed())+outsideWindows.filter{$0.owner==id}.map{"tile-"+String($0.number)}
            guard ids.count>=2 else {return}
            heldApp=id;began=frame_time();selected=0;items=Array(ids)
            DispatchQueue.global().asyncAfter(deadline:.now()+0.46){pixels_ready()}
        }
    } else if !shown || !area.inset(-12).has(pointerX,pointerY) {dismiss();return}
    guard !heldApp.isEmpty,frame_time()-began>=0.45,let icon=dockItems.first(where:{$0.1==heldApp})?.0 else {return}
    let live=Set(windowsOf(heldApp)+outsideWindows.filter{$0.owner==heldApp}.map{"tile-"+String($0.number)})
    items.removeAll{!live.contains($0)}
    guard items.count>=2 else {dismiss();return}
    shown=true;selected=min(selected,items.count-1)
    let side=dockEdge != .bottom,limit=side ? (height-60)/128:(width-24)/178
    let count=max(1,min(limit,items.count)),start=selected/count*count
    let w=(side ? 1:count)*178+14,h=(side ? count:1)*128+14
    let x=side ? dockEdge == .left ? icon.right+6:icon.x-w-6:icon.cx-w/2
    let y=side ? icon.cy-h/2:icon.y-h-6
    area=Box(max(6,min(width-w-6,x)),max(Metric.barHeight,min(height-h-6,y)),w,h)
    sheet(area);button(area){}
    for i in start..<min(start+count,items.count) {
        let id=items[i],r=area.child(7+(side ? 0:(i-start)*178),7+(side ? (i-start)*128:0),178,128)
        let over=button(r){choose(i)}
        if over || i==selected {gpu.rect(r,0x0867d9,9,over ? 0.25:0.12)}
        let thumb=r.child(8,7,162,92)
        if isOutsideTile(id) {drawOutside(id,thumb)} else {gpu.drawMinimized(id,thumb)}
        let title=isOutsideTile(id) ? outsideTitle(id):windowTitle(id)
        gpu.text(gpu.fittedMiddle(title,158,12),r.cx,r.bottom-15,12,ink,center:true)
    }
}
func overDockChooser(_ x:Int,_ y:Int)->Bool {shown && area.inset(-12).has(x,y)}
