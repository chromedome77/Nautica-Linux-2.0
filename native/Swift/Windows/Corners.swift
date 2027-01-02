import PacificNativeKit

/// Hot corners, all windows side by side, and Show Desktop.
private var corners=HotCorners()
private var desktopReturn:(page:String,bar:String,outside:Int?,widgets:Bool)?
var arrangingWidgets:Bool {desktopReturn?.widgets==true && stack.contains("widgets")}
var showingDesktop:Bool {desktopReturn != nil}
func leaveDesktop() {desktopReturn=nil}
private var overviewIndex = -1
var pointerDown=false
var overviewPlaces=[(String,Box)]()
var showingOverview:Bool {overlay=="overview" || overlay=="overviewApp"}

func cornerAction(_ i:Int)->CornerAction {CornerAction(rawValue:prefs[HotCorners.keys[i]] ?? "") ?? HotCorners.usual[i]}
func cornerMotion(_ x:Int,_ y:Int) {
    if overviewIndex>=0 {overviewIndex = -1;dirty()}
    // Never interrupts a held button, a question or a sheet.
    let free=["","overview","overviewApp","launcher","notifications","controls"].contains(overlay)
    let busy=pointerDown || alerting || pending != nil || !free
    guard let i=corners.move(x,y,width,height,busy:busy) else {return}
    let was=overlay
    switch cornerAction(i) {
    case .none:return
    case .windows:showOverview("overview")
    case .app:showOverview("overviewApp")
    case .desktop:showDesktop()
    case .notifications:noticeOffset=0;overlay=was=="notifications" ? "":"notifications"
    case .launcher:popup("launcher")
    case .controls:showModules=false;popup("controls",width-330)
    case .note:overlay="";newSticky()
    }
    dirty()
}
/// The compositor keeps the entire mixed scene under the same cover as Overview.
/// A temporary view of the desktop must not hide, minimize or restack any client.
func showDesktop(widgets:Bool=false) {
    overlay="";clearInput()
    if let old=desktopReturn {
        leaveDesktop()
        barApp=old.bar
        if stack.contains(old.page) {useWindow(old.page)}
        if let n=old.outside,outsideWindows.contains(where:{$0.number==n && !$0.minimized}) {
            tellOutside("show",[n])
        }
    } else {
        guard !stack.isEmpty || outsideWindows.contains(where:{!$0.minimized}) else {dirty();return}
        desktopReturn=(page,barApp,outsideFront?.number,widgets)
        if outsideFront != nil {_=sendSetting("front","native;")}
        endRename();outsideLeft();barApp="";useWindow("")
    }
    dirty()
}
// The compositor hands focus to Native for F3. Its focus event may arrive before the key.
private var fromOtherClient=false
private var overviewSource:String {
    if let w=outsideFront {return "tile-\(w.number)"}
    return fromOtherClient ? overviewOutside().last ?? page:page
}
func showOverview(_ kind:String,fromClient:Bool=false) {
    if overlay==kind {overlay="";dirty();return}
    if !overlay.isEmpty && !showingOverview {clearInput()}
    overviewIndex = -1;overlay=kind;fromOtherClient=fromClient;dirty()
    // So many terminals are easier to flip through than to pick from a grid. S changes to the grid.
    if kind=="overview",hydraStacks,let id=hydraFront {windowStack=WindowStack();windowStack.focus(id)}
}
/// Minimized windows stay in the Dock, but those of one app are shown with it.
func overviewWindows()->[String] {
    if overlay=="overviewApp" {
        let front=frontID
        return (stashed+stack).filter{parkedDesktop($0)==nil && appID($0)==front && windowBox($0) != nil}
    }
    return (stashed.filter(staged.contains)+stack).filter{windowBox($0) != nil}
}
private func pick(_ id:String) {
    overlay=""
    if isOutsideTile(id) {showTile(id);return}
    overviewPicked=id
    if id != page {clearInput()}
    if stack.contains(id) {focus(id)} else {openPage(id)}
    dirty()
}
private struct OverviewPress {
    let id:String,x:Int,y:Int,start:Box
    var dragging=false
    func place(_ x:Int,_ y:Int)->Box {start.offset(x-self.x,y-self.y)}
    mutating func move(_ x:Int,_ y:Int) {
        if max(abs(x-self.x),abs(y-self.y))>4 {dragging=true}
    }
}
private var press:OverviewPress?
private var arranged=[(String,Box)]()
var gridHeld:Bool {press != nil}
private var overStrip:Bool {pointerY<desktopStrip.band.bottom}
func overviewGrid(_ ids:[String],_ places:[Box],_ area:Box)->[(String,Box)] {
    var items=Array(zip(ids,places))
    guard overlay=="overview" else {return items}
    var moved=arranged
    if let g=press,g.dragging,!overStrip {moved.append((g.id,g.place(pointerX,pointerY)))}
    for (id,b) in moved {
        guard let i=items.firstIndex(where:{$0.0==id}) else {continue}
        var current=items.remove(at:i).1
        current.x=max(area.x,min(area.right-current.w,b.x))
        current.y=max(area.y,min(area.bottom-current.h-OverviewLayout.caption,b.y))
        items.append((id,current))
    }
    return items
}
func overviewMotion(_ x:Int,_ y:Int)->Bool {
    if inWindowStack {return windowStack.move(x,y)}
    guard press != nil else {return false}
    press?.move(x,y);dirty();return true
}
func overviewRelease(_ x:Int,_ y:Int) {
    if inWindowStack {
        if let id=windowStack.release(x,y),!alerting,pending==nil,(overviewWindows()+overviewOutside()).contains(id) {pick(id)}
        return
    }
    guard var held=press else {return}
    press=nil;dirty()
    guard overlay=="overview",!alerting,pending==nil,(overviewWindows()+overviewOutside()).contains(held.id) else {return}
    held.move(x,y)
    if !held.dragging {pick(held.id);return}
    if let to=desktopStrip.target(x,y,from:activeDesktop) {
        arranged.removeAll{$0.0==held.id}
        moveOverviewWindow(held.id,to:to)
    } else if y>=desktopStrip.band.bottom {
        arranged.removeAll{$0.0==held.id}
        arranged.append((held.id,held.place(x,y)))
    }
}
func clearOverviewPress() {press=nil;arranged=[];windowStack=WindowStack()}
private func toggleStack() {
    guard overlay=="overview",press==nil,!overviewPlaces.isEmpty else {return}
    if let id=windowStack.selection {
        overviewIndex=overviewPlaces.firstIndex{$0.0==id} ?? -1
        windowStack=WindowStack()
    } else {
        let active=overviewSource
        let i=overviewPlaces.indices.contains(overviewIndex) ? overviewIndex:overviewPlaces.firstIndex{$0.0==active} ?? overviewPlaces.count-1
        windowStack.focus(overviewPlaces[i].0)
        overviewIndex = -1
    }
    dirty()
}
private func stackSwitch() {
    guard overlay=="overview",!overviewPlaces.isEmpty else {return}
    let room=desktopStrip.cell(0).x
    let w=room>=136 ? 110:36
    let b=Box(max(5,min(22,room-w-5)),desktopStrip.band.cy-16,w,32)
    let over=button(b){toggleStack()}
    gpu.rect(b,over ? 0x088afb:0x066ad9,12)
    gpu.outline(b,12,0xffffff,over ? 0.66:0.25)
    gpu.text(w==36 ? "3D":"3D Stack",b.cx-(w==36 ? 0:12),b.cy,14,0xffffff,center:true,face:.semibold)
    if w>36 {
        gpu.rect(b.child(w-29,6,20,20),0xffffff,5,0.2)
        gpu.text("S",b.right-19,b.cy,12,0xffffff,center:true,face:.semibold)
        if room>216 && desktopStrip.band.h>=108 {
            gpu.text("Shift + arrows to move",b.x,b.bottom+19,13,0xdce5f2)
            if !arranged.isEmpty {
                let reset=b.offset(0,-40)
                let hover=button(reset){_=overviewKey(48)}
                gpu.rect(reset,0xffffff,10,hover ? 0.24:0.11)
                gpu.text("Reset   0",reset.cx,reset.cy,13,0xffffff,center:true)
            }
        }
    }
}
func overviewChoices() {
    if let held=press,!overviewPlaces.contains(where:{$0.0==held.id}) {press=nil}
    let dragging=press?.dragging==true ? press?.id:nil
    if inWindowStack {stackControls(pick);stackTools();return}
    defer {if overlay=="overview" {overviewDesktops(overStrip ? dragging:nil);stackSwitch()}}
    if overviewPlaces.isEmpty {
        gpu.text("No Open Windows",width/2,height/2,22,0xffffff,true,center:true)
        return
    }
    let hover=overviewPlaces.lastIndex{$0.1.has(pointerX,pointerY)}
    for (i,(id,b)) in overviewPlaces.enumerated() {
        button(b){
            if overlay=="overview" {press=OverviewPress(id:id,x:pointerX,y:pointerY,start:b)}
            else {pick(id)}
        }
        if overlay=="overview" {hits[hits.count-1].pointer="grab"}
        if let dragging {
            if id==dragging {
                if overStrip {gpu.rect(b,0x111116,9,0.58)}
                else {gpu.outline(b.inset(-2),10,0x268eff)}
            }
            continue
        }
        guard i==overviewIndex || (overviewIndex<0 && hover==i) else {continue}
        gpu.outline(b.inset(-3),9,tint);gpu.outline(b.inset(-4),10,tint);gpu.outline(b.inset(-5),11,tint)
        let title=gpu.fitted(isOutsideTile(id) ? outsideTitle(id):windowTitle(id),260,13),w=gpu.measure(title,13)+24
        let label=Box(max(6,min(width-w-6,b.cx-w/2)),b.bottom+7,w,24)
        gpu.rect(label,0x1c1c1e,7,0.82)
        gpu.text(title,label.cx,label.cy,13,0xffffff,center:true)
    }
}
private func moveSelection(_ key:Int32)->Bool {
    let modifiers=terminal_modifiers()
    guard overlay=="overview",modifiers==1 || (modifiers==2 && inWindowStack) else {return false}
    let dx:Int,dy:Int
    switch key {
    case 0xff51...0xff54:
        let arrows=arrow_chord() | (1 << (key-0xff51))
        dx=Int((arrows>>2)&1)-Int(arrows&1)
        dy=Int((arrows>>3)&1)-Int((arrows>>1)&1)
    case 0xff50,0xffb7:dx = -1;dy = -1
    case 0xff55,0xffb9:dx=1;dy = -1
    case 0xff57,0xffb1:dx = -1;dy=1
    case 0xff56,0xffb3:dx=1;dy=1
    default:return false
    }
    let step=dx*dy==0 ? 24:17
    if inWindowStack {
        windowStack.adjust(modifiers==2 ? .rotate:.move,Float(dx*step),Float(dy*step))
    } else if !overviewPlaces.isEmpty {
        let active=overviewSource
        let i=overviewPlaces.indices.contains(overviewIndex) ? overviewIndex:
            overviewPlaces.lastIndex{$0.1.has(pointerX,pointerY)} ?? overviewPlaces.firstIndex{$0.0==active} ?? overviewPlaces.count-1
        let (id,b)=overviewPlaces[i]
        arranged.removeAll{$0.0==id}
        arranged.append((id,b.offset(dx*step,dy*step)))
        overviewIndex=overviewPlaces.count-1
        dirty()
    }
    return true
}
func overviewKey(_ key:Int32)->Bool {
    if windowStack.held && key != 0xff1b {return true}
    if press != nil {
        if key==0xff1b {press=nil;dirty()}
        return true
    }
    let free=pending==nil && !alerting
    if free && key==0xff1b && arrangingWidgets && overlay.isEmpty {showDesktop();return true}
    if free && (key==0xffc0 || key==0xffc8) && (showingOverview || overlay.isEmpty) {
        if key==0xffc0 {showOverview("overview")} else {showDesktop()}
        return true
    }
    guard free && showingOverview else {return false}
    if moveSelection(key) {return true}
    if overlay=="overview" && (key==115 || key==83) {toggleStack();return true}
    if inWindowStack {
        switch key {
        case 0xff1b:overlay=""
        case 98,66:windowStack.tool = .browse
        case 114,82:windowStack.tool = .rotate
        case 109,77:windowStack.tool = .move
        case 48,0xff50:windowStack.reset()
        case 0xff51,0xff52,0xfe20:windowStack.step(-1)
        case 0xff53,0xff54:windowStack.step(1)
        case 0xff09:windowStack.step(shift_pressed() != 0 ? -1:1)
        case 0xff0d,32:if let id=windowStack.selection {pick(id)}
        default:break
        }
        dirty();return true
    }
    let count=overviewPlaces.count
    switch key {
    case 48,0xff50:arranged=[];overviewIndex = -1
    case 0xff1b:overlay=""
    case 0xff51,0xff52:if count>0 {overviewIndex=(max(0,overviewIndex)+count-1)%count}
    case 0xff53,0xff54,0xff09:if count>0 {overviewIndex=(overviewIndex+1)%count}
    case 0xff0d:if overviewPlaces.indices.contains(overviewIndex) {pick(overviewPlaces[overviewIndex].0)}
    default:break
    }
    dirty();return true
}
func cornerRows()->[PrefRow] {
    HotCorners.keys.indices.map{i in
        let row=choiceRow(HotCorners.titles[i],HotCorners.keys[i],166,cornerAction(i).rawValue,CornerAction.allCases.map{($0.rawValue,$0.title)})
        return resettable(row,cornerAction(i) != HotCorners.usual[i]){prefs[HotCorners.keys[i]]=nil}
    }
}
