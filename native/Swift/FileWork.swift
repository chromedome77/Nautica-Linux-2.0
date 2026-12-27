import PacificNativeKit
import Glibc

// MARK: Selection

/// The item that was chosen last. Setting it chooses only this one; choose() keeps several.
var selectedItem="" {didSet{fileSelection=selectedItem.isEmpty ? []:[selectedItem];selectionAnchor=selectedItem}}
private(set) var fileSelection=Set<String>()
private(set) var selectionAnchor=""
private var collapseTo=""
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
private var held:(more:Bool,range:Bool,option:Bool) {
    let m=terminal_modifiers()
    return (m&12 != 0,m&1 != 0,m&2 != 0)
}
/// A press on an item. Several that are chosen stay so until the button is let go, because they may be dragged.
func pressItem(_ key:String) {
    if focusField=="files" {resultFocus=true}
    let now=frame_time(),keys=held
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

/// A question stays with the window it is about, as a sheet on a Mac: only that window waits, everything else goes on.
/// One about the whole computer has no window. It stands in the middle of the screen and comes first.
struct Question {
    let title:String,icon:String,buttons:[String]
    var detail:String
    /// The first button is the one that Return presses, and the last one is for Escape.
    let tick:String?
    var ticked=false
    let destroys:Bool
    var form:NameSheet?=nil
    let answer:(Int,Bool)->Void
}
struct NameSheet {
    let title:String,detail:String,action:String
    var entry:NameEntry,label="",secure=false,extra:(name:String,run:()->Void)?=nil
    let commit:(String)->String?
}
/// By window, and "" for the computer. The desktop has no window either.
var questions=[String:Question]()
private var facingKey:String? {questions[""] != nil ? "":questions[page] != nil ? page:nil}
/// The question that the keyboard answers.
var facing:Question? {facingKey.flatMap{questions[$0]}}
var asking:Bool {facingKey != nil}
/// Nothing else can be used until this is answered.
var alerting:Bool {questions[""] != nil}
var inputSheet:NameSheet? {
    get {facing?.form}
    set {if let key=facingKey,let form=newValue {questions[key]!.form=form}}
}
/// `over` is the window that asks, by default the one in front. The icon is that of its app.
func ask(_ title:String,_ detail:String,over:String?=nil,icon:String?=nil,_ buttons:[String],destroys:Bool=false,tick:String?=nil,_ answer:@escaping (Int,Bool)->Void) {
    let window=over ?? page
    overlay=""
    questions[window]=Question(title:title,icon:icon ?? (window.isEmpty ? "files":appID(window)),buttons:buttons,detail:detail,tick:tick,destroys:destroys,answer:answer)
    dirty()
}
func showPrompt(_ title:String,_ detail:String,_ action:String,_ initial:String,over:String?=nil,label:String="",secure:Bool=false,
                extra:(name:String,run:()->Void)?=nil,_ commit:@escaping (String)->String?) {
    overlay=""
    questions[over ?? page]=Question(title:title,icon:"",buttons:[],detail:detail,tick:nil,destroys:false,
        form:NameSheet(title:title,detail:detail,action:action,entry:NameEntry(initial),label:label,secure:secure,extra:extra,commit:commit),answer:{_,_ in})
    dirty()
}
private func take()->Question? {
    guard let key=facingKey else {return nil}
    dirty()
    return questions.removeValue(forKey:key)
}
private func reply(_ index:Int) {
    guard let window=facingKey,let asked=take() else {return}
    if index==asked.buttons.count-1 {cancelQuit(appID(window))}
    asked.answer(index,asked.ticked)
}
private func cancelForm() {if let window=facingKey {cancelQuit(appID(window));_=take()}}
private func acceptForm() {
    guard let key=facingKey,var asked=take(),let form=asked.form else {return}
    if let problem=form.commit(form.entry.value) {
        asked.form!.entry.fail(problem)
        questions[key]=asked;beep()
    }
}
func questionKey(_ key:Int32,_ code:Int32=0,command:Bool=false) {
    guard let asked=facing else {return}
    if var form=asked.form {
        if form.secure && command && (key==99 || key==120) {return}
        var held=command && key==118 ? pasteboard:""
        let step=form.entry.press(key,code,command:command,shift:shift_pressed() != 0,clipboard:&held)
        if command && (key==99 || key==120) && !held.isEmpty {pasteboard=held}
        inputSheet=form;dirty()
        if step == .accept {acceptForm()} else if step == .cancel {cancelForm()}
    } else if key==0xff0d {reply(asked.destroys ? asked.buttons.count-1:0)}
    else if key==0xff1b || (command && key==46) {reply(asked.buttons.count-1)}
    else if key==32 && !command && asked.tick != nil,let k=facingKey {questions[k]!.ticked.toggle();dirty()}
}
/// ⌘ and a key while a sheet waits: its own window does nothing, but other apps and windows stay in reach.
func questionPasses(_ key:Int32)->Bool {
    !alerting && [0xff09,0xfe20,96,126,104,109,32].contains(key)
}
private func measured(_ text:String,_ size:Int,_ face:QuestionFace)->Int {gpu.measure(text,size,face:face == .bold ? .bold:face == .medium ? .medium:.regular)}
func alertPanel(_ b:Box) {
    sheet(b,11)
}
/// Drawn right after its window, so that windows in front of it cover the sheet too. The window can still be moved,
/// resized and minimized, as on a Mac, and does nothing else.
func windowQuestion(_ id:String,from firstHit:Int) {
    guard let asked=questions[id],let b=windowBox(id) else {return}
    let edges=hits[firstHit...].filter{!$0.edges.isEmpty},whole=isTiled(id)
    hits.removeSubrange(firstHit...)
    textAreas.removeAll{$0.window==id}
    gpu.rect(b,0,whole ? 0:Metric.windowRadius,dark ? 0.3:0.16)
    button(b){beep()}
    if compactFrames {
        let bar=DiminutiveTitleBar(b,threeControls:true)
        if !whole {button(bar.title){drag=(id,pointerX-b.x,pointerY-b.y)}}
        if id != "about" {button(bar.minimize!){closePage(id,true)}}
    } else {
        if !whole {button(Box(b.x,b.y,b.w,isSticky(id) ? StickyNote.strip:Metric.titleHeight)){drag=(id,pointerX-b.x,pointerY-b.y)}}
        if !isSticky(id) {button(DesktopLayout.lightTarget(DesktopLayout.light(b,appID(id),1))){closePage(id,true)}}
    }
    hits+=edges
    questionBox(asked,id)
}
func alertView() {
    guard let asked=questions[""] else {return}
    hits.removeAll(keepingCapacity:true)
    questionBox(asked,"")
}
private func questionBox(_ asked:Question,_ window:String) {
    let home=window.isEmpty ? nil:windowBox(window)
    if let form=asked.form {formBox(form,window,home);return}
    let l=QuestionLayout(title:asked.title,detail:asked.detail,tick:asked.tick,buttons:asked.buttons,over:home,in:full,top:Metric.barHeight,measure:measured)
    alertPanel(l.panel);button(l.panel){}
    let badge=l.badge
    if asked.icon=="logo" {gpu.icon("logo-frame-large",badge.cx,badge.cy,64,ink);gpu.icon("logo-letter-large",badge.cx,badge.cy,64,ink)}
    else {gpu.icon(app(asked.icon).icon,badge.cx,badge.cy,64)}
    for t in l.title {gpu.text(t.text,t.x,t.y,13,ink,center:true,face:.bold)}
    for t in l.detail {gpu.text(t.text,t.x,t.y,11,ink,center:true)}
    if let tick=l.tick {
        button(tick.row){questions[window]?.ticked.toggle()}
        card(tick.box,4,asked.ticked ? tint:colors.field.rgb,asked.ticked ? tint:colors.keyline.rgb)
        if asked.ticked {symbol("check",tick.box.cx,tick.box.cy,12,0xffffff)}
        gpu.text(asked.tick!,tick.box.right+6,tick.row.cy,tick.size,ink)
    }
    for (i,r) in l.buttons.enumerated() {alertButton(r,asked.buttons[i],main:i==0 && !asked.destroys,red:(i==0 && asked.destroys) || asked.buttons[i]=="Don’t Save"){reply(i)}}
}
private func alertButton(_ r:Box,_ name:String,main:Bool=false,red:Bool=false,_ action:@escaping ()->Void) {
    let over=button(r,action)
    if main {gpu.rect(r,titleTheme?.primary ?? tint,6);if over {gpu.rect(r,0xffffff,6,0.08)}}
    else {gpu.rect(r,ink,6,over ? 0.17:0.13)}
    gpu.text(name,r.cx,r.cy,13,main ? 0xffffff:red ? (dark ? 0xfc6e67:0xc72b26):ink,center:true,face:.medium)
}
private func formBox(_ form:NameSheet,_ window:String,_ home:Box?) {
    let l=QuestionLayout(form:form.title,detail:form.detail,label:form.label,action:form.action,extra:form.extra?.name,over:home,in:full,top:Metric.barHeight,measure:measured)
    alertPanel(l.panel);button(l.panel){}
    for t in l.title {gpu.text(t.text,t.x,t.y,13,ink,face:.bold)}
    for t in l.detail {gpu.text(t.text,t.x,t.y,11,muted)}
    gpu.text(form.label,l.label.x,l.label.y,13,ink)
    let field=l.field,mine=facingKey==window,entry=form.entry
    card(field,6,colors.field.rgb,mine ? tint:colors.keyline.rgb)
    var display=entry
    if form.secure {
        display=NameEntry(String(repeating:"•",count:entry.value.count))
        display.move(entry.anchor);display.move(entry.caret,extend:true)
    }
    let from=drawEntry(display,field.inset(5),13,active:mine)
    if mine {promptArea=field}
    button(field){inputSheet?.entry.move(gpu.column(display.value,pointerX-field.x-8+from,13),extend:shift_pressed() != 0)}
    gpu.text(entry.error,l.error.x,l.error.y,11,0xff5548,limit:386)
    alertButton(l.buttons[0],form.action,main:true,acceptForm)
    alertButton(l.buttons[1],"Cancel",cancelForm)
    if let extra=form.extra {alertButton(l.buttons[2],extra.name,red:extra.name=="Delete"){if take() != nil {extra.run()}}}
}

// MARK: Work on files

var fileHistory=FileHistory(),trashOrigins=[String:String](),trashFull=false
func filePaths(_ keys:[String])->[String] {
    outermost(keys.filter{$0.hasPrefix("local:") || $0.hasPrefix("group:")}.map{String($0.dropFirst(6))})
}
private func quoted(_ paths:[String])->String {paths.count==1 ? "“"+NativeVolume.name(paths[0])+"”":"\(paths.count) items"}
func fileKey(_ path:String)->String {OtherPlace.has(path) ? otherKey(path):(volume.isFolder(path) ? "group:":"local:")+path}
private func inTrash(_ path:String)->Bool {path.hasPrefix("Trash/")}
/// Files that are open for writing stay where they are.
private func editing(_ paths:[String])->Bool {
    guard editors.values.contains(where:{open in paths.contains{open.path==$0 || open.path.hasPrefix($0+"/")}}) else {return false}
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
    let next=folder+"/"+name
    FolderTags.move(&itemTags,from:path,to:next)
    FolderTags.move(&folderSymbols,from:path,to:next)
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
    return true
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
    guard folder.contains("/"),folder != utilityFolder,folder != outsideFolder,isLibrary,indexByFolder[folder]==nil,!volume.isFolder(folder) else {return}
    var up=NativeVolume.parent(folder)
    while up.contains("/") && !volume.isFolder(up) {up=NativeVolume.parent(up)}
    tabs.visit(up);scroll=0
}
func trashFiles(_ paths:[String]) {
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
    fileJob=FileJob("Duplicating "+quoted(paths),"Duplicate of "+quoted(paths),paths.map{FileJob.Item(path:$0,folder:NativeVolume.parent($0),move:false,replace:false)})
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
    let taken=paths.filter{NativeVolume.parent($0) != folder && volume.exists(folder+"/"+NativeVolume.name($0))}
    var items=[FileJob.Item]()
    // All questions come first. Nothing is touched before the last one is answered.
    func settle(_ index:Int,_ all:Bool?) {
        for i in index..<paths.count {
            let path=paths[i],name=NativeVolume.name(path),there=folder+"/"+name
            func add(_ replace:Bool) {items.append(FileJob.Item(path:path,folder:folder,move:move,replace:replace))}
            guard taken.contains(path) else {add(false);continue}
            // An item inside the one that it would replace can't do that.
            let inside=path.hasPrefix(there+"/")
            if let all=all,!(all && inside) {add(all);continue}
            let more=taken.firstIndex(of:path)!+1<taken.count
            ask("An item named “"+gpu.fitted(name,190,13,face:.bold)+"” already exists in this location.",
                inside ? "Both can be kept, and the new one gets a number.":"Do you want to replace it with the one you’re "+(move ? "moving":"copying")+"? The item that is there now goes to the Trash.",
                inside ? ["Keep Both","Stop"]:["Keep Both","Replace","Stop"],tick:more ? "Apply to All":nil){choice,all in
                let replace = !inside && choice==1
                if choice==(inside ? 1:2) || (replace && editing([there])) {return}
                add(replace);settle(i+1,all ? replace:nil)
            }
            return
        }
        guard !working else {return}
        fileJob=FileJob((move ? "Moving ":"Copying ")+quoted(paths)+" to “"+NativeVolume.name(folder)+"”",(move ? "Move of ":"Copy of ")+quoted(paths),items,done)
        stepFiles()
    }
    settle(0,nil)
}
final class FileJob {
    struct Item {let path:String,folder:String,move:Bool,replace:Bool}
    let words:String,name:String,began=frame_time(),total:Int
    private let done:()->Void
    private var items:[Item],copy:FileCopy?,ready=0,parts=[FilePart](),made=[String]()
    init(_ words:String,_ name:String,_ items:[Item],_ done:@escaping ()->Void={}) {
        self.words=words;self.name=name;self.items=items.reversed();self.done=done
        total=items.filter{!$0.move}.reduce(0){$0+(volume.survey($1.path)?.bytes ?? 0)}
    }
    var progress:Int {ready+(copy?.done ?? 0)}
    private func place(_ item:Item) throws(FileProblem)->String {
        let name=NativeVolume.name(item.path),beside=NativeVolume.parent(item.path)==item.folder
        if item.replace && volume.exists(item.folder+"/"+name) {
            guard let kept=discard(item.folder+"/"+name) else {throw .refused}
            parts.append(.move(item.folder+"/"+name,kept));return name
        }
        return volume.unused(name,in:item.folder,copy:beside,directory:volume.isFolder(item.path))
    }
    /// Gives false when there is nothing left to do.
    private func step() throws(FileProblem)->Bool {
        guard let item=items.last else {return false}
        if item.move {
            let name=try place(item),target=item.folder+"/"+name
            guard relocate(item.path,item.folder,name) else {throw volume.exists(item.path) ? .failed:.missing}
            parts.append(.move(item.path,target));made.append(target);items.removeLast()
        } else if let copy=copy {
            if try copy.step() {
                let name=try place(item)
                try copy.finish(as:name)
                parts.append(.made(item.folder+"/"+name,nil));made.append(item.folder+"/"+name)
                ready+=copy.total;self.copy=nil;items.removeLast()
            }
        } else {
            guard total-ready<volume.free else {throw .space}
            copy=try FileCopy(volume,item.path,into:item.folder)
        }
        return true
    }
    /// Works for a few milliseconds of a frame.
    func work()->Bool {
        let until=frame_time()+0.008
        do throws(FileProblem) {
            while frame_time()<until {if try !step() {end();return false}}
            return true
        } catch {
            let failed=items.last.map{NativeVolume.name($0.path)} ?? ""
            end(complete:false);complain("“"+failed+"”: "+error.rawValue);return false
        }
    }
    func end(complete:Bool=true) {
        copy?.discard();copy=nil;items=[]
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
    let copied=paths+otherPaths(keys)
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
    let paths=filePaths(chosenKeys),place=page.isEmpty ? "Desktop":folder,option=held.option
    switch key {
    case 97:if option {selectedItem=""} else {selectAllFiles()}
    case 99:if option {if !paths.isEmpty {pasteboard=paths.joined(separator:"\n")}} else {copyFiles(paths+otherPaths(chosenKeys))}
    case 120:copyFiles(paths,cut:true)
    case 118:pasteFiles(place,move:option && !fileClip.paths.isEmpty)
    case 122,90:turnFiles(back:!shift)
    case 100:duplicateFiles(paths)
    case 0xff08,0xffff:
        if shift {emptyTrash()} else if paths.contains(where:inTrash) {eraseFiles(paths)} else {trashFiles(paths)}
    default:return false
    }
    return true
}

// MARK: Dragging

struct FileDrag {
    let paths:[String],lead:String,x:Int,y:Int
    var active=false,rest="",since=0.0
    var thumbnail:Int?
    /// A place that only exists in Finder, such as Applications. It goes into the sidebar and nowhere else.
    var fixed=false
    /// Chosen text instead of files, its styles, and the window and range it comes from.
    var text="",styles=[UInt8](),from="",range=0..<0
    /// Another program carries it, and draws it too.
    var visitor:Arrival?=nil
    /// Between the variants a drag always copies.
    func crosses(_ place:String)->Bool {OtherPlace.has(place) || paths.contains(where:OtherPlace.has)}
}
struct Marquee {
    let x:Int,y:Int,offset:Int,before:Set<String>,finder:Bool
    var active=false,moved=0.0
}
/// A place that takes what is dragged: a folder, or with `take` anything else. A line shows where it goes in between.
struct DropArea {let box:Box,folder:String,radius:Int,window:String,tab:Int?;var line=false,app="",body=false,take:(()->Void)?=nil}
var dragCopies:Bool {held.option || fileDrag?.thumbnail != nil}
var fileDrag:FileDrag?,marquee:Marquee?
var dropAreas=[DropArea]()
/// Where each item of Finder's list lies now, also one that is scrolled out of sight.
var finderSpot:((Int)->Box)?,finderPitch=1,finderOffset=0,finderBody=Box(0,0,0,0)
func dropPlace(_ b:Box,_ folder:String,_ radius:Int=5,window:String?=nil,tab:Int?=nil) {
    if fileDrag?.active==true {dropAreas.append(DropArea(box:b.intersection(gpu.clip),folder:folder,radius:radius,window:window ?? drawing,tab:tab))}
}
private func folderOf(_ key:String)->String? {
    if key.hasPrefix("group:") {return String(key.dropFirst(6))}
    return NativeVolume.roots.contains(key) || OtherPlace.has(key) ? key:nil
}
func startMarquee(finder:Bool) {
    let more=held.more || held.range
    if !more {selectedItem=""}
    marquee=Marquee(x:pointerX,y:pointerY,offset:finderOffset,before:more ? fileSelection:[],finder:finder)
}
func dropTarget()->DropArea? {
    guard let drag=fileDrag,full.has(pointerX,pointerY) else {return nil}
    let x=pointerX,y=pointerY,copy=held.option
    func allowed(_ place:String)->Bool {
        if drag.fixed {return false}
        if let v=drag.visitor {return (v.file || v.text || v.addresses) && writableFolder(place)}
        if !drag.text.isEmpty {return writableFolder(place)}
        if drag.crosses(place) {return receives(place,drag.paths) && !drag.paths.allSatisfy{NativeVolume.parent($0)==OtherPlace.path(place)}}
        if place=="Trash" {return drag.paths.contains{!inTrash($0)}}
        guard writableFolder(place),!drag.paths.contains(where:{place==$0 || place.hasPrefix($0+"/")}) else {return false}
        return copy || drag.paths.contains{NativeVolume.parent($0) != place}
    }
    func area(_ window:String,_ items:[(Box,String,String)])->DropArea? {
        let found=dropAreas.last{$0.window==window && $0.box.has(x,y)} ??
            items.last{$0.2==window && $0.0.has(x,y)}.flatMap{item in folderOf(item.1).map{DropArea(box:item.0,folder:$0,radius:7,window:window,tab:nil)}}
        return found.flatMap{allowed($0.folder) ? $0:nil}
    }
    if showDock && dockBox.has(x,y) {return (drag.visitor==nil ? folderPinDrop(drag.paths):nil) ?? area("dock",[]) ?? dockDrop(drag)}
    if let id=shownStack.reversed().first(where:{windowBox($0)?.has(x,y)==true}) {
        guard isFinder(id) else {return windowDrop(id,drag)}
        return asFinder(id) {
        let found=area(id,fileAreas)
        if let row=sidebarDrop(drag.paths,into:found != nil) {return row}
        if let found=found {return found}
        // Over an item that takes nothing, the whole folder is meant.
        return finderBody.has(x,y) && allowed(folder) ? DropArea(box:finderBody.inset(1),folder:folder,radius:3,window:id,tab:nil,body:true):nil
        }
    }
    if y<Metric.barHeight {return nil}
    return area("",desktopAreas.map{($0.0,$0.1,"")}) ?? (allowed("Desktop") ? DropArea(box:Box(0,0,0,0),folder:"Desktop",radius:0,window:"",tab:nil):nil)
}
/// Gives true while the pointer belongs to a drag or to the box.
func fileMotion(_ x:Int,_ y:Int)->Bool {
    if visitMotion() {return true}
    if let drag=fileDrag {
        if !drag.active && max(abs(x-drag.x),abs(y-drag.y))>4 {
            fileDrag?.active=true;collapseTo="";lastClick=0
            if !drag.fixed && !drag.paths.isEmpty && !drag.paths.contains(where:inTrash) {
                _=sendSetting("pacific","\(pointer_press_time())\t"+drag.paths.joined(separator:"\t"))
            }
        }
        if fileDrag?.active==true {dirty();return true}
    }
    guard let box=marquee else {return false}
    if !box.active && max(abs(x-box.x),abs(y-box.y))<4 {return true}
    marquee?.active=true;stretchMarquee();dirty();return true
}
private func marqueeBox()->Box? {
    guard let m=marquee,m.active else {return nil}
    let edge=m.finder ? finderBody:Box(0,Metric.barHeight,width,height-Metric.barHeight)
    let top=m.finder ? m.y-(finderOffset-m.offset)*finderPitch:m.y
    let x=max(edge.x,min(edge.right,pointerX)),y=max(edge.y,min(edge.bottom,pointerY))
    return Box(min(x,m.x),min(y,top),max(1,abs(x-m.x)),max(1,abs(y-top)))
}
private func stretchMarquee() {
    guard let m=marquee,let box=marqueeBox() else {return}
    func touched(_ b:Box)->Bool {let c=b.intersection(box);return c.w>0 && c.h>0}
    let keys=m.finder ? shownKeys.indices.filter{i in finderSpot.map{touched($0(i))} ?? false}.map{shownKeys[$0]}
        :desktopAreas.filter{touched($0.0.inset(6))}.map{$0.1}
    let next=m.before.symmetricDifference(keys)
    if next != fileSelection {choose(next)}
}
/// Drawn last, over everything.
func drawFileDrag() {
    if let m=marquee,m.active {
        if m.finder && maxScroll>0 {
            let by=pointerY<finderBody.y+20 ? -1:pointerY>finderBody.bottom-20 ? 1:0
            if by != 0 {
                if frame_time()-m.moved>0.07 {shift(by);marquee?.moved=frame_time()}
                stretchMarquee();dirty()
            }
        }
        guard let box=marqueeBox() else {return}
        let color=dark || !m.finder ? 0xffffff:0x59595e
        gpu.clipped(m.finder ? finderBody:full) {gpu.rect(box,color,0,0.14);gpu.outline(box,0,color,0.5)}
        return
    }
    guard let drag=fileDrag,drag.active else {return}
    guard full.has(pointerX,pointerY) else {fileDrag?.rest="";return}
    let target=dropTarget()
    if let place=target {
        if place.line {gpu.rect(place.box,tint,1)}
        else if place.box.w>0 {if !place.body {gpu.rect(place.box,tint,place.radius,0.16)};gpu.outline(place.box,place.radius,tint,0.9)}
        // Resting on a folder opens it, so that a file can go deeper.
        let springs=place.take==nil && drag.text.isEmpty && place.window != "dock" && place.folder != "Trash" && !place.body && (!isFinder(place.window) || place.window==page) && drag.visitor==nil && (place.folder != folder || !isFinder(page))
        let id=springs ? place.folder:""
        if drag.rest != id {fileDrag?.rest=id;fileDrag?.since=frame_time()}
        else if springs && frame_time()-drag.since>0.75 {
            fileDrag?.rest=""
            if let tab=place.tab {tabs.select(tab);openPage(finderID)} else if place.window != "" || place.box.w>0 {navigate(place.folder)}
        }
        if springs && place.box.w>0 {dirty()}
    } else {fileDrag?.rest=""}
    if drag.visitor != nil {return}
    let count=drag.paths.count,x=pointerX,y=pointerY
    for (n,path) in drag.paths.filter({"local:"+$0 != drag.lead && "group:"+$0 != drag.lead && otherKey($0) != drag.lead}).prefix(2).enumerated().reversed() {
        fileIcon(fileKey(path),x+7+n*6,y+7+n*6,44)
    }
    if !drag.text.isEmpty {
        let text=gpu.fitted(String(drag.text.prefix(60).map{$0.isNewline ? " ":$0}),220,13),chip=Box(x+10,y+6,gpu.measure(text,13)+16,24)
        gpu.rect(chip,panel,5,0.85);gpu.outline(chip,5,stroke);gpu.text(text,chip.x+8,chip.cy,13,ink);return
    }
    fileIcon(drag.lead,x,y,48)
    let name=gpu.fitted(itemTitle(drag.lead),150,12),w=gpu.measure(name,12)+12
    gpu.rect(Box(x-w/2,y+31,w,18),tint,5);gpu.text(name,x,y+40,12,0xffffff,center:true)
    func badge(_ bx:Int,_ text:String,_ color:Int) {
        let w=max(18,gpu.measure(text,11,face:.semibold)+10),b=Box(bx-w/2,y-33,w,18)
        gpu.rect(b,color,9);gpu.text(text,b.cx,b.cy,11,0xffffff,center:true,face:.semibold)
    }
    if count>1 {badge(x+26,String(count),0xff3b30)}
    if let place=target,place.take==nil,dragCopies || drag.crosses(place.folder),place.folder != "Trash" {badge(x-26,"+",0x28a745)}
}
/// A window from which something is dragged stays behind the others, or it would cover the place it is meant for. A click brings it forward.
private var behind=""
func holdBack(_ window:String,_ order:[String]) {
    guard fileDrag != nil,order.contains(window),order.last != window,!on("stage") else {return}
    stack=order;behind=window
}
private func settleFront(_ dropped:String?) {
    guard !behind.isEmpty else {return}
    let id=dropped==nil || dropped==behind ? behind:stack.last ?? ""
    behind="";focus(id);dirty()
}
func fileLift() {
    if !behind.isEmpty {let active=fileDrag?.active==true;settleFront(active ? dropTarget()?.window ?? "none":nil)}
    defer {collapseTo="";fileDrag=nil;marquee=nil}
    if let drag=fileDrag,drag.active {
        dirty()
        guard let place=dropTarget() else {return}
        if let serial=drag.thumbnail,!finishThumbnail(serial,drag.paths[0],open:false) {return}
        let copy=dragCopies
        fileDrag=nil
        if let take=place.take {take()}
        else if !drag.text.isEmpty {saveClipping(drag.text,in:place.folder)}
        else if place.folder=="Trash" {trashFiles(drag.paths)} else {transfer(drag.paths,to:place.folder,move:!copy)}
    } else if let drag=fileDrag,let serial=drag.thumbnail {
        _=finishThumbnail(serial,drag.paths[0],open:true)
    } else if let drag=fileDrag,!drag.text.isEmpty {
        // Chosen text was only clicked.
        if let target=editors[drag.from] ?? stickies[drag.from]?.editor {target.buffer.move(target.place(pointerX,pointerY));target.lastDown=frame_time();dirty()}
    } else if !collapseTo.isEmpty {let at=lastClick;selectedItem=collapseTo;lastClick=at;dirty()}
    else if marquee?.active==true {dirty()}
}
func cancelFileDrag()->Bool {
    guard fileDrag != nil || marquee?.active==true else {return false}
    if let m=marquee {choose(m.before)}
    settleFront("none")
    fileDrag=nil;marquee=nil;collapseTo="";dirty();return true
}
