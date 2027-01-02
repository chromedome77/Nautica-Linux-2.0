import PacificNativeKit
import FoundationEssentials
import Glibc

private var selection:ControlID?
func leaveControls() {selection=nil}

private var controlScope:ControlScope? {
    guard overlay.isEmpty,activeFileSheet==nil,!showingOverview,!leavingNow else {return nil}
    if let alert=questions[""] {return alert.scope("")}
    guard pending==nil,outsideFront==nil else {return nil}
    if let question=questions[page] {return question.scope(page)}
    guard !page.isEmpty else {return nil}
    return windowScope(page)
}

func windowScope(_ id:String)->ControlScope {
    ControlScope(id,id=="settings" ? pane:id=="math" ? calculatorKind:"window")
}

/// Window tools retain their normal pointer behavior even in transient overlays.
@discardableResult func windowTool(_ box:Box,_ key:String,_ label:String,enabled:Bool=true,checked:Bool?=nil,pressable:Bool=false,_ run:@escaping ()->Void)->Bool {
    guard !drawing.isEmpty,drawing==page,!label.isEmpty,overlay.isEmpty,questions[drawing]==nil,
          questions[""]==nil,activeFileSheet==nil,pending==nil else {
        return enabled && button(box,run)
    }
    return controlButton(box,ControlID(windowScope(drawing),key),.button,label,enabled:enabled,checked:checked,pressable:pressable,run)
}

private func currentControls()->ControlOrder? {
    guard (asking || focusField.isEmpty),let scope=controlScope else {return nil}
    return ControlOrder(scope,hits.compactMap(\.control))
}

func editingField(_ scope:ControlScope)->Bool {
    selection?.scope != scope || selection?.key=="entry"
}

@discardableResult
func controlButton(_ box:Box,_ id:ControlID,_ role:ControlNode.Role,_ label:String,enabled:Bool=true,checked:Bool?=nil,pressable:Bool=false,
                   _ action:@escaping ()->Void)->Bool {
    let target=box.intersection(gpu.clip)
    guard target.w>0,target.h>0 else {return false}
    let node=ControlNode(id,role,label,target,enabled:enabled,checked:checked,pressable:pressable)
    hits.append(Hit(box:target,window:id.scope.window,action:{
        guard enabled,controlScope==id.scope else {return}
        action()
    },control:node))
    return enabled && target.has(pointerX,pointerY)
}

private func entry(_ nodes:[ControlNode])->ControlID? {
    nodes.first(where:{$0.role == .textField || $0.role == .passwordField})?.id
}

func controlKey(_ key:Int32)->Bool {
    let enter=key==0xffc4 && !asking // F7 reaches tools without taking Tab from a document or terminal.
    if enter {leaveTitleControls()}
    if enter && selection != nil {leaveControls();dirty();return true}
    let tab=enter || ((key==0xff09 || key==0xfe20) && (asking || page=="settings" || selection != nil))
    if !tab && key != 32 && key != 0xff1b && key<0xffe1 && !asking {leaveControls()}
    guard tab || (key==32 && selection != nil) || (key==0xff1b && selection != nil && !asking),
          let order=currentControls() else {return false}
    if tab {
        let start=selection ?? entry(order.nodes)
        guard let next=order.next(from:start,backwards:key==0xfe20 || shift_pressed() != 0) else {return false}
        selection=next
    } else if key==0xff1b {leaveControls()}
    else {
        guard let node=order.resolve(selection) else {leaveControls();return true}
        if node.role == .textField || node.role == .passwordField {return false}
        stop_key_repeat()
        if let hit=hits.first(where:{$0.control === node}) {(hit.semantic ?? hit.action)()}
        if selection?.scope != controlScope {leaveControls()}
    }
    dirty()
    return true
}

// Keep file identities inside the renderer. Only visible names and opaque row numbers leave it.
let assistiveActions=getenv("PACIFIC_ATSPI").map{String(cString:$0)=="actions"} ?? false
private var previousItems=[String:String](),visibleItems=[String:String](),itemSerial:UInt64=0
func itemControl(_ hit:inout Hit,_ key:String,_ label:@autoclosure ()->String,selected:Bool,select:@escaping ()->Void) {
    let box=hit.box
    guard assistiveActions,drawing==page,controlScope==windowScope(page),focusField.isEmpty,
          visibleItems.count<96,box.w>0,box.h>0 else {return}
    let id:String
    if let old=previousItems[key] ?? visibleItems[key] {id=old}
    else {itemSerial &+= 1;id="row.\(itemSerial)"}
    visibleItems[key]=id
    let node=ControlNode(ControlID(windowScope(page),id),.listItem,label(),box,checked:selected,pressable:true)
    hit.control=node
    hit.semantic=select
}
func controlLabel(_ key:String,_ label:String,_ box:Box) {
    guard assistiveActions,drawing==page,controlScope==windowScope(page) else {return}
    let node=ControlNode(ControlID(windowScope(page),key),.label,label,box.intersection(gpu.clip))
    hits.append(Hit(box:node.bounds,window:drawing,action:{},control:node))
}

private var generation:UInt64=0
private var replyAfterDraw=false
private func handlePress(_ order:ControlOrder?,unchanged:Bool) {
    let index=control_request(unchanged ? generation:0)
    guard index>=0 else {return}
    guard !pointerDown,!asking,focusField.isEmpty,
          let node=order?.action(at:Int(index)),node.id.scope==controlScope,
          let hit=hits.first(where:{$0.control === node}) else {control_reply(0);return}
    (hit.semantic ?? hit.action)()
    replyAfterDraw=true
    dirty()
}

// The test snapshot is still write-only and never enables actions.
private let inspectControls=getenv("PACIFIC_TEST_CONTROLS") != nil
private let accessibility=getenv("PACIFIC_ATSPI") != nil
private var previousSnapshot:Data?
private struct Snapshot:Encodable {
    let nodes:[ControlNode],focus:ControlID?
}
func finishControls() {
    guard selection != nil || inspectControls || accessibility else {return}
    let order=currentControls()
    if let selected=order?.resolve(selection) {
        let target=selected.bounds
        if selected.role != .textField,selected.role != .passwordField,target.w>4,target.h>4 {
            gpu.outline(target.inset(1),6,ink)
            gpu.outline(target.inset(2),5,tint)
        }
    } else {leaveControls()}
    guard inspectControls || accessibility else {return}
    if assistiveActions {
        previousItems=visibleItems
        visibleItems.removeAll(keepingCapacity:true)
    }
    let visible = !assistiveActions || controls_active() != 0
    let nodes=visible ? order?.nodes ?? []:[]
    let focus=selection ?? entry(nodes)
    let encoder=JSONEncoder()
    encoder.outputFormatting=[.sortedKeys]
    guard var data=try? encoder.encode(Snapshot(nodes:nodes,focus:visible ? focus:nil)) else {return}
    // An unusually large tree must revoke the old controls as well.
    let fits=data.count<=65535 && nodes.count<=128
    if !fits {data=Data(#"{"nodes":[]}"#.utf8)}
    // Commit the resulting tree before acknowledging a press, including actions that change no labels.
    let replying=replyAfterDraw
    replyAfterDraw=false
    defer {if replying {control_reply(1)}}
    if assistiveActions && !replying {handlePress(order,unchanged:visible && fits && data==previousSnapshot)}
    guard data != previousSnapshot else {return}
    if accessibility {
        if assistiveActions {generation &+= 1}
        let sent=data.withUnsafeBytes { publish_controls($0.baseAddress, $0.count,generation) }
        if sent==0 {previousSnapshot=nil;return}
    }
    if !inspectControls {previousSnapshot=data;return}
    do {
        try data.write(to:URL(fileURLWithPath:"/run/native-data/.test-controls"),options:.atomic)
        previousSnapshot=data
    } catch {previousSnapshot=nil}
}
