import PacificNativeKit
import FoundationEssentials

/// Apps and their windows are two things, as on a Mac: an app can run without a window, and it is hidden or quits as a whole.

/// The app in front when it has no window there. Empty means Finder or the app of `page`.
var barApp=""
/// Apps that go on running after their last window was closed.
var lingering=[String]()
/// The windows that were open when their app was hidden, from back to front.
private var hiddenApps=[String:[String]]()
/// The app used last comes first.
private var appOrder=["files"]
private var quittingApp="",quitLoop=false
private var switchRow=0

var frontID:String {page.isEmpty ? (barApp.isEmpty ? "files":barApp):appID(page)}
/// An app is in front, but none of its windows.
var windowless:Bool {page.isEmpty && !barApp.isEmpty}
/// Apps that open several documents stay. The others end with their only window.
private func staysOpen(_ app:String)->Bool {["textedit","terminal","preview","player","activity","assistant"].contains(app)}
func windowsOf(_ app:String)->[String] {(stashed+stack).filter{appID($0)==app}}
func isHidden(_ id:String)->Bool {hiddenApps[appID(id)]?.contains(id)==true}
func touch(_ app:String) {appOrder.removeAll{$0==app};appOrder.insert(app,at:0)}
var runningApps:[String] {
    var seen=Set<String>()
    let all=(["files"]+(stack+stashed).map(appID)+lingering+runningOutside).filter{seen.insert($0).inserted}
    return appOrder.filter(all.contains)+all.filter{!appOrder.contains($0)}
}

/// Called by focus(): a hidden app comes back with all of its windows.
func appFocused(_ id:String) {
    barApp=""
    let app=id.isEmpty ? "files":appID(id)
    touch(app)
    guard !id.isEmpty else {return}
    lingering.removeAll{$0==app}
    if let ids=hiddenApps.removeValue(forKey:app) {
        let back=ids.filter{$0 != id && stashed.contains($0)}
        stashed.removeAll{back.contains($0)}
        stack+=back
    }
}
/// Called by closePage() after a window has left the screen. The keys go to the next window of the same app. Without one the
/// app stays in front, or it ends and the next app takes over.
func windowLeft(_ app:String,wasFront:Bool,minimized:Bool) {
    let ends = !minimized && windowsOf(app).isEmpty && !staysOpen(app) && app != "files"
    if !minimized && windowsOf(app).isEmpty && staysOpen(app) && !lingering.contains(app) {lingering.append(app)}
    if wasFront {
        if let next=stack.last(where:{appID($0)==app}) {focus(next)}
        else if ends {appOrder.removeAll{$0==app};nextApp(after:app)}
        else {barApp=app=="files" ? "":app;page=""}
    }
    if app==quittingApp {continueQuit()}
}
/// The app used last takes over, if it has a window to show. Finder is always there.
private func nextApp(after gone:String) {
    barApp=""
    for app in appOrder where app != gone {
        if let id=stack.last(where:{appID($0)==app}) {
            let ids=stack.filter{appID($0)==app}
            stack=stack.filter{!ids.contains($0)}+ids
            focus(id);raisePanes(ids.count);return
        }
        if app=="files" {break}
    }
    focus(stack.last ?? "")
}
private func ended(_ app:String) {
    lingering.removeAll{$0==app};hiddenApps[app]=nil;appOrder.removeAll{$0==app}
    if barApp==app || (page.isEmpty && barApp.isEmpty) {nextApp(after:app)}
    dirty()
}
func appEnded(_ app:String) {ended(app)}
func cancelQuit(_ app:String) {if quittingApp==app {quittingApp=""}}
/// Closes one window after the other. A question about unsaved text holds it up, and Cancel ends it.
private func continueQuit() {
    guard !quittingApp.isEmpty,!quitLoop else {return}
    quitLoop=true
    defer {quitLoop=false}
    let app=quittingApp
    while let id=windowsOf(app).last {
        closePage(id)
        if windowsOf(app).contains(id) {
            if !asking {quittingApp=""}
            return
        }
    }
    quittingApp="";ended(app)
}
func quitApp(_ app:String) {
    if hasOutside(app) {overlay="";quitOutside(app);dirty();return}
    if app=="files" || opensOutside(app) {beep();return}
    overlay=""
    if app=="stickies" {quitStickies();ended(app)}
    else if app=="terminal" {quitTerminal()}
    else {quittingApp=app;continueQuit()}
    dirty()
}
func hideApp(_ app:String) {
    if hasOutside(app) {hideOutside{$0.owner==app};overlay="";dirty();return}
    guard !opensOutside(app) else {beep();return}
    let front=frontID==app,ids=stack.filter{appID($0)==app}
    if !ids.isEmpty {
        stack.removeAll{ids.contains($0)};stashed+=ids
        staged.subtract(ids)
        hiddenApps[app]=(hiddenApps[app] ?? []).filter{stashed.contains($0) && !ids.contains($0)}+ids
    }
    if front {nextApp(after:app)}
    overlay="";clearInput();dirty()
}
func hideOthers() {
    let keep=outsideFront?.owner ?? frontID
    hideOutside{$0.owner != keep}
    for app in runningApps where app != keep && !opensOutside(app) && !hasOutside(app) {hideApp(app)}
}
var somethingHidden:Bool {outsideHidden || hiddenApps.values.contains{$0.contains(where:stashed.contains)}}
func showAllApps() {
    showHiddenOutside()
    let back=hiddenApps.values.flatMap{$0}.filter{stashed.contains($0)}
    hiddenApps=[:]
    stashed.removeAll{back.contains($0)}
    stack=back+stack
    dirty()
}
/// All windows of an app come forward together, minimized ones stay in the Dock.
func activateApp(_ app:String) {
    overlay="";clearInput();frontChosen()
    if hasOutside(app) {showOutside(app);return}
    if opensOutside(app) {select(PacificNative.app(app));return}
    let hidden=(hiddenApps[app] ?? []).filter{stashed.contains($0)}
    let ids=stack.filter{appID($0)==app}
    if let last=ids.last {
        stack=stack.filter{!ids.contains($0)}+ids
        focus(last);raisePanes(ids.count)
    } else if let last=hidden.last {focus(last);raisePanes(hidden.count)}
    else if let last=stashed.last(where:{appID($0)==app && parkedDesktop($0) != nil}) {focus(last)}
    else {
        focus("")
        if app != "files" {barApp=app;touch(app)}
    }
    dirty()
}
/// Whether an app has windows to bring forward. Minimized ones don't count: opening the app opens those one at a time.
func hasWindows(_ app:String)->Bool {
    !opensOutside(app) && (stack.contains{appID($0)==app} || hiddenApps[app]?.contains(where:stashed.contains)==true)
}
/// ⌘` goes through the windows of the app in front.
private func nextWindow(_ backwards:Bool) {
    let ids=stack.filter{appID($0)==frontID}
    guard ids.count>1 else {return}
    if backwards {
        stack.removeAll{$0==ids[ids.count-1]}
        stack.insert(ids[ids.count-1],at:stack.firstIndex(of:ids[0]) ?? 0)
        focus(ids[ids.count-2])
    } else {focus(ids[0])}
    clearInput();dirty()
}

/// ⌥⌘W. A question about one window ends the round, as that window is still open.
func closeAll() {
    for id in stack.filter({appID($0)==frontID}) {
        closePage(id)
        if asking {return}
    }
}
func minimizeAll() {for id in stack.filter({appID($0)==frontID}) {closePage(id,true)}}

// MARK: Keys

/// The next app in the row that ⌘Tab shows, or the one before it.
func switchApps(_ backwards:Bool) {
    let apps=runningApps
    guard !apps.isEmpty else {return}
    // An app without a window in front is still the first one.
    if overlay != "apps" {switchRow=0;overlay="apps"}
    switchRow=(switchRow+(backwards ? apps.count-1:1))%apps.count
    dirty()
}
func appShortcut(_ key:Int32)->Bool {
    let held=terminal_modifiers(),shift=held&1 != 0,option=held&2 != 0,command=held&8 != 0
    if command && (key==0xff09 || key==0xfe20) {
        guard overlay.isEmpty || overlay=="apps" else {return false}
        switchApps(shift || key==0xfe20);return true
    }
    if overlay=="apps" {return switcherKey(key)}
    guard overlay.isEmpty else {return false}
    if command {
        switch key {
        case 104 where !shift:if option {hideOthers()} else {hideApp(frontID)};return true
        case 102 where held&4 != 0 && !option && !shift:if page.isEmpty {beep()} else {toggleFull(page)};return true
        case 113 where shift:if option {leaveAtOnce()} else {select(exitItem)};return true
        case 113:quitApp(frontID);return true
        case 119 where option:closeAll();return true
        case 96,126:nextWindow(shift);return true
        case 44:activateMenu("front","Settings…");dirty();return true
        case 109 where option:minimizeAll();return true
        default:break
        }
    }
    guard windowless else {return false}
    switch key {
    case 110 where barApp=="textedit":editDocument()
    case 110 where barApp=="terminal":newTerminal()
    case 111 where barApp=="textedit":navigate("Documents")
    default:return !shift && held&4==0 && key>32 && key<127      // the desktop's shortcuts aren't this app's
    }
    dirty();return true
}
private func switcherKey(_ key:Int32)->Bool {
    let apps=runningApps
    guard !apps.isEmpty else {overlay="";dirty();return true}
    let row=min(switchRow,apps.count-1)
    switch key {
    case 0xff53:switchRow=(row+1)%apps.count
    case 0xff51,96:switchRow=(row+apps.count-1)%apps.count
    case 0xff1b:overlay=""
    case 0xff0d:activateApp(apps[row])
    case 104:hideApp(apps[row]);overlay="apps"
    case 113:
        quitApp(apps[row])
        if !asking {overlay="apps";switchRow=min(row,max(0,runningApps.count-1))}
    default:break
    }
    dirty();return true
}
/// ⌘ was let go.
func commandReleased(_ cancelled:Bool) {
    guard overlay=="apps" else {return}
    let apps=runningApps
    overlay="";dirty()
    if !cancelled && apps.indices.contains(switchRow) {activateApp(apps[switchRow])}
}
func appSwitcher() {
    let apps=runningApps
    guard !apps.isEmpty else {return}
    let row=min(switchRow,apps.count-1),pad=20
    let cell=max(44,min(116,(width-80-2*pad)/apps.count)),icon=cell*5/6
    let b=Box((width-cell*apps.count)/2-pad,height/2-cell/2-pad,cell*apps.count+2*pad,cell+2*pad+18)
    shadow(b,22)
    gpu.frost(b,22);gpu.rect(b,dark ? 0x26262b:0xf2f2f5,22,0.62);rim(b,22)
    button(b){}
    for (i,id) in apps.enumerated() {
        let place=Box(b.x+pad+i*cell,b.y+pad,cell,cell)
        button(place){activateApp(id)}
        if i==row {gpu.rect(place,dark ? 0xffffff:0,14,dark ? 0.2:0.13)}
        gpu.icon(app(id).icon,place.cx,place.cy,icon)
        if i==row {gpu.text(gpu.fitted(id=="files" ? "Finder":app(id).name,b.w-20,13),place.cx,b.bottom-19,13,ink,center:true)}
    }
}

// MARK: Menus

private let builtInDetails:String = {
    struct Release:Decodable {
        let CFBundleShortVersionString,CFBundleVersion,CFBundleDeveloperName:String
    }
    guard let data=try? Data(contentsOf:URL(fileURLWithPath:"/opt/pacific-native/Info.plist")),
          let info=try? PropertyListDecoder().decode(Release.self,from:data) else {return "Nautica OS Native "+Metric.nativeVersion}
    return "Nautica OS Native\nVersion "+info.CFBundleShortVersionString+" (Build "+info.CFBundleVersion+")\n"+info.CFBundleDeveloperName
}()

func appMenu()->[MenuItem] {
    let id=frontID,name=id=="files" ? "Finder":app(id).name
    let others=runningApps.contains{$0 != id && !opensOutside($0) && stack.contains{w in appID(w) != id}} || outsideWindows.contains{!$0.minimized}
    var rows=[MenuItem("About "+name){ask(name,builtInDetails,icon:id,["OK"]){_,_ in}},.divider,
              MenuItem("Settings…","⌘,"){activateMenu("front","Settings…")},.divider]
    if id=="files" {rows += [MenuItem("Empty Trash…","⇧⌘⌫",enabled:trashFull,action:emptyTrash),.divider]}
    rows += [MenuItem("Hide "+name,"⌘H",enabled:id != "files" || stack.contains(where:isFinder)){hideApp(id)},MenuItem("Hide Others","⌥⌘H",enabled:others,action:hideOthers),
             MenuItem("Show All",enabled:somethingHidden,action:showAllApps)]
    if id != "files" {rows += [.divider,MenuItem("Quit "+name,"⌘Q"){quitApp(id)}]}
    return rows
}
/// The menus of an app that runs without a window.
func windowlessMenu(_ name:String)->[MenuItem]? {
    guard windowless else {return nil}
    let close=MenuItem(barApp=="terminal" ? "Close Window":"Close","⌘W",enabled:false)
    switch name {
    case "File":
        return (barApp=="textedit" ? [MenuItem("New","⌘N"){editDocument()},MenuItem("Open…","⌘O"){openEditorPanel()},.divider]:[])+[close]
    case "Shell":return [MenuItem("New Window","⌘N"){newTerminal()},.divider,close]
    default:return nil
    }
}
/// The windows that a Window menu lists: only those of its own app.
func menuWindows()->[String] {(stack+stashed).filter{appID($0)==frontID}.sorted{windowTitle($0).lowercased()<windowTitle($1).lowercased()}}
