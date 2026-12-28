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
    guard page=="settings" else {return nil}
    return ControlScope(page,pane)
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
    if selection==id,enabled,controlScope==id.scope,role != .textField,role != .passwordField,
       target.w>4,target.h>4 {
        gpu.outline(target.inset(1),6,ink)
        gpu.outline(target.inset(2),5,tint)
    }
    return enabled && target.has(pointerX,pointerY)
}

private func entry(_ nodes:[ControlNode])->ControlID? {
    nodes.first(where:{$0.role == .textField || $0.role == .passwordField})?.id
}

func controlKey(_ key:Int32)->Bool {
    let tab=key==0xff09 || key==0xfe20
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
private var previousSnapshot:Data?
private struct Snapshot:Encodable {
    let nodes:[ControlNode],focus:ControlID?
}
func finishControls() {
    guard selection != nil || inspectControls else {return}
    let order=currentControls()
    if order?.resolve(selection)==nil {leaveControls()}
    guard inspectControls else {return}
    let nodes=order?.nodes ?? []
    let focus=selection ?? entry(nodes)
    let encoder=JSONEncoder()
    encoder.outputFormatting=[.sortedKeys]
    guard let data=try? encoder.encode(Snapshot(nodes:nodes,focus:focus)),data != previousSnapshot else {return}
    do {
        try data.write(to:URL(fileURLWithPath:"/run/native-data/.test-controls"),options:.atomic)
        previousSnapshot=data
    } catch {previousSnapshot=nil}
}
