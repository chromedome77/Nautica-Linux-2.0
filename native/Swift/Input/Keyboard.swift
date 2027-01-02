// A key without ⌘. Whatever lies on top gets it first.
import PacificNativeKit
import FoundationEssentials
import Glibc

func keyPress(_ a:Int32,_ b:Int32) {
    if leavingNow {return}
    if a==0xff1b && stopAppTest() {return}
    if captureKeyPress(a) || dockChooserKey(a) || titleKey(a) {return}
    // Print Screen opens the capture bar, for keyboards without ⌘.
    if a==0xff61 && pending==nil && !alerting {openCaptureBar();return}
    if a==0xff1b && (cancelTerminalTabDrag() || cancelDesktopDrag() || cancelIconDrag() || cancelFileDrag()) {return}
    if let item=pending,asksItself(item.id) {
        if a==0xff1b {pending=nil;dirty()}
        return
    }
    if controlKey(a) {return}
    if overlayKey(a,b) {return}
    if quickLookKey(a,b) {return}
    if page=="care" && pending==nil && !alerting && overlay.isEmpty && careKey(a) {return}
    if pageKey(a,b) {return}
    if a==0xff1b {
        if page=="settings" && overlay.isEmpty && viewingDisk {leaveDisk();return}
        if page=="settings" && overlay.isEmpty && viewingAppPermissions {leaveAppPermissions()}
        else if overlay.isEmpty && ["files","activity","terminalFind","traffic","accessFilter","networkanalysis"].contains(focusField) {focusField="";query="";scroll=0;dirty()}
        else {back()}
        return
    }
    if pending != nil {return}
    if page=="pictures" && overlay.isEmpty && a==0xff0d,let i=pickedPhoto {choosePaper(i);return}
    let search=overlay=="launcher" || overlay=="spotlight"
    if !search && itemKey(a,b) {return}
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
/// Choosing files in Finder and on the desktop.
private func itemKey(_ a:Int32,_ b:Int32)->Bool {
    if !searchTyping && overlay.isEmpty && frontID=="files" {
        if a==0xffbf && terminal_modifiers()==0 {
            if chosenKeys.count==1 {beginRename(chosenKeys[0])}
            return true
        }
        if isFinder(page) && b>32 && b != 127 && terminal_modifiers()&2==0 {
            if focusField != "files" {findInFinder()} else {resultFocus=false}
        }
    }
    if !searchTyping && overlay.isEmpty && isFinder(page) {
        if a==32 && canPreview(chosenItem) {quickLook(chosenItem);return true}
        if (0xff51...0xff54).contains(a) && !shownKeys.isEmpty {
            let delta=a==0xff51 ? -1:a==0xff53 ? 1:a==0xff52 ? -fileColumns:fileColumns
            let old=shownKeys.firstIndex(of:selectedItem),extend=shift_pressed() != 0 && old != nil
            let next=max(0,min(shownKeys.count-1,old.map{$0+delta} ?? 0))
            if extend {extendSelection(to:shownKeys[next])} else {selectedItem=shownKeys[next]}
            revealFinderRow(next)
            dirty();return true
        }
    }
    if focusField.isEmpty && overlay.isEmpty && page.isEmpty {
        if a==32 && canPreview(chosenItem) {quickLook(chosenItem);return true}
        if (0xff51...0xff54).contains(a) && !desktopRows.isEmpty {
            // The columns begin at the right.
            let delta=a==0xff51 ? desktopPerColumn:a==0xff53 ? -desktopPerColumn:a==0xff52 ? -1:1
            let old=desktopRows.firstIndex(of:selectedItem),next=max(0,min(desktopRows.count-1,old.map{$0+delta} ?? 0))
            if shift_pressed() != 0 && old != nil {extendSelection(to:desktopRows[next])} else {selectedItem=desktopRows[next]}
            dirty();return true
        }
    }
    return false
}
/// A name being edited, an open menu, or the app in front.
private func pageKey(_ a:Int32,_ b:Int32)->Bool {
    if renameKey(a,b,false) {return true}
    if overviewKey(a) {return true}
    if calculatorKey(a,b) {return true}
    if activityKey(a) {return true}
    if (overlay=="cameraPeek" || (page=="imagecapture" && pending==nil)) && cameraKey(a) {return true}
    if (overlay=="previewOpen" || (page=="preview" && pending==nil)) && previewKey(a) {return true}
    if overlay=="downloads" {stackKey(a);return true}
    if desktopPickerKey(a) || menuKey(a) {return true}
    if !overlay.isEmpty && overlay != "spotlight" && overlay != "launcher" {
        if a==0xff1b {dismissOverlay()}
        return true
    }
    if overlay.isEmpty && pending==nil && isTerminal(page) && focusField != "terminalFind" {terminalKey(a,b);return true}
    if overlay.isEmpty && pending==nil && page=="player" && playerKey(a,b) {return true}
    if overlay.isEmpty && pending==nil && page=="github" {gitKey(a);return true}
    if overlay.isEmpty && pending==nil && page=="aifigure" {currentFigure?.key(a);return true}
    if overlay.isEmpty && pending==nil && page=="aibrief" {reportKey(a);return true}
    if overlay.isEmpty && pending==nil && page==HydraReader.id {HydraReader.key(a);return true}
    if overlay.isEmpty && pending==nil && page=="uifix" {uiFix.key(a,b);return true}
    if overlay.isEmpty && pending==nil && page=="assistant" {assistantKey(a,b);return true}
    if overlay.isEmpty && pending==nil && isEditor(page) {editor.key(a,b);return true}
    if overlay.isEmpty && pending==nil,let note=stickies[page] {note.key(a,b);return true}
    if page=="iconpreview" && overlay.isEmpty && pending==nil && iconPreviewKey(a,b) {return true}
    if page=="widgets" && overlay.isEmpty && pending==nil && widgetKey(a) {return true}
    if settingsSearchKey(a) {return true}
    return false
}
/// What lies over the windows takes the key first.
private func overlayKey(_ a:Int32,_ b:Int32)->Bool {
    if overlay=="terminalProfiles" {terminalProfilesKey(a,b,false);return true}
    if overlay=="frameColor" {frameColorKey(a,b,false);return true}
    if overlay=="routerSetup" {routerKey(a,b,false);return true}
    if overlay=="aiSetup" {if a==0xff1b {cancelAISetup()};return true}
    if overlay=="writing" {suggestion?.key(a,b);return true}
    if overlay=="displayPreview" {if a==0xff1b {endDisplayPreview(false)};return true}
    if overlay=="firewallSheet" {firewallKey(a,b,false);return true}
    if overlay=="networkSheet" {networkKey(a,b,false);return true}
    if overlay=="server" {serverKey(a,b,false);return true}
    if overlay=="clipboard" {clipboardKey(a);return true}
    if overlay=="spotlight" && spotlightKey(a) {return true}
    if asking && overlay.isEmpty {questionKey(a,b);return true}
    if overlay=="iconLibrary" {iconLibraryKey(a,b);return true}
    return false
}
/// Quick Look: another item, scrolling, open and close.
private func quickLookKey(_ a:Int32,_ b:Int32)->Bool {
    if overlay=="quick" {
        if quickTable?.key(a,b)==true {return true}
        if a==0xff0d {openPreviewItem()}
        else if a==0xff51 || a==0xff53 {
            stepQuickLook(a==0xff51 ? -1:1)
        }
        else if let reader=quickMarkdown,a != 32 && a != 0xff1b {reader.key(a)}
        else if a==0xff52 || a==0xff54 {quickScroll=min(quickMax,max(0,quickScroll+(a==0xff54 ? 1:-1)))}
        else if a==32 || a==0xff1b {overlay=""}
        dirty();return true
    }
    return false
}
