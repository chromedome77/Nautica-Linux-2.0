import PacificNativeKit

var dockItems=[(Box,String)](),dockTarget="",dockHeight=0

/// Minimized windows have a picture of their own in the Dock, beside the Trash. The Dock knows them as "min:" and the window.
/// Notes come back together through their app, and windows put aside by Show Desktop or Stage Manager aren't minimized.
func isMinimized(_ id:String)->Bool {stashed.contains(id) && parkedDesktop(id)==nil && !staged.contains(id) && !isHidden(id) && !isSticky(id)}
func minimizedWindow(_ item:String)->String? {
    guard item.hasPrefix("min:") else {return nil}
    let id=String(item.dropFirst(4))
    return stashed.contains(id) ? id:nil
}
/// A click on an app in the Dock, as on a Mac: its windows come forward together, or its last minimized one when no other is
/// open. It never hides a window.
func activateWindow(_ id:String) {
    frontChosen();overlay="";clearInput();focus(id);dirty()
}
func bringForward(_ target:App) {
    let all=windowsOf(target.id)
    if !all.contains(where:{parkedDesktop($0)==nil}),let last=all.last {followWindow(last)}
    let ids=all.filter{parkedDesktop($0)==nil && !isMinimized($0)}
    guard !isSticky(all.last ?? ""),let front=stack.last(where:ids.contains) ?? ids.last ?? all.last else {select(target);return}
    if ids.count>1 {
        staged.subtract(ids)
        stashed.removeAll(where:ids.contains)
        stack=stack.filter{!ids.contains($0)}+ids.filter{$0 != front}
    }
    activateWindow(front);raisePanes(ids.isEmpty ? 1:ids.count)
}
/// The app's open windows at the top of its Dock menu, so that each can be found again.
func dockWindows()->[MenuItem] {
    let ids=isOutsideWindow(dockTarget) ? []:windowsOf(dockTarget)
    guard !ids.isEmpty else {return []}
    return ids.map{id in MenuItem(windowTitle(id)+(parkedDesktop(id).map{" (Desktop "+String($0)+")"} ?? (isMinimized(id) ? " (minimized)":"")),checked:id==page){activateWindow(id)}}+[.divider]
}
/// The menu of a Dock icon, grouped as on a Mac: windows, what the app offers, Options, and what ends or opens it.
func dockEntries()->[MenuItem] {
    if let path=dockFolderPath(dockTarget) {return dockFolderMenu(path)}
    let options=["Remove from Dock","Keep in Dock"],last=["Open","Show All Windows","Hide","Close Window","Quit"]
    let outside=outsideWindows.last{$0.owner==dockTarget}
    let rows=dockMenu().filter{outside==nil || $0 != "Close Window"},windows=dockWindows()
    var entries=windows
    if let outside {entries += windowItems(outside)+[.divider]}
    if dockTarget=="files" {
        entries += [MenuItem("Change Finder Icon…"){openIcons(for:.finder);openIconLibrary()},.divider]
    }
    func divide() {if let row=entries.last,row.title != "-" {entries.append(.divider)}}
    for item in commandMenu("dockItem",rows.filter{!options.contains($0) && !last.contains($0)}) {
        if item.title=="-" {divide()} else {entries.append(item)}
    }
    divide()
    let kept=commandMenu("dockItem",rows.filter(options.contains))
    if !kept.isEmpty {entries.append(MenuItem("Options",children:kept));divide()}
    // An app with windows is open already.
    entries += commandMenu("dockItem",last.filter{rows.contains($0) && ($0 != "Open" || windows.isEmpty && outside==nil)})
    while entries.last?.title=="-" {entries.removeLast()}
    return entries
}
/// The menu of the Dock itself, beside its icons.
func dockBarMenu()->[MenuItem] {
    if let full=outsideFull {return windowItems(full)+[.divider,MenuItem("Dock Settings…"){settingsPage("dock")}]}
    return [MenuItem(autoHide ? "Turn Hiding Off":"Turn Hiding On"){autoHide.toggle();dirty()},
     MenuItem(magnify ? "Turn Magnification Off":"Turn Magnification On"){magnify.toggle();dirty()},.divider,
     MenuItem("Position on Screen",children:DockEdge.allCases.map{edge in MenuItem(edge.rawValue,checked:edge==dockEdge){dockEdge=edge}}),
     MenuItem("Dock Settings…"){settingsPage("dock")}]
}
func dockMenu()->[String] {
    let id=dockTarget
    var rows=["Open"]
    if id.hasPrefix("min:") {return rows+["-","Close Window"]}
    if isOutsideWindow(id) {return rows+["-","Hide","Close Window","Quit"]}
    if id=="trash" {return rows+["-","Empty Trash…"]}
    if id=="stickies" {rows += ["New Note","-"]}
    if id=="terminal" {rows += ["New Window","-"]}
    if id=="files" {rows += ["New Finder Window","New Tab","-","Go to Folder…","Connect to Server…","-"]}
    if pins.contains(id) {
        if id != "files" && id != "launcher" {rows.append("Remove from Dock")}
    } else {rows.append("Keep in Dock")}
    if isException(id) && hasOutside(id) {rows+=["-","Hide","Close Window","Quit"]}
    if !windowsOf(id).isEmpty {rows+=["-","Show All Windows","Hide"]}
    if id != "files" && (!windowsOf(id).isEmpty || lingering.contains(id)) {rows+=["Quit"]}
    return rows
}
func dockAction(_ row:String) {
    let id=dockTarget
    guard dockMenu().contains(row) else {return}
    if row=="Close Window" && hasOutside(id) {closeOutside(id);return}
    if id.hasPrefix("min:") {
        if let window=minimizedWindow(id) {if row=="Open" {openPage(window)} else {closePage(window)}}
        return
    }
    switch row {
    case "Empty Trash…":emptyTrash()
    case "New Note":newSticky()
    case "New Window":newTerminal()
    case "Show All Windows":activateApp(id);showOverview("overviewApp")
    case "Hide":hideApp(id)
    case "Quit":quitApp(id)
    case "New Finder Window":newFinderWindow()
    case "New Tab":newTab(folder)
    case "Go to Folder…":folderPrompt()
    case "Connect to Server…":serverDialog()
    case "Open":
        if id=="trash" {navigate("Trash")}
        else {select(id=="launcher" ? launcher:app(id))}
    case "Keep in Dock":pins.append(id)
    case "Remove from Dock":pins.removeAll{$0==id};hear(.poof)
    case "Close Window":closePage(id)
    default:break
    }
}

func shortcut(_ key:Int32)->Bool {
    let shift=shift_pressed() != 0
    if page=="imagecapture" && pending==nil && cameraShortcut(key,shift) {return true}
    if iconShortcut(key,shift) {return true}
    if page=="activity" && pending==nil && activityShortcut(key,shift) {return true}
    // Screenshots work with a menu open too, as on a Mac. ⌃ with ⌘ puts the picture on the clipboard.
    let held=terminal_modifiers(),clipboard=held&4 != 0 && held&8 != 0
    if key==0xff61 {openCaptureBar();return true}
    if shift,let number=[35:3,51:3,36:4,52:4,37:5,53:5][key] {captureKey(number,clipboard:clipboard);return true}
    if overlay=="quick",key==99,!shift,quickCopy() {return true}
    if overlay=="quick" && key==105 && !shift {inspect(quickKey);return true}
    if page=="preview" && pending==nil && previewShortcut(key,shift) {return true}
    if pending==nil && calculatorShortcut(key,shift) {return true}
    guard overlay.isEmpty else {return false}
    if held&14==8 && ((0xff51...0xff54).contains(key) || key==0xff08 || key==0xffff) {
        if isEditor(page) {editor.key(key,0);return true}
        if let note=stickies[page] {note.key(key,0);return true}
    }
    if page=="pictures" && pending==nil && pictureShortcut(key,shift) {return true}
    if page=="uifix" && uiFix.shortcut(key) {return true}
    if page=="assistant" && assistantShortcut(key) {return true}
    if page=="recorder",recorderShortcut(key) {return true}
    if isSticky(page) {return stickyShortcut(key,shift)}
    if isEditor(page) {
        switch key {
        case 108 where editor.code:editor.goToLine()
        case 47 where editor.code:editor.comment()
        case 101 where editor.markdown != nil && editor.mode == .text:editor.showReader(!editor.reading)
        case 98,105,117:editor.format(key==98 ? 1:key==105 ? 2:4)
        case 100 where shift:editor.drawer.toggle()
        case 115:saveEditor(as:shift)
        case 110:editDocument()
        case 111:openEditorPanel()
        case 122:editor.edit(shift ? "Redo":"Undo")
        case 121:editor.edit("Redo")
        case 120:editor.edit("Cut")
        case 99:editor.edit("Copy")
        case 118:editor.edit(shift ? "Paste and Match Style":"Paste")
        case 97:editor.edit("Select All")
        case 102:editor.edit(held&2 != 0 || shift ? "Find and Replace…":"Find…")
        case 104 where held&4 != 0:editor.edit("Find and Replace…")
        case 103:editor.edit(shift ? "Find Previous":"Find Next")
        case 61,43:editor.edit("Larger")
        case 45:editor.edit("Smaller")
        case 48:editor.edit("Actual Size")
        default:return false
        }
    } else if isFinder(page) || page.isEmpty {
        let destination=page.isEmpty ? "Desktop":targetFolder
        let option=terminal_modifiers()&2 != 0
        switch key {
        case 116 where terminal_modifiers()&12==12:addToSidebar()
        case 116:newTab(folder)
        case 119:if isFinder(page) {if shift {closePage(page)} else {closeTab()}}
        case _ where fileShortcut(key,shift):break
        case 105:inspect(chosenItem.isEmpty ? (page.isEmpty ? "Desktop":folderKey(folder)):chosenItem)
        case 106:popup("options")
        case 110:if shift {newFolder(destination)} else if option {editDocument(in:destination)} else {newFinderWindow()}
        case 0xff54:openFiles(chosenKeys)
        case 111:if chosenKeys.isEmpty {navigate("Documents")} else {openFiles(chosenKeys)}
        case 49...52:setView(Int(key)-49)
        case 121:if canPreview(chosenItem) {quickLook(chosenItem)}
        case 114:if !isFinder(page) || !refreshPackage() {refreshNativeFiles()}
        default:return false
        }
    } else {return false}
    dirty()
    return true
}

func disabledAction(_ menu:String,_ row:String)->Bool {
    if menu=="sort" && ["Date Created","Date Added"].contains(row) {return true}
    if row=="App Store…" {return true}
    if let ending=Ending(row:row) {return !ending.possible}
    if row=="Lock Screen" {return !canLock}
    if row=="Empty Trash…" {return !trashFull}
    if menu=="dockItem" || menu=="item" || menu=="recent" {return false}
    if (page.isEmpty || isFull(page) && ["Minimize","Zoom"].contains(row)) && ["Minimize","Zoom","Close Window","Close"].contains(row) {return true}
    if row=="Close Tab" {return !isFinder(page) || tabs.tabs.count<2}
    if row=="Force Quit…" {return frontID=="files"}
    if row=="Bring All to Front" {return menuWindows().isEmpty}
    if menu=="Edit" {
        if !isText(page) || stickies[page]?.note.collapsed==true {return true}
        if editor.reading && ["Undo","Redo","Cut","Copy","Paste","Paste and Match Style"].contains(row) {return true}
        if let web=editor.webView {
            switch row {
            case "Copy":return !web.selected
            case "Select All":return !web.selectable
            case "Cut","Paste","Paste and Match Style","Find…":return true
            default:break
            }
        }
        switch row {
        case "Undo":return !editor.inputBuffer.canUndo
        case "Redo":return !editor.inputBuffer.canRedo
        case "Cut","Copy":return editor.inputBuffer.selection.isEmpty
        case "Select All":return editor.inputBuffer.chars.isEmpty
        case "Paste","Paste and Match Style":return pasteboard.isEmpty
        case "Find…":return isSticky(page)
        default:return false
        }
    }
    if row=="Recent Items" {return recentKeys.isEmpty}
    if row=="Add to Sidebar" {return sidebarCandidates().isEmpty}
    if row=="Open" {return chosenKeys.isEmpty}
    if row=="Rename" {return filePaths(chosenKeys).count != 1}
    if row=="Move to Trash",chosenKeys.contains(where:isOther) {return !canTrashShared(chosenKeys)}
    if row=="Move to Trash",chosenKeys.count==1,let i=imageID(chosenItem) {return artPlaces[i]==nil}
    if row=="Move to Trash",chosenKeys.count==1,chosenItem.hasPrefix("app:") {return !canRemoveApp(String(chosenItem.dropFirst(4)))}
    if row=="Duplicate" || row=="Move to Trash" {return !filePaths(chosenKeys).contains{!$0.hasPrefix("Trash/")}}
    if row=="Quick Look" {return !canPreview(chosenItem)}
    return false
}
