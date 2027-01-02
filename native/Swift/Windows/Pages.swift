// Opening, choosing, closing and leaving windows.
import PacificNativeKit
import FoundationEssentials
import Glibc

func clearInput() { query=""; cursor = -1; focusField=""; scroll=0; maxScroll=0; message=""; group="" }
func popup(_ name:String,_ x:Int=8,_ y:Int=30,trailing:Bool=false) {
    resetMenu()
    overlay=overlay==name ? "" : name
    if name=="spotlight" {spotlightScope(preferenceNumber("spotlightStart"))}
    monthDelta=0; menuX=x; menuY=y; menuTrailing=trailing
    if name=="spotlight" || name=="launcher" {clearInput()}
    dirty()
}
func focus(_ id:String) {
    recallPlacement(id)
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
let monitorProcess=CommandLine.arguments.dropFirst().first=="--activity-window"
func openPage(_ id:String) {
    if monitorProcess || (noteProcess && !isSticky(id) && id != "stickies") {return}
    if id=="activity",getenv("PACIFIC_SEPARATE_ACTIVITY") != nil,sendSetting("monitor","open;") {
        dismissOverlay();clearInput();return
    }
    // Finder means its last window, unless this very one is open.
    if id=="files",finderID != id,!stack.contains(id),!stashed.contains(id) {openPage(finderID);return}
    if id=="stickies" {openStickies();return}
    if id=="screenshot" {openCaptureBar();return}
    if id=="terminal" {if let front=frontTerminal {openPage(front)} else {newTerminal()};return}
    if id=="player" {refreshPlayer(rescan:true)}
    if stashed.contains(id) {
        overlay="";clearInput();focus(id);dirty();return
    }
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
    if id=="widgets" {cancelDesktopDrag();if !minimize {allWidgets()}}
    if id=="report" {lockPreferences()}
    let app=appID(id)       // unknown once the window is gone
    if !minimize && isSticky(id) {deleteSticky(id);return}
    if !minimize && id=="imagecapture" && !closeCamera() {return}
    if !minimize && id=="preview" {closePreview()}
    if !minimize && isTerminal(id) && !closeTerminal(id,{closePage(id)}) {return}
    if !minimize,let document=editors[id],!document.draft.save(document,closing:true) {
        openPage(id);return
    }
    if !minimize && id=="recorder" {closeRecorder()}
    if !minimize && id=="player" {closeMusicSearch();stopPlayer()}
    if !minimize && id=="github" {closeGitHub()}
    if !minimize && id=="uifix" {uiFix.stop()}
    if !minimize && id=="assistant" {closeAssistant()}
    if !minimize && id=="iconpreview" {endIconPreview()}
    if !minimize && isEditor(id) {
        editors[id]=nil
        editor=Editor()
    }
    if minimize && isFull(id) {beep();return}        // as on a Mac, it leaves the full screen first
    // Preview fits each document. Only explicit moves and resizes should persist across documents.
    if !minimize && id != "preview" {rememberPlacement(id,app)}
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
