import PacificNativeKit

/// Hot corners, all windows side by side, and Show Desktop.
private var corners=HotCorners()
private var desktopAside=[String](),outsideFirst=false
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
func isAside(_ id:String)->Bool {desktopAside.contains(id) || staged.contains(id)}
func forgetAside(_ id:String) {desktopAside.removeAll{$0==id}}
/// Puts every window aside, and the second time brings the same ones back.
func showDesktop() {
    overlay="";clearInput()
    if stack.isEmpty && !outsideWindows.contains(where:{!$0.minimized}) {
        let back=desktopAside.filter{stashed.contains($0)}
        desktopAside=[]
        if let front=back.last {
            stashed.removeAll{back.contains($0)}
            stack=back
            focus(front)
        }
        // The one that was in front comes last, when the window server has the places of the others.
        if outsideFirst || back.isEmpty {afterPanes{showHiddenOutside()}}
        else if showHiddenOutside() {afterPanes{_=sendSetting("front","native;");raisePanes(back.count);dirty()}}
    } else {
        outsideFirst=outsideFront != nil
        desktopAside=desktopAside.filter{stashed.contains($0)}+stack
        stashed+=stack;stack=[]
        focus("")
        hideOutside{_ in true}
    }
    dirty()
}
func showOverview(_ kind:String) {
    if overlay==kind {overlay="";dirty();return}
    if stack.isEmpty && !desktopAside.isEmpty {showDesktop()}
    if !overlay.isEmpty && !showingOverview {clearInput()}
    overviewIndex = -1;overlay=kind;dirty()
}
/// Minimized windows stay in the Dock, but those of one app are shown with it.
func overviewWindows()->[String] {
    if overlay=="overviewApp" {
        let front=frontID
        return (stashed+stack).filter{appID($0)==front && windowBox($0) != nil}
    }
    return (staged.filter{stashed.contains($0)}+stack).filter{windowBox($0) != nil}
}
private func pick(_ id:String) {
    overlay=""
    if isOutsideTile(id) {showTile(id);return}
    overviewPicked=id
    if id==page {dirty();return}
    clearInput()
    if stack.contains(id) {focus(id)} else {openPage(id)}
    dirty()
}
func overviewChoices() {
    if overviewPlaces.isEmpty {
        gpu.text("No Open Windows",width/2,height/2,22,0xffffff,true,center:true)
        return
    }
    for (i,(id,b)) in overviewPlaces.enumerated() {
        let over=button(b){pick(id)}
        guard i==overviewIndex || (overviewIndex<0 && over) else {continue}
        gpu.outline(b.inset(-3),9,tint);gpu.outline(b.inset(-4),10,tint);gpu.outline(b.inset(-5),11,tint)
        let title=gpu.fitted(isOutsideTile(id) ? outsideTitle(id):windowTitle(id),260,13),w=gpu.measure(title,13)+24
        let label=Box(max(6,min(width-w-6,b.cx-w/2)),b.bottom+7,w,24)
        gpu.rect(label,0x1c1c1e,7,0.82)
        gpu.text(title,label.cx,label.cy,13,0xffffff,center:true)
    }
}
func overviewKey(_ key:Int32)->Bool {
    let free=pending==nil && !alerting
    if free && (key==0xffc0 || key==0xffc8) && (showingOverview || overlay.isEmpty) {
        if key==0xffc0 {showOverview("overview")} else {showDesktop()}
        return true
    }
    guard free && showingOverview else {return false}
    let count=overviewPlaces.count
    switch key {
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
        choiceRow(HotCorners.titles[i],HotCorners.keys[i],166,cornerAction(i).rawValue,CornerAction.allCases.map{($0.rawValue,$0.title)})
    }
}
