import PacificNativeKit

private let appsWithTools=["files","settings","textedit","terminal","preview","activity","assistant","pictures","player","weather","stickies"]
private var customizing="files",held:String?
private func preference(_ app:String)->String {"frame.tools."+app}
func orderedTools(_ tools:[TitleTool],_ id:String?)->[TitleTool] {
    guard let id,let saved=prefs[preference(appID(id))] else {return tools}
    return TitleToolOrder(tools.map{$0.label},saved:saved).visible.compactMap{name in tools.first{$0.label==name}}
}
func customizeTitles(_ id:String="files") {
    customizing=appsWithTools.contains(appID(id)) ? appID(id):"files"
    held=nil;popup("titleEditor")
}
func titleEditor() {
    let box=Box((width-624)/2,(height-396)/2,624,396)
    sheet(box);button(box){}
    gpu.text("Customize Title Bars",box.x+20,box.y+24,16,ink,face:.bold)
    gpu.text("Drag actions to reorder them. Click a checkmark to hide or show an action.",box.x+20,box.y+49,13,muted)
    let list=box.child(14,70,183,264),panel=box.child(207,70,403,264)
    gpu.paint(list,colors.fill,9);gpu.paint(panel,colors.pane,9)
    for (i,id) in appsWithTools.enumerated() {
        let r=list.child(3,i*23+5,list.w-6,23)
        if id==customizing {gpu.rect(r,0x0867d9,6)}
        gpu.icon(app(id).icon,r.x+15,r.cy,18)
        gpu.text(app(id).name,r.x+31,r.cy,12,id==customizing ? 0xffffff:ink)
        button(r){customizing=id;held=nil}
    }
    let key=preference(customizing)
    let tools=customizing=="preview" ? Array(previewTitleTools(sample:true).reversed()):windowHeader(customizing).tools
    let labels=tools.map{$0.label}
    var order=TitleToolOrder(labels,saved:prefs[key])
    let pitch=min(31,250/max(1,labels.count))
    for (i,name) in order.names.enumerated() {
        let r=panel.child(7,7+i*pitch,panel.w-14,pitch)
        guard let tool=tools.first(where:{$0.label==name}) else {continue}
        let hidden=order.hidden.contains(name)
        let over=button(r){
            held=name
            slide={_ in
                let target=min(labels.count-1,max(0,(pointerY-panel.y-7)/pitch))
                order.move(name,to:target);prefs[key]=order.saved
            }
        }
        if held==name || over {gpu.rect(r,0x0867d9,7,held==name ? 0.22:0.09)}
        let check=r.child(9,(pitch-15)/2,15,15)
        if hidden {gpu.outline(check,4,muted)} else {gpu.rect(check,0x0867d9,4);symbol("check",check.cx,check.cy,12,0xffffff)}
        button(check.inset(-6)){
            if hidden {order.hidden.remove(name)} else {order.hidden.insert(name)}
            prefs[key]=order.saved
        }
        gpu.icon(tool.symbol,r.x+48,r.cy,17,hidden ? muted:ink)
        gpu.text(name,r.x+69,r.cy,13,hidden ? muted:ink)
        for y in [-3,0,3] {gpu.rect(Box(r.right-28,r.cy+y,14,1),muted)}
    }
    if !pointerDown {held=nil}
    action(box.child(15,350,145,29),"Restore Defaults"){prefs[key]=nil}
    smallButton(box.child(box.w-104,350,90,29),"Done",primary:true){overlay=""}
}
