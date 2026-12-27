import PacificNativeKit
import Glibc

var itemInfo=[String:(size:String,date:String,bytes:Int,time:Int)]()
var indexByFolder=[String:[NativeItem]]()
/// How many items of a folder aren't in its list: names that Native can't use, and more than 1000.
var unshown=[String:Int]()
/// The files that Native has no view for, and their kind. They open in the person's usual program, in its own window.
private var foreign=[String:String]()
func isForeign(_ key:String)->Bool {foreign[key] != nil}
func foreignKind(_ key:String)->String? {foreign[key]}
func openForeign(_ key:String) {applicationRequest("file",String(key.dropFirst(6)))}
// MARK: Which app opens a file

/// Endings of files that Native could show, but that the person always wants in another app.
var outsideEndings:Set<String> {
    get {Set((prefs["openOutside"] ?? "").split(separator:"|").map(String.init))}
    set {prefs["openOutside"]=newValue.sorted().joined(separator:"|")}
}
func ending(_ key:String)->String {
    let name=NativeVolume.name(key)
    return name.lastIndex(of:".").map{name[name.index(after:$0)...].lowercased()} ?? ""
}
private func isFile(_ key:String)->Bool {(key.hasPrefix("local:") || isOtherFile(key)) && !isExtension(key)}
/// Whether opening this file leaves Native.
func goesOutside(_ key:String)->Bool {isFile(key) && (!canPreview(key) || hasAssociation(ending(key)) || outsideEndings.contains(ending(key)))}
private func openHere(_ key:String) {
    if NativeVolume.paper(key) {openPaper(key);return}
    if isOtherFile(key) {fetchOther(key,open:!on("quickText"))}
    else if NativeVolume.image(key) || on("quickText") {quickLook(key)}
    else {editDocument(key)}
}
/// “Open With” and “Always Open With”. Native's own view comes first where there is one.
func openWithItems(_ key:String)->[MenuItem] {
    guard isFile(key),!key.hasPrefix("local:Trash/") else {return []}
    let found=fileOpeners(key),path=String(key.dropFirst(6)),here=canPreview(key),out=goesOutside(key)
    func rows(_ always:Bool)->[MenuItem] {
        var rows=[MenuItem]()
        if here {
            rows=[MenuItem(NativeVolume.paper(key) ? "Document Viewer":NativeVolume.image(key) || on("quickText") ? "Quick Look":"TextEdit (Native)",checked:!out){
                if always {
                    let ext=ending(key)
                    if hasAssociation(ext) {applicationRequest("default","."+ext+"\treset")}
                    outsideEndings.remove(ext)
                    nativePrefs.changed()
                }
                openHere(key)
            }]
            if found?.isEmpty==false {rows.append(.divider)}
        }
        return rows+(found ?? []).map{app in
            MenuItem(app.name,checked:out && app.usual){
                applicationRequest(always ? "always":"with",app.id+"\t"+path)
            }
        }
    }
    return [("Open With",false),("Always Open With",true)].map{let r=rows($0.1);return MenuItem($0.0,enabled:!r.isEmpty,children:r)}
}
var emptyFolder:String {
    if OtherPlace.has(folder) {return otherNote(folder)}
    return unshown[folder].map{$0==1 ? "1 item here has a name that can’t be used":"\($0) items here have names that can’t be used"} ?? "No items"
}
var fileAreas=[(Box,String,String)]()        // with their window
var shownKeys=[String](),fileColumns=1
var fileGroup="None",fileSort="Name",contextFolder=""
var quickKey="",quickRows=[String](),quickScroll=0,quickMax=0
private var recentFileList=[String](),ownRecent=[(String,Int)]()
var recentKeys:[String] {on("hideRecents") ? []:otherMode=="off" ? recentFileList.filter{!$0.hasPrefix("snapshot:")}:recentFileList}
var localPhotos=[String:Int]()
var nextPhoto=120
func photoPath(_ key:String)->String {otherPicture(key) ?? String(key.dropFirst(6))}
var isLibrary:Bool {NativeVolume.roots.contains(String(folder.split(separator:"/").first ?? ""))}
var targetFolder:String {isLibrary && !folder.hasPrefix("Trash") ? folder:"Documents"}
func itemTitle(_ key:String)->String {
    if let i=imageID(key) {return artwork[i].title}
    if key.hasPrefix("app:") {return app(String(key.dropFirst(4))).name}
    if key.hasPrefix("snapshot:") {return String(key.dropFirst(9))}
    if key.hasPrefix("local:") || key.hasPrefix("group:") || isOther(key) {return NativeVolume.name(key)}
    return key
}
func canPreview(_ key:String)->Bool {
    if isFile(key) && NativeVolume.paper(key) {return foreignKind(key) != "Alias" && (itemInfo[key]?.bytes ?? 0)<=48<<20}
    if isOtherFile(key) {
        // As much as the host brings here: TEXT and PICTURE in variants_service.py.
        let bytes=itemInfo[key]?.bytes ?? 0
        return NativeVolume.image(key) ? bytes<=48<<20:NativeVolume.document(key) && bytes<=NativeVolume.limit
    }
    return imageID(key) != nil || (key.hasPrefix("local:") && !isForeign(key)) || key.hasPrefix("snapshot:")
}
func documentText(_ key:String)->String? {
    if isOtherFile(key) {return otherText(key)}
    if key.hasPrefix("local:") {return volume.load(String(key.dropFirst(6)))}
    if key.hasPrefix("snapshot:"),docs.contains(itemTitle(key)),let bytes=read_document(itemTitle(key)) {
        defer {free(bytes)}
        return String(validatingCString:bytes)
    }
    return nil
}
/// The words for the size and the time of an item.
func fileFacts(_ item:NativeItem)->(size:String,date:String,bytes:Int,time:Int) {
    var seconds=item.modified
    var local=tm(),stamp=[CChar](repeating:0,count:64)
    localtime_r(&seconds,&local)
    strftime(&stamp,stamp.count,"%b %-d, %Y at %-I:%M %p",&local)
    let size=item.directory ? "--":item.bytes<1024 ? "\(item.bytes) bytes":"\((item.bytes+512)/1024) KB"
    return (size,String(cString:stamp),item.bytes,item.modified)
}
func refreshNativeFiles() {
    let oldPhotos=localPhotos,oldInfo=itemInfo
    localPhotos=[:]
    var queue=NativeVolume.roots
    indexByFolder=[:];itemInfo=[:];unshown=[:];foreign=[:]
    var recent=[(String,Int)](),packages=[(path:String,mark:String)]()
    var index=0
    while index<queue.count && index<240 {
        let name=queue[index]
        index+=1
        let (rows,others)=volume.listing(name)
        indexByFolder[name]=rows
        if others>0 {unshown[name]=others}
        for item in rows {
            let path=name+"/"+item.name
            itemInfo[(item.directory ? "group:":"local:")+path]=fileFacts(item)
            if !item.shown {
                let key="local:"+path
                foreign[key]=item.link ? "Alias":otherKind(key)
                if !name.hasPrefix("Trash") {recent.append((key,item.modified))}
            }
            else if item.name.lowercased().hasSuffix(".pax") {packages.append((path,"\(item.bytes) \(item.modified)"))}
            else if item.directory {queue.append(path)}
            else if NativeVolume.image(item.name) {
                let k="local:"+path
                if let index=oldPhotos[k],oldInfo[k]?.bytes==item.bytes && oldInfo[k]?.time==item.modified {localPhotos[k]=index}
                else {localPhotos[k]=nextPhoto;nextPhoto+=1}
            }
            else if !name.hasPrefix("Trash") {recent.append(("local:"+path,item.modified))}
        }
    }
    mergeOther()
    extensionFiles(packages)
    trashFull=volume.trashCount>0
    leaveMissingFolder()
    ownRecent=recent;mergeRecents()
}
/// The copies from the start of the session only stand in for the files themselves while those can't be reached.
func mergeRecents() {
    recentFileList=(ownRecent+otherRecent).sorted{$0.1>$1.1}.map{$0.0}+(otherShown ? []:docs.map{"snapshot:"+$0})
}
func localItems(_ folder:String)->[(String,String)] {
    let entries=indexByFolder[folder] ?? []
    return entries.map{item in
        ((item.directory ? "group:":"local:")+folder+"/"+item.name,item.directory ? "folder":"file")
    }
}
func contents(_ folder:String)->[(String,String)] {
    if OtherPlace.has(folder) {return otherItems(folder)}
    var items=localItems(folder)
    switch folder {
    case "home":items=homeFolders
    case "Recents":items=recentKeys.map{($0,"file")}
    case "Documents" where otherMode != "off" && !otherShown:items+=docs.map{("snapshot:"+$0,"file")}
    case "Pictures":items+=homeItems(folder)+[("Wallpapers","pictures-folder")]
    case _ where OtherPlace.folders.contains(folder):items+=homeItems(folder)
    case "Applications":items=[("group:"+outsideFolder,"folder"),("group:"+utilityFolder,"folder")]+apps.filter{!isTool($0.id) && !opensOutside($0.id)}.map{("app:"+$0.id,$0.icon)}
    case utilityFolder:items=apps.filter{isTool($0.id) && !opensOutside($0.id)}.map{("app:"+$0.id,$0.icon)}
    case outsideFolder:items=apps.filter{opensOutside($0.id)}.map{("app:"+$0.id,$0.icon)}
    case "Computer":items=[("home","folder")]+(otherShown ? [(OtherPlace.name,"about")]:[])
    case "Wallpapers":items=artwork.indices.map{("photo:"+String($0),"pictures")}
    default:break
    }
    if folder.hasPrefix("Search ") {
        let term=folder.dropFirst(7).lowercased()
        items=recentFileList.filter{itemTitle($0).lowercased().contains(term)}.map{($0,"file")}
        items+=artwork.indices.filter{artwork[$0].title.lowercased().contains(term)}.map{("photo:"+String($0),"pictures")}
    }
    if folder.hasPrefix("Tag ") {
        items=itemTags.filter{$0.value.names.contains(String(folder.dropFirst(4)))}.map{($0.key,canPreview($0.key) ? "file":"folder")}
    }
    return items
}
func finderItems()->[(String,String)] {
    var items=contents(folder)
    if focusField=="files" && !query.isEmpty {
        // A search in Pacific-Hybrid looks through the folder that is open.
        let term=query.lowercased()
        items=OtherPlace.has(folder) ? items.filter{itemTitle($0.0).lowercased().contains(term)}:contents("Search "+query)
    }
    if fileSort=="Size" {items.sort{(itemInfo[$0.0]?.bytes ?? 0)>(itemInfo[$1.0]?.bytes ?? 0)}}
    if fileSort=="Date Modified" {items.sort{(itemInfo[$0.0]?.time ?? 0)>(itemInfo[$1.0]?.time ?? 0)}}
    if fileSort=="Kind" || fileSort=="Application" {items.sort{fileKind($0)<fileKind($1)}}
    if fileSort=="Date Last Opened" {items.sort{(lastOpened[$0.0] ?? 0)>(lastOpened[$1.0] ?? 0)}}
    if fileSort=="Tags" {items.sort{(itemTags[$0.0]?.tint ?? "")<(itemTags[$1.0]?.tint ?? "")}}
    if fileGroup=="Kind" || fileGroup=="Application" {items.sort{fileKind($0)<fileKind($1)}}
    if fileGroup=="Tags" {items.sort{(itemTags[$0.0]?.tint ?? "")<(itemTags[$1.0]?.tint ?? "")}}
    if fileSort=="Name" && folder != "Recents" {items.sort{itemTitle($0.0).lowercased()<itemTitle($1.0).lowercased()}}
    return items
}
func enterFolder(_ key:String) {
    guard !key.isEmpty else {return}
    if let manager=prefs["folderManager"] {
        let path=key.hasPrefix("group:") ? String(key.dropFirst(6)):key
        if (key.hasPrefix("group:") && indexByFolder[path] != nil && !path.hasPrefix("Trash"))
            || NativeVolume.roots.dropLast().contains(key) || (OtherPlace.has(key) && key != OtherPlace.name && key != otherApplications) {
            applicationRequest("folder",manager+"\t"+path);return
        }
    }
    if isOtherFile(key) {if goesOutside(key) {openForeign(key)} else {openHere(key)};return}
    if !isOther(key) {lastOpened[key]=time(nil)}
    if isExtension(key) {openExtension(String(key.dropFirst(6)));return}
    if key.hasPrefix("local:"),playerAccepts(String(key.dropFirst(6))),!hasAssociation(ending(key)),!outsideEndings.contains(ending(key)) {
        playInPlayer(String(key.dropFirst(6)));return
    }
    if goesOutside(key) {openForeign(key);return}
    if localPhotos[key] != nil || imageID(key) != nil || (canPreview(key) && (on("quickText") || NativeVolume.paper(key))) {quickLook(key);return}
    if key.hasPrefix("app:") {
        if let view=apps.first(where:{$0.id==String(key.dropFirst(4))}) { select(view) }
    } else if key.hasPrefix("group:") {navigate(String(key.dropFirst(6)))}
    else if canPreview(key) {editDocument(key)}
    else if desktopFolders.contains(key) && !homeFolders.contains(where:{$0.0==key}) {
        if otherShown {navigate(OtherPlace.path("Desktop/"+key))} else {complain("This folder is in Pacific-Hybrid. Its files aren’t shared.")}
    } else {navigate(key)}
}
/// Several documents open together. Of several folders, each gets a tab.
func openFiles(_ keys:[String]) {
    if keys.count<2 {enterFolder(keys.first ?? "");return}
    for key in keys.prefix(12) {
        if key.hasPrefix("group:") {newTab(String(key.dropFirst(6)))}
        else if OtherPlace.has(key) {newTab(key)}
        else if isFile(key) && !goesOutside(key) {openHere(key)}
        else if key.hasPrefix("app:") {enterFolder(key)}
    }
    // One request at a time goes to the host.
    let rest=keys.filter(goesOutside)
    if let key=rest.first {openForeign(key)}
    if rest.count>1 {complain("Files for other programs open one at a time.")}
}
func fileAction(_ label:String,_ key:String) {
    if label=="Get Info" {inspect(key);return}
    if label=="Edit Tags…" || label=="Customize Folder…" {popup("tags",menuX,menuY);return}
    if label=="Open" {openFiles(targets(key));return}
    if label=="Quick Look" {quickLook(key);return}
    // Several that are chosen together are all meant.
    if label=="Copy" {copyFiles(filePaths(targets(key))+otherPaths(targets(key)));return}
    let paths=filePaths(targets(key))
    guard !paths.isEmpty else {
        if !targets(key).isEmpty {complain("This item belongs to the system or to Hybrid. It can’t be changed here.")}
        return
    }
    switch label {
    case "Rename":beginRename(fileKey(paths[0]))
    case "Duplicate":duplicateFiles(paths)
    case "Cut":copyFiles(paths,cut:true)
    case "Put Back":putBack(paths)
    case "Delete Immediately…":eraseFiles(paths)
    case "Move to Trash":trashFiles(paths)
    case "Move to Documents","Move to Desktop":transfer(paths,to:String(label.dropFirst(8)),move:true)
    default:break
    }
}
func quickLook(_ key:String) {
    if NativeVolume.paper(key) && canPreview(key) {openPaper(key);return}
    if isOtherFile(key),otherText(key)==nil,otherPicture(key)==nil {fetchOther(key,open:false);return}
    if htmlName(key) {editDocument(key);return}
    if overlay != "quick" {quickWhole=true}
    if localPhotos[key] != nil || imageID(key) != nil {quickKey=key;overlay="quick";dirty();return}
    guard let text=documentText(key) else {complain("No text preview available.");return}
    quickKey=key;quickScroll=0;quickRows=[]
    let columns=max(18,(min(width-40,680)-60)/10)
    for part in text.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}) {
        var span=part[...]
        repeat {
            quickRows.append(String(span.prefix(columns)))
            span=span.dropFirst(columns)
        } while !span.isEmpty
    }
    overlay="quick";dirty()
}
private var opensInPreview:Bool { !isOtherFile(quickKey) && quickKey.hasPrefix("local:") && localPhotos[quickKey] != nil}
func openPreviewItem() {
    overlay=""
    if localPhotos[quickKey] != nil {editImage(quickKey,.edit);return}
    if let i=imageID(quickKey) {pickedPhoto=i;album=artwork[i].group;openPage("pictures")}
    else {editDocument(quickKey)}
}
/// How far the Quick Look panel was dragged from the middle of the screen. It stays there for the next file.
private var quickShift=(x:0,y:0),quickWhole=false
/// The panel's frame. Its bar always stays within reach, also after the screen has become smaller.
func quickFrame(_ w:Int,_ h:Int)->Box {
    let x=(width-w)/2,y=(height-h)/2,reach=160,bar=DiminutiveTitleBar.height
    // Opened anew, it is all on the screen, wherever it was pushed before.
    if quickWhole {
        quickWhole=false
        quickShift=(max(-x,min(x,quickShift.x)),max(min(0,Metric.barHeight-y),min(y,quickShift.y)))
    }
    return Box(max(reach-w,min(width-reach,x+quickShift.x)),max(min(y,Metric.barHeight),min(height-bar,y+quickShift.y)),w,h)
}
/// Keep the whole panel as the reference even when only the title can drag.
func quickGrab(_ b:Box) {
    button(compactFrames ? b.child(0,0,b.w,DiminutiveTitleBar.height):b){
        let x0=pointerX-b.x,y0=pointerY-b.y
        slide={_ in
            quickShift=(pointerX-x0-(width-b.w)/2,pointerY-y0-(height-b.h)/2)
            let held=quickFrame(b.w,b.h)
            quickShift=(held.x-(width-b.w)/2,held.y-(height-b.h)/2)
        }
    }
}
func quickView() {
    let image=imageID(quickKey) ?? localPhotos[quickKey]
    let b=image==nil ? quickFrame(min(width-40,680),min(height-68,510)):quickFrame(min(width-62,920),min(height-78,656))
    let label=image==nil ? "Open in TextEdit":opensInPreview ? "Edit Image":localPhotos[quickKey] != nil ? "Edit a Copy":"Open in Pictures"
    titleShadow(b,DiminutiveTitleBar.corner)
    if let image,borderless {
        gpu.paint(b,colors.pane,DiminutiveTitleBar.corner)
        gpu.fullPreview(image,b,path:photoPath(quickKey),corner:DiminutiveTitleBar.corner)
        if !showViewerControls(b) {return}
    }
    quickGrab(b)
    var tools=[TitleTool]()
    if image != nil && localPhotos[quickKey] != nil {
        tools.append(TitleTool("pk-fine-look-turn","Rotate Left"){_ in editImage(quickKey,.rotate)})
        tools.append(TitleTool("pk-fine-look-edit","Adjust Image"){_ in editImage(quickKey,.edit)})
    }
    if compactFrames {
        if image != nil {tools.append(TitleTool("pk-screen","Borderless",selected:borderless){_ in toggleBorderless()})}
        tools.append(TitleTool("pk-fine-look-share","Share"){r in titlePopup(r,[
            MenuItem("Email…"){shareFile(quickKey,itemTitle(quickKey))},.divider,
            MenuItem("Copy Name"){pasteboard=itemTitle(quickKey)},
            MenuItem("Copy Path",enabled:quickKey.hasPrefix("local:")){pasteboard=photoPath(quickKey)}])})
        tools.append(TitleTool("pk-ring-info","Get Info"){_ in inspect(quickKey)})
    }
    if let theme=titleTheme,borderless,image != nil {
        WindowHeader(title:itemTitle(quickKey),tools:tools.reversed(),action:(label,openPreviewItem)).draw(b,theme,id:nil,close:{overlay=""})
        return
    }
    let body=DiminutiveTitleBar.draw(b,itemTitle(quickKey),close:{overlay=""},tools:tools,action:(label,openPreviewItem),background:colors.pane)
    if let image {
        gpu.fullPreview(image,body,path:photoPath(quickKey),corner:DiminutiveTitleBar.inner)
        return
    }
    let text=body.inset(18),count=max(1,text.h/21)
    quickMax=max(0,quickRows.count-count)
    quickScroll=min(quickScroll,quickMax)
    for (i,row) in quickRows.dropFirst(quickScroll).prefix(count).enumerated() {
        gpu.text(row,text.x,text.y+10+i*21,14,ink,limit:text.w)
    }
}
