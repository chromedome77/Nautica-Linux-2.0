import PacificNativeKit

/// Keep actions with the source, even if a different window is under the pointer on release.
private struct Session {
    var gesture:DragGesture
    let move:()->Void,click:()->Void,drop:()->Void,cancel:()->Void
}
private var session:Session?
func beginDrag(move:@escaping ()->Void,click:@escaping ()->Void,drop:@escaping ()->Void,cancel:@escaping ()->Void) {
    _=cancelDesktopDrag()
    session=Session(gesture:DragGesture(pointerX,pointerY),move:move,click:click,drop:drop,cancel:cancel)
}
func adoptFileDrag() {
    guard session==nil,fileDrag != nil,fileDrag?.visitor==nil else {return}
    beginDrag(move:{_=fileMotion(pointerX,pointerY)},click:fileLift,drop:fileLift,cancel:{_=cancelFileDrag()})
}
func desktopDragMotion()->Bool {
    guard session != nil else {return false}
    if pointerX>=0 && pointerY>=0 && session!.gesture.update(pointerX,pointerY) {session?.move();dirty()}
    return true
}
func desktopDrop(_ x:Int,_ y:Int) {
    guard let current=session else {fileLift();return}
    if !full.has(x,y) {
        // file-drag.c reports an external drop at (-2,-2), cancellation at (-1,-1).
        if x == -2 && y == -2,let drag=fileDrag,let serial=drag.thumbnail {
            _=finishThumbnail(serial,drag.paths[0],open:false)
        }
        _=cancelDesktopDrag();return
    }
    if x != pointerX || y != pointerY {pointerX=x;pointerY=y;_=desktopDragMotion()}
    let moved=session?.gesture.moving==true
    session=nil
    if moved {current.drop()} else {current.click()}
    dirty()
}
@discardableResult func cancelDesktopDrag()->Bool {
    guard let current=session else {return false}
    session=nil;current.cancel();dirty();return true
}

var desktopWidgets=DesktopWidgets()
private var carried:WidgetDrag?
var placingWidget:Bool {carried != nil}
private func destination(_ widget:Widget,_ x:Int,_ y:Int)->Box {DesktopWidgets.box(widget,x,y,in:desktopWork,size:desktopWidgets.size(of:widget))}
private func place(_ widget:Widget,_ box:Box) {
    desktopWidgets.place(widget,box.x,box.y)
    nativePrefs.changed()
}
private func placement(_ w:Widget)->WidgetPlacement {
    let occupied=fullPage != nil && !placingWidget ? desktopIconBoxes(desktopItems().count):desktopAreas.map{$0.0}
    return WidgetPlacement(in:desktopWork,widgets:desktopWidgets,excluding:w,icons:occupied)
}
private func widgetTarget(_ drag:WidgetDrag)->Box? {
    guard overlay.isEmpty,pending==nil,!alerting else {return nil}
    return placement(drag.widget).target(drag,pointerX,pointerY,dock:dockBox)
}
func widgetPress(_ widget:Widget,from box:Box?=nil,desktop:Bool=false,click:@escaping ()->Void={}) {
    let drag=WidgetDrag(widget,from:box,at:pointerX,pointerY,size:desktopWidgets.size(of:widget))
    beginDrag(move:{carried=drag},click:click,drop:{
        defer {carried=nil}
        guard let b=widgetTarget(drag),desktop ? desktopWidgets.contains(widget):page=="widgets" else {return}
        place(widget,b)
        if !desktop {showDesktop(widgets:true)}
    },cancel:{carried=nil})
}
func toggleWidget(_ widget:Widget) {
    if desktopWidgets.contains(widget) {desktopWidgets.remove(widget);nativePrefs.changed();return}
    if let b=placement(widget).automatic(widget) {
        place(widget,b);showDesktop(widgets:true);return
    }
    complain("Drag the widget where you want it on the desktop.")
}
func desktopShows(_ widget:Widget)->Bool {
    fullPage==nil && overlay != "launcher" && !showingOverview && desktopWidgets.contains(widget)
}
func drawDesktopWidgets() {
    for entry in desktopWidgets.entries where carried?.widget != entry.widget {
        let w=entry.widget,b=destination(w,entry.x,entry.y)
        drawDesktopWidget(w,b,entry.size,drag:false)
        let small=entry.size == .small
        let strip=w == .search && !small && glassSpotlight ? spotlightStrip(b):nil
        let grab=strip.map{Box(b.x,$0.y-34,b.w,34)} ?? b.child(0,0,b.w,small ? 33:Int((39*entry.size.scale).rounded()))
        let over=button(grab){widgetPress(w,from:b,desktop:true){openWidgetDetail(w,b.x,compact:small)}}
        if (over || strip?.has(pointerX,pointerY)==true) && overlay.isEmpty && !placingWidget {
            // Three dots at the top edge, above the title: S, M and L. Each takes clicks in a larger area than it shows.
            // Ink has a black frame around a pale face, and a Spotlight strip has the wallpaper. White with a dark edge shows on all of them.
            let surface=WidgetSurface(w,b.x,b.y,scale:entry.size.scale,mode:.desktop),edged=strip != nil || surface.usesInk
            for (i,size) in DesktopWidgetSize.allCases.enumerated() {
                let box=Box(grab.cx-24+16*i,grab.y,16,20),selected=entry.size==size
                let hover=button(box){
                    guard !selected else {return}
                    if let dest=placement(w).resized(w,from:b,size:size) {
                        desktopWidgets.place(w,dest.x,dest.y,size:size);nativePrefs.changed()
                    } else {complain("Move the widget to make room for that size.")}
                }
                if w == .monitor && hover {
                    let name=MonitorView(size).rawValue
                    let width=gpu.measure(name,12,face:.semibold)+20
                    let tip=Box(box.cx-width/2,grab.y+(grab.y>=desktopWork.y+32 ? -30:21),width,24)
                    gpu.rect(tip,0x18273b,8)
                    gpu.hairline(tip,8,0xc5dcff,0.55)
                    gpu.text(name,tip.cx,tip.cy,12,0xffffff,center:true,face:.semibold)
                }
                let dot=Box(box.cx-3,box.y+7,6,6),strength:Float=selected ? 1:hover ? 0.75:0.4
                if edged {gpu.rect(dot.inset(-1),0,4,strength*0.7)}
                gpu.rect(dot,edged ? 0xffffff:surface.fg,3,strength)
            }
            let close=grab.child(b.w-34,grab.h/2-13,26,26)
            let r=w == .monitor && small ? close.inset(3).offset(0,-4):close
            gpu.rect(r,tile,r.w/2)
            gpu.text("×",r.cx,r.cy,18,ink,true,center:true)
            button(close){desktopWidgets.remove(w);nativePrefs.changed()}
        }
    }
}
func drawCarriedWidget() {
    guard let item=carried else {return}
    let target=widgetTarget(item)
    let b=target ?? item.frame(pointerX,pointerY,in:desktopWork)
    let radius=drawDesktopWidget(item.widget,b,item.size,drag:true)
    if target==nil {gpu.rect(b,0xff453a,radius,0.14)}
    let color=target==nil ? 0xff453a:tint
    gpu.outline(b.inset(-3),radius+3,color)
    gpu.outline(b.inset(-4),radius+4,color,0.78)
}
func widgetPlacementBar() {
    guard arrangingWidgets,!placingWidget else {return}
    let work=desktopWork
    let bottom=Box(work.cx-104,work.bottom-60,208,46)
    let bar=desktopWidgets.entries.contains{entry in
        let overlap=destination(entry.widget,entry.x,entry.y).intersection(bottom)
        return overlap.w>0 && overlap.h>0
    } ? Box(bottom.x,work.y+14,bottom.w,bottom.h):bottom
    shadow(bar,15);gpu.frost(bar,15);gpu.paint(bar,colors.center,15);rim(bar,15)
    button(bar){}
    action(bar.child(9,9,111,28),"Add Widgets…"){showDesktop();allWidgets()}
    smallButton(bar.child(128,9,71,28),"Done",primary:true){showDesktop();closePage("widgets")}
}
