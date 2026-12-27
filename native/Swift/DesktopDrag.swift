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
    if !full.has(x,y) {_=cancelDesktopDrag();return}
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
private var carried:(widget:Widget,dx:Int,dy:Int)?
var placingWidget:Bool {carried != nil}
private func destination(_ widget:Widget,_ x:Int,_ y:Int)->Box {DesktopWidgets.box(widget,x,y,in:desktopWork)}
private func place(_ widget:Widget,_ box:Box) {
    desktopWidgets.place(widget,box.x,box.y)
    nativePrefs.changed()
}
func widgetPress(_ widget:Widget,from box:Box?=nil,click:@escaping ()->Void={}) {
    let b=WidgetLayout(widget,x:0,y:0).bounds
    let dx=box.map{pointerX-$0.x} ?? b.w/2,dy=box.map{pointerY-$0.y} ?? b.h/2
    beginDrag(move:{carried=(widget,dx,dy)},click:click,drop:{
        carried=nil
        if desktopWork.has(pointerX,pointerY) {place(widget,destination(widget,pointerX-dx,pointerY-dy))}
    },cancel:{carried=nil})
}
func toggleWidget(_ widget:Widget) {
    if desktopWidgets.contains(widget) {desktopWidgets.remove(widget);return}
    let work=desktopWork
    let occupied=desktopWidgets.entries.map{destination($0.widget,$0.x,$0.y)}+desktopAreas.map{$0.0}
    for x in stride(from:work.x+16,to:work.right,by:320) {
        for y in stride(from:work.y+16,to:work.bottom,by:24) {
            let b=destination(widget,x,y)
            if !occupied.contains(where:{let p=$0.inset(-5).intersection(b);return p.w>0 && p.h>0}) {place(widget,b);return}
        }
    }
    complain("Drag the widget where you want it on the desktop.")
}
func drawDesktopWidgets() {
    for entry in desktopWidgets.entries where carried?.widget != entry.widget {
        let w=entry.widget,b=destination(w,entry.x,entry.y)
        WidgetSurface(w,b.x,b.y).draw()
        let grab=b.child(0,0,b.w,39)
        let over=button(grab){widgetPress(w,from:b){openWidget(w,b.x)}}
        if over {
            let r=b.child(b.w-34,6,26,26)
            gpu.rect(r,tile,13)
            gpu.text("×",r.cx,r.cy,18,ink,true,center:true)
            button(r){desktopWidgets.remove(w)}
        }
    }
}
func drawCarriedWidget() {
    guard let item=carried else {return}
    let b=destination(item.widget,pointerX-item.dx,pointerY-item.dy)
    let count=hits.count
    WidgetSurface(item.widget,b.x,b.y).draw()
    hits.removeSubrange(count...)
    gpu.outline(b.inset(-3),15,desktopWork.has(pointerX,pointerY) ? tint:0xff453a,1)
}
