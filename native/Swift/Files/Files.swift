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
var documentOpeners=[String:String]()
func openForeign(_ key:String) {
    let path=String(key.dropFirst(6))
    if let choice=documentOpeners[key],choice != "builtin" {applicationRequest("with",choice+"\t"+path)}
    else {applicationRequest("file",path)}
}
// MARK: Which app opens a file

/// Endings of files that Native could show, but that the person always wants in another app.
var outsideEndings:Set<String> {
    get {prefs["openOutside"].map{Set($0.split(separator:"|").map(String.init))} ?? DefaultApp.endings("browser")}
    set {prefs["openOutside"]=newValue.sorted().joined(separator:"|")}
}
func ending(_ key:String)->String {
    let name=NativeVolume.name(key)
    return name.lastIndex(of:".").map{name[name.index(after:$0)...].lowercased()} ?? ""
}
func isPictureFile(_ path:String)->Bool {NativeVolume.image(path) || ["webp","avif"].contains(ending(path))}
private func isFile(_ key:String)->Bool {(key.hasPrefix("local:") || isOtherFile(key)) && !isExtension(key)}
func sonyRaw(_ key:String)->Bool {
    isFile(key) && ending(key)=="arw" && foreignKind(key) != "Alias" && !key.hasPrefix("local:Trash/")
}
func playsHere(_ key:String)->Bool {isFile(key) && foreignKind(key) != "Alias" && playerAccepts(String(key.dropFirst(6)))}
func previewPhoto(_ key:String)->Bool {
    key.hasPrefix("local:") && !key.hasPrefix("local:Trash/") && foreignKind(key) != "Alias" &&
    LaunchServices.standard.handler(key)=="local.pacific.Preview" && itemInfo[key] != nil
}
func opensHere(_ key:String)->Bool {canPreview(key) || playsHere(key)}
func goesOutside(_ key:String)->Bool {
    guard isFile(key) else {return false}
    if NativeVolume.previewOnly(key) && !DelimitedTable.extensions.contains(ending(key)) && canPreview(key) {return false}
    if let id=documentOpeners[key] {return id != "builtin" || !opensHere(key)}
    return !opensHere(key) || hasAssociation(ending(key)) || outsideEndings.contains(ending(key))
}
private func nativeViewer(_ key:String)->String {
    if playsHere(key) {return "Player"}
    if NativeVolume.paper(key) {return "Document Viewer"}
    if previewPhoto(key) {return "Preview"}
    return NativeVolume.image(key) || sonyRaw(key) || NativeVolume.previewOnly(key) || on("quickText") ? "Quick Look":"TextEdit"
}
private func openHere(_ key:String) {
    if playsHere(key) {playInPlayer(String(key.dropFirst(6)));return}
    if NativeVolume.paper(key) {openPaper(key);return}
    if previewPhoto(key) {previewFile(String(key.dropFirst(6)));return}
    if NativeVolume.previewOnly(key) {quickLook(key)}
    else if isOtherFile(key) {fetchOther(key,open:!on("quickText"))}
    else if NativeVolume.image(key) || on("quickText") {quickLook(key)}
    else {editDocument(key)}
}

struct FileOpener {
    let id:String,name:String,usual:Bool
}
func fileChoices(_ key:String)->[FileOpener] {
    guard isFile(key),!key.hasPrefix("local:Trash/") else {return []}
    let outside=goesOutside(key)
    var rows=opensHere(key) ? [FileOpener(id:"",name:nativeViewer(key),usual:!outside)]:[]
    for app in fileOpeners(key) ?? [] {
        let name=rows.contains(where:{$0.name==app.name}) ? app.name+" (Hybrid)":app.name
        rows.append(FileOpener(id:app.id,name:name,usual:outside && (documentOpeners[key].map{$0==app.id} ?? app.usual)))
    }
    if let n=rows.firstIndex(where:{$0.usual}),n>0 {rows.insert(rows.remove(at:n),at:0)}
    return rows
}
func chooseDocumentViewer(_ key:String,_ id:String) {
    documentOpeners[key]=id.isEmpty ? "builtin":id
    nativePrefs.changed()
}
func setDefaultViewer(_ key:String,_ id:String) {
    guard let ext=DefaultApp.fileExtension(ending(key)),!applicationBusy else {return}
    documentOpeners[key]=nil
    nativePrefs.changed()
    if !id.isEmpty {applicationRequest("default","."+ext+"\t"+id);return}
    if hasAssociation(ext) {applicationRequest("default","."+ext+"\treset")}
    outsideEndings.remove(ext)
    nativePrefs.changed()
}
func confirmDefaultViewer(_ key:String,_ selected:FileOpener) {
    guard let ext=DefaultApp.fileExtension(ending(key)) else {return}
    ask("Change all ."+ext+" documents?","They will open with "+selected.name+". You can change this again in Get Info.",["Continue","Cancel"]) { result,_ in
        if result==0 {setDefaultViewer(key,selected.id)}
    }
}
func openWithItems(_ key:String)->[MenuItem] {
    guard isFile(key),!key.hasPrefix("local:Trash/") else {return []}
    let apps=fileChoices(key)
    return [("Open With",false),("Always Open With",true)].map { title,always in
        var rows=[MenuItem]()
        for app in apps {
            if rows.count==1 && apps[0].usual {rows.append(.divider)}
            let saved=documentOpeners[key]==(app.id.isEmpty ? "builtin":app.id)
            rows.append(MenuItem(app.name+(app.usual ? " (default)":""),checked:always && saved) {
                if always {chooseDocumentViewer(key,app.id)}
                if app.id.isEmpty {
                    openHere(key)
                } else {applicationRequest("with",app.id+"\t"+String(key.dropFirst(6)))}
            })
        }
        if always,documentOpeners[key] != nil,let selected=apps.first(where:{$0.usual}),
           let ext=DefaultApp.fileExtension(ending(key)),!NativeVolume.previewOnly(key) || DelimitedTable.extensions.contains(ext) {
            rows += [.divider,MenuItem("Change All ."+ext+" Files…",enabled:!applicationBusy){confirmDefaultViewer(key,selected)}]
        }
        return MenuItem(title,enabled:!rows.isEmpty,children:rows)
    }
}
var emptyFolder:String {
    if OtherPlace.has(folder) {return otherNote(folder)}
    return unshown[folder].map{$0==1 ? "1 item here has a name that can’t be used":"\($0) items here have names that can’t be used"} ?? "No items"
}
var fileAreas=[(Box,String,String)]()        // with their window
var shownKeys=[String](),fileColumns=1
var fileGroup="None",fileSort="Name",contextFolder=""
private var ownRecent=[(String,Int)]()
private var documents=FileNameIndex([],title:itemTitle)
private var copies:[String] {otherMode=="off" || otherShown ? []:docs.map{"snapshot:"+$0}}
var recentKeys:[String] {
    guard !on("hideRecents") else {return []}
    let fallback=copies
    return fallback.isEmpty ? documents.keys:documents.keys+fallback
}
func matchingDocuments(_ term:String,limit:Int=Int.max)->[String] {
    var keys=documents.matches(term,limit:limit)
    if keys.count<limit {
        keys+=copies.lazy.filter{term.isEmpty || itemTitle($0).lowercased().contains(term)}.prefix(limit-keys.count)
    }
    return keys
}
private var photoNames:FileNameIndex?
var localPhotos=[String:Int]() {didSet {photoNames=nil}}
func matchingPictures(_ term:String,limit:Int)->[String] {
    guard limit>0 && !term.isEmpty else {return []}
    if photoNames==nil {photoNames=FileNameIndex(localPhotos.keys.filter{!$0.hasPrefix("local:Trash/")}.sorted(),title:itemTitle)}
    return photoNames?.matches(term,limit:limit) ?? []
}
var nextPhoto=120
func photoPath(_ key:String)->String {otherPicture(key) ?? String(key.dropFirst(6))}
var isLibrary:Bool {NativeVolume.inOpt(folder) || NativeVolume.roots.contains(String(folder.split(separator:"/").first ?? ""))}
var targetFolder:String {
    if folder=="home" && otherShown || OtherPlace.has(folder) {return folder}
    return isLibrary && !folder.hasPrefix("Trash") ? folder:"Documents"
}
func itemTitle(_ key:String)->String {
    if packageMember(key) {return NativeVolume.name(key)}
    if let i=imageID(key) {return artwork[i].title}
    if key.hasPrefix("app:") {return app(String(key.dropFirst(4))).name}
    if key.hasPrefix("snapshot:") {return String(key.dropFirst(9))}
    if key.hasPrefix("local:") || key.hasPrefix("group:") || isOther(key) {return NativeVolume.name(key)}
    return key
}
func canPreview(_ key:String)->Bool {
    if packageMember(key) {return packagePreview(key) != nil}
    if previewPhoto(key) || sonyRaw(key) {return true}
    if isFile(key) && NativeVolume.paper(key) {return foreignKind(key) != "Alias" && (itemInfo[key]?.bytes ?? 0)<=48<<20}
    if isOtherFile(key) {
        // As much as the host brings here: TEXT and PICTURE in variants_service.py.
        let bytes=itemInfo[key]?.bytes ?? 0
        return NativeVolume.image(key) ? bytes<=48<<20:(NativeVolume.document(key) || NativeVolume.previewOnly(key)) && bytes<=NativeVolume.limit
    }
    return imageID(key) != nil || (key.hasPrefix("local:") && !isForeign(key)) || key.hasPrefix("snapshot:")
}
func documentText(_ key:String)->String? {
    if packageMember(key) {return packagePreview(key)}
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
    return fileFacts(item.directory,item.bytes,item.modified)
}
func fileFacts(_ folder:Bool,_ bytes:Int,_ modified:Int)->(size:String,date:String,bytes:Int,time:Int) {
    var seconds=modified
    var local=tm(),stamp=[CChar](repeating:0,count:64)
    localtime_r(&seconds,&local)
    strftime(&stamp,stamp.count,"%b %-d, %Y at %-I:%M %p",&local)
    let size=folder ? "—":FileSize.text(bytes)
    return (size,String(cString:stamp),bytes,modified)
}
func refreshNativeFiles() {
    let oldPhotos=localPhotos,oldInfo=itemInfo
    localPhotos=[:]
    var queue=NativeVolume.roots
    indexByFolder=[:];itemInfo=itemInfo.filter{packageMember($0.key)};unshown=[:];foreign=[:]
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
    // Opt contains bundle resources. Index only the displayed level, never flood Recents with them.
    if volume.isFolder(NativeVolume.opt) {
        indexByFolder[NativeVolume.opt]=volume.list(NativeVolume.opt)
    }
    mergeOther()
    extensionFiles(packages)
    trashFull=volume.trashCount>0
    leaveMissingFolder()
    ownRecent=recent;mergeRecents()
}
/// The copies from the start of the session only stand in for the files themselves while those can't be reached.
func mergeRecents() {
    documents=FileNameIndex((ownRecent+otherRecent).sorted{$0.1>$1.1}.map{$0.0},title:itemTitle)
}
func localItems(_ folder:String)->[(String,String)] {
    if NativeVolume.inOpt(folder),indexByFolder[folder]==nil {
        indexByFolder[folder]=volume.list(folder)
    }
    let entries=indexByFolder[folder] ?? []
    return entries.map{item in
        ((item.directory ? "group:":"local:")+folder+"/"+item.name,item.directory ? "folder":"file")
    }
}
func applicationFolder(_ id:String)->String {
    if isDeveloperApp(id) {return developerFolder}
    if isTool(id) {return utilityFolder}
    return opensOutside(id) && id != "citrix" ? outsideFolder:"Applications"
}
func contents(_ folder:String)->[(String,String)] {
    if let items=packageContents(folder) {return items}
    if OtherPlace.has(folder) {return otherItems(folder)}
    var items=localItems(folder)
    switch folder {
    case "home":items=homeFolders+accountFolders
    case "Recents":items=recentKeys.map{($0,"file")}
    case "Documents" where !otherShown:items+=copies.map{($0,"file")}
    case "Pictures":items+=homeItems(folder)+[("Wallpapers","pictures-folder")]
    case _ where OtherPlace.folders.contains(folder):items+=homeItems(folder)
    case "Applications",developerFolder,utilityFolder,outsideFolder:
        items=apps.filter{applicationFolder($0.id)==folder}.map{("app:"+$0.id,$0.icon)}
        if folder=="Applications" {
            items=[("group:"+developerFolder,"folder"),("group:"+outsideFolder,"folder"),("group:"+utilityFolder,"folder")]+items
            if indexByFolder[NativeVolume.opt] != nil {items.append(("group:"+NativeVolume.opt,"folder"))}
        }
        if folder==utilityFolder,itemInfo["local:"+crashReportFile] != nil {items.append(("local:"+crashReportFile,"file"))}
    case "Computer":items=[("home","folder")]+(otherShown ? [(OtherPlace.name,"about")]:[])
    case "Wallpapers":items=shownArt.map{("photo:"+String($0),"pictures")}
    default:break
    }
    if folder.hasPrefix("Search ") {
        let term=folder.dropFirst(7).lowercased()
        items=matchingDocuments(term).map{($0,"file")}
        items+=shownArt.filter{artwork[$0].title.lowercased().contains(term)}.map{("photo:"+String($0),"pictures")}
    }
    if folder.hasPrefix("Tag ") {
        let color=String(folder.dropFirst(4))
        items=itemTags.filter{$0.value.names.contains(color) && canTag($0.key)}.map{($0.key,canPreview($0.key) ? "file":"folder")}
    }
    return items
}
func finderContents(_ place:String)->[(String,String)] {
    let items=contents(place)
    return fileSort=="Kind" ? sortedByKind(items,title:itemTitle,isFolder:isFolderItem):items
}
func finderItems()->[(String,String)] {
    let searching=focusField=="files" && !query.isEmpty
    let shared=OtherPlace.has(folder)
    var items=finderContents(searching && !shared ? "Search "+query:folder)
    if searching && shared {
        let term=query.lowercased()
        items=items.filter{itemTitle($0.0).lowercased().contains(term)}
    }
    if fileSort=="Size" {items.sort{(itemInfo[$0.0]?.bytes ?? 0)>(itemInfo[$1.0]?.bytes ?? 0)}}
    if fileSort=="Date Modified" {items.sort{(itemInfo[$0.0]?.time ?? 0)>(itemInfo[$1.0]?.time ?? 0)}}
    if fileSort=="Application" {items.sort{fileKind($0)<fileKind($1)}}
    if fileSort=="Date Last Opened" {items.sort{(lastOpened[$0.0] ?? 0)>(lastOpened[$1.0] ?? 0)}}
    if fileSort=="Tags" {items.sort{(itemTags[$0.0]?.tint ?? "")<(itemTags[$1.0]?.tint ?? "")}}
    if (fileGroup=="Kind" && fileSort != "Kind") || fileGroup=="Application" {items.sort{fileKind($0)<fileKind($1)}}
    if fileGroup=="Tags" {items.sort{(itemTags[$0.0]?.tint ?? "")<(itemTags[$1.0]?.tint ?? "")}}
    if fileSort=="Name" && folder != "Recents" {items=sortedByTitle(items,itemTitle)}
    return items
}
func enterFolder(_ key:String) {
    if packageMember(key) {openPackageMember(key);return}
    guard !key.isEmpty else {return}
    if folder==utilityFolder && key=="local:"+crashReportFile {showCrashReports();return}
    if let manager=prefs["folderManager"],!OtherPlace.has(key) || otherMode=="write" {
        let path=key.hasPrefix("group:") ? String(key.dropFirst(6)):key
        if (key.hasPrefix("group:") && indexByFolder[path] != nil && !path.hasPrefix("Trash"))
            || NativeVolume.roots.dropLast().contains(key) || (OtherPlace.has(key) && key != OtherPlace.name && key != otherApplications) {
            applicationRequest("folder",manager+"\t"+path);return
        }
    }
    if !isOther(key) {lastOpened[key]=time(nil)}
    if isExtension(key) {openExtension(String(key.dropFirst(6)));return}
    if goesOutside(key) {openForeign(key);return}
    if isFile(key) {openHere(key);return}
    if localPhotos[key] != nil || imageID(key) != nil || (canPreview(key) && (on("quickText") || NativeVolume.paper(key) || NativeVolume.previewOnly(key))) {quickLook(key);return}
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
    if label=="Open" {openFiles(targets(key));return}
    if label=="Quick Look" {quickLook(key);return}
    // Several that are chosen together are all meant.
    if label=="Rename" && canRenameAccount(key) {beginRename(key);return}
    if label=="Copy" {copyFiles(copyPaths(targets(key)));return}
    let keys=targets(key)
    if label=="Move to Trash" && keys.contains(where:isOther) {
        guard canTrashShared(keys) else {complain("Choose writable shared items separately from Native items.");return}
        trashShared(otherPaths(keys));return
    }
    if label=="Move to Trash",keys.count==1,let i=imageID(keys[0]) {trashPicture(i);return}
    if label=="Move to Trash",keys.contains(where:{$0.hasPrefix("app:")}) {
        if keys.count==1 {removeApp(String(keys[0].dropFirst(4)))} else {complain("Remove apps one at a time.")}
        return
    }
    let paths=filePaths(keys)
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
