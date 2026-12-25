import PacificNativeKit

var dockItems=[(Box,String)](),dockTarget="",dockHeight=0

/// The window that a Dock icon stands for: the front one of apps that have several.
private func dockWindow(_ id:String)->String {(id=="textedit" ? frontEditor:id=="terminal" ? frontTerminal:nil) ?? id}
func windowsOf(_ app:String)->[String] {(stashed+stack).filter{appID($0)==app}}
/// Minimized windows have a picture of their own in the Dock, beside the Trash. The Dock knows them as "min:" and the window.
/// Notes come back together through their app, and windows put aside by Show Desktop or Stage Manager aren't minimized.
func isMinimized(_ id:String)->Bool {stashed.contains(id) && !isAside(id) && !isSticky(id)}
func minimizedWindow(_ item:String)->String? {
    guard item.hasPrefix("min:") else {return nil}
    let id=String(item.dropFirst(4))
    return stashed.contains(id) ? id:nil
}
/// A click on an app in the Dock, as on a Mac: its windows come forward together, or its last minimized one when no other is
/// open. It never hides a window.
func bringForward(_ target:App) {
    let all=windowsOf(target.id),ids=all.filter{!isMinimized($0)}
    guard !isSticky(all.last ?? ""),let front=stack.last(where:ids.contains) ?? ids.last ?? all.last else {select(target);return}
    if ids.count>1 {
        for id in ids where id != front {forgetAside(id);staged.removeAll{$0==id}}
        stashed.removeAll(where:ids.contains)
        stack=stack.filter{!ids.contains($0)}+ids.filter{$0 != front}
    }
    frontChosen();openPage(front);raisePanes(ids.isEmpty ? 1:ids.count)
}
/// The app's open windows at the top of its Dock menu, so that each can be found again.
func dockWindows()->[MenuItem] {
    let ids=isOutsideWindow(dockTarget) ? []:windowsOf(dockTarget)
    guard !ids.isEmpty else {return []}
    return ids.map{id in MenuItem(windowTitle(id)+(isMinimized(id) ? " (minimized)":""),checked:id==page){openPage(id)}}+[.divider]
}
/// The menu of a Dock icon, grouped as on a Mac: windows, what the app offers, Options, and what ends or opens it.
func dockEntries()->[MenuItem] {
    let options=["Remove from Dock","Keep in Dock","Move Left","Move Right"],rows=dockMenu(),windows=dockWindows()
    var entries=windows
    func divide() {if let last=entries.last,last.title != "-" {entries.append(.divider)}}
    let own=rows.filter{!options.contains($0) && !["Open","Minimize","Close Window"].contains($0)}
    for item in commandMenu("dockItem",own) {if item.title=="-" {divide()} else {entries.append(item)}}
    divide()
    let kept=commandMenu("dockItem",rows.filter(options.contains))
    if !kept.isEmpty {entries.append(MenuItem("Options",children:kept));divide()}
    if windows.count>1 {
        let app=dockTarget
        entries.append(MenuItem("Show All Windows"){bringForward(PacificNative.app(app));showOverview("overviewApp")})
    }
    // An app with windows is open already.
    entries += commandMenu("dockItem",rows.filter{["Minimize","Close Window"].contains($0) || ($0=="Open" && windows.isEmpty)})
    while entries.last?.title=="-" {entries.removeLast()}
    return entries
}
/// The menu of the Dock itself, beside its icons.
func dockBarMenu()->[MenuItem] {
    [MenuItem(autoHide ? "Turn Hiding Off":"Turn Hiding On"){autoHide.toggle();dirty()},
     MenuItem(magnify ? "Turn Magnification Off":"Turn Magnification On"){magnify.toggle();dirty()},.divider,
     MenuItem("Dock Settings…"){settingsPage("dock")}]
}
func dockMenu()->[String] {
    let id=dockTarget
    var rows=["Open"]
    if id.hasPrefix("min:") {return rows+["-","Close Window"]}
    if isOutsideWindow(id) {return rows+["-","Close Window"]}
    if id=="downloads" {return ["Open in Finder","-","Fan","Grid","List"]}
    if id=="trash" {return rows+["-","Empty Trash…"]}
    if id=="stickies" {rows += ["New Note","-"]}
    if id=="terminal" {rows += ["New Window","-"]}
    if id=="files" {rows += ["New Tab","-","Go to Folder…","Connect to Server…","-"]}
    if let index=pins.firstIndex(of:id) {
        if id != "files" && id != "launcher" {rows.append("Remove from Dock")}
        if index>0 {rows.append("Move Left")}
        if index+1<pins.count {rows.append("Move Right")}
    } else {rows.append("Keep in Dock")}
    let window=dockWindow(id)
    if stack.contains(window) {rows+=["-","Minimize","Close Window"]}
    else if stashed.contains(window) {rows+=["-","Close Window"]}
    if isException(id) && hasOutside(id) {rows+=["-","Close Window"]}
    if id=="stickies" && (stack+stashed).contains(where:isSticky) {rows+=["-","Hide","Quit"]}
    return rows
}
func dockAction(_ row:String) {
    let id=dockTarget
    guard dockMenu().contains(row) else {return}
    if row=="Close Window" && closeOutside(id) {return}
    if id.hasPrefix("min:") {
        if let window=minimizedWindow(id) {if row=="Open" {openPage(window)} else {closePage(window)}}
        return
    }
    switch row {
    case "Open in Finder":navigate("Downloads")
    case "Empty Trash…":emptyTrash()
    case "New Note":newSticky()
    case "New Window":newTerminal()
    case "Hide":hideStickies()
    case "Quit":quitStickies()
    case "New Tab":newTab(folder)
    case "Go to Folder…":folderPrompt()
    case "Connect to Server…":serverDialog()
    case "Fan","Grid","List":stackStyle=StackStyle(rawValue:row) ?? .grid
    case "Open":
        if id=="downloads" || id=="trash" {navigate(id=="downloads" ? "Downloads":"Trash")}
        else {select(id=="launcher" ? launcher:app(id))}
    case "Keep in Dock":pins.append(id)
    case "Remove from Dock":pins.removeAll{$0==id};hear(.poof)
    case "Move Left","Move Right":
        if let i=pins.firstIndex(of:id) {pins.swapAt(i,i+(row=="Move Left" ? -1:1))}
    case "Minimize","Close Window":closePage(dockWindow(id),row=="Minimize")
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
    if page=="preview" && pending==nil && previewShortcut(key,shift) {return true}
    guard overlay.isEmpty else {return false}
    if page=="assistant" && (key==118 || key==99 || key==110) {assistantShortcut(key);return true}
    if isSticky(page) {return stickyShortcut(key,shift)}
    if isEditor(page) {
        switch key {
        case 98,105,117:editor.format(key==98 ? 1:key==105 ? 2:4)
        case 115:saveEditor(as:shift)
        case 110:editDocument()
        case 111:navigate("Documents")
        case 122:editor.edit(shift ? "Redo":"Undo")
        case 121:editor.edit("Redo")
        case 120:editor.edit("Cut")
        case 99:editor.edit("Copy")
        case 118:editor.edit("Paste")
        case 97:editor.edit("Select All")
        case 102:editor.edit("Find…")
        case 61,43:editor.edit("Larger")
        case 45:editor.edit("Smaller")
        case 48:editor.edit("Actual Size")
        default:return false
        }
    } else if page=="files" || page.isEmpty {
        let destination=page.isEmpty ? "Desktop":targetFolder
        switch key {
        case 116:newTab(folder)
        case 119:if page=="files" {closeTab()}
        case 107:serverDialog()
        case _ where fileShortcut(key,shift):break
        case 105:inspect(chosenItem.isEmpty ? (page.isEmpty ? "Desktop":folderKey(folder)):chosenItem)
        case 106:popup("options")
        case 103:folderPrompt()
        case 91:folderStep(-1)
        case 93:folderStep(1)
        case 0xff52:navigate(ancestors().dropLast().last ?? "home")
        case 110:if shift {newFolder(destination)} else {editDocument(in:destination)}
        case 111:if chosenKeys.isEmpty {navigate("Documents")} else {openFiles(chosenKeys)}
        case 49...52:setView(Int(key)-49)
        case 121:if canPreview(chosenItem) {quickLook(chosenItem)}
        case 114:refreshNativeFiles()
        default:return false
        }
    } else {return false}
    dirty()
    return true
}

func disabledAction(_ menu:String,_ row:String)->Bool {
    if menu=="sort" && ["Date Created","Date Added"].contains(row) {return true}
    if ["App Store…","Sleep","Restart…","Shut Down…"].contains(row) {return true}
    if row=="Lock Screen" {return !canLock}
    if row=="Empty Trash…" {return !trashFull}
    if menu=="dockItem" || menu=="item" || menu=="recent" {return false}
    if page.isEmpty && ["Minimize","Zoom","Close Window","Hide","Force Quit…"].contains(row) {return true}
    if menu=="Edit" {
        if !isText(page) || stickies[page]?.note.collapsed==true {return true}
        switch row {
        case "Undo":return !editor.buffer.canUndo
        case "Redo":return !editor.buffer.canRedo
        case "Cut","Copy":return editor.buffer.selection.isEmpty
        case "Select All":return editor.buffer.chars.isEmpty
        case "Paste":return pasteboard.isEmpty
        case "Find…":return isSticky(page)
        default:return false
        }
    }
    if row=="Recent Items" {return recentKeys.isEmpty}
    if row=="Open" {return chosenKeys.isEmpty}
    if row=="Rename…" {return filePaths(chosenKeys).count != 1}
    if row=="Duplicate" || row=="Move to Trash" {return !filePaths(chosenKeys).contains{!$0.hasPrefix("Trash/")}}
    if row=="Quick Look" {return !canPreview(chosenItem)}
    return false
}
