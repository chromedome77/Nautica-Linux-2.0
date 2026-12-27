import PacificNativeKit
import FoundationEssentials
import Glibc

struct App {
    let id,name,icon,words:String
    let fallback:String?
    init(_ id:String,_ name:String,_ icon:String,words:String="",fallback:String?=nil) {
        self.fallback=fallback
        self.id=id; self.name=name; self.icon=icon; self.words=words
    }
}
struct Hit {
    let box:Box;let window:String;let action:()->Void
    var pivot:(Int,Int,Float)?
    /// A window border: the edges that a drag from here moves.
    var edges=WindowEdges()
    /// The shape the pointer takes over this area.
    var pointer=""
    func contains(_ x:Int,_ y:Int)->Bool {
        guard let (cx,cy,angle)=pivot else {return box.has(x,y)}
        let dx=Float(x-cx),dy=Float(y-cy)
        return box.has(cx+Int((dx*cosf(angle)+dy*sinf(angle)).rounded()),
                       cy+Int((dy*cosf(angle)-dx*sinf(angle)).rounded()))
    }
}
let gpu=Renderer()
let launcher=App("launcher","Applications","launcher")
let exitItem=App("exit","Exit session","about")
var apps=[App](), docs=[String](), artwork=[(title:String,group:String)](), panes=[[String]]()
var prefs=[String:String](), desktopFolders=[String](), hidden=Set<String>()
var pins=["files","launcher","terminal","pictures","math"]
var barOrder=["Screenshot","Focus","Bluetooth","Sound","Network","Search"]
var width=1280, height=720, pointerX = -1, pointerY = -1
var dark=true, pending:App?
var page="" {didSet {if oldValue != page {leaveTitleControls()}}}
var scroll=0, maxScroll=0
var placed=Set<String>()
var customSize=[String:Box]()
/// A resize in progress: the window, the edges it moves, its frame and the pointer when it began.
var resizing:(id:String,edges:WindowEdges,start:Box,x:Int,y:Int)?
var message="", cursor = -1, menuX=8, menuY=30
var overlay="" {didSet {if oldValue=="overview" && overlay != oldValue {clearOverviewPress()}}}
var stack=[String](), stashed=[String](), frames=[String:Box](), expanded=Set<String>()
var drawing="", hits=[Hit](), drag:(id:String,x:Int,y:Int)?
var slide:((Int)->Void)?
/// In a search in Finder, the keys belong to the results after a click on one, and to the text again after typing.
var resultFocus=false
var query="" {didSet{resultFocus=false}}
var focusField="" {didSet{resultFocus=false}}
var searchTyping:Bool {!focusField.isEmpty && !resultFocus}
var lastClick=0.0, history=[String]()
var pane="about", group="", paneHistory=["general"]
var dockSize=52, magnify=true, autoHide=false, barBackground=true
var dockShown=1.0
var dockBox=Box(0,0,0,0), showDock=true
var colors:Palette { Palette(dark:dark) }
var ink:Int { colors.text.rgb }
var muted:Int { colors.secondaryText(contrast:on("contrast")).rgb }
var panel:Int { colors.window.rgb }
var tile:Int { colors.s_group.rgb }
var stroke:Int { colors.line.rgb }
var tint:Int { colors.accent(prefs["accent"] ?? "blue") }
var hover:Int { dark ? 0x393b46 : 0xe6e8f0 }
var barInk:Int {BarStyle().foreground}
var user:String { prefs["name"] ?? "Home" }
var full:Box { Box(0,0,width,height) }
/// Whole rows of the launcher that fit under its search field.
var launchRows:Int { max(1,(height-145)/141) }
var launchColumns:Int { min(7,max(3,(width-160)/170)) }
var matches:[App] {
    let base=results()
    // Launchpad shows Native's own apps, and one folder for all others. A search finds both.
    guard overlay=="spotlight" else {
        return query.isEmpty ? base.filter{!opensOutside($0.id)}+[App("match:group:"+outsideFolder,"Non-Native Apps","folder")]:base
    }
    return spotlightResults(base)
}
func results()->[App] {
    // A name that starts with what was typed comes first, then one that contains it, then the keywords of the launcher.
    let q=query.lowercased()
    return apps.compactMap { a -> (Int,String,App)? in
        let name=a.name.lowercased()
        let alias=["assistant":"pacific ai","care":"pacific care","about":"about pacific os"][a.id]
        let rank=q.isEmpty || name.hasPrefix(q) || alias==q ? 0:name.contains(q) ? 1:a.words.contains(q) ? 2:3
        return rank<3 ? (rank,name,a):nil
    }.sorted{($0.0,$0.1)<($1.0,$1.1)}.map{$0.2}
}
func app(_ id:String)->App { id=="aibrief" ? App(id,"Nautica AI","assistant"):isOutsideWindow(id) ? outsideApp(id):apps.first(where:{$0.id==appID(id)}) ?? App(id,id,"folder") }
func readRows(_ name:String)->[[String]] {
    guard let fp=fopen(name,"r") else { return [] }
    defer { fclose(fp) }
    var buf=[CChar](repeating:0,count:2048), result=[[String]]()
    while fgets(&buf,2048,fp) != nil {
        let row=String(cString:buf).split(separator:"\n").first ?? ""
        result.append(row.split(separator:"\t",omittingEmptySubsequences:false).map(String.init))
    }
    return result
}
func setup() {
    for row in readRows("/run/desktop/appearance") where !row.isEmpty {
        if row[0]=="hidden" { hidden=Set(row.dropFirst()) }
        else if row[0]=="pins" {pins=Array(row.dropFirst())}
        else if row[0]=="order" {
            let defaults=barOrder
            var order=[String]()
            for key in row.dropFirst() where defaults.contains(key) && !order.contains(key) { order.append(key) }
            for (i,key) in defaults.enumerated() where !order.contains(key) {
                order.insert(key,at:i==0 ? 0:(order.firstIndex(of:defaults[i-1]) ?? -1)+1)
            }
            barOrder=order
        }
        else if row[0]=="art" && row.count==4 { artwork.append((row[1],row[2]));artKeys.append(row[3]) }
        else if row[0]=="desktop" && row.count==2 { desktopFolders.append(row[1]) }
        else if row.count==2 { prefs[row[0]]=row[1] }
    }
    panes=SettingsPage.rows((try? Data(contentsOf:URL(filePath:"icons/panes.plist"))) ?? Data())
    refreshNativeFiles()
    weatherSetup()
    nativePrefs.restore()
    dark=prefs["dark"] != "0"
    dockSize=min(96,max(32,Int(prefs["dock_size"] ?? "") ?? 52))
    magnify=prefs["dock_magnify"] != "0"; autoHide=prefs["dock_hide"]=="1"
    dockShown=autoHide ? 0:1
    barBackground=prefs["bar_background"] != "0"
    second_clock(prefs["clock_seconds"]=="1" ? 1:0)
    while desktopPapers[1]>=0 && !gpu.setWallpaper(desktopPapers[1]) {desktopPapers.decoded(desktopPapers[1],success:false)}
    configureInput()
    nativePrefs.start()
    setupLock()
    setupKnowledge()
    scheduleAudit()
    setupAudio()
    if getenv("PACIFIC_OPEN_RECORDER") != nil {openPage("recorder");return}
    if getenv("PACIFIC_OPEN_TERMINAL") != nil {openPage("terminal");return}
    if prefs["openAssistant"]=="1" {openPage("assistant");return}
    if prefs["openIcons"]=="1" {openPage("iconpreview");return}
    for id in loginIDs where loginApps.contains(id) {
        if let item=apps.first(where:{$0.id==id}) {select(item)}
    }
    reopenApps()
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
private var shownPointer=""
/// One place decides the pointer: a resize in progress, then a window border under it, then Preview's wish.
func settlePointer() {
    var name=capturePointer.isEmpty ? pointerWish:capturePointer
    if let r=resizing {name=r.edges.pointer}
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
private var dividing=""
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
func slider(_ box:Box,_ update:@escaping (Int)->Void) {
    button(box) {
        slide={x in update(max(0,min(box.w,x-box.x)))}
        slide?(pointerX)
    }
}
func card(_ box:Box,_ radius:Int,_ color:Int,_ edge:Int) {
    gpu.rect(box,edge,radius)
    gpu.rect(box.inset(1),color,radius-1)
}
/// A button. A disabled one lets half of the window through, with its edge no brighter than its middle.
func blend(_ base:Int,_ over:Int,_ part:Double)->Int {
    [16,8,0].reduce(0) { sum,at in
        let a=Double((base>>at)&255),b=Double((over>>at)&255)
        return sum|(Int((a+(b-a)*part).rounded())<<at)
    }
}
func keyFace(_ b:Box,_ enabled:Bool,_ primary:Bool) {
    func half(_ c:Int)->Int {enabled ? c:blend(colors.window.rgb,c,0.5)}
    if primary {gpu.rect(b,half(tint),6)} else {card(b,6,half(colors.key.rgb),half(colors.keyline.rgb))}
}
func shadow(_ b:Box,_ r:Int=11) {
    gpu.rect(Box(b.x-32,b.y-27,b.w+64,b.h+64),0,r,dark ? 0.31:0.19,-1)
}
func sheet(_ b:Box,_ radius:Int=17) {
    titleShadow(b,radius)
    gpu.paint(b,colors.alert,radius)
    gpu.outline(b,radius,colors.ring.rgb,colors.ring.opacity)
}
func symbol(_ name:String,_ x:Int,_ y:Int,_ size:Int=16,_ color:Int?=nil) {
    gpu.icon("pk-"+name,x,y,size,color ?? muted)
}
func trim(_ text:String,_ n:Int)->String { text.count<=n ? text : String(text.prefix(max(0,n-1)))+"…" }
func clearInput() { query=""; cursor = -1; focusField=""; scroll=0; maxScroll=0; message=""; group="" }
func popup(_ name:String,_ x:Int=8,_ y:Int=30) {
    resetMenu()
    overlay=overlay==name ? "" : name
    if name=="spotlight" {spotlightScope(0)}
    monthDelta=0; menuX=x; menuY=y
    if name=="spotlight" || name=="launcher" {clearInput()}
    dirty()
}
func focus(_ id:String) {
    followWindow(id)
    endRename();outsideLeft()
    appFocused(id)
    stack.removeAll{$0==id}; stashed.removeAll{$0==id}
    staged.remove(id)
    if !id.isEmpty {
        leaveDesktop()
        if on("stage") {
            let keep=stack.filter{stickies[$0]?.note.floating==true || (isSticky(id) && isSticky($0))}
            let aside=stack.filter{!keep.contains($0)}
            staged.formUnion(aside);stashed+=aside;stack=keep
        }
        stack.append(id)
        raiseFloating()
    }
    useWindow(id)
    if !id.isEmpty {raisePanes()}
}
/// Restore a key target without changing the scene order, e.g. on leaving Show Desktop.
func useWindow(_ id:String) {
    // The desktop and Finder never share what is chosen.
    if isFinder(id) {showFinder(id)}
    if (id.isEmpty || isFinder(id)) && id != selectionHome {selectionHome=id;selectedItem=""}
    page=id
    if let active=editors[id] {editor=active}
    focusedSticky(id)
    restorePosition(id)
}
func openPage(_ id:String) {
    // Finder means its last window, unless this very one is open.
    if id=="files",finderID != id,!stack.contains(id),!stashed.contains(id) {openPage(finderID);return}
    if id=="stickies" {openStickies();return}
    if id=="screenshot" {openCaptureBar();return}
    if id=="terminal" {if let front=frontTerminal {openPage(front)} else {newTerminal()};return}
    if stashed.contains(id) {
        overlay="";clearInput();focus(id);dirty();return
    }
    if id=="player" {refreshPlayer()}
    if id=="recorder" {setupAudio()}
    if id=="imagecapture" {openCamera()}
    if id=="preview" {overlay="";clearInput();focus(id);openPreview();dirty();return}
    if id=="care" {healthCheck()}
    if id=="iconpreview" {beginIconPreview()}
    overlay=""; clearInput(); focus(id)
    if isFinder(id) {selectedItem="";clearInput()}
    dirty()
}
func closePage(_ id:String,_ minimize:Bool=false) {
    let app=appID(id)       // unknown once the window is gone
    if !minimize && isSticky(id) {deleteSticky(id);return}
    if !minimize && id=="imagecapture" && !closeCamera() {return}
    if !minimize && id=="preview" {closePreview()}
    if !minimize && isTerminal(id) && !closeTerminal(id,{closePage(id)}) {return}
    if !minimize && editors[id]?.modified==true {
        openPage(id)
        whenSaved(id) {closePage(id)}
        return
    }
    if !minimize && id=="recorder" {closeRecorder()}
    if !minimize && id=="player" {stopPlayer()}
    if !minimize && id=="github" {closeGitHub()}
    if !minimize && id=="assistant" {closeAssistant()}
    if !minimize && id=="iconpreview" {endIconPreview()}
    if !minimize && isEditor(id) {
        editors[id]=nil
        editor=Editor()
    }
    if minimize && isFull(id) {beep();return}        // as on a Mac, it leaves the full screen first
    leaveFull(id)
    if !minimize {forgetDesktop(id);forgetPosition(id);_=restoreTile(id);stashed.removeAll{$0==id}}
    staged.remove(id)

    if minimize && !stashed.contains(id) { stashed.append(id) }
    let wasFront=page==id
    stack.removeAll{$0==id}
    if id=="settings" {firewallNavigation("");networkNavigation("")}
    // An app with a single window opens it again where it was.
    if !minimize {
        if app != id || id=="preview" {
            paneIDs.forget(id)
            frames[id]=nil;customSize[id]=nil;placed.remove(id);expanded.remove(id)
        }
        if id=="settings" {revealedPane=""}
    }
    if !minimize && isFinder(id) {finderClosed(id)}
    overlay=""; clearInput(); dirty()
    windowLeft(app,wasFront:wasFront,minimized:minimize)
}
func select(_ item:App) {
    overlay="";frontChosen()
    if performSpotlightItem(item.id) {return}
    if item.id.hasPrefix("settings:") {settingsPage(String(item.id.dropFirst(9)));return}
    if item.id.hasPrefix("ask:") {askAI(String(item.id.dropFirst(4)));return}
    if item.id.hasPrefix("match:") {enterFolder(String(item.id.dropFirst(6)));return}
    if item.id.hasPrefix("answer:") {
        calculatorTakes(item.name);pasteboard=item.name;openPage("math");return
    }
    if hasWindows(item.id) {activateApp(item.id);return}
    if item.id=="textedit" {
        if let id=frontEditor {openPage(id)} else {editDocument()}
        return
    }
    if isOutsideWindow(item.id) {showOutside(item.id);return}
    if isException(item.id) {openException(item);dirty();return}
    if isWindowsApp(item.id) {openWindowsApp(item);dirty();return}
    if item.id=="exit" {askToLeave()}
    else if item.id=="shell" { message="";command("terminal") }
    else if item.id=="launcher" { popup("launcher") }
    else { openPage(item.id) }
    dirty()
}
func back() {
    if pending != nil { pending=nil }
    else if !message.isEmpty { message="" }
    else if !overlay.isEmpty {
        if overlay=="launcher" || overlay=="spotlight" {clearInput()}
        overlay=""
    }
    else if !query.isEmpty { query=""; cursor = -1; scroll=0 }
    dirty()
}
func shift(_ by:Int) { scroll=min(maxScroll,max(0,scroll+by)); dirty() }
func keyPress(_ a:Int32,_ b:Int32) {
    if leavingNow {return}
    if captureKeyPress(a) || dockChooserKey(a) || titleKey(a) {return}
    // Print Screen opens the capture bar, for keyboards without ⌘.
    if a==0xff61 && pending==nil && !alerting {openCaptureBar();return}
    if a==0xff1b && (cancelDesktopDrag() || cancelIconDrag() || cancelFileDrag()) {return}
    if let item=pending,asksItself(item.id) {
        if a==0xff1b {pending=nil;dirty()}
        return
    }
    if overlay=="frameColor" {frameColorKey(a,b,false);return}
    if overlay=="routerSetup" {routerKey(a,b,false);return}
    if overlay=="aiSetup" {if a==0xff1b {cancelAISetup()};return}
    if overlay=="writing" {suggestion?.key(a,b);return}
    if overlay=="displayPreview" {if a==0xff1b {endDisplayPreview(false)};return}
    if overlay=="firewallSheet" {firewallKey(a,b,false);return}
    if overlay=="networkSheet" {networkKey(a,b,false);return}
    if overlay=="server" {serverKey(a,b,false);return}
    if overlay=="clipboard" {clipboardKey(a);return}
    if overlay=="spotlight" && spotlightKey(a) {return}
    if asking && overlay.isEmpty {questionKey(a,b);return}
    if overlay=="iconLibrary" {iconLibraryKey(a,b);return}
    if overlay=="quick" {
        if a==0xff0d {openPreviewItem()}
        else if a==0xff51 || a==0xff53 {
            let documents=shownKeys.filter(canPreview)
            if let i=documents.firstIndex(of:quickKey) {
                let j=min(documents.count-1,max(0,i+(a==0xff51 ? -1:1)))
                selectedItem=documents[j]
                quickLook(selectedItem)
            }
        }
        else if a==0xff52 || a==0xff54 {quickScroll=min(quickMax,max(0,quickScroll+(a==0xff54 ? 1:-1)))}
        else if a==32 || a==0xff1b {overlay=""}
        dirty();return
    }
    if renameKey(a,b,false) {return}
    if overviewKey(a) {return}
    if calculatorKey(a,b) {return}
    if activityKey(a) {return}
    if (overlay=="cameraPeek" || (page=="imagecapture" && pending==nil)) && cameraKey(a) {return}
    if (overlay=="previewOpen" || (page=="preview" && pending==nil)) && previewKey(a) {return}
    if overlay=="downloads" {stackKey(a);return}
    if menuKey(a) {return}
    if !overlay.isEmpty && overlay != "spotlight" && overlay != "launcher" {
        if a==0xff1b {overlay="";dirty()}
        return
    }
    if overlay.isEmpty && pending==nil && isTerminal(page) && focusField != "terminalFind" {terminalKey(a,b);return}
    if overlay.isEmpty && pending==nil && page=="player" && playerKey(a) {return}
    if overlay.isEmpty && pending==nil && page=="github" {gitKey(a);return}
    if overlay.isEmpty && pending==nil && page=="aibrief" {reportKey(a);return}
    if overlay.isEmpty && pending==nil && page=="assistant" {assistantKey(a,b);return}
    if overlay.isEmpty && pending==nil && isEditor(page) {editor.key(a,b);return}
    if overlay.isEmpty && pending==nil,let note=stickies[page] {note.key(a,b);return}
    if page=="iconpreview" && overlay.isEmpty && pending==nil && iconPreviewKey(a,b) {return}
    if settingsSearchKey(a) {return}
    if a==0xff1b {
        if overlay.isEmpty && ["files","activity","terminalFind","traffic"].contains(focusField) {focusField="";query="";scroll=0;dirty()}
        else {back()}
        return
    }
    if pending != nil {return}
    if page=="pictures" && overlay.isEmpty && a==0xff0d,let i=pickedPhoto {choosePaper(i);return}
    let search=overlay=="launcher" || overlay=="spotlight"
    if !search && !searchTyping && overlay.isEmpty && frontID=="files" {
        if a==0xffbf && terminal_modifiers()==0 {
            if chosenKeys.count==1 {beginRename(chosenKeys[0])}
            return
        }
        if isFinder(page) && b>32 && b != 127 && terminal_modifiers()&2==0 {
            if focusField != "files" {findInFinder()} else {resultFocus=false}
        }
    }
    if !search && !searchTyping && overlay.isEmpty && isFinder(page) {
        if a==32 && canPreview(chosenItem) {quickLook(chosenItem);return}
        if (0xff51...0xff54).contains(a) && !shownKeys.isEmpty {
            let delta=a==0xff51 ? -1:a==0xff53 ? 1:a==0xff52 ? -fileColumns:fileColumns
            let old=shownKeys.firstIndex(of:selectedItem),extend=shift_pressed() != 0 && old != nil
            let next=max(0,min(shownKeys.count-1,old.map{$0+delta} ?? 0))
            if extend {extendSelection(to:shownKeys[next])} else {selectedItem=shownKeys[next]}
            let visible=(shownKeys.count+fileColumns-1)/fileColumns-maxScroll
            scroll=max(0,min(next/fileColumns,max(scroll,next/fileColumns-visible+1)))
            dirty();return
        }
    }
    if !search && focusField.isEmpty && overlay.isEmpty && page.isEmpty {
        if a==32 && canPreview(chosenItem) {quickLook(chosenItem);return}
        if (0xff51...0xff54).contains(a) && !desktopRows.isEmpty {
            // The columns begin at the right.
            let delta=a==0xff51 ? desktopPerColumn:a==0xff53 ? -desktopPerColumn:a==0xff52 ? -1:1
            let old=desktopRows.firstIndex(of:selectedItem),next=max(0,min(desktopRows.count-1,old.map{$0+delta} ?? 0))
            if shift_pressed() != 0 && old != nil {extendSelection(to:desktopRows[next])} else {selectedItem=desktopRows[next]}
            dirty();return
        }
    }
    if !search && !searchTyping {
        if a==0xff54 { shift(1) } else if a==0xff52 { shift(-1) }
        else if a==0xff0d && chosenKeys.count==1 {beginRename(chosenKeys[0])}      // ⌘O and ⌘↓ open, as on a Mac
        return
    }
    switch a {
    case 0xff08: if !query.isEmpty { query.removeLast() }
    case 0xff0d:
        if search {
            let choices=matches
            if !choices.isEmpty {select(choices[min(choices.count-1,max(0,cursor))])}
        }
        else if focusField=="wallpapers", let item=galleryItems.first { choosePaper(item) }
        return
    case 0xff51,0xff52,0xff53,0xff54,0xff09:
        let columns=overlay=="launcher" ? launchColumns : overlay=="spotlight" ? 1:4
        let delta = a==0xff51 ? -1 : a==0xff52 ? -columns : a==0xff54 ? columns : 1
        cursor=min(matches.count-1,max(0,cursor+delta))
        if overlay=="launcher" {scroll=max(0,min(cursor/columns,max(scroll,cursor/columns-launchRows+1)))}
        dirty(); return
    default:
        if b>=32 && b != 127 && query.count<(overlay=="spotlight" ? 300:48), let c=Unicode.Scalar(Int(b)) { query.unicodeScalars.append(c) }
        else { return }
    }
    cursor = -1;if focusField != "panes" {scroll=0};dirty()
}

@_cdecl("input")
func onInput(_ type:Int32,_ a:Int32,_ b:Int32) {
    defer {if type==2 || type==4 || type==5 || type==7 {nativePrefs.changed()}}
    settleLayer()
    // The keys of the number pad do what the others with the same name do.
    let pad:[Int32:Int32]=[0xff8d:0xff0d,0xff95:0xff50,0xff96:0xff51,0xff97:0xff52,0xff98:0xff53,0xff99:0xff54,0xff9a:0xff55,0xff9b:0xff56,0xff9c:0xff57,0xff9e:0xff63,0xff9f:0xffff]
    let a=type==4 || type==5 ? pad[a] ?? a:a
    if activeFileSheet?.input(type,a,b)==true {return}
    if overlay=="barEditor" && (type==4 || type==5 || type==8) {if a==0xff1b || a==0xff0d {overlay="";dirty()};return}
    if overlay=="document" {
        if type==3 {documentScroll(a>0 ? 1:-1);return}
        if type==4 || type==5 {documentKey(a,type==5);return}
        if type==8 {return}
    }
    if type==5 && desktopShortcut(a) {return}
    if type==4 && optionTyped(a,b) {return}
    if type==5 && a==32 && [12,6].contains(terminal_modifiers()&14) {openCharacters();return}
    if type==8 && textContext(Int(a),Int(b)) {return}
    if layered {
        if type==4 {characterKey(a,b);return}
        if type==5 {return}
        if type==3 {characterScroll(a>0 ? 1:-1);return}
    }
    let x=Int(a), y=Int(b)
    switch type {
    case 0: width=x; height=y; dirty()
    case 1:
        let old=hitIndex(), was=dockBox.has(pointerX,pointerY)
        if borderless && (page=="preview" || overlay=="quick") {dirty()}
        pointerX=x; pointerY=y
        if desktopDragMotion() {return}
        if overviewMotion(x,y) {return}
        menuMotion()
        cornerMotion(x,y)
        settlePointer()
        if captureMotion(x,y) {return}
        if calculatorMotion(x,y) {return}
        if fileMotion(x,y) {return}
        previewPointer()
        if toolbarDrag != nil || draggedTab != nil {dirty();return}
        if terminalSelecting {terminalPoint(x,y);return}
        if trackingText {editor.point(x,y,drag:true);return}
        if let r=resizing {
            let work=desktopWork
            placed.insert(r.id)
            var next=DesktopLayout.resize(r.id=="preview" ? previewKind():r.id=="math" ? calculatorKind:appID(r.id),from:r.start,edges:r.edges,dx:x-r.x,dy:y-r.y,in:work)
            if r.id=="preview" {
                // The panel keeps the shape of its photo. The edges that were not grabbed stay put.
                let shaped=previewShaped(next)
                next=Box(r.edges.contains(.left) ? next.right-shaped.w:next.x,r.edges.contains(.top) ? next.bottom-shaped.h:next.y,shaped.w,shaped.h)
            }
            customSize[r.id]=next;frames[r.id]=next
            dirty();return
        }
        if let slide=slide {slide(x);dirty();return}
        if let drag=drag, var r=frames[drag.id] {
            r.x=x-drag.x; r.y=y-drag.y
            placed.insert(drag.id)
            frames[drag.id]=DesktopLayout.constrained(r,to:desktopWork)
            dirty()
        } else if old != hitIndex() || was || overDockChooser(x,y) || dockBox.has(x,y) || dockEdge.distance(x,y,in:full)<=3 || (hidesDock && showDock) || (fullPage != nil && (y<=0 || barDrop>0)) { dirty() }
    case 2:
        leaveTitleControls()
        cancelDesktopDrag()
        pointerDown=true
        pointerX=x; pointerY=y
        if renameClick(x,y) {return}
        if let index=hitIndex() {
            let hit=hits[index],order=stack
            if !hit.window.isEmpty && page != hit.window { clearInput(); focus(hit.window) }
            else if !hit.window.isEmpty && overlay.isEmpty {outsideLeft();raisePanes()}
            hit.action(); adoptFileDrag();holdBack(hit.window,order); dirty()
        } else if alerting || pending != nil {beep()}
    case 3:
        if overlay=="spotlight" {moveSpotlight(a>0 ? 2:-2);return}
        if overlay=="barEditor" {scrollBarEditor(a>0 ? 2:-2);return}
        if scrollMenu(a>0 ? 1:-1) {return}
        if scrollWifi(a>0 ? 1:-1) {return}
        if overlay=="displayActions" {scrollDisplayMenu(a>0 ? 1:-1);return}
        if asking && overlay.isEmpty {return}
        if overlay=="extensionAsk" {scrollExtensionQuestion(a>0 ? 1:-1);return}
        if overlay.isEmpty && page=="github" {gitScroll(a>0 ? 3:-3);return}
        if overlay.isEmpty && page=="aibrief" {insightScroll(a>0 ? 3:-3);return}
        if overlay=="writing" || (overlay.isEmpty && page=="assistant") {scrollAssistant(a>0 ? 3:-3);return}
        if showingOverview {return}
        if calculatorScroll(a>0 ? 1:-1) {return}
        if overlay=="clipboard" {scrollClipboard(a>0 ? 1:-1);return}
        if overlay=="downloads" {scrollStack(a>0 ? 1:-1);return}
        if overlay=="quick" {quickScroll=max(0,min(quickMax,quickScroll+(a>0 ? 3:-3)));dirty();return}
        if isTerminal(page) && overlay.isEmpty && pending==nil {scrollTerminal(a>0 ? -3:3);return}
        if isText(page) && overlay.isEmpty {editor.offset=max(0,editor.offset+(a>0 ? 3:-3));dirty();return}
        if overlay=="notifications" || (overlay=="date" && on("date_notifications") && pointerY>Metric.widgetSize+42) {scrollNotices(a>0 ? 1:-1);return}
        if cameraScroll(a>0 ? 1:-1) || previewScroll(a>0 ? 1:-1) || iconScroll(a>0 ? 1:-1) || activityScroll(a>0 ? 1:-1) {return}
        if overlay=="date" {monthDelta=max(-1200,min(1200,monthDelta+(a>0 ? 1:-1)));dirty();return}
        if overlay=="launcher" && pending==nil {shift(a>0 ? 1:-1);return}
        if !overlay.isEmpty {return}
        if pending==nil {
            let frame=windowBox(page).map{clientWindow(page,$0)}
            if page=="widgets",let r=frame,pointerX>=r.x+GalleryPreview.sidebar {
                let preview=GalleryPreview(r,galleryWidget,previewZoom,density:gpu.scale,panX:panX,panY:panY)
                panY=max(0,min(preview.overflowY,preview.panY+(a>0 ? 48:-48)))
                dirty()
            } else if isFinder(page),let r=frame,pointerX<r.x+finderWidth {
                sideOffset=min(maxSideOffset,max(0,sideOffset+(a>0 ? 56:-56)));dirty()
            } else if page=="report",let r=frame,pointerX<r.x+DesktopLayout.sidebar("report") {
                reportOffset=max(0,min(reportLimit,reportOffset+(a>0 ? 2:-2)*ReportLayout.rowHeight));dirty()
            } else if page=="settings",let r=frame,scrollSettingsSidebar(r,a>0 ? 56:-56) {return}
            else { shift(a>0 ? 1 : -1) }
        }
    case 4: keyPress(a,b)
    case 5:
        if overlay=="frameColor" {frameColorKey(a,b,true);return}
        if overlay=="routerSetup" {routerKey(a,b,true);return}
        if overlay=="writing" {suggestion?.key(a,b,command:true);return}
        if overlay=="displayPreview" || overlay=="aiSetup" {return}
        if overlay=="firewallSheet" {firewallKey(a,b,true);return}
        if overlay=="networkSheet" {networkKey(a,b,true);return}
        if overlay=="server" {serverKey(a,b,true);return}
        if asking && overlay.isEmpty && !questionPasses(a) {questionKey(a,b,command:true);return}
        guard pending==nil else { return }
        if renameKey(a,b,true) {return}
        if overlay=="spotlight" && (48...52).contains(a) {spotlightScope(Int(a-48));return}
        if appShortcut(a) {return}
        if frontID=="files" && overlay.isEmpty && finderCommand(a) {return}
        if page=="settings",a==102,overlay.isEmpty {findSettings();return}
        if compactFrames,a==102,overlay.isEmpty,let field=titleSearchField(page) {
            focusField=field;query="";dirty();return
        }
        if isTerminal(page) && overlay.isEmpty && terminalShortcut(a,b) {return}
        if queryShortcut(a) || shortcut(a) {return}
        if a==32 { popup("spotlight") }
        if a==113 && !page.isEmpty { if isSticky(page) {quitStickies()} else {closePage(page)} }
        if a==119 { if overlay.isEmpty {if !page.isEmpty {closePage(page)}} else {overlay="";dirty()} }
        if a==102 && page != "settings" { focusField=page=="activity" ? "activity":"files"; query=""; dirty() }
        if a==109 && !page.isEmpty { closePage(page,true) }
    case 6:
        message = a==100 ? "" : "Workspace unavailable. Isolated Bash stayed closed."
        postNotice("Isolated Bash",a==100 ? "The temporary workspace was closed.":message,"terminal")
        dirty()
    case 10:observedAt=0;dirty()
    case 11:receiveFirewall();dirty()
    case 12:receiveNetwork();dirty()
    case 45:receiveShield();dirty()
    case 44:receiveMail();dirty()
    case 43:receiveArchUpdates();dirty()
    case 13:receiveSystem();dirty()
    case 14:receiveHardware();dirty()
    case 15:receivePatchReview();receivePatchLog();dirty()
    case 41:receiveTraffic();dirty()
    case 42:receiveBluetooth();dirty()
    case 40:receiveDocument()
    case 39:receiveGitHub();dirty()
    case 38:receiveInsight();dirty()
    case 16:receiveAssistant();dirty()
    case 23:receiveKnowledge();dirty()
    case 24:receiveWindows();dirty()
    case 17:receiveApplications();dirty()
    case 18:receiveActivity();dirty()
    case 36:receiveAudio()
    case 37:receiveListeners()
    case 19:receivePlayer();dirty()
    case 21:receiveCamera();dirty()
    case 22:receivePreview();dirty()
    case 25:receiveExtensions()
    case 26:receiveFront()
    case 28:receiveClipboard()
    case 35:receiveHistory()
    case 33:provideClipboard()
    case 34:clipboardAnswer()
    case 29:receiveOutsideWindows()
    case 30:receiveVariants()
    case 32:receiveScreen()
    case 31:receivePilot();dirty()
    case 27:commandReleased(a != 0)
    case 20:terminalReply(x,y);dirty()
    case 9:if !alerting {exitAfterSaving(leave)}
    case 7: overviewRelease(x,y);calculatorLift();captureRelease(x,y);pointerDown=false;liftTerminal(x,y);desktopDrop(x,y);finishFinderDrag(x,y);drag=nil;slide=nil;dividing="";resizing=nil;trackingText=false;previewLift();iconLift();soundLift();volumeLift();extensionLift();settlePointer()
    case 8:
        if let i=hitIndex(),!hits[i].window.isEmpty,questions[hits[i].window] != nil {return}
        guard !alerting && pending==nil && overlay != "firewallSheet" && overlay != "networkSheet" && overlay != "displayPreview" else {return}
        if overlay=="writing" || overlay=="aiSetup" || overlay=="routerSetup" || overlay=="frameColor" {return}
        if showingOverview {overlay="";dirty();return}
        if noticeContext(x,y) {dirty();return}
        if thumbContext(x,y) {dirty();return}
        contextClick(x,y)
    default: break
    }
}
func dialog(_ app:App) {
    hits.removeAll(keepingCapacity:true)
    gpu.rect(Box(0,0,width,height),0x000000,0,0.56)
    windowsDialog()
}
private var windowsDrawn=0
func draw() {
    settleLayer()
    drawBeneath(drawDesktop)
    drawLayer()
    activeFileSheet?.draw()
    sendPanes(since:windowsDrawn)
    gpu.flush(width,height)
}
private func drawDesktop() {
    // The window went away by itself, for example because the program in it ended.
    for id in questions.keys where !id.isEmpty && !stack.contains(id) && !stashed.contains(id) {questions[id]=nil}
    activityTick();gitTick();applicationTick();assistantTick();insightTick();extensionTick();frontTick();clipboardTick();outsideTick();outsideFrontTick();variantsTick();accessTick();reopenTick();networkTick();bluetoothTick();trafficTick();arrivalTick()
    documentTick();readConditions()
    collectStickies();keepDrafts()
    gpu.receiveImages()
    nativePrefs.check();checkCapture();stepFiles()
    dropAreas.removeAll(keepingCapacity:true)
    hits.removeAll(keepingCapacity:true)
    textAreas.removeAll(keepingCapacity:true);launcherAreas.removeAll(keepingCapacity:true);pictureAreas.removeAll(keepingCapacity:true);desktopAreas.removeAll(keepingCapacity:true);fileAreas.removeAll(keepingCapacity:true);dockItems.removeAll(keepingCapacity:true)
    gpu.background(width,height,overlay=="launcher")
    windowsDrawn=gpu.drawn
    if overlay=="launcher" { launchpad() }
    else {
        drawing=""
        button(full) { focus(""); clearInput(); startMarquee(finder:false) }
        systemNavigation();hardwareNavigation();mailNavigation();dnsNavigation(page=="settings" && pane=="vpn")
        if !showingOverview && (fullPage==nil || placingWidget) {desktopIcons();drawDesktopWidgets()}
        maxScroll=0
        if showingOverview {gpu.drawOverview()} else {gpu.drawWindows()}
        windowsDrawn=gpu.drawn
        dock()
        gpu.rememberDock()
        if stepBar() {topBar()}
        // The capture tools lie over the windows and the bar, under their own menus.
        drawCapture()
        if !showingOverview {tilePicker();dockChooser()}
        if !overlay.isEmpty {drawOverlay()}
        else if pending==nil && !alerting {notificationBanner()}
    }
    if overlay != "titleActions" {titleMenuItems=[]}
    if !message.isEmpty {
        let b=Box(width/2-249,39,498,36)
        button(b,{message=""})
        card(b,9,tile,stroke)
        gpu.text(message+"   ×",b.cx,b.cy,13,ink,center:true)
    }
    if let item=pending { dialog(item) }
    filePanel()
    drawFileDrag();drawSidebarDrag();drawIconDrag();drawCarriedWidget()
    alertView()
    leaveView()
}
for arg in CommandLine.arguments.dropFirst() {
    if arg.hasPrefix("document:") { docs.append(String(arg.dropFirst(9))); continue }
    let p=arg.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
    if p.count==3 { apps.append(App(p[0],p[1],p[2])) }
}
guard connect_desktop() != 0 else { exit(1) }
gpu.prepare()
if panelProcess {
    FinderSheet.start()
    while wait_for_events() != 0 {gpu.receiveImages();activeFileSheet?.draw();gpu.flush(width,height)}
    exit(0)
}
setup()
restoreDrafts()
applicationRequest("list")
windowsRequest("list")
receivePatchReview()
receiveArchUpdates()
receivePatchLog()
receiveExtensions()
while wait_for_events() != 0 { draw() }

endTerminals();collectStickies();keepDrafts(now:true);nativePrefs.finish();finishCapture()
