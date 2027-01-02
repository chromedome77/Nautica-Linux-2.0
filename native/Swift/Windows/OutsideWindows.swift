import PacificNativeKit

/// The windows of other apps, whoever started them. See front_service.py. The Dock shows their apps, and the overview the windows.
struct OutsideWindow {
    let number:Int,key:String,name:String,title:String,active:Bool,minimized:Bool,fullscreen:Bool,shot:String,w:Int,h:Int
    let fallback:String?
    /// The Dock's icon for it: the app from Applications, or one that only exists while the window is open.
    var owner:String {outsideOwners.owner(key,name:name)}
}
/// The one used last stands at the end.
private(set) var outsideWindows=[OutsideWindow]()
func isOutsideWindow(_ id:String)->Bool {id.hasPrefix("window-")}
func outsideApp(_ id:String)->App {
    let w=outsideWindows.last{"window-"+$0.key==id}
    return App(id,w?.name ?? "App",id,fallback:w?.fallback)
}
func hasOutside(_ id:String)->Bool {outsideWindows.contains{$0.owner==id}}

func receiveOutsideWindows() {
    outsideWindows=readRows("/run/front/windows").compactMap {r in
        guard (9...11).contains(r.count),let n=Int(r[0]),let w=Int(r[7]),let h=Int(r[8]),r[1].count==16,r[1].allSatisfy(\.isHexDigit),!r[6].contains("/") else {return nil}
        return OutsideWindow(number:n,key:r[1],name:r[2],title:r[3],active:r[4]=="1",minimized:r[5]=="1",fullscreen:r.count>=10 && r[9]=="1",shot:r[6],w:w,h:h,fallback:r.count==11 ? r[10]:nil)
    }
    reconcileDesktops()
    // Between the request and the window server's answer a window still counts as open.
    let known=Set(outsideWindows.map(\.number)),gone=Set(outsideWindows.filter(\.active).map(\.number))
    hiddenOutside=hiddenOutside.intersection(known).subtracting(gone)
    if let now=outsideWindows.last(where:\.active) {leaveDesktop();outsideFront=now;touch(now.owner)}
    // A click on its name in the menu bar brings Native forward, but the menu is still that of the app.
    else if overlay.isEmpty && !alerting && pending==nil {outsideFront=nil}
    dirty()
}
/// The other app that is in front of Native. The menu bar shows its name, and no window of Native looks active.
private(set) var outsideFront:OutsideWindow?
func outsideLeft() {
    outsideFront=nil
    // Shell focus must supersede the last menu even if the client is stopped.
    noteMenuActive=false
}
/// The menus of another app. Its own ones stay in its window.
func outsideMenu(_ menu:String)->[MenuItem]? {
    guard let front=outsideFront else {return nil}
    let mine=outsideWindows.filter{$0.owner==front.owner}
    func show(_ n:Int) {tellOutside("show",[n])}
    switch menu {
    case "front":
        let name=gpu.fitted(front.name,200,13)
        return [MenuItem("Hide "+name,"⌘H"){hideApp(front.owner)},MenuItem("Hide Others","⌥⌘H"){hideOthers();show(front.number)},
                MenuItem("Show All",enabled:somethingHidden,action:showAllApps),.divider,MenuItem("Quit "+name,"⌘Q"){quitApp(front.owner)}]
    case "Window":
        let rows=windowItems(front)+[.divider,MenuItem("Show All Windows","F3"){showOverview("overview")},.divider]
        return rows+mine.map{w in MenuItem(gpu.fitted(w.title.isEmpty ? w.name:w.title,240,13),checked:w.number==front.number){show(w.number)}}
    default:return nil
    }
}
/// What can be done with one window, in the menu bar and in the Dock.
func windowItems(_ w:OutsideWindow)->[MenuItem] {
    [MenuItem(w.fullscreen ? "Exit Full Screen":"Enter Full Screen","⌃⌘F"){tellOutside("full",[w.number])},
     MenuItem("Minimize","⌘M"){tellOutside("hide",[w.number])},MenuItem("Zoom",enabled:!w.fullscreen){tellOutside("zoom",[w.number])},
     MenuItem("Close Window","⌘W"){tellOutside("close",[w.number])}]
}
/// A menu of the app in front was left without a choice: the app gets the keyboard back.
func outsideFrontTick() {
    guard let front=outsideFront,overlay.isEmpty,!alerting,pending==nil,returning else {
        if outsideFront != nil && ["front","Window","system","Help","controls","date","widget","desktops","dockItem","dockBar"].contains(overlay) {returning=true}
        return
    }
    returning=false
    if outsideWindows.contains(where:{$0.number==front.number}) {_=sendSetting("front","show \(front.number);")} else {outsideFront=nil}
}
private var returning=false
/// Brings the app's last window to the front, or the one before it if that is there already. False: it has none.
@discardableResult func showOutside(_ id:String)->Bool {
    let mine=outsideWindows.filter{$0.owner==id}
    guard let last=mine.last else {return false}
    followOutside(last.number)
    overlay="";clearInput();frontChosen()
    let back=mine.filter{hiddenOutside.contains($0.number)}.map(\.number)
    if !back.isEmpty {tellOutside("show",back);dirty();return true}
    _=sendSetting("front","show \((last.active ? mine.first:last)!.number);")
    dirty();return true
}
/// The windows that went away with ⌘H. One that is on the screen again no longer counts.
private var hiddenOutside=Set<Int>()
var outsideHidden:Bool {!hiddenOutside.isEmpty}
/// All of them are named in one request, as the helper does one after the other.
func tellOutside(_ what:String,_ numbers:[Int]) {
    guard !numbers.isEmpty else {return}
    if what=="show" {hiddenOutside.subtract(numbers)}
    frontChosen();returning=false
    _=sendSetting("front",what+" "+numbers.suffix(100).map(String.init).joined(separator:",")+";")
}
func hideOutside(where chosen:(OutsideWindow)->Bool) {
    let numbers=outsideWindows.filter{!$0.minimized && chosen($0)}.map(\.number)
    hiddenOutside.formUnion(numbers);tellOutside("hide",numbers)
}
@discardableResult func showHiddenOutside()->Bool {
    let numbers=outsideWindows.filter{hiddenOutside.contains($0.number)}.map(\.number)
    tellOutside("show",numbers);return !numbers.isEmpty
}
func closeOutside(_ id:String) {if let last=outsideWindows.last(where:{$0.owner==id}) {tellOutside("close",[last.number])}}
/// Each window is asked to close, so a program can still ask about unsaved work.
func quitOutside(_ id:String) {tellOutside("close",outsideWindows.filter{$0.owner==id}.map(\.number))}

// MARK: The overview of all windows

private var shownThen=false,chosen=false
func isOutsideTile(_ id:String)->Bool {id.hasPrefix("tile-")}
func outsideTile(_ id:String)->OutsideWindow? {outsideWindows.first{"tile-\($0.number)"==id}}
func overviewOutside()->[String] {overlay=="overview" ? outsideWindows.filter{!$0.minimized && parkedOutside($0.number)==nil}.map{"tile-\($0.number)"}:[]}
func outsideTitle(_ id:String)->String {
    guard let w=outsideTile(id) else {return ""}
    return w.title.isEmpty ? w.name:w.title
}
func outsideBox(_ id:String)->Box {
    guard let w=outsideTile(id),w.w>0,w.h>0 else {return Box(width/2-360,height/2-225,720,450)}
    return Box(width/2-w.w,height/2-w.h,2*w.w,2*w.h)
}
func showTile(_ id:String) {
    if let w=outsideTile(id) {followOutside(w.number);chosen=true;frontChosen();_=sendSetting("front","show \(w.number);")}
    dirty()
}
func drawOutside(_ id:String,_ b:Box) {
    guard let w=outsideTile(id) else {return}
    shadow(b,10)
    if !w.shot.isEmpty && gpu.windowPicture("/run/front/shots/"+w.shot,b) {return}
    gpu.rect(b,dark ? 0x2a2a2e:0xf2f2f5,10)
    gpu.icon(app(w.owner).icon,b.cx,b.cy,min(128,b.h/2))
}
/// Native comes to the front for the overview, and the pictures are taken only while it is open.
func outsideTick() {
    let now=overlay=="overview"
    guard now != shownThen else {return}
    shownThen=now
    if now {chosen=false;_=sendSetting("front","overview;")}
    else {
        // Left without a choice: the app that was in front comes back.
        _=sendSetting("front",(chosen || !overlay.isEmpty || !overviewPicked.isEmpty ? "":"back;")+"done;")
        overviewPicked=""
    }
}
var overviewPicked=""
