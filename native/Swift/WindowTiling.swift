import PacificNativeKit
import Dispatch

private var tiles=[String:Bool]()
private var tileHover:(id:String,since:Double)?
func restoreTile(_ id:String)->Bool {tiles.removeValue(forKey:id) != nil}
func isTiled(_ id:String)->Bool {fullScreenWindow==id || expanded.contains(id) || tiles[id] != nil}
private func split(_ id:String,_ work:Box,right:Bool)->Box? {
    let kind=id=="math" ? calculatorKind:id=="preview" ? previewKind():appID(id)
    let (w,h)=DesktopLayout.least(kind)
    guard work.w>=w+200,work.h>=h else {return nil}
    let size=max(w,(work.w+(right ? 1:0))/2)
    return work.child(right ? work.w-size:0,0,size,work.h)
}
func tiledFrame(_ id:String)->Box? {
    if fullScreenWindow==id {return full}
    let work=desktopWork
    if let right=tiles[id] {return split(id,work,right:right) ?? work}
    return expanded.contains(id) ? work:nil
}
func tilePicker() {
    let id=page
    guard compactFrames,!id.isEmpty,!isSticky(id),outsideFront==nil,overlay.isEmpty,!asking,!alerting,pending==nil,
          activeFileSheet==nil,!pointerDown,fullScreenWindow==nil,windowControlsFor(id,option:false)[2] != nil,
          let frame=windowBox(id),let buttonBox=DiminutiveTitleBar(frame,threeControls:true).zoom else {tileHover=nil;return}
    let b=Box(min(width-240,buttonBox.x-18),buttonBox.bottom,233,96)
    if tileHover?.id != id {
        guard buttonBox.has(pointerX,pointerY) else {tileHover=nil;return}
        tileHover=(id,frame_time())
        DispatchQueue.global().asyncAfter(deadline:.now()+0.52){pixels_ready()}
        return
    }
    guard let since=tileHover?.since else {return}
    let shown=frame_time()-since>=0.5
    guard buttonBox.has(pointerX,pointerY) || (shown && b.has(pointerX,pointerY)) else {tileHover=nil;return}
    guard shown else {return}
    sheet(b);button(b){}
    let work=desktopWork
    let names=["Left","Right","Fill","Restore"]
    for (i,label) in names.enumerated() {
        let r=b.child(8+i*55,9,52,74)
        let enabled=i>=2 || split(id,work,right:i==1) != nil
        let hot=button(r){
            guard enabled else {return}
            tileHover=nil;expanded.remove(id);tiles[id]=nil
            if i<2 {tiles[id]=i==1} else if i==2 {expanded.insert(id)}
        }
        if hot && enabled {gpu.rect(r,0x0867d9,9,0.16)}
        let box=r.child(7,12,38,29)
        gpu.outline(box,5,muted)
        let fill=i==3 ? box.child(7,6,24,17):i==2 ? box.inset(3):box.child(i==0 ? 3:20,3,15,23)
        gpu.rect(fill,enabled ? 0x0867d9:muted,3,enabled ? 0.92:0.32)
        gpu.text(label,r.cx,r.y+56,11,enabled ? ink:muted,center:true)
    }
}
