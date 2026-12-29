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
func showOverview(_ kind:String) {
    if overlay==kind {overlay="";dirty();return}
    if !overlay.isEmpty && !showingOverview {clearInput()}
    overviewIndex = -1;overlay=kind;dirty()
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
    let id:String,x:Int,y:Int
    var dragging=false
    mutating func move(_ x:Int,_ y:Int) {
        if max(abs(x-self.x),abs(y-self.y))>4 {dragging=true}
    }
}
private var press:OverviewPress?
func overviewMotion(_ x:Int,_ y:Int)->Bool {
    guard press != nil else {return false}
    press?.move(x,y);dirty();return true
}
func overviewRelease(_ x:Int,_ y:Int) {
    guard var held=press else {return}
    press=nil;dirty()
    guard overlay=="overview",!alerting,pending==nil,(overviewWindows()+overviewOutside()).contains(held.id) else {return}
    held.move(x,y)
    if !held.dragging {pick(held.id);return}
    if let to=desktopStrip.target(x,y,from:activeDesktop) {moveOverviewWindow(held.id,to:to)}
}
func clearOverviewPress() {press=nil}
func overviewChoices() {
    if let held=press,!overviewPlaces.contains(where:{$0.0==held.id}) {press=nil}
    let dragging=press?.dragging==true ? press?.id:nil
    defer {if overlay=="overview" {overviewDesktops(dragging)}}
    if overviewPlaces.isEmpty {
        gpu.text("No Open Windows",width/2,height/2,22,0xffffff,true,center:true)
        return
    }
    for (i,(id,b)) in overviewPlaces.enumerated() {
        let over=button(b){
            if overlay=="overview" {press=OverviewPress(id:id,x:pointerX,y:pointerY)}
            else {pick(id)}
        }
        if let dragging {
            if id==dragging {gpu.rect(b,0x111116,9,0.58)}
            continue
        }
        guard i==overviewIndex || (overviewIndex<0 && over) else {continue}
        gpu.outline(b.inset(-3),9,tint);gpu.outline(b.inset(-4),10,tint);gpu.outline(b.inset(-5),11,tint)
        let title=gpu.fitted(isOutsideTile(id) ? outsideTitle(id):windowTitle(id),260,13),w=gpu.measure(title,13)+24
        let label=Box(max(6,min(width-w-6,b.cx-w/2)),b.bottom+7,w,24)
        gpu.rect(label,0x1c1c1e,7,0.82)
        gpu.text(title,label.cx,label.cy,13,0xffffff,center:true)
    }
}
func overviewKey(_ key:Int32)->Bool {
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
        let row=choiceRow(HotCorners.titles[i],HotCorners.keys[i],166,cornerAction(i).rawValue,CornerAction.allCases.map{($0.rawValue,$0.title)})
        return resettable(row,cornerAction(i) != HotCorners.usual[i]){prefs[HotCorners.keys[i]]=nil}
    }
}
