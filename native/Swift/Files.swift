import PacificNativeKit
import Glibc

var itemInfo=[String:(size:String,date:String,bytes:Int,time:Int)]()
var indexByFolder=[String:[NativeItem]]()
var fileAreas=[(Box,String)]()
var shownKeys=[String](),fileColumns=1
var fileGroup="None",fileSort="Name",contextFolder=""
var quickKey="",quickRows=[String](),quickScroll=0,quickMax=0
private var recentFileList=[String]()
var recentKeys:[String] {on("hideRecents") ? []:recentFileList}
var localPhotos=[String:Int]()
private var nextPhoto=120
func photoPath(_ key:String)->String {String(key.dropFirst(6))}
var isLibrary:Bool {NativeVolume.roots.contains(String(folder.split(separator:"/").first ?? ""))}
var targetFolder:String {isLibrary && !folder.hasPrefix("Trash") ? folder:"Documents"}
func itemTitle(_ key:String)->String {
    if let i=imageID(key) {return artwork[i].title}
    if key.hasPrefix("app:") {return app(String(key.dropFirst(4))).name}
    if key.hasPrefix("snapshot:") {return String(key.dropFirst(9))}
    if key.hasPrefix("local:") || key.hasPrefix("group:") {return NativeVolume.name(String(key.dropFirst(6)))}
    return key
}
func canPreview(_ key:String)->Bool {imageID(key) != nil || key.hasPrefix("local:") || key.hasPrefix("snapshot:")}
func documentText(_ key:String)->String? {
    if key.hasPrefix("local:") {return volume.load(String(key.dropFirst(6)))}
    if key.hasPrefix("snapshot:"),docs.contains(itemTitle(key)),let bytes=read_document(itemTitle(key)) {
        defer {free(bytes)}
        return String(validatingCString:bytes)
    }
    return nil
}
func refreshNativeFiles() {
    let oldPhotos=localPhotos,oldInfo=itemInfo
    localPhotos=[:]
    var queue=NativeVolume.roots
    indexByFolder=[:];itemInfo=[:]
    var recent=[(String,Int)]()
    var index=0
    while index<queue.count && index<240 {
        let name=queue[index]
        index+=1
        let rows=volume.list(name)
        indexByFolder[name]=rows
        for item in rows {
            let path=name+"/"+item.name
            var seconds=item.modified
            var local=tm(),stamp=[CChar](repeating:0,count:64)
            localtime_r(&seconds,&local)
            strftime(&stamp,stamp.count,"%b %-d, %Y at %-I:%M %p",&local)
            let size=item.directory ? "--":item.bytes<1024 ? "\(item.bytes) bytes":"\((item.bytes+512)/1024) KB"
            itemInfo[(item.directory ? "group:":"local:")+path]=(size,String(cString:stamp),item.bytes,item.modified)
            if item.directory {queue.append(path)}
            else if NativeVolume.image(item.name) {
                let k="local:"+path
                if let index=oldPhotos[k],oldInfo[k]?.bytes==item.bytes && oldInfo[k]?.time==seconds {localPhotos[k]=index}
                else {localPhotos[k]=nextPhoto;nextPhoto+=1}
            }
            else if !name.hasPrefix("Trash") {recent.append(("local:"+path,item.modified))}
        }
    }
    recentFileList=recent.sorted{$0.1>$1.1}.map{$0.0}+docs.map{"snapshot:"+$0}
}
func localItems(_ folder:String)->[(String,String)] {
    let entries=indexByFolder[folder] ?? []
    return entries.map{item in
        ((item.directory ? "group:":"local:")+folder+"/"+item.name,item.directory ? "folder":"file")
    }
}
func contents(_ folder:String)->[(String,String)] {
    var items=localItems(folder)
    switch folder {
    case "home":items=homeFolders
    case "Recents":items=recentKeys.map{($0,"file")}
    case "Documents":items+=docs.map{("snapshot:"+$0,"file")}
    case "Desktop":items+=desktopFolders.map{($0,"folder")}
    case "Pictures":items.append(("Wallpapers","pictures-folder"))
    case "Applications":items=apps.filter{!$0.guest}.map{("app:"+$0.id,$0.icon)}
    case "Computer":items=[("home","folder")]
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
    if focusField=="files" && !query.isEmpty {items=contents("Search "+query)}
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
    lastOpened[key]=time(nil)
    if localPhotos[key] != nil || imageID(key) != nil || (canPreview(key) && on("quickText")) {quickLook(key);return}
    if key.hasPrefix("app:") {
        if let view=apps.first(where:{!$0.guest && $0.id==String(key.dropFirst(4))}) { select(view) }
    } else if key.hasPrefix("group:") {navigate(String(key.dropFirst(6)))}
    else if canPreview(key) {editDocument(key)}
    else if key=="Compatibility Portal" {openPage("portal")}
    else if desktopFolders.contains(key) && !homeFolders.contains(where:{$0.0==key}) {
        message="Hybrid folder. Open Pacific-Hybrid to see its contents."
    } else {navigate(key)}
}
func newFolder(_ whereAt:String) {
    showPrompt("New Folder","Pacific-Native  ›  "+whereAt,"Create","untitled folder"){name in
        guard volume.createFolder(whereAt,name) else {return "Choose a valid, unused folder name."}
        refreshNativeFiles()
        selectedItem="group:"+whereAt+"/"+name
        return nil
    }
}
func fileAction(_ label:String,_ key:String) {
    let path=String(key.dropFirst(6))
    let isFolder=key.hasPrefix("group:")
    let oldName=NativeVolume.name(path),base=NativeVolume.parent(path)
    if label=="Get Info" {inspect(key);return}
    if label=="Edit Tags…" || label=="Customize Folder…" {popup("tags",menuX,menuY);return}
    if label=="Open" {enterFolder(key);return}
    if label=="Quick Look" {quickLook(key);return}
    guard isFolder || key.hasPrefix("local:") else {return}
    if editors.values.contains(where:{$0.path==path || $0.path.hasPrefix(path+"/")}) {
        message="Close the open document before moving or renaming it.";return
    }
    func move(_ dest:String,_ name:String)->Bool {
        if !volume.move(path,to:dest,name:name) {return false}
        let next=dest+"/"+name
        FolderTags.move(&itemTags,from:path,to:next)
        FolderTags.move(&folderSymbols,from:path,to:next)
        FolderTags.move(&comments,from:path,to:next)
        FolderTags.move(&lastOpened,from:path,to:next)
        refreshNativeFiles()
        selectedItem=dest==base ? (isFolder ? "group:":"local:")+dest+"/"+name:""
        return true
    }
    switch label {
    case "Rename…":
        let ext=isFolder ? "":"."+(oldName.split(separator:".").last.map(String.init) ?? "txt")
        showPrompt("Rename",oldName,"Rename",String(oldName.dropLast(ext.count))){name in
            guard NativeVolume.valid(name) else {return "Choose a valid name."}
            let next=isFolder || name.hasSuffix(ext) ? name:name+ext
            return next==oldName || move(base,next) ? nil:"That name can’t be used here."
        }
    case "Duplicate":
        guard !isFolder,let text=volume.load(path) else {return}
        let ext="."+String(oldName.split(separator:".").last ?? "txt")
        showPrompt("Duplicate","Pacific-Native  ›  "+base,"Duplicate",String(oldName.dropLast(ext.count))+" copy"){name in
            let next=name.hasSuffix(ext) ? name:name+ext
            guard volume.save(text,at:base+"/"+next) else {return "Choose a valid, unused name."}
            refreshNativeFiles();selectedItem="local:"+base+"/"+next;return nil
        }
    case "Move to Trash","Move to Documents","Move to Desktop":
        let dest=String(label.dropFirst(8))
        if !move(dest,oldName) {message="Can’t move this item. Check for a name conflict."}
    default:break
    }
}
func quickLook(_ key:String) {
    if localPhotos[key] != nil || imageID(key) != nil {quickKey=key;overlay="quick";dirty();return}
    guard let text=documentText(key) else {message="No text preview available.";return}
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
func openPreviewItem() {
    if localPhotos[quickKey] != nil {navigate(NativeVolume.parent(photoPath(quickKey)));return}
    if let i=imageID(quickKey) {pickedPhoto=i;album=artwork[i].group;openPage("pictures")}
    else {editDocument(quickKey)}
}
func quickView() {
    if let i=imageID(quickKey) ?? localPhotos[quickKey] {
        let w=min(width-62,920),h=min(height-78,656)
        let b=Box((width-w)/2,(height-h)/2,w,h)
        shadow(b,19);gpu.frost(b,19);gpu.paint(b,colors.menu,19);button(b){}
        gpu.rect(b.child(14,13,16,16),muted,8)
        gpu.text("×",b.x+22,b.y+21,14,panel,center:true)
        button(b.child(8,7,29,29)){overlay=""}
        gpu.text(gpu.fitted(itemTitle(quickKey),w-276,14),b.x+54,b.y+21,14,ink,true)
        action(b.child(w-166,7,151,28),i>=120 ? "Show in Finder":"Open in Pictures"){openPreviewItem()}
        gpu.fullPreview(i,b.child(6,42,b.w-12,b.h-48),path:photoPath(quickKey))
        return
    }
    let w=min(width-40,680),h=min(height-68,510)
    let b=Box((width-w)/2,(height-h)/2,w,h)
    shadow(b,12)
    card(b,12,panel,stroke)
    button(b){}
    gpu.light(0,"on",b.x+20,b.y+22,12)
    button(b.child(10,12,20,20)){overlay=""}
    gpu.text(gpu.fitted(itemTitle(quickKey),w-248,14,face:.semibold),b.x+42,b.y+22,14,ink,true)
    action(b.child(b.w-172,9,158,27),"Open in TextEdit"){overlay="";editDocument(quickKey)}
    gpu.rect(b.child(0,44,b.w,1),stroke)
    let count=max(1,(b.h-68)/21)
    quickMax=max(0,quickRows.count-count)
    for i in 0..<count where i+quickScroll<quickRows.count {
        gpu.text(quickRows[i+quickScroll],b.x+24,b.y+68+i*21,14,ink,limit:b.w-48)
    }
}
