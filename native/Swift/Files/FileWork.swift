import PacificNativeKit
import Glibc

// MARK: Selection

/// The item that was chosen last. Setting it chooses only this one; choose() keeps several.
var selectedItem="" {didSet{fileSelection=selectedItem.isEmpty ? []:[selectedItem];selectionAnchor=selectedItem}}
private(set) var fileSelection=Set<String>()
private(set) var selectionAnchor=""
var collapseTo=""
func restoreSelection(_ keys:Set<String>,_ anchor:String) {fileSelection=keys;selectionAnchor=anchor}
/// Where the present choice was made: the desktop ("") or Finder.
var selectionHome=""
var desktopRows=[String](),desktopPerColumn=1
func choose(_ keys:Set<String>,lead:String="",anchor:String?=nil) {
    let start=anchor ?? selectionAnchor
    selectedItem=keys.contains(lead) ? lead:keys.contains(selectedItem) ? selectedItem:visibleRows.first(where:keys.contains) ?? ""
    fileSelection=keys
    selectionAnchor=keys.contains(start) ? start:selectedItem
}
private var visibleRows:[String] {isFinder(page) ? shownKeys:page.isEmpty ? desktopRows:[]}
/// What an action is for: chosen, and on the screen. An item that a search hides is never moved or deleted.
var chosenKeys:[String] {visibleRows.filter(fileSelection.contains)}
var chosenItem:String {let keys=chosenKeys;return keys.contains(selectedItem) ? selectedItem:keys.first ?? ""}
func targets(_ key:String)->[String] {
    let keys=chosenKeys
    return keys.count>1 && keys.contains(key) ? keys:key.isEmpty ? []:[key]
}
func selectAllFiles() {choose(Set(visibleRows))}
func extendSelection(to key:String) {choose(Set(fileRange(visibleRows,selectionAnchor,key)),lead:key,anchor:selectionAnchor)}
var pressedSelection:(more:Bool,range:Bool,option:Bool) {
    let m=terminal_modifiers()
    return (m&12 != 0,m&1 != 0,m&2 != 0)
}
/// A press on an item. Several that are chosen stay so until the button is let go, because they may be dragged.
func pressItem(_ key:String) {
    if focusField=="files" {resultFocus=true}
    let now=frame_time(),keys=pressedSelection
    collapseTo=""
    if keys.more {
        var next=fileSelection
        if next.insert(key).inserted {choose(next,lead:key,anchor:key)} else {next.remove(key);choose(next);return}
    } else if keys.range && !fileSelection.isEmpty {
        choose(fileSelection.union(fileRange(visibleRows,selectionAnchor,key)),lead:key,anchor:selectionAnchor)
    } else if selectedItem==key && now-lastClick<doubleClickTime {lastClick=0;enterFolder(key);return}
    else if fileSelection.count>1 && fileSelection.contains(key) {collapseTo=key;lastClick=now}
    else {selectedItem=key;lastClick=now}
    if key.hasPrefix("app:"),fileSelection.count==1 {
        dockPress(String(key.dropFirst(4)),fromApps:true){}
        return
    }
    let grabbed=filePaths(chosenKeys)+otherPaths(chosenKeys),path=key.hasPrefix("group:") ? String(key.dropFirst(6)):key
    if chosenKeys.count==1,canBeFavorite(path),OtherPlace.has(path) ? grabbed.isEmpty:!path.contains("/") || indexByFolder[path]==nil {
        fileDrag=FileDrag(paths:[path],lead:key,x:pointerX,y:pointerY,fixed:true)
    } else if !grabbed.isEmpty {fileDrag=FileDrag(paths:grabbed,lead:key,x:pointerX,y:pointerY)}
}

// MARK: A question with buttons

// MARK: Work on files

var fileHistory=FileHistory(),trashOrigins=[String:String](),trashFull=false
func filePaths(_ keys:[String])->[String] {
    outermost(keys.filter{$0.hasPrefix("local:") || $0.hasPrefix("group:")}.map{String($0.dropFirst(6))})
}
private func quoted(_ paths:[String])->String {paths.count==1 ? "“"+NativeVolume.name(paths[0])+"”":"\(paths.count) items"}
func fileKey(_ path:String)->String {OtherPlace.has(path) ? otherKey(path):(volume.isFolder(path) ? "group:":"local:")+path}
func inTrash(_ path:String)->Bool {path.hasPrefix("Trash/")}
/// Files that are open for writing stay where they are.
private func hasOpenDocument(_ path:String)->Bool {
    editors.values.contains{$0.path==path || $0.path.hasPrefix(path+"/")}
}
func editing(_ paths:[String])->Bool {
    guard paths.contains(where:hasOpenDocument) else {return false}
    complain("Close the open document before moving, replacing or renaming it.");return true
}
var working:Bool {
    let busy=fileJob != nil || otherBusy
    if busy {complain("Wait until the files are copied, or stop that first.")}
    return busy
}
/// The one way for a file to another place. What belongs to it, such as its tags, goes along.
private func relocate(_ path:String,_ folder:String,_ name:String)->Bool {
    guard volume.move(path,to:folder,name:name) else {return false}
    didRelocate(path,folder,name)
    return true
}
func didRelocate(_ path:String,_ folder:String,_ name:String) {
    let next=folder+"/"+name
    FolderTags.move(&itemTags,from:path,to:next)
    FolderTags.move(&folderSymbols,from:path,to:next)
    FolderTags.move(&documentOpeners,from:path,to:next)
    FolderTags.move(&comments,from:path,to:next)
    FolderTags.move(&lastOpened,from:path,to:next)
    func moved(_ old:String)->String {old==path ? next:old.hasPrefix(path+"/") ? next+old.dropFirst(path.count):old}
    moveDockFolders(moved)
    favorites.follow{old in let new=moved(old);return new != old && inTrash(next) ? nil:new}
    expandedFolders=Set(expandedFolders.map{$0.hasPrefix("group:") ? "group:"+moved(String($0.dropFirst(6))):$0})
    updateCopiedFiles(moved)
    let from=NativeVolume.parent(path)=="Trash",to=folder=="Trash"
    if from {
        let origin=trashOrigins.removeValue(forKey:NativeVolume.name(path))
        if to {trashOrigins[name]=origin}
    } else if to {trashOrigins[name]=path}
}
/// Gives the place in the Trash.
private func discard(_ path:String)->String? {
    let name=volume.unused(NativeVolume.name(path),in:"Trash",directory:volume.isFolder(path))
    return relocate(path,"Trash",name) ? "Trash/"+name:nil
}
private func settled(_ name:String,_ parts:[FilePart],select paths:[String]=[]) {
    fileHistory.note(FileStep(name,parts))
    showFiles(paths)
}
/// Files that the host has put into a folder of Native.
func filesArrived(_ name:String,_ paths:[String]) {settled(name,paths.map{.made($0,nil)},select:paths)}
/// Looks at the folders again and chooses what is new, if it can be seen here.
private func showFiles(_ paths:[String]) {
    message=""
    refreshNativeFiles()
    if isFinder(page) {shownKeys=finderItems().map{$0.0}} else if page.isEmpty {desktopRows=desktopItems().map{$0.0}}
    let keys=Set(paths.map(fileKey)).intersection(visibleRows)
    choose(keys);dirty()
}
/// The folder that Finder shows can be gone after a move.
func leaveMissingFolder() {
    guard folder.contains("/"),folder != developerFolder,folder != utilityFolder,folder != outsideFolder,isLibrary,indexByFolder[folder]==nil,!volume.isFolder(folder) else {return}
    var up=NativeVolume.parent(folder)
    while up.contains("/") && !volume.isFolder(up) {up=NativeVolume.parent(up)}
    tabs.visit(up);scroll=0
}
func trashFiles(_ paths:[String]) {
    if paths.contains(where:OtherPlace.has) {trashShared(paths);return}
    let paths=paths.filter{!inTrash($0) && $0.contains("/")}
    guard !paths.isEmpty,!working,!editing(paths) else {return}
    var parts=[FilePart](),failed=""
    for path in paths {
        if let place=discard(path) {parts.append(.move(path,place))} else {failed=path;break}
    }
    if !parts.isEmpty {hear(.trash)}
    settled("Move of "+quoted(paths)+" to Trash",parts)
    if !failed.isEmpty {complain("“"+NativeVolume.name(failed)+"” can’t be moved to the Trash.")}
}
func putBack(_ paths:[String]) {
    if paths.contains(where:{OtherPlace.has(trashOrigins[NativeVolume.name($0)] ?? "")}) {restoreShared(paths);return}
    guard !working else {return}
    var parts=[FilePart](),back=[String](),problem=""
    for path in paths where inTrash(path) {
        let name=NativeVolume.name(path)
        guard NativeVolume.parent(path)=="Trash",let home=trashOrigins[name] else {
            problem="The original folder of “"+name+"” isn’t known. Drag it to a folder instead.";break
        }
        if volume.exists(home) {problem="Another item named “"+NativeVolume.name(home)+"” is now in its original folder.";break}
        guard makeFolder(NativeVolume.parent(home)),relocate(path,NativeVolume.parent(home),NativeVolume.name(home)) else {
            problem="“"+name+"” can’t be put back.";break
        }
        parts.append(.move(path,home));back.append(home)
    }
    if !parts.isEmpty {hear(.drop)}
    settled("Put Back of "+quoted(back.isEmpty ? paths:back),parts,select:back)
    if !problem.isEmpty {complain(problem)}
}
private func makeFolder(_ path:String)->Bool {
    if volume.isFolder(path) {return true}
    let up=NativeVolume.parent(path)
    return !up.isEmpty && makeFolder(up) && volume.createFolder(up,NativeVolume.name(path))
}
private func forget(_ path:String) {
    fileHistory.forget(path)
    if NativeVolume.parent(path)=="Trash" {trashOrigins[NativeVolume.name(path)]=nil}
    func inside(_ key:String)->Bool {
        let p=key.dropFirst(6)
        return (key.hasPrefix("local:") || key.hasPrefix("group:")) && (p==path || p.hasPrefix(path+"/"))
    }
    itemTags=itemTags.filter{!inside($0.key)};folderSymbols=folderSymbols.filter{!inside($0.key)}
    documentOpeners=documentOpeners.filter{!inside($0.key)}
    comments=comments.filter{!inside($0.key)};lastOpened=lastOpened.filter{!inside($0.key)}
    updateCopiedFiles{$0==path || $0.hasPrefix(path+"/") ? nil:$0}
}
func eraseFiles(_ paths:[String]) {
    let paths=paths.filter(inTrash)
    guard !paths.isEmpty,!working else {return}
    ask("Delete "+quoted(paths)+"?",paths.count==1 ? "This deletes it immediately. You can’t undo this.":"This deletes them immediately. You can’t undo this.",["Delete","Cancel"],destroys:true){choice,_ in
        guard choice==0,!editing(paths) else {return}
        var left=0
        for path in paths {if volume.erase(path) {forget(path)} else {left+=1}}
        hear(.trash);showFiles([])
        if left>0 {complain("\(left) of \(paths.count) items couldn’t be deleted.")}
    }
}
func emptyTrash() {
    guard volume.trashCount>0,!working else {return}
    ask("Empty the Trash?","The items in it will be deleted. You can’t undo this.",["Empty Trash","Cancel"],destroys:true){choice,_ in
        guard choice==0,!editing(["Trash"]) else {return}
        let left=volume.emptyTrash()
        if left==0 {forget("Trash");trashOrigins=[:]}
        hear(.trash);showFiles([])
        if left>0 {complain("\(left) items couldn’t be deleted.")}
    }
}
/// Gives the reason when it can't be done.
func rename(_ path:String,to wanted:String)->String? {
    let old=NativeVolume.name(path),base=NativeVolume.parent(path)
    guard !working,!editing([path]) else {return nil}
    let ext=volume.isFolder(path) ? "":old.lastIndex(of:".").map{String(old[$0...])} ?? ""
    guard NativeVolume.valid(wanted) else {return "“\(wanted)” can’t be used as a name."}
    let next=wanted.hasSuffix(ext) ? wanted:wanted+ext
    if next==old {return nil}
    if volume.exists(base+"/"+next) {return "The name “\(next)” is already taken. Please choose a different name."}
    guard relocate(path,base,next) else {return "The item can’t be renamed."}
    settled("Rename",[.move(path,base+"/"+next)],select:[base+"/"+next]);return nil
}
func newFolder(_ whereAt:String) {
    if whereAt=="home" || OtherPlace.has(whereAt) {createAccountFolder(whereAt);return}
    showPrompt("New Folder","Nautica OS Native  ›  "+whereAt,"Create",volume.unused("untitled folder",in:whereAt,directory:true)){name in
        guard volume.createFolder(whereAt,name) else {return "Choose a valid, unused folder name."}
        settled("New Folder",[.made(whereAt+"/"+name,nil)],select:[whereAt+"/"+name])
        return nil
    }
}
func newFile(_ path:String,_ step:String) {settled(step,[.made(path,nil)],select:[path])}

// MARK: Copying and moving into a folder

func pasteFiles(_ place:String,move:Bool=false) {
    let clip=fileClip,selection=fileCopyNumber
    if !clip.paths.isEmpty,OtherPlace.has(place) || clip.paths.contains(where:OtherPlace.has) {carry(clip.paths,to:place);return}
    guard writableFolder(place) else {beep();return}
    let paths=clip.paths.filter(volume.exists)
    if paths.isEmpty {
        if clip.paths.isEmpty && canPasteMedia {pasteMedia(place)}
        else if clip.paths.isEmpty {pasteDocument(place)} else {complain("The copied items are no longer there.")}
        return
    }
    let moving=(move || clip.cut) && !paths.contains{$0.hasPrefix("Clipboard/")}
    transfer(paths,to:place,move:moving){
        // What was moved can't be pasted again, neither as files nor by its names.
        if moving,selection==fileCopyNumber,!fileClip.paths.isEmpty {pasteboard=""}
    }
}
func duplicateFiles(_ paths:[String]) {
    let paths=paths.filter{!inTrash($0)}
    guard !paths.isEmpty,!working else {return}
    fileJob=FileJob("Duplicating "+quoted(paths),"Duplicate of "+quoted(paths),paths.map{FileJob.Item(path:$0,folder:NativeVolume.parent($0),move:false,replacing:nil)})
    stepFiles()
}
func transfer(_ list:[String],to folder:String,move:Bool,done:@escaping ()->Void={}) {
    if OtherPlace.has(folder) || list.contains(where:OtherPlace.has) {carry(list,to:folder);return}
    let paths=outermost(list).filter{!move || NativeVolume.parent($0) != folder}
    guard !paths.isEmpty,!working else {return}
    if folder=="Trash" && move {trashFiles(paths);return}
    guard writableFolder(folder) else {complain("Files can’t be put here.");return}
    if move && editing(paths) {return}
    for path in paths {
        if let problem=volume.obstacle(path,into:folder) {complain("“"+NativeVolume.name(path)+"”: "+problem.rawValue);return}
    }
    var conflicts=[String:FileRevision]()
    for path in paths where NativeVolume.parent(path) != folder {
        conflicts[path]=volume.revision(folder+"/"+NativeVolume.name(path))
    }
    var items=[FileJob.Item]()
    // All questions come first. Nothing is touched before the last one is answered.
    func settle(_ index:Int,_ all:Bool?) {
        for i in index..<paths.count {
            let path=paths[i],name=NativeVolume.name(path),there=folder+"/"+name
            func add(_ replace:Bool) {items.append(FileJob.Item(path:path,folder:folder,move:move,replacing:replace ? conflicts[path]:nil))}
            guard conflicts[path] != nil else {add(false);continue}
            // An item inside the one that it would replace can't do that.
            let inside=path.hasPrefix(there+"/")
            if let all=all,!(all && inside) {add(all);continue}
            let more=paths[(i+1)...].contains{conflicts[$0] != nil}
            ask("An item named “"+gpu.fitted(name,190,13,face:.bold)+"” already exists in this location.",
                inside ? "Both can be kept, and the new one gets a number.":"Do you want to replace it with the one you’re "+(move ? "moving":"copying")+"? The item that is there now goes to the Trash.",
                inside ? ["Keep Both","Stop"]:["Keep Both","Replace","Stop"],tick:more ? "Apply to All":nil){choice,all in
                let replace = !inside && choice==1
                if choice==(inside ? 1:2) {return}
                add(replace);settle(i+1,all ? replace:nil)
            }
            return
        }
        let targets=items.compactMap{$0.replacing != nil ? $0.target:nil}
        guard !working,!editing(move ? paths+targets:targets) else {return}
        fileJob=FileJob((move ? "Moving ":"Copying ")+quoted(paths)+" to “"+NativeVolume.name(folder)+"”",(move ? "Move of ":"Copy of ")+quoted(paths),items,done)
        stepFiles()
    }
    settle(0,nil)
}
final class FileJob {
    struct Item {
        let path:String,folder:String,move:Bool,replacing:FileRevision?
        var target:String {folder+"/"+NativeVolume.name(path)}
    }
    let words:String,name:String,began=frame_time(),total:Int
    private let done:()->Void
    private var items:[Item],copy:FilePreparation?,ready=0,parts=[FilePart](),made=[String]()
    init(_ words:String,_ name:String,_ items:[Item],_ done:@escaping ()->Void={}) {
        self.words=words;self.name=name;self.items=items.reversed();self.done=done
        total=items.filter{!$0.move}.reduce(0){$0+(volume.survey($1.path)?.bytes ?? 0)}
    }
    var progress:Int {ready+(copy?.progress ?? 0)}
    private func place(_ item:Item,_ prepared:FileCopy?) throws(FileProblem) {
        let original=NativeVolume.name(item.path),beside=NativeVolume.parent(item.path)==item.folder
        if item.move && hasOpenDocument(item.path) {throw .refused}
        let name=item.replacing != nil ? original:volume.unused(original,in:item.folder,copy:beside,directory:volume.isFolder(item.path))
        let target=item.folder+"/"+name
        func install() throws(FileProblem) {
            if let prepared {try prepared.finish(as:name)}
            else if !volume.move(item.path,to:item.folder,name:name) {throw volume.exists(item.path) ? .failed:.missing}
        }
        if let expected=item.replacing {
            guard !hasOpenDocument(target) else {throw .refused}
            try volume.replacing(target,expected:expected,kept:{saved in
                didRelocate(target,"Trash",NativeVolume.name(saved))
                parts.append(.move(target,saved))
            },install:install)
        } else {try install()}
        if item.move {
            didRelocate(item.path,item.folder,name)
            parts.append(.move(item.path,target))
        } else {parts.append(.made(target,nil))}
        made.append(target)
        if prepared?.synced==false {throw .sync}
    }
    /// Works for a few milliseconds of a frame.
    func work()->Bool {
        let until=frame_time()+0.008
        do throws(FileProblem) {
            while frame_time()<until {
                guard let item=items.last else {end();return false}
                if item.move {try place(item,nil)}
                else {
                    if copy==nil {
                        guard total-ready<volume.free else {throw .space}
                        copy=FilePreparation(volume,item.path,into:item.folder)
                    }
                    guard let prepared=try copy?.take() else {return true}
                    try place(item,prepared)
                    ready+=prepared.total;copy=nil
                }
                items.removeLast()
            }
            return true
        } catch {
            let failed=items.last.map{NativeVolume.name($0.path)} ?? ""
            end(complete:false);complain("“"+failed+"”: "+error.rawValue);return false
        }
    }
    func end(complete:Bool=true) {
        copy?.cancel();copy=nil;items=[]
        settled(name,parts,select:made)
        if !made.isEmpty {hear(.drop)}
        if complete {done()}
    }
}
var fileJob:FileJob?
func stepFiles() {
    guard let job=fileJob else {return}
    if !job.work() {fileJob=nil}
    dirty()
}
func stopFiles() {
    stopOther()
    guard let job=fileJob else {return}
    fileJob=nil;job.end(complete:false);dirty()
}
/// A copy under way, by Native itself or by the host.
struct FileProgress {let words:String,began:Double,progress:Int,total:Int,stop:()->Void}
private var panelShift=(x:0,y:0)
func filePanel() {
    guard let job=fileJob.map({FileProgress(words:$0.words,began:$0.began,progress:$0.progress,total:$0.total,stop:stopFiles)}) ?? otherProgress else {panelShift=(0,0);return}
    guard frame_time()-job.began>0.7 else {return}
    let home=windowBox(finderID) ?? full
    let b=Box(max(8,min(width-408,home.cx-200+panelShift.x)),max(Metric.barHeight+8,min(height-102,home.cy-47+panelShift.y)),400,94)
    drawing="";alertPanel(b)
    button(b){
        let from=(x:pointerX-panelShift.x,y:pointerY-panelShift.y)
        slide={_ in panelShift=(pointerX-from.x,pointerY-from.y)}
    }
    gpu.text(gpu.fitted(job.words,368,13,face:.semibold),b.x+16,b.y+25,13,ink,true)
    let bar=b.child(16,46,341,5)
    gpu.rect(bar,colors.track.rgb,2)
    gpu.rect(bar.child(0,0,max(5,bar.w*job.progress/max(1,job.total)),5),tint,2)
    let stop=b.child(366,39,18,18)
    let over=button(stop.inset(-3),job.stop)
    gpu.paint(stop,over ? colors.track:colors.fill,9);symbol("close",stop.cx,stop.cy,10,over ? ink:muted)
    func size(_ n:Int)->String {n<1_000_000 ? "\(n/1000) KB":n<1_000_000_000 ? "\(n/100_000)".tenths+" MB":"\(n/100_000_000)".tenths+" GB"}
    var note=size(job.progress)+" of "+size(job.total)
    let spent=frame_time()-job.began
    if spent>2 && job.progress>0 {
        let left=spent*Double(job.total-job.progress)/Double(job.progress)
        note+=" – About "+(left<55 ? "\(max(5,Int(left/5+0.5)*5)) seconds":left<90 ? "1 minute":"\(Int(left/60+0.5)) minutes")
    }
    gpu.text(note,b.x+16,b.y+71,11,muted)
}
private extension String {
    var tenths:String {count<2 ? "0."+self:String(dropLast())+"."+String(last!)}
}

// MARK: Undo

func turnFiles(back:Bool) {
    let moves=fileHistory.moves(back:back)
    guard !moves.isEmpty else {beep();return}
    if moves.contains(where:{OtherPlace.has($0.from) || OtherPlace.has($0.to ?? "")}) {turnShared(moves,back:back);return}
    guard !working,!editing(moves.map{$0.from}) else {return}
    var taken=[(from:String,to:String)](),trashed=[String?](),problem=""
    for move in moves {
        var place:String?
        if let to=move.to {
            if !volume.exists(move.from) {problem="“"+NativeVolume.name(to)+"” is no longer where it was put.";break}
            if volume.exists(to) {problem="Another item named “"+NativeVolume.name(to)+"” is there now.";break}
            if makeFolder(NativeVolume.parent(to)),relocate(move.from,NativeVolume.parent(to),NativeVolume.name(to)) {place=to}
        } else if volume.exists(move.from) {place=discard(move.from)}
        guard let place=place else {problem="“"+NativeVolume.name(move.from)+"” is no longer there.";break}
        trashed.append(move.to==nil ? place:nil);taken.append((move.from,place))
    }
    if !problem.isEmpty {
        // All of a step, or nothing of it.
        for step in taken.reversed() {_=relocate(step.to,NativeVolume.parent(step.from),NativeVolume.name(step.from))}
        fileHistory.drop(back:back);showFiles([])
        complain("This can’t be "+(back ? "undone":"done again")+". "+problem);return
    }
    fileHistory.turned(back:back,trashed:trashed)
    let shown=taken.map{$0.to}.filter{!inTrash($0)}
    hear(shown.isEmpty ? .trash:.drop);showFiles(shown)
}

// MARK: The menus

func finderEditMenu()->[MenuItem] {
    let keys=chosenKeys,paths=filePaths(keys),place=page.isEmpty ? "Desktop":folder
    let back=fileHistory.undo,again=fileHistory.redo
    let filled=fileClip.paths.isEmpty ? writableFolder(place) && (canPasteMedia || !pasteboard.isEmpty):receives(place,fileClip.paths)
    let copied=copyPaths(keys)
    return [MenuItem(back.map{"Undo "+$0} ?? "Undo","⌘Z",enabled:back != nil){turnFiles(back:true)},
            MenuItem(again.map{"Redo "+$0} ?? "Redo","⇧⌘Z",enabled:again != nil){turnFiles(back:false)},.divider,
            MenuItem("Cut","⌘X",enabled:!paths.isEmpty){copyFiles(paths,cut:true)},
            MenuItem("Copy","⌘C",enabled:!copied.isEmpty){copyFiles(copied)},
            MenuItem(pasteTitle,"⌘V",enabled:filled){pasteFiles(place)},
            MenuItem(fileClip.paths.count>1 ? "Move Items Here":"Move Item Here","⌥⌘V",enabled:writableFolder(place) && !fileClip.paths.isEmpty && !fileClip.paths.contains{OtherPlace.has($0) || $0.hasPrefix("Clipboard/")}){pasteFiles(place,move:true)},
            MenuItem("Copy as Pathname","⌥⌘C",enabled:!paths.isEmpty){pasteboard=paths.joined(separator:"\n")},.divider,
            MenuItem("Select All","⌘A",enabled:!visibleRows.isEmpty){selectAllFiles()},
            MenuItem("Deselect All","⌥⌘A",enabled:!keys.isEmpty){selectedItem=""},.divider,
            MenuItem("Find…","⌘F",action:findInFinder)]
}
var pasteTitle:String {fileClip.paths.isEmpty ? "Paste":fileClip.paths.count==1 ? "Paste Item":"Paste \(fileClip.paths.count) Items"}
/// The keys of the Edit menu, in Finder and on the desktop.
func fileShortcut(_ key:Int32,_ shift:Bool)->Bool {
    if searchTyping {return false}
    let paths=filePaths(chosenKeys),place=page.isEmpty ? "Desktop":folder,option=pressedSelection.option
    switch key {
    case 97:if option {selectedItem=""} else {selectAllFiles()}
    case 99:if option {if !paths.isEmpty {pasteboard=paths.joined(separator:"\n")}} else {copyFiles(copyPaths(chosenKeys))}
    case 120:copyFiles(paths,cut:true)
    case 118:pasteFiles(place,move:option && !fileClip.paths.isEmpty)
    case 122,90:turnFiles(back:!shift)
    case 100:duplicateFiles(paths)
    case 0xff08,0xffff:
        if shift {emptyTrash()} else if paths.contains(where:inTrash) {eraseFiles(paths)} else {fileAction("Move to Trash",chosenItem)}
    default:return false
    }
    return true
}

// MARK: Dragging
