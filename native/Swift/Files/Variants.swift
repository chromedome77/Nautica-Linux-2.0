import PacificNativeKit
import Glibc

// The folders of Pacific-Hybrid, which Finder shows under Locations like another computer. The host reads and copies
// (variants_service.py); this view names a folder or a file and waits for the answer.
// A folder there has its path as its key, and a file has “other:” before it.

private var report=VariantReport()
private var outbox=[String](),sent="",waiting=0.0,begun=false
private var lists=[String:(items:[NativeItem],problem:String,others:Int,time:Double,reach:UInt32)](),asked=Set<String>()
/// What was brought here to be shown: the only text, and a picture with the number that the renderer knows it by.
private var arrived=(key:"",text:nil as String?,picture:nil as Int?,file:"")
private var opening=[String:(open:Bool,from:String?)]()
private var carrying:(words:String,step:String,folder:String,began:Double,after:Int,running:Bool)?
private var chosenLater=(folder:"",names:[String]())

/// Not a folder on the disk: the person's own apps there, which can be copied.
let otherApplications=OtherPlace.name+"/Applications"
let lookFolder="/run/variants/look/"
var otherMode:String {prefs["otherFiles"] ?? "write"}
var otherShown:Bool {report.there && otherMode != "off"}
var otherBusy:Bool {carrying != nil || trashRequest != nil}
func isOtherFile(_ key:String)->Bool {key.hasPrefix("other:")}
func isOther(_ key:String)->Bool {isOtherFile(key) || OtherPlace.has(key)}

// MARK: Requests

/// One request at a time. The next one waits for the answer, so two never arrive as one.
private func ask(_ packet:String) {outbox.append(packet);send()}
private func send() {
    guard let next=outbox.first,waiting==0 || frame_time()-waiting>4 else {return}
    if sendSetting("variants",next) {sent=outbox.removeFirst();waiting=frame_time()}
    else {
        outbox=[];asked=[];opening=[:];carrying=nil;trashRequest=nil
        if saving != nil {finishSaving("The file couldn’t be saved.");return}
        complain("The folders of Pacific-Hybrid are unavailable.")
    }
}
func requestPortrait(_ id:UInt64,_ path:String,background:Bool=false) {
    let shared=OtherPlace.has(path)
    ask([background ? "background":"portrait",String(id),shared ? "shared":"own",shared ? OtherPlace.inner(path):path].joined(separator:"\t"))
}
func portraitPreview()->[UInt8]? {
    NativeVolume.profilePreview(at:"/run/variants/portrait")
}
/// The host shares nothing until it knows the choice of the person.
func variantsTick() {
    profileTick()
    lockImageTick()
    if !begun {begun=true;ask("mode\t"+otherMode+"\thome");askHome()}
}
func shareOther(_ mode:String) {
    prefs["otherFiles"]=mode
    localPhotos[arrived.key]=nil;arrived=("",nil,nil,"")
    lists=[:];asked=[];opening=[:];imports=[:];thumbnails=[]
    ask("mode\t"+mode+"\thome")
    refreshNativeFiles();refreshPlayer();askHome()
}
/// Finder's Desktop, Documents and so on show what is in the ordinary home folder too, so these are known from the start.
private func askHome() {
    guard otherMode != "off" else {return}
    for name in [""]+OtherPlace.folders where asked.insert(name).inserted {ask("list\t"+name)}
}
func receiveVariants() {
    guard let next=VariantReport(readRows("/run/variants/status")) else {waiting=0;send();return}
    let answer=next.answered != report.answered,before=report
    report=next
    if answer {
        waiting=0
        if let result=next.portrait,result.number != before.portrait?.number {
            receivePortrait(result.number,result.problem)
            receiveLockImage(result.number,result.problem)
            outbox.append("discard\t"+String(result.number))
        }
        let part=sent.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
        if part[0]=="trash" {finishTrash(next.trash?.number != before.trash?.number ? next.trash:nil)}
        if part[0]=="list",part.count==2 {receiveList(part[1],next.folder)}
        if ["look","raw"].contains(part[0]),part.count==2,let look=next.look,look.number != before.look?.number {
            receiveLook(part[0]=="raw" ? "local:"+part[1]:"other:"+OtherPlace.path(part[1]),look)
        }
        if ["save","create"].contains(part[0]),let saved=next.saved,saved.number != before.saved?.number {finishSaving(saved.problem)}
        if part.count>=2,["mkdir","rename"].contains(part[0]),let edit=next.edited,edit.number != before.edited?.number {
            if !edit.problem.isEmpty {complain(edit.problem)}
            else {
                let old=OtherPlace.path(part[1]),parent=NativeVolume.parent(old)
                if part[0]=="rename",part.count==3 {
                    didRelocate(old,parent,part[2])
                    nativePrefs.changed()
                }
                refreshAccount(parent,part.count==3 ? part[2]:NativeVolume.name(part[1]))
            }
        }
        if part[0]=="permit",part.count==3,let done=next.permitted,done.number != before.permitted?.number {
            if !done.problem.isEmpty {complain(done.problem)}
            // The panel shows what the disk says, never what was asked for.
            let above=NativeVolume.parent(part[1])
            if asked.insert(above).inserted {ask("list\t"+above)}
        }
        // The last request of a copy starts it. If nothing began, the host refused it.
        if part.count>1,part[1]=="last",let work=carrying,(next.job?.number ?? 0)<=work.after {carrying=nil;complain("The files couldn’t be copied.")}
    }
    for path in next.changed where lists[OtherPlace.path(path)] != nil && asked.insert(path).inserted {ask("list\t"+path)}
    if let job=next.job,let work=carrying,job.number>work.after {
        if job.running {carrying?.running=true} else {carrying=nil;arrive(work.step,work.folder,next.made,job.note)}
    }
    send();dirty()
}

// MARK: Folders

private func receiveList(_ inner:String,_ place:VariantReport.Folder?) {
    asked.remove(inner)
    guard let place=place,otherShown else {return}
    let path=OtherPlace.path(inner)
    let updatePlayer=(inner=="Music" || inner=="Videos") && (stack+stashed).contains("player")
    let previous=updatePlayer ? sharedTracks(inner):[]
    lists[path]=(place.path==inner ? VariantReport.items(readRows("/run/variants/list")):[],place.problem,place.others,frame_time(),place.reach)
    if lists.count>200,let old=lists.filter({!OtherPlace.folders.contains(OtherPlace.inner($0.key))}).min(by:{$0.value.time<$1.value.time})?.key {lists[old]=nil}
    mergeOther();mergeRecents()
    if updatePlayer && sharedTracks(inner) != previous {refreshPlayer()}
    activeFileSheet?.showOther(path)
    if chosenLater.folder==path {
        let keys=Set(chosenLater.names.compactMap{name in lists[path]?.items.first{$0.name==name}.map{otherKey(path,$0)}})
        chosenLater=("",[])
        if isFinder(page) && (folder==path || OtherPlace.path(folder)==path || (folder=="home" && path==OtherPlace.name)) {
            shownKeys=finderItems().map{$0.0};choose(keys.intersection(shownKeys))
        }
    }
}
/// Finder's tables hold Native's own files, and are made anew each time. What is known of the others goes into them too.
func mergeOther() {
    for (path,list) in lists {
        for item in list.items {itemInfo[otherKey(path,item)]=fileFacts(item)}
        if list.others>0 {unshown[path]=list.others} else {unshown[path]=nil}
    }
    if let picture=arrived.picture {localPhotos[arrived.key]=picture}
    updateDockContents()
    invalidateQuickPictures()
}
func refreshSharedMedia() {
    guard otherShown else {return}
    for name in ["Music","Videos"] where asked.insert(name).inserted {ask("list\t"+name)}
}
func sharedTracks(_ folder:String)->[String] {
    let path=OtherPlace.path(folder)
    guard otherShown,let list=lists[path],list.problem.isEmpty else {return []}
    return list.items.compactMap { item in
        guard !item.directory,item.permissions?.mine==true,item.bytes>0,item.bytes<=NativeVolume.trackLimit,NativeVolume.media(item.name) else {return nil}
        return path+"/"+item.name
    }
}
func sharedDockItems(_ folder:String)->[(String,String)] {
    guard otherShown,OtherPlace.has(folder) || OtherPlace.folders.contains(folder) else {return []}
    let path=OtherPlace.has(folder) ? folder:OtherPlace.path(folder)
    return (lists[path]?.items ?? []).map{(otherKey(path,$0),$0.directory ? "folder":"file")}
}
private func otherKey(_ path:String,_ item:NativeItem)->String {(item.directory ? "":"other:")+path+"/"+item.name}
/// The key of a path that is being dragged.
func otherKey(_ path:String)->String {
    let item=lists[NativeVolume.parent(path)]?.items.first{$0.name==NativeVolume.name(path)}
    return item?.directory==false ? "other:"+path:path
}
func otherItems(_ path:String)->[(String,String)] {
    guard otherShown else {return []}
    if path==otherApplications {return hybridApps}
    let list=lists[path],inner=OtherPlace.inner(path)
    // What is on the screen is asked for again now and then. Another program can have changed it.
    if list==nil || frame_time()-list!.time>3,asked.insert(inner).inserted {ask("list\t"+inner)}
    let own=path==OtherPlace.name && !hybridApps.isEmpty ? [(otherApplications,"folder")]:[]
    return own+(list?.items ?? []).map{item in
        (otherKey(path,item),item.directory ? inner.isEmpty ? homeFolders.first{$0.0==item.name}?.1 ?? "folder":"folder":"file")
    }
}
/// What stands beside Native's own files in a folder of the same name: the live one of the ordinary home folder.
func homeItems(_ folder:String)->[(String,String)] {OtherPlace.folders.contains(folder) ? otherItems(OtherPlace.path(folder)):[]}
/// The texts and other documents there, for Recents and the search.
var otherRecent:[(String,Int)] {
    guard otherShown else {return []}
    return lists.flatMap{path,list in list.items.filter{!$0.directory && !NativeVolume.image($0.name)}.map{(otherKey(path,$0),$0.modified)}}
}
func otherNote(_ path:String)->String {
    if !otherShown {return report.there ? "File sharing with Pacific-Hybrid is off":"Pacific-Hybrid isn’t available"}
    if path==otherApplications {return "No apps of your own"}
    guard let list=lists[path] else {return "Loading…"}
    return list.problem.isEmpty ? "No items":list.problem
}
var accountFolders:[(String,String)] {
    guard otherShown,!report.home.isEmpty else {return []}
    return otherItems(OtherPlace.name).filter{entry in !homeFolders.contains{$0.0==NativeVolume.name(entry.0)}}
}
var projectsFolder:String? {
    let path=OtherPlace.path("Projects")
    return accountFolders.contains{$0.0==path} ? path:nil
}
func accountDestination(_ input:String)->String? {
    guard otherShown else {return nil}
    if let path=OtherPlace.resolve(input,home:report.home) {return path}
    if OtherPlace.accountPath(input),let first=input.split(separator:"/").first,
       accountFolders.contains(where:{$0.0==OtherPlace.path(String(first))}) {return OtherPlace.path(input)}
    return nil
}
func refreshAccount(_ path:String,_ name:String) {
    chosenLater=(path,[name])
    let inner=OtherPlace.inner(path)
    if asked.insert(inner).inserted {ask("list\t"+inner)}
}
func createAccountFolder(_ place:String) {
    let target=place=="home" ? OtherPlace.name:place
    guard otherShown,otherMode=="write",target==OtherPlace.name || otherWritable(target) else {complain("This folder is read only.");return}
    let parent=OtherPlace.inner(target)
    showPrompt("New Folder","~/"+parent,"Create","untitled folder"){name in
        let path=OtherPlace.inner(target+"/"+name)
        guard NativeVolume.valid(name),OtherPlace.accountPath(path) else {return "Choose a valid folder name."}
        if lists[target]?.items.contains(where:{$0.name==name})==true {return "That name is already taken."}
        ask("mkdir\t"+path);return nil
    }
}
private typealias SharedMove=(home:String,slot:String)
private var trashRequest:(items:[SharedMove],restore:Bool,undo:Bool?)?

func canTrashShared(_ keys:[String])->Bool {
    !keys.isEmpty && keys.allSatisfy{canRenameAccount($0)}
}

func trashShared(_ paths:[String]) {
    guard paths.allSatisfy(OtherPlace.has),canTrashShared(paths.map(otherKey)) else {
        complain("Choose writable shared items separately from Native items.");return
    }
    sendToTrash(paths)
}
/// Its folder may never have been listed here. The host checks the owner again in any case.
func trashPicture(_ index:Int) {
    guard let path=artPlaces[index] else {complain("This picture comes with the system and can’t be removed.");return}
    sendToTrash([path])
}
private func sendToTrash(_ paths:[String]) {
    var taken=Set<String>()
    let items:[SharedMove]=paths.map{path in
        let slot=NativeVolume.unused(NativeVolume.name(path),directory:!isOtherFile(otherKey(path))){
            taken.contains($0) || volume.exists("Trash/"+$0)
        }
        taken.insert(slot)
        return (path,slot)
    }
    requestTrash(items,restore:false)
}
func restoreShared(_ paths:[String]) {
    let items:[SharedMove]=paths.compactMap{path in
        let slot=NativeVolume.name(path)
        guard NativeVolume.parent(path)=="Trash",let home=trashOrigins[slot],OtherPlace.has(home) else {return nil}
        return (home,slot)
    }
    guard items.count==paths.count else {complain("Put back shared and Native items separately.");return}
    requestTrash(items,restore:true)
}
func turnShared(_ moves:[(from:String,to:String?)],back:Bool) {
    let restore=inTrash(moves[0].from)
    let items:[SharedMove]=moves.compactMap{move in
        guard let to=move.to else {return nil}
        let (home,trash)=restore ? (to,move.from):(move.from,to)
        guard OtherPlace.has(home),NativeVolume.parent(trash)=="Trash" else {return nil}
        return (home,NativeVolume.name(trash))
    }
    guard items.count==moves.count else {beep();return}
    requestTrash(items,restore:restore,undo:back)
}
private func requestTrash(_ items:[SharedMove],restore:Bool,undo:Bool?=nil) {
    guard !items.isEmpty,!working else {return}
    guard otherMode=="write",otherShown else {complain("This folder is read only.");return}
    guard !editing(items.map{"Trash/"+$0.slot}) else {return}
    var packet=restore ? "trash\tback":"trash\tout"
    for item in items {
        let source="other:"+item.home
        guard !editors.values.contains(where:{$0.source==source || $0.source.hasPrefix(source+"/")}) else {
            complain("Close the open document before moving it.");return
        }
        let path=OtherPlace.inner(item.home)
        guard OtherPlace.accountPath(path),path.contains("/"),NativeVolume.valid(item.slot) else {
            complain("This item can’t be moved.");return
        }
        packet+="\t"+path+"\t"+item.slot
    }
    guard packet.utf8.count<4096,items.count<=128 else {complain("Choose fewer items to move at once.");return}
    trashRequest=(items,restore,undo)
    ask(packet)
}
private func finishTrash(_ result:(number:Int,count:Int,problem:String)?) {
    guard let request=trashRequest else {return}
    trashRequest=nil
    guard let result,(0...request.items.count).contains(result.count) else {
        complain("The shared folder didn’t confirm the move. Check the Trash.");return
    }
    let items=request.items.prefix(result.count)
    if !items.isEmpty {
        var parts=[FilePart]()
        for (home,slot) in items {
            let path="Trash/"+slot
            let (from,to)=request.restore ? (path,home):(home,path)
            parts.append(.move(from,to))
            didRelocate(from,NativeVolume.parent(to),NativeVolume.name(to))
            if request.restore {removedArt.remove(home)} else {removedArt.insert(home)}
        }
        if let back=request.undo,result.count==request.items.count {
            fileHistory.turned(back:back,trashed:[])
        } else {
            fileHistory.note(FileStep(request.restore ? "Put Back":"Move to Trash",parts))
        }
        if let i=pickedPhoto,!shownArt.contains(i) {pickedPhoto=nil}
        selectedItem=""
        hear(request.restore ? .drop:.trash)
        nativePrefs.changed()
        refreshNativeFiles()
        for parent in Set(items.map{NativeVolume.parent($0.home)}) {
            let inner=OtherPlace.inner(parent)
            if request.restore && (folder==parent || OtherPlace.path(folder)==parent) {
                chosenLater=(parent,items.filter{NativeVolume.parent($0.home)==parent}.map{NativeVolume.name($0.home)})
            }
            if asked.insert(inner).inserted {ask("list\t"+inner)}
        }
    }
    if !result.problem.isEmpty {complain(result.problem)}
}

func canRenameAccount(_ key:String)->Bool {
    let path=isOtherFile(key) ? String(key.dropFirst(6)):key
    return isOther(key) && otherWritable(NativeVolume.parent(path)) && sharedPermissions(key)?.mine==true
}
func renameAccount(_ key:String,_ name:String) {
    let path=isOtherFile(key) ? String(key.dropFirst(6)):key
    guard canRenameAccount(key),NativeVolume.valid(name) else {complain("Choose a valid name in a writable folder.");return}
    guard !editors.values.contains(where:{$0.source=="other:"+path || $0.source.hasPrefix("other:"+path+"/")}) else {
        complain("Close the open document before renaming it.");return
    }
    ask("rename\t"+OtherPlace.inner(path)+"\t"+name)
}
/// The folders that are known, for Go to Folder.
var otherFolders:[String] {otherShown ? [OtherPlace.name]+homeFolders.map{OtherPlace.name+"/"+$0.0}+lists.keys.filter{$0.split(separator:"/").count>2}:[]}
func sharedPermissions(_ key:String)->(mine:Bool,bits:UInt32)? {
    let path=isOtherFile(key) ? String(key.dropFirst(6)):key
    guard otherShown,let list=lists[NativeVolume.parent(path)] else {return nil}
    return list.items.first{$0.name==NativeVolume.name(path)}?.permissions
}
/// Which other accounts get as far as the folder that holds it: group (8) and everyone (1).
func sharedReach(_ key:String)->UInt32 {lists[NativeVolume.parent(isOtherFile(key) ? String(key.dropFirst(6)):key)]?.reach ?? 0}
func permitShared(_ key:String,_ bits:UInt32) {
    ask("permit\t"+OtherPlace.inner(isOtherFile(key) ? String(key.dropFirst(6)):key)+"\t"+String(bits))
}
func sharedItemCount(_ key:String)->Int? {
    guard otherShown,let list=lists[key],list.problem.isEmpty,list.others==0 else {return nil}
    return list.items.count
}
func textKind(_ key:String)->String {
    let ext=ending(key)
    if DelimitedTable.extensions.contains(ext) {return ext.uppercased()+" table"}
    switch ext {
    case "sh","bash","zsh":return "Shell script"
    case "md","markdown":return "Markdown"
    default:return SourceCode.language(key).map{$0+" source"} ?? "Plain text"
    }
}
func otherKind(_ key:String)->String {
    if sonyRaw(key) {return "Sony RAW"}
    if NativeVolume.image(key) {return "Image"}
    if NativeVolume.document(key) || NativeVolume.previewOnly(key) {return textKind(key)}
    if NativeVolume.paper(key) {return "PDF document"}
    let name=itemTitle(key)
    guard let dot=name.lastIndex(of:"."),dot != name.startIndex,name.distance(from:dot,to:name.endIndex)<8 else {return "Document"}
    return name[name.index(after:dot)...].uppercased()+" file"
}

// One visible thumbnail at a time, behind any pending Finder work. Quick Look has its own copy.
private var thumbnails=[(key:String,time:Int,bytes:Int,path:String)](),thumbNumber=0
func sharedThumbnail(_ key:String,_ box:Box)->Bool {
    guard otherShown,isOtherFile(key),let info=itemInfo[key],info.bytes<=16<<20 else {return false}
    if let item=thumbnails.last(where:{$0.key==key && $0.time==info.time && $0.bytes==info.bytes}) {
        guard let (w,h)=gpu.photoSize(item.path),w>0 else {return false}
        let r=CameraLayout.fit(box,w,h)
        gpu.photo(item.path,r,5,1);gpu.outline(r,5,ink,0.12)
        return true
    }
    if waiting==0,outbox.isEmpty {
        thumbNumber+=1
        let path=OtherPlace.inner(String(key.dropFirst(6)))
        thumbnails.append((key,info.time,info.bytes,"/run/variants/thumb-\(thumbNumber).jpg"))
        if thumbnails.count>64 {thumbnails.removeFirst()}
        ask("thumb\t\(thumbNumber)\t"+path)
    }
    return false
}

// MARK: Looking at a file

func otherText(_ key:String)->String? {arrived.key==key ? arrived.text:nil}
func otherPicture(_ key:String)->String? {arrived.key==key && arrived.picture != nil ? lookFolder+arrived.file:nil}
/// Brings a file here to show it in Quick Look, or to open it.
func fetchOther(_ key:String,open:Bool,from:String?=nil) {
    guard canPreview(key),isOtherFile(key) || sonyRaw(key) else {complain("No preview available for this kind of file.");return}
    guard opening.updateValue((open,from),forKey:key)==nil else {return}
    let path=String(key.dropFirst(6))
    ask(isOtherFile(key) ? "look\t"+OtherPlace.inner(path):"raw\t"+path)
}
private var imports=[String:(String)->Void]()
func importSharedPNG(_ path:String,_ take:@escaping (String)->Void) {
    let key="other:"+path
    guard otherShown,opening[key]==nil,canPreview(key) else {complain("This picture isn’t available.");return}
    imports[key]=take;fetchOther(key,open:false)
}
private func receiveLook(_ key:String,_ look:VariantReport.Look) {
    guard let (open,from)=opening.removeValue(forKey:key) else {return}
    if let from,overlay != "quick" || quickKey != from {return}
    if let take=imports.removeValue(forKey:key) {
        guard otherShown,look.problem.isEmpty,look.file.lowercased().hasSuffix(".png") else {complain("Couldn’t import this PNG.");return}
        take(lookFolder+look.file);return
    }
    if !open,let panel=activeFileSheet {panel.looked(key,look.problem.isEmpty ? readText(lookFolder+look.file):nil);return}
    if !look.problem.isEmpty {complain("“"+itemTitle(key)+"”: "+look.problem);return}
    // The host keeps only the last file.
    localPhotos[arrived.key]=nil
    if NativeVolume.image(look.file) {
        arrived=(key,nil,nextPhoto,look.file);nextPhoto+=1
        localPhotos[key]=arrived.picture
    } else {
        guard let text=readText(lookFolder+look.file) else {complain("“"+itemTitle(key)+"” isn’t a text that can be shown.");return}
        arrived=(key,text,nil,look.file)
    }
    if open && arrived.picture==nil && !NativeVolume.previewOnly(key) {editDocument(key)} else {quickLook(key,stepping:from != nil)}
}
private func readText(_ path:String)->String? {
    guard let fp=fopen(path,"r") else {return nil}
    defer {fclose(fp)}
    var data=[UInt8](repeating:0,count:NativeVolume.limit+1)
    let n=fread(&data,1,data.count,fp)
    guard n<=NativeVolume.limit,!data.prefix(n).contains(0) else {return nil}
    return String(validating:data.prefix(n),as:UTF8.self)
}

// MARK: Saving

private var saving:(key:String,text:String,began:Double,done:(String?)->Void)?
/// Puts a new text into the file itself, if it still holds the old one. The texts go through a file in Native's own folder.
func saveOther(_ key:String,old:String,new:String,create:Bool=false,done:@escaping (String?)->Void) {
    if let last=saving,frame_time()-last.began<6 {done("Another save is still in progress.");return}
    guard otherShown,otherMode=="write" else {done("The files of Pacific-Hybrid can’t be changed.");return}
    let place="/run/native-data/.save",bytes=Array("\(old.utf8.count)\n".utf8)+Array(old.utf8)+Array(new.utf8)
    unlink(place)
    let fd=open(place,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
    guard fd>=0 else {done("The file couldn’t be saved.");return}
    let complete=bytes.withUnsafeBytes{b in write(fd,b.baseAddress,b.count)==b.count}
    close(fd)
    guard complete else {unlink(place);done("There isn’t enough free space.");return}
    saving=(key,new,frame_time(),done)
    ask((create ? "create\t":"save\t")+OtherPlace.inner(String(key.dropFirst(6))))
}
private func finishSaving(_ problem:String) {
    guard let work=saving else {return}
    saving=nil
    if problem.isEmpty {
        if arrived.key==work.key {arrived.text=work.text}
        refreshAccount(NativeVolume.parent(String(work.key.dropFirst(6))),NativeVolume.name(work.key))
    }
    work.done(problem.isEmpty ? nil:problem)
    dirty()
}

// MARK: Copying

func copyPaths(_ keys:[String])->[String] {
    if otherShown && OtherPlace.has(folder) {
        let apps=Set(hybridApps.map{$0.0})
        let listed=keys.flatMap{key -> [String] in
            if key==otherApplications {return apps.sorted()}
            return [key]
        }
        let bundles=listed.filter{apps.contains($0)}.map{otherApplications+"/"+$0.dropFirst(4)}
        return outermost(otherPaths(listed)+bundles)
    }
    return filePaths(keys)+otherPaths(keys)
}
func otherPaths(_ keys:[String])->[String] {
    // Hybrid's text documents also stand in Native's Documents, as copies from the start of the session. The file itself is meant.
    let keys=keys.map{$0.hasPrefix("snapshot:") && otherShown ? OtherPlace.path("Documents/"+$0.dropFirst(9)):$0}
    return outermost(keys.filter(isOther).map{isOtherFile($0) ? String($0.dropFirst(6)):$0}.filter{$0 != OtherPlace.name && $0 != otherApplications})
}
/// Whether files of Native can be put there.
func otherWritable(_ place:String)->Bool {
    guard otherShown,otherMode=="write",place != OtherPlace.name,let list=lists[place] else {return false}
    return list.problem.isEmpty
}
/// A drop can target a displayed folder before its contents have ever been requested.
func canCopyIntoAccount(_ place:String)->Bool {
    guard otherShown,otherMode=="write",OtherPlace.has(place),OtherPlace.accountPath(OtherPlace.inner(place)) else {return false}
    if lists[place] != nil {return otherWritable(place)}
    return lists[NativeVolume.parent(place)]?.items.contains{$0.directory && $0.name==NativeVolume.name(place)}==true
}
/// Whether these files can go into this folder, on either side.
func receives(_ place:String,_ paths:[String])->Bool {
    if paths.isEmpty {return false}
    if paths.contains(where:OtherPlace.has) && !paths.allSatisfy(OtherPlace.has) {return false}
    if OtherPlace.has(place) {
        return canCopyIntoAccount(place) &&
            !paths.contains{place==$0 || place.hasPrefix($0+"/")}
    }
    return writableFolder(place)
}
/// Between the variants, files are always copied, as between two computers. What is there stays as it is.
func carry(_ list:[String],to place:String) {
    guard !working else {return}
    let give=OtherPlace.has(place),paths=outermost(list)
    let shared=paths.allSatisfy(OtherPlace.has)
    if !give && !shared {complain("Copy files from one location at a time.");return}
    guard receives(place,paths) else {
        complain(give && otherMode=="read" ? "Pacific-Hybrid can only be read. System Settings › Sharing has the switch for it.":
                 "Files can’t be put here.");return
    }
    let command=give ? (shared ? "copy":"give"):"take"
    let packets=OtherPlace.packets(command,to:give ? OtherPlace.inner(place):place,shared ? paths.map(OtherPlace.inner):paths)
    guard paths.count<=5000,packets.allSatisfy({$0.utf8.count<4096}) else {complain("Choose fewer items for one copy.");return}
    let what=paths.count==1 ? "“"+NativeVolume.name(paths[0])+"”":"\(paths.count) items"
    carrying=("Copying "+what+" to “"+NativeVolume.name(place)+"”","Copy of "+what,place,frame_time(),report.job?.number ?? 0,false)
    for packet in packets {ask(packet)}
}
private func arrive(_ step:String,_ place:String,_ names:[String],_ note:String) {
    if !names.isEmpty {hear(.drop)}
    if OtherPlace.has(place) {
        message=""
        chosenLater=(place,names)
        if asked.insert(OtherPlace.inner(place)).inserted {ask("list\t"+OtherPlace.inner(place))}
    } else {filesArrived(step,names.map{place+"/"+$0})}
    if !note.isEmpty {complain(note)}
}
func stopOther() {
    guard carrying != nil else {return}
    outbox.removeAll{$0.hasPrefix("give\t") || $0.hasPrefix("take\t") || $0.hasPrefix("copy\t")}
    let begun=waiting>0 && (sent.hasPrefix("give\tlast") || sent.hasPrefix("take\tlast") || sent.hasPrefix("copy\tlast"))
    if carrying?.running != true && !begun {carrying=nil}
    ask("stop")
}
var otherProgress:FileProgress? {
    carrying.map{work in
        let job=report.job.flatMap{$0.number>work.after ? $0:nil}
        return FileProgress(words:work.words,began:work.began,progress:job?.done ?? 0,total:job?.total ?? 0,stop:stopOther)
    }
}

// MARK: Menus and Settings

func otherMenu(_ key:String,_ place:String)->[MenuItem] {
    if key.isEmpty {
        var rows=[MenuItem(pasteTitle,"⌘V",enabled:receives(place,fileClip.paths)){pasteFiles(place)},.divider,
                MenuItem("Get Info","⌘I"){inspect(folderKey(place))},.divider,
                MenuItem("View",children:commandMenu("viewMode",["as Icons","as List","as Columns","as Gallery"])),
                MenuItem("Sort By",children:commandMenu("sort",sortFields)),MenuItem("Show View Options","⌘J"){popup("options")},.divider,
                MenuItem("Sharing Settings…"){settingsPage("sharing")}]
        if OtherPlace.terminalFolder(place) {
            rows.insert(terminalItem(place),at:rows.count-1)
        }
        if place != otherApplications {
            rows += [.divider,MenuItem("New Folder","⇧⌘N",enabled:otherWritable(place) || (place==OtherPlace.name && otherMode=="write")){newFolder(place)},
                     MenuItem("New Document","⌥⌘N",enabled:otherWritable(place)){editDocument(in:place)}]
        }
        return rows
    }
    let keys=targets(key),paths=copyPaths(keys),one=keys.count==1
    var rows=[MenuItem(one ? "Open":"Open \(keys.count) Items","⌘O"){openFiles(keys)}]
    if one {rows+=openWithItems(key);if !isOtherFile(key),canDock(key) {rows.append(dockFolderItem(key))}}
    if one,let show=packageMenuItem(key) {rows.append(show)}
    if one && !isOtherFile(key) && !key.hasPrefix("app:") {
        rows.append(MenuItem("Open in New Tab"){newTab(key)})
        if OtherPlace.terminalFolder(key) {rows.append(terminalItem(key))}
    }
    if one {rows += [.divider,MenuItem("Get Info","⌘I"){inspect(key)}]}
    if one && canPreview(key) {rows.append(MenuItem("Quick Look","⌘Y"){quickLook(key)})}
    if keys.allSatisfy(isOther) && !paths.isEmpty {
        rows += [.divider,MenuItem("Move to Trash","⌘⌫",enabled:canTrashShared(keys)){fileAction("Move to Trash",key)}]
    }
    rows += [.divider,MenuItem("Copy","⌘C",enabled:!paths.isEmpty){copyFiles(paths)}]
    if one && canRenameAccount(key) {rows.append(MenuItem("Rename","F2"){beginRename(key)})}
    rows += mailItems(otherPaths(keys))+[.divider,MenuItem(one ? "Copy Name":"Copy Names"){pasteboard=keys.map(itemTitle).joined(separator:"\n")}]
    if isOther(key) {rows += tagMenu(keys)}
    return rows
}
func sharingSections()->[PrefSection] {
    let words=["Off","Read Only","Read & Write"]
    guard report.there else {return [("Pacific-Hybrid",[readout("Files of Pacific-Hybrid","Not installed")])]}
    let open:PrefRow=prefAction("Pacific-Hybrid in Finder","Show in Finder",enabled:otherShown){navigate(OtherPlace.name)}
    return [("Pacific-Hybrid",[segmented("Folder access",words,OtherPlace.modes.firstIndex(of:otherMode) ?? 2){shareOther(OtherPlace.modes[$0])},open]),
            ("Shared Folders",[readout("Finder","Visible folders in your home directory"),
                               readout("Hidden files and links","Excluded"),
                               readout("Read & Write","Create, edit, copy, rename and move to Trash")])]
}
