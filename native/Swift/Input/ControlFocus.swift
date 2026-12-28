import PacificNativeKit
import FoundationEssentials
import Glibc

private var selection:ControlID?
func leaveControls() {selection=nil}

private var controlScope:ControlScope? {
    guard overlay.isEmpty,activeFileSheet==nil,!leavingNow else {return nil}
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
@discardableResult func windowTool(_ box:Box,_ key:String,_ label:String,enabled:Bool=true,checked:Bool?=nil,_ run:@escaping ()->Void)->Bool {
    guard !drawing.isEmpty,drawing==page,!label.isEmpty,overlay.isEmpty,questions[drawing]==nil,
          questions[""]==nil,activeFileSheet==nil,pending==nil else {
        return enabled && button(box,run)
    }
    return controlButton(box,ControlID(windowScope(drawing),key),.button,label,enabled:enabled,checked:checked,run)
}

private func currentControls()->ControlOrder? {
    guard (asking || focusField.isEmpty),let scope=controlScope else {return nil}
    return ControlOrder(scope,hits.compactMap(\.control))
}

func editingField(_ scope:ControlScope)->Bool {
    selection?.scope != scope || selection?.key=="entry"
}

@discardableResult
func controlButton(_ box:Box,_ id:ControlID,_ role:ControlNode.Role,_ label:String,enabled:Bool=true,checked:Bool?=nil,
                   _ action:@escaping ()->Void)->Bool {
    let target=box.intersection(gpu.clip)
    guard target.w>0,target.h>0 else {return false}
    let node=ControlNode(id,role,label,target,enabled:enabled,checked:checked)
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
        hits.first{$0.control === node}?.action()
        if selection?.scope != controlScope {leaveControls()}
    }
    dirty()
    return true
}

// Private test windows can inspect the same order used by the keyboard. No incoming commands.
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
    let nodes=order?.nodes ?? []
    let focus=selection ?? entry(nodes)
    let encoder=JSONEncoder()
    encoder.outputFormatting=[.sortedKeys]
    guard let data=try? encoder.encode(Snapshot(nodes:nodes,focus:focus)),data != previousSnapshot else {return}
    if accessibility {
        let sent=data.withUnsafeBytes { publish_controls($0.baseAddress, $0.count) }
        if sent==0 {previousSnapshot=nil;return}
    }
    if !inspectControls {previousSnapshot=data;return}
    do {
        try data.write(to:URL(fileURLWithPath:"/run/native-data/.test-controls"),options:.atomic)
        previousSnapshot=data
    } catch {previousSnapshot=nil}
}
