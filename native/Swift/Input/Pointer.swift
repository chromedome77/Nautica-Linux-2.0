// What lies under the pointer, and what shape it has.
import PacificNativeKit
import FoundationEssentials
import Glibc

struct Hit {
    let box:Box;let window:String;let action:()->Void
    var control:ControlNode?
    var semantic:(()->Void)?
    var pivot:(Int,Int,Float)?
    var plane:Int?
    /// A window border: the edges that a drag from here moves.
    var edges=WindowEdges()
    /// The shape the pointer takes over this area.
    var pointer=""
    var sheet:SheetPosition?
    func contains(_ x:Int,_ y:Int)->Bool {
        if control?.enabled==false || control?.role == .label {return false}
        if let plane {return windowStack.planes.indices.contains(plane) && windowStack.planes[plane].contains(x,y)}
        guard let (cx,cy,angle)=pivot else {return box.has(x,y)}
        let dx=Float(x-cx),dy=Float(y-cy)
        return box.has(cx+Int((dx*cosf(angle)+dy*sinf(angle)).rounded()),
                       cy+Int((dy*cosf(angle)-dx*sinf(angle)).rounded()))
    }
}
func hitIndex()->Int? { hits.lastIndex { $0.contains(pointerX,pointerY) } }
/// A border of the window being drawn that resizes it when dragged.
func grip(_ id:String,_ area:Box,_ edges:WindowEdges) {
    var hit=Hit(box:area.intersection(gpu.clip),window:drawing){
        resizing=(id,edges,frames[id] ?? area,pointerX,pointerY);settlePointer()
    }
    hit.edges=edges
    hits.append(hit)
}
/// The borders of a window. A window that can't grow upwards or sideways passes fewer edges.
func grips(_ id:String,_ b:Box,_ allowed:WindowEdges = .all) {
    for (area,edges) in DesktopLayout.grips(b) where allowed.isSuperset(of:edges) {grip(id,area,edges)}
}
/// What Preview wants the pointer to say when nothing else does.
var pointerWish=""
private var shownPointer="",shownStyle=""
/// One place decides the pointer: a resize in progress, then a window border under it, then Preview's wish.
func settlePointer() {
    if let style=prefs["pointerStyle"],style != shownStyle {shownStyle=style;pointer_style(style)}
    var name=pointerWish
    if !capturePointer.isEmpty {name=capturePointer}
    else if drag != nil || SheetPosition.dragging {name="grabbing"}
    else if showingOverview && !alerting && pending==nil {
        name=windowStack.held || gridHeld ? "grabbing":hitIndex().map{hits[$0].pointer} ?? ""
    }
    else if let r=resizing {name=r.edges.pointer}
    else if drag==nil && slide==nil,let i=hitIndex(),!hits[i].edges.isEmpty {name=hits[i].edges.pointer}
    else if !dividing.isEmpty {name=dividing}
    else if name.isEmpty && !pointerDown,let i=hitIndex(),!hits[i].pointer.isEmpty {name=hits[i].pointer}
    else if name.isEmpty && !pointerDown && terminalLinkHovered() {name="pointer"}
    if name != shownPointer {shownPointer=name;pointer_shape(name.isEmpty ? "left_ptr":name)}
}
@discardableResult func button(_ b:Box,_ action:@escaping ()->Void)->Bool {
    let target=b.intersection(gpu.clip)
    hits.append(Hit(box:target,window:drawing,action:action))
    return target.has(pointerX,pointerY)
}
var dividing=""
/// A line between two columns that can be dragged. It moves by as much as the pointer, wherever it was grabbed.
func divider(_ line:Box,_ move:@escaping (Int)->Void) {
    var hit=Hit(box:Box(line.x-4,line.y,9,line.h).intersection(gpu.clip),window:drawing) {
        let grab=pointerX-line.x
        slide={x in move(x-grab)}
        dividing="ew-resize";settlePointer()
    }
    hit.pointer="ew-resize"
    hits.append(hit)
}
