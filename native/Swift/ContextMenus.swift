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
    return [MenuItem("New Folder","⇧⌘N",enabled:writable){newFolder(place)},
            MenuItem("New Document",enabled:writable,children:[MenuItem("Plain Text","⌘N"){editDocument(in:place)}])]
}
func pasteDocument(_ place:String) {
    guard writableFolder(place),!pasteboard.isEmpty else {return}
    let text=pasteboard
    showPrompt("Paste Text","Pacific-Native  ›  "+place,"Save","Pasted Text"){name in
        let next=name.lowercased().hasSuffix(".txt") ? name:name+".txt"
        guard NativeVolume.valid(name),NativeVolume.valid(next),volume.save(text,at:place+"/"+next) else {return "Choose a valid, unused name."}
        refreshNativeFiles();selectedItem="local:"+place+"/"+next
        return nil
    }
}
private func pasteItem(_ place:String)->MenuItem {
    MenuItem("Paste","⌘V",enabled:writableFolder(place) && !pasteboard.isEmpty){pasteDocument(place)}
}
private func openIn(_ place:String)->[MenuItem] {
    [MenuItem("Finder"){navigate(place)},MenuItem("New Tab"){newTab(place)}]
}
func desktopMenu()->[MenuItem] {
    var items=creationItems("Desktop")
    items += [pasteItem("Desktop"),.divider,MenuItem("Get Info","⌘I"){inspect("Desktop")},
              MenuItem("Change Wallpaper…"){settingsPage("wallpaper")},.divider]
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
              .divider,MenuItem("Open Desktop In",children:openIn("Desktop")),.divider,
              MenuItem("Desktop & Dock Settings…"){settingsPage("dock")},MenuItem("Display Settings…"){settingsPage("displays")}]
    return items
}
private func favoriteItem(_ path:String)->MenuItem {
    let exists=favoriteFolders.contains(path)
    let allowed=path.contains("/") && indexByFolder[path] != nil && !path.contains("|") && !path.hasPrefix("Trash")
    return MenuItem(exists ? "Remove from Favorites":"Add to Favorites",enabled:exists || (allowed && favoriteFolders.count<24)){
        if exists {favoriteFolders.removeAll{$0==path}} else {favoriteFolders.append(path)}
    }
}
func fileMenu(_ key:String,_ place:String)->[MenuItem] {
    if key.isEmpty {
        var rows:[MenuItem]=[favoriteItem(place),.divider]
        rows+=creationItems(place)
        rows += [.divider,MenuItem("Get Info","⌘I"){inspect(folderKey(place))},pasteItem(place),.divider,
                 MenuItem("View",children:commandMenu("viewMode",["as Icons","as List","as Columns","as Gallery"])),
                 MenuItem("Sort By",children:commandMenu("sort",sortFields)),MenuItem("Show View Options","⌘J"){popup("options")},
                 .divider,MenuItem("Open In",children:openIn(place))]
        return rows
    }
    func operation(_ label:String,_ hint:String="")->MenuItem {MenuItem(label,hint){fileAction(label,key)}}
    let local=key.hasPrefix("local:") || key.hasPrefix("group:")
    let path=local ? String(key.dropFirst(6)):key
    let directory=isFolderItem(key)
    let navigable=directory && (local || !desktopFolders.contains(key) || homeFolders.contains(where:{$0.0==key}))
    var rows=[operation("Open","⌘O")]
    if navigable {rows.append(MenuItem("Open in New Tab"){newTab(path)})}
    if local && !path.hasPrefix("Trash/") {rows += [.divider,operation("Move to Trash","⌘⌫")]}
    rows += [.divider,operation("Get Info","⌘I")]
    if local {
        rows.append(operation("Rename…"))
        if !directory && !NativeVolume.image(path) && !path.hasPrefix("Trash/") {rows.append(operation("Duplicate","⌘D"))}
        if !path.hasPrefix("Desktop/") {rows.append(operation("Move to Desktop"))}
        if NativeVolume.parent(path) != "Documents" {rows.append(operation("Move to Documents"))}
    }
    if canPreview(key) {rows.append(operation("Quick Look","⌘Y"))}
    rows += [.divider,MenuItem("Copy Name"){pasteboard=itemTitle(key)}]
    if local {rows.append(MenuItem("Copy as Pathname"){pasteboard=path})}
    rows += [.divider,.tags,operation(directory ? "Customize Folder…":"Edit Tags…")]
    if navigable {
        rows.append(.divider)
        if local {rows.append(favoriteItem(path))}
        rows.append(MenuItem("Open In",children:openIn(path)))
    }
    return rows
}
func contextClick(_ x:Int,_ y:Int) {
    guard y>=Metric.barHeight && (overlay.isEmpty || overlay==currentMenuName) else {return}
    pointerX=x;pointerY=y
    func show(_ name:String) {overlay="";popup(name,x+1,y+1)}
    if let item=dockItems.last(where:{$0.0.has(x,y)}) {
        dockTarget=item.1;show("dockItem");return
    }
    if let id=stack.reversed().first(where:{windowBox($0)?.has(x,y)==true}),let frame=windowBox(id) {
        if id != page {focus(id);clearInput()}
        if id=="files" {
            if y<frame.y+Metric.titleUnified {show("tools");return}
            selectedItem=fileAreas.last(where:{$0.0.has(x,y)})?.1 ?? ""
            contextFolder=folder;show("item")
        } else if isEditor(id) {show("contextEdit")}
        else {overlay="";dirty()}
        return
    }
    focus("")
    selectedItem=desktopAreas.last(where:{$0.0.has(x,y)})?.1 ?? ""
    contextFolder="Desktop";show(selectedItem.isEmpty ? "desktop":"item")
}
