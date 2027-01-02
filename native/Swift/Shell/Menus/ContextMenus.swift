import PacificNativeKit

let desktopSortFields=["Name","Kind","Date Modified","Size"]
var desktopSort:String {prefs["desktop_sort"] ?? "Name"}
func desktopItems()->[(String,String)] {
    var items=contents("Desktop")
    items.sort { a,b in
        if on("desktop_folders_first") && (a.1=="folder") != (b.1=="folder") {return a.1=="folder"}
        if desktopSort=="Kind" && fileKind(a) != fileKind(b) {return fileKind(a)<fileKind(b)}
        if desktopSort=="Size" || desktopSort=="Date Modified" {
            let left=itemInfo[a.0],right=itemInfo[b.0]
            let x=desktopSort=="Size" ? left?.bytes:left?.time
            let y=desktopSort=="Size" ? right?.bytes:right?.time
            if (x ?? 0) != (y ?? 0) {return (x ?? 0)>(y ?? 0)}
        }
        return itemTitle(a.0).lowercased()<itemTitle(b.0).lowercased()
    }
    return items
}
func writableFolder(_ place:String)->Bool {
    indexByFolder[place] != nil && !place.hasPrefix("Trash")
}
private func creationItems(_ place:String)->[MenuItem] {
    let writable=writableFolder(place)
    return [MenuItem("New Folder","⇧⌘N",enabled:writable || (place=="home" && otherShown && otherMode=="write")){newFolder(place)},
            MenuItem("New Document",enabled:writable,children:[MenuItem("Markdown","⌥⌘N"){editDocument(in:place)},MenuItem("Plain Text"){editDocument(in:place,plain:true)}])]
}
func pasteDocument(_ place:String) {
    guard writableFolder(place),!pasteboard.isEmpty else {return}
    let board=Pasteboard.general,revision=board.changeCount,text=pasteboard
    board.loadStyles(for:text){styles in
        guard board.changeCount==revision,writableFolder(place) else {return}
        let rich=styles?.contains{$0 != 0}==true
        let body=rich ? RichText.encode(TextBuffer(text,styles:styles ?? [])):text
        let name=volume.unused("Pasted Text"+(rich ? ".html":".txt"),in:place)
        guard volume.save(body,at:place+"/"+name) else {complain("This text is too large for a document, or can’t be saved here.");return}
        newFile(place+"/"+name,"Paste")
    }
}
private func pasteItem(_ place:String)->MenuItem {
    MenuItem(pasteTitle,"⌘V",enabled:writableFolder(place) && (!fileClip.paths.isEmpty || canPasteMedia || !pasteboard.isEmpty)){pasteFiles(place)}
}
private func openIn(_ place:String)->[MenuItem] {
    [MenuItem("Finder"){navigate(place)},MenuItem("New Window"){newFinderWindow(place)},MenuItem("New Tab"){newTab(place)}]
}
/// A Terminal window that begins in this folder.
func terminalFolder(_ path:String)->Bool {
    OtherPlace.has(path) ? otherShown && otherMode=="write" && OtherPlace.terminalFolder(path) && !isOtherFile(otherKey(path)):writableFolder(path)
}
func terminalItem(_ place:String)->MenuItem {
    // Finder's Home is a virtual location. The default shell already starts in the account home.
    let home=place=="home"
    return MenuItem("Open in Terminal",enabled:home || terminalFolder(place)){newTerminal(at:home ? "":place)}
}
func desktopMenu()->[MenuItem] {
    var items=creationItems("Desktop")
    items += [pasteItem("Desktop"),.divider,MenuItem("Get Info","⌘I"){inspect("Desktop")},
              MenuItem("Change Wallpaper…"){settingsPage("wallpaper")},MenuItem("Widget Gallery…"){showGallery()},.divider]
    let visible=prefs["desktop_icons"] != "0"
    if visible {
        var sorts=desktopSortFields.map { key in MenuItem(key,checked:key==desktopSort){prefs["desktop_sort"]=key} }
        sorts += [.divider,MenuItem("Keep Folders on Top",checked:on("desktop_folders_first")){prefs["desktop_folders_first"]=on("desktop_folders_first") ? "0":"1"}]
        let sizes=[("Small",48),("Medium",64),("Large",80),("Extra Large",96)].map { name,size in
            MenuItem(name,checked:size==(Int(prefs["desktop_icon_size"] ?? "") ?? 64)){prefs["desktop_icon_size"]=String(size)}
        }
        items += [MenuItem("Sort By",children:sorts),MenuItem("Icon Size",children:sizes)]
    }
    items += [MenuItem("Show Desktop Items",checked:visible){prefs["desktop_icons"]=visible ? "0":"1"},
              .divider,terminalItem("Desktop"),MenuItem("Open Desktop In",children:openIn("Desktop")),.divider,
              MenuItem("Desktop & Dock Settings…"){settingsPage("dock")},MenuItem("Display Settings…"){settingsPage("displays")}]
    return items
}
func fileMenu(_ key:String,_ place:String)->[MenuItem] {
    if isOther(key) || (OtherPlace.has(place) && (key.isEmpty || key.hasPrefix("app:"))) {return otherMenu(key,place)}
    if key.isEmpty {
        var rows:[MenuItem]=place=="Trash" ? [MenuItem("Empty Trash…","⇧⌘⌫",enabled:trashFull){emptyTrash()},.divider]:[sidebarItem(place),.divider]
        if canDock(place) {rows.insert(dockFolderItem(place),at:1)}
        let terminal=terminalItem(place)
        if terminal.enabled {rows.insert(terminal,at:0)}
        rows+=creationItems(place)
        rows += [.divider,MenuItem("Get Info","⌘I"){inspect(folderKey(place))},pasteItem(place),.divider,
                 MenuItem("View",children:commandMenu("viewMode",["as Icons","as List","as Columns","as Gallery"])),
                 MenuItem("Sort By",children:commandMenu("sort",sortFields)),MenuItem("Show View Options","⌘J"){popup("options")},
                 .divider,MenuItem("Open In",children:openIn(place))]
        return rows
    }
    func operation(_ label:String,_ hint:String="")->MenuItem {MenuItem(label,hint){fileAction(label,key)}}
    if packageMember(key) {
        var items=[operation("Get Info","⌘I"),.divider,MenuItem("Copy Name"){pasteboard=itemTitle(key)}]
        if canPreview(key) {items.insert(operation("Quick Look","⌘Y"),at:0)}
        if isFolderItem(key) {items.insert(operation("Open","⌘O"),at:0)}
        return items
    }
    let local=key.hasPrefix("local:") || key.hasPrefix("group:")
    let path=local ? String(key.dropFirst(6)):key
    let directory=isFolderItem(key)
    let navigable=directory && (local || !desktopFolders.contains(key) || homeFolders.contains(where:{$0.0==key}))
    let several=targets(key)
    if several.count>1 {return severalMenu(key,several)}
    if local && path.hasPrefix("Trash/") {
        var rows=[MenuItem("Put Back",enabled:trashOrigins[String(path.dropFirst(6))] != nil){fileAction("Put Back",key)},operation("Delete Immediately…","⌘⌫"),.divider]
        if canPreview(key) {rows.append(operation("Quick Look","⌘Y"))}
        if directory {rows.append(operation("Open","⌘O"))}
        return rows+[operation("Get Info","⌘I"),operation("Copy","⌘C"),.divider,MenuItem("Empty Trash…","⇧⌘⌫"){emptyTrash()}]
    }
    var rows=[operation("Open","⌘O")]+openWithItems(key)
    if let show=packageMenuItem(key) {rows.append(show)}
    if navigable {
        rows.append(MenuItem("Open in New Tab"){newTab(path)})
        let terminal=terminalItem(path)
        if terminal.enabled {rows.append(terminal)}
    }
    if local && !path.hasPrefix("Trash/") {rows += [.divider,operation("Move to Trash","⌘⌫")]}
    if let i=imageID(key),artPlaces[i] != nil {rows += [.divider,operation("Move to Trash","⌘⌫")]}
    if key.hasPrefix("app:"),let item=removalItem(String(key.dropFirst(4))) {rows += [.divider,item]}
    rows += [.divider,operation("Get Info","⌘I")]
    if local {
        rows.append(operation("Rename","F2"))
        rows.append(operation("Duplicate","⌘D"))
        if !path.hasPrefix("Desktop/") {rows.append(operation("Move to Desktop"))}
        if NativeVolume.parent(path) != "Documents" {rows.append(operation("Move to Documents"))}
    }
    if key.hasPrefix("app:") {
        let own=ownAppItems(String(key.dropFirst(4)))
        if !own.isEmpty {rows += [.divider]+own}
    }
    if canPreview(key) {rows.append(operation("Quick Look","⌘Y"))}
    if local && canBeLogo(path) {rows.append(MenuItem("Use as Logo"){useAsLogo(path)})}
    if local {rows += [.divider,operation("Cut","⌘X"),operation("Copy","⌘C")]}
    rows+=mailItems(filePaths([key])+otherPaths([key]))
    rows += [.divider,MenuItem("Copy Name"){pasteboard=itemTitle(key)}]
    if local {rows.append(MenuItem("Copy as Pathname"){pasteboard=path})}
    rows += tagMenu(several)
    if navigable {
        rows.append(.divider)
        rows.append(sidebarItem(path))
        if canDock(path) {rows.append(dockFolderItem(path))}
        rows.append(MenuItem("Open In",children:openIn(path)))
    }
    return rows
}
/// The menu for several items at once.
private func severalMenu(_ key:String,_ keys:[String])->[MenuItem] {
    let paths=filePaths(keys),local = !paths.isEmpty
    func operation(_ label:String,_ hint:String="")->MenuItem {MenuItem(label,hint,enabled:local){fileAction(label,key)}}
    if local && paths.allSatisfy({$0.hasPrefix("Trash/")}) {
        return [operation("Put Back"),operation("Delete Immediately…","⌘⌫"),.divider,operation("Copy","⌘C"),.divider,MenuItem("Empty Trash…","⇧⌘⌫"){emptyTrash()}]
    }
    var rows:[MenuItem]=[MenuItem("Open \(keys.count) Items","⌘O"){openFiles(keys)},.divider,operation("Move to Trash","⌘⌫"),.divider,operation("Duplicate","⌘D")]
    for place in ["Desktop","Documents"] where !paths.allSatisfy({NativeVolume.parent($0)==place}) {rows.append(operation("Move to "+place))}
    rows += [.divider,operation("Cut","⌘X"),MenuItem("Copy","⌘C",enabled:!copyPaths(keys).isEmpty){copyFiles(copyPaths(keys))},MenuItem("Copy Names"){pasteboard=keys.map(itemTitle).joined(separator:"\n")}]+mailItems(paths+otherPaths(keys))+tagMenu(keys)
    return rows
}
func contextClick(_ x:Int,_ y:Int) {
    if overlay=="quick" {quickContext(x,y);return}
    if y<Metric.barHeight {showBarContext(x,y);return}
    guard overlay.isEmpty || overlay==currentMenuName else {return}
    pointerX=x;pointerY=y;endRename()
    func show(_ name:String) {overlay="";popup(name,x+1,y+1)}
    // Several chosen items stay chosen when the click is on one of them.
    func contextChoose(_ areas:[(Box,String)]) {
        let key=areas.last(where:{$0.0.has(x,y)})?.1 ?? ""
        if key.isEmpty || !chosenKeys.contains(key) {selectedItem=key} else {choose(fileSelection,lead:key)}
    }
    if let item=dockItems.last(where:{$0.0.has(x,y)}) {
        dockTarget=item.1;show("dockItem");return
    }
    if dockBox.has(x,y) {show("dockBar");return}
    if let id=shownStack.reversed().first(where:{windowBox($0)?.has(x,y)==true}),let frame=windowBox(id) {
        if id != page {clearInput();focus(id)}
        if compactFrames && y<frame.y+DiminutiveTitleBar.height {
            titlePopup(Box(x,y,1,1),[MenuItem("Customize Title Bars…"){customizeTitles(id)},MenuItem("Appearance…"){settingsPage("appearance")}])
            return
        }
        if isFinder(id) {
            if !compactFrames && y<frame.y+Metric.titleUnified {show("tools");return}
            if x<clientWindow(id,frame).x+finderWidth {show(sidebarContext(x,y));return}
            contextChoose(fileAreas.filter{$0.2==id}.map{($0.0,$0.1)})
            contextFolder=folder;show("item")
        } else if isEditor(id) {editor.findBar?.context(x,y);show("contextEdit")}
        else if isSticky(id) {show("sticky")}
        else if id=="imagecapture" && cameraContext(x,y) {show("cameraItem")}
        else if id=="activity",let menu=activityContext(x,y) {show(menu)}
        else if id=="player" {playerContext(x,y)}
        else if let menu=windowContext(id,x,y) {show(menu)}
        else {overlay="";dirty()}
        return
    }
    focus("")
    contextChoose(desktopAreas)
    contextFolder="Desktop";show(selectedItem.isEmpty ? "desktop":"item")
}
