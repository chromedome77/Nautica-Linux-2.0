import Glibc
import PacificNativeKit

// Terminal windows as on a Mac: each opens straight into a shell of its own, 80 by 24 characters.
// The bridge owns each PTY, screen and scrollback by slot. A window owns only a group of slots.
private enum Phase { case starting, running, finished }
private final class Shell {
    var profile:TerminalProfile
    init(command:String,profile:TerminalProfile) {self.command=command;self.profile=profile}
    var phase=Phase.starting,command=""
    var grid=Box(0,0,0,0),columns=80,rows=24
    var anchor:Int?,end:Int?
    var selection:ClosedRange<Int>? {
        guard let a=anchor,let b=end else {return nil}
        return min(a,b)...max(a,b)
    }
}
private var sessions=[Int32:Shell](),groups=[String:TerminalTabs](),nextWindowID=0
private func activeShell(_ id:String)->Shell? {groups[id].flatMap{sessions[$0.active]}}
var terminalSelecting=false
private enum TerminalHit:Equatable {case address(String),label(String)}
private var pressedLink:(id:String,cell:Int,target:TerminalHit)?
private let usualFont=13
private var terminalFont:Int {Int(prefs["terminalFont"] ?? "") ?? usualFont}
private var advance:Int {max(5,(terminalFont*6+5)/10)}
private var pitch:Int {terminalFont+3}
/// Room around the characters.
private let edge=5

func isTerminal(_ id:String)->Bool {groups[id] != nil}
var frontTerminal:String? {stack.last(where:isTerminal) ?? stashed.last(where:isTerminal)}
/// The calls to Terminal.c that follow are about this window.
@discardableResult private func use(_ id:String)->Bool {
    terminal_select(groups[id]?.active ?? -1) != 0
}
private func clearSelection() {activeShell(page)?.anchor=nil;activeShell(page)?.end=nil;terminalSelecting=false}
private func frame(_ columns:Int,_ rows:Int)->(w:Int,h:Int) {
    let rim=compactFrames ? DiminutiveTitleBar.rim:0
    let header=compactFrames ? DiminutiveTitleBar.height:Metric.titleHeight
    return (columns*advance+2*(TerminalTabs.gutter+rim),header+rim+TerminalTabs.height+rows*pitch+2*edge)
}
private func showTerminal(_ slot:Int32,at point:(Int,Int)?=nil) {
    guard let shell=sessions[slot] else {return}
    nextWindowID+=1
    let id="terminal-"+String(nextWindowID),size=frame(shell.columns,shell.rows)
    groups[id]=TerminalTabs(slot)
    var box=Box(0,0,size.w,size.h)
    if let (x,y)=point {
        box=DesktopLayout.constrained(Box(x-size.w/2,y-16,size.w,size.h),to:desktopWork)
        frames[id]=box;placed.insert(id)
    }
    customSize[id]=box
    openPage(id)
}
var terminalProfiles=TerminalProfiles()
var currentTerminalProfile:TerminalProfile {activeShell(page)?.profile ?? terminalProfiles.standard}
func refreshTerminalThemes() {
    for (slot,shell) in sessions {
        if let profile=terminalProfiles.list.first(where:{$0.id==shell.profile.id}) {
            shell.profile.theme=profile.theme;shell.profile.name=profile.name
        }
        if terminal_select(slot) != 0 {setPalette(shell.profile.theme)}
    }
    use(page)
}
private func setPalette(_ theme:TerminalTheme?) {
    terminal_theme((theme?.light ?? !dark) ? 1:0,Int32(theme?.paper ?? -1),Int32(theme?.ink ?? -1),Int32(theme?.accent ?? -1))
}
func newTerminal(_ command:String="",at folder:String?=nil,tab:Bool=false,profile:TerminalProfile?=nil) {
    var chosen=profile ?? terminalProfiles.standard
    // A Finder launch owns its directory. Built-in commands expect the managed Bash environment.
    let standard=folder != nil || !command.isEmpty
    if standard {chosen.shell = .bash;chosen.folder=folder ?? ""}
    let slot=terminal_open(24,80,chosen.folder,standard ? "":chosen.shell.rawValue)
    guard slot>=0 else {complain(sessions.count>=Int(TERMINALS) ? "Close a Terminal tab before opening another.":"Terminal service unavailable.");return}
    sessions[slot]=Shell(command:command,profile:chosen)
    setPalette(chosen.theme)
    if tab && isTerminal(page) && nodeTitle(page)==nil {
        groups[page]?.add(slot)
        tabChanged()
    } else {showTerminal(slot)}
}
/// A window for a job, without a shell. What runs in it is up to Nodes.swift.
/// `behind`: an agent asked for it, so it must not take the keys of what the person is typing in.
/// With a `desktop` it opens there and is not shown before the person goes there.
func newNodeWindow(_ box:Box?=nil,behind:Bool=false,desktop:Int?=nil)->(id:String,slot:Int32)? {
    let slot=terminal_blank(16,58)
    guard slot>=0 else {complain("Close a Terminal tab before opening another.");return nil}
    let shell=Shell(command:"",profile:terminalProfiles.standard)
    shell.phase = .finished;shell.columns=58;shell.rows=16
    sessions[slot]=shell
    setPalette(shell.profile.theme)
    let away=desktop != nil && desktop != activeDesktop
    if behind,away || !stack.isEmpty,let box {
        nextWindowID+=1
        let id="terminal-"+String(nextWindowID),b=DesktopLayout.constrained(box,to:desktopWork)
        groups[id]=TerminalTabs(slot);frames[id]=b;customSize[id]=b;placed.insert(id)
        if away {parkWindow(id,desktop!)} else {stack.insert(id,at:stack.count-1)}
        use(page);dirty()
        return (id,slot)
    }
    showTerminal(slot)
    if let box {let b=DesktopLayout.constrained(box,to:desktopWork);frames[page]=b;customSize[page]=b;placed.insert(page)}
    return (page,slot)
}
func terminalSize(_ slot:Int32)->(rows:Int,columns:Int) {sessions[slot].map{($0.rows,$0.columns)} ?? (24,80)}
var freeTerminals:Int {Int(TERMINALS)-sessions.count}
func terminalRuns(_ slot:Int32,_ on:Bool) {sessions[slot]?.phase=on ? .running:.finished}
private func tabChanged() {
    terminalSelecting=false;pressedLink=nil;contextLink=nil;tabDrag=nil
    clearInput();dirty()
}
/// What the title bar and the Window menu say: the folder or what a program calls itself, the program, and the size.
func terminalTitle(_ id:String)->String {
    if let title=nodeTitle(id) {return title}
    guard let shell=activeShell(id),use(id) else {return "Terminal"}
    let title=String(cString:terminal_title()),program=String(cString:terminal_program())
    let folder=title.isEmpty || title=="~" ? user:title
    return folder+" — "+(program.isEmpty ? shell.profile.shell.rawValue:program)+" — \(shell.columns)×\(shell.rows)"
}
private func busy(_ slot:Int32)->Bool {terminal_select(slot) != 0 && terminal_busy() != 0}
private func dropShell(_ slot:Int32) {
    if terminal_select(slot) != 0 {terminal_close()}
    sessions[slot]=nil
}
private func closeTab(_ id:String,_ slot:Int32) {
    guard let tabs=groups[id],tabs.slots.contains(slot) else {return}
    if tabs.slots.count==1 {closePage(id);return}
    func remove() {
        guard groups[id]?.take(slot)==true else {return}
        dropShell(slot);tabChanged()
    }
    if busy(slot) {
        ask("Close this tab?","Its running process will terminate. Other tabs will stay open.",over:id,["Terminate","Cancel"],destroys:true) { answer,_ in
            if answer==0 {remove()}
        }
    } else {remove()}
}
func closeTerminal(_ id:String,_ then:@escaping ()->Void)->Bool {
    guard let tabs=groups[id] else {return true}
    let count=tabs.slots.filter(busy).count
    if count>0 {
        openPage(id)
        let detail=tabs.slots.count==1 ? "The running process will terminate.":"All \(tabs.slots.count) tabs will close. Tabs with running processes: \(count)."
        ask("Close this Terminal window?",detail,over:id,["Terminate","Cancel"],destroys:true) { answer,_ in
            let more=quitting
            quitting=false
            guard answer==0 else {return}
            dropTerminal(id);then()
            if more {quitTerminal()}
        }
        return false
    }
    dropTerminal(id)
    return true
}
private func dropTerminal(_ id:String) {
    dropNode(id)
    groups.removeValue(forKey:id)?.slots.forEach(dropShell)
    if contextLink?.id==id {contextLink=nil}
    if tabDrag?.id==id {tabDrag=nil}
    terminalSelecting=false
}
private var quitting=false
/// Closes one window after the other. A question on the way holds it up, and Cancel ends it.
func quitTerminal() {
    quitting=true
    while let id=frontTerminal {
        closePage(id)
        if isTerminal(id) && windowsOf("terminal").contains(id) {return}
    }
    quitting=false
    appEnded("terminal")
}
func endTerminals() {for id in Array(groups.keys) {dropTerminal(id)}}

private func destination(_ id:String,_ shell:Shell,_ cell:Int)->String? {
    guard use(id) else {return nil}
    let row=cell/shell.columns,col=cell%shell.columns
    if let target=terminal_link(Int32(row),Int32(col)) {
        return String(validatingCString:target).flatMap(TerminalLink.target)
    }
    // A path may run through several full-width rows. Don't join lines with trailing blanks.
    func continues(_ r:Int)->Bool {
        r>=0 && r+1<shell.rows && terminal_cell(Int32(r),Int32(shell.columns-1)).chars.0>32 &&
            terminal_cell(Int32(r+1),0).chars.0>32
    }
    var first=row,last=row
    while (row-first)*shell.columns<2048 && continues(first-1) {first-=1}
    while (last-row)*shell.columns<2048 && continues(last) {last+=1}
    var line=[Character](),index=0,c=0
    while c<(last-first+1)*shell.columns {
        let at=terminal_cell(Int32(first+c/shell.columns),Int32(c%shell.columns))
        if c<=(row-first)*shell.columns+col {index=line.count}
        line.append(characters(at).first ?? " ")
        c+=max(1,Int(at.width))
    }
    return TerminalLink.visible(line,at:index)
}

private func hit(_ id:String,_ shell:Shell,_ cell:Int)->TerminalHit? {
    if let url=destination(id,shell,cell) {return .address(url)}
    let row=Int32(cell/shell.columns),col=Int32(cell%shell.columns)
    guard terminal_link(row,col)==nil,terminal_cell(row,col).underline != 0 else {return nil}
    var start=col,end=col
    while start>0 && terminal_cell(row,start-1).underline != 0 {start-=1}
    while end+1<shell.columns && terminal_cell(row,end+1).underline != 0 {end+=1}
    let label=(start...end).map{characters(terminal_cell(row,$0))}.joined()
    return label.isEmpty ? nil:.label(label)
}

func terminalLinkHovered()->Bool {
    guard let s=activeShell(page),s.grid.has(pointerX,pointerY),overlay.isEmpty,!asking,
          !terminalSelecting,use(page) else {return false}
    return hit(page,s,(pointerY-s.grid.y)/pitch*s.columns+(pointerX-s.grid.x)/advance) != nil
}

func liftTerminal(_ x:Int,_ y:Int) {
    if liftWire(x,y) {return}
    if let drag=tabDrag {finishTab(drag,x,y);return}
    defer {pressedLink=nil;terminalSelecting=false}
    guard terminalSelecting,let link=pressedLink,link.id==page,let shell=activeShell(page),
          shell.grid.has(x,y),link.cell==(y-shell.grid.y)/pitch*shell.columns+(x-shell.grid.x)/advance,
          shell.anchor==link.cell,shell.end==link.cell,overlay.isEmpty,!asking,
          hit(page,shell,link.cell)==link.target else {return}
    clearSelection()
    switch link.target {
    case .address(let url):offerLink(url)
    case .label:
        if terminal_click_label(Int32(link.cell/shell.columns),Int32(link.cell%shell.columns))==0 {
            ask("No address attached","The program printed an underlined label without a destination. Click a visible file path or look for the preview in Pictures.",over:page,["Open Pictures","Cancel"]){n,_ in
                if n==0 {navigate("Pictures")}
            }
        }
    }
}

func offerLink(_ target:String) {
    let mail=target.hasPrefix("mailto:")
    if mail || target.hasPrefix("https://") || target.hasPrefix("http://") {
        ask(mail ? "Open an email draft?":"Open this website?",target,over:page,["Open","Copy Link","Cancel"]) {answer,_ in
            if answer==0 {applicationRequest("link",target)}
            if answer==1 {pasteboard=target}
        }
    } else {applicationRequest("link",target)}
}

func terminalPoint(_ x:Int,_ y:Int) {
    guard let shell=activeShell(page) else {return}
    let column=max(0,min(shell.columns-1,(x-shell.grid.x)/advance))
    let row=max(0,min(shell.rows-1,(y-shell.grid.y)/pitch))
    let cell=row*shell.columns+column
    if shell.anchor==nil {
        activeShell(page)?.anchor=cell
        pressedLink=nil
        if shell.grid.has(x,y),shift_pressed()==0,let target=hit(page,shell,cell) {
            pressedLink=(page,cell,target)
        }
    } else if cell != shell.anchor {pressedLink=nil}
    activeShell(page)?.end=cell
    dirty()
}
private func characters(_ cell:TerminalCell)->String {
    let chars=cell.chars
    var text=""
    for c in [chars.0,chars.1,chars.2,chars.3,chars.4,chars.5] {
        guard c>0,let scalar=Unicode.Scalar(c) else {break}
        text.unicodeScalars.append(scalar)
    }
    return text
}
private func copySelection() {
    guard let shell=activeShell(page),let range=shell.selection,use(page) else {return}
    let columns=shell.columns
    var result="",line=""
    for i in range {
        let cell=terminal_cell(Int32(i/columns),Int32(i%columns))
        if cell.width>0 {line+=cell.chars.0==0 ? " ":characters(cell)}
        if i%columns==columns-1 || i==range.upperBound {
            while line.last==" " {line.removeLast()}
            result+=line
            if i<range.upperBound && terminal_continuation(Int32(i/columns+1))==0 {result+="\n"}
            line=""
        }
    }
    pasteboard=result
}
private var codex:Bool {use(page) && String(cString:terminal_program())=="codex"}
func terminalBundleDrop(_ id:String,_ app:String,_ stamp:String)->DropArea? {
    guard let shell=activeShell(id),shell.phase == .running,let box=windowBox(id),
          overlay.isEmpty,!asking,pending==nil,bundleStamp(app)==stamp else {return nil}
    return DropArea(box:box.inset(2),folder:"",radius:Metric.windowRadius-2,window:id,tab:nil) {
        openPage(id)
        requestBundle(app,stamp) { text in
            guard page==id,activeShell(id) === shell,overlay.isEmpty,!asking,pending==nil,
                  running,terminalPaste(text) else {complain("Terminal couldn’t take the app path. Try again.");return}
        }
    }
}
func terminalPasteFiles(_ paths:[String])->Bool {
    let root=codex ? String(validatingCString:terminal_files()):nil
    return terminalFilePaths(paths,imageRoot:root).map(terminalPaste) == true
}
private enum PasteMode {case standard, preferImage, imageOnly}
private func pasteText(_ mode:PasteMode) {
    clearSelection()
    let paths=fileClip.paths
    if mode == .imageOnly && !(paths.isEmpty ? canPastePicture:paths.count==1 && NativeVolume.image(paths[0])) {
        complain("Copy a picture first, or use Ctrl+V to paste text.")
    } else if !paths.isEmpty {
        if !terminalPasteFiles(paths) {complain("Terminal couldn’t paste these files.")}
    } else if canPastePicture && (mode != .standard || pasteboard.isEmpty) {
        let opened=activeShell(page),program=codex
        loadClipboardMedia {path in
            guard running,activeShell(page) === opened,program==codex,overlay.isEmpty,pending==nil else {return}
            if !terminalPasteFiles([path]) {complain("Terminal couldn’t paste this picture.")}
        }
    } else if pasteboard.isEmpty {
        complain("Copy a screenshot or text first, then paste it into Terminal.")
    } else if !terminalPaste(pasteboard) {complain("Paste unavailable or selection too large.")}
}
func terminalPaste(_ text:String)->Bool {use(page) && terminal_paste(text) != 0}
private func selectAll() {
    guard let shell=activeShell(page) else {return}
    activeShell(page)?.anchor=0;activeShell(page)?.end=shell.columns*shell.rows-1
}
private func clearScreen() {clearSelection();use(page);terminal_clear()}
private var terminalAccent:Int {blend(dark ? 0xffffff:0x000000,tint,0.58)}
func applyTerminalSize(_ size:Int) {
    guard size != terminalFont else {return}
    fontSize(size)
}
private func fontSize(_ size:Int) {
    prefs["terminalFont"]=String(min(28,max(9,size)))
    // As on a Mac the window grows with its characters, and keeps the number of them.
    let work=desktopWork
    for id in groups.keys where !isTiled(id) {
        guard let shell=activeShell(id),let old=frames[id] else {continue}
        let size=frame(shell.columns,shell.rows),next=DesktopLayout.constrained(Box(old.x,old.y,size.w,size.h),to:work)
        frames[id]=next;customSize[id]=next
    }
    dirty()
}
private var running:Bool {activeShell(page)?.phase == .running}
private var contextLink:(id:String,target:String)?
func terminalContext(_ x:Int,_ y:Int) {
    contextLink=nil
    guard let s=activeShell(page),s.grid.has(x,y),let target=destination(page,s,(y-s.grid.y)/pitch*s.columns+(x-s.grid.x)/advance) else {return}
    contextLink=(page,target)
}
func terminalContextMenu()->[MenuItem] {
    guard let link=contextLink,link.id==page else {return terminalMenu()}
    return [MenuItem("Open Link…"){offerLink(link.target)},MenuItem("Copy Link"){pasteboard=link.target},.divider]+terminalMenu()
}
private func dictateCodex(){
    guard let shell=activeShell(page),running,codex else {
        ask("Start Codex first","Open Codex in Terminal, then choose Edit → Dictate Prompt or press ⇧⌘D. Dictation never types into a shell.",["Open Codex","Cancel"]){n,_ in
            if n==0 {newTerminal("codex")}
        }
        return
    }
    dictate {text in
        guard activeShell(page) === shell,running,codex else{return false}
        return terminalPaste(text)
    }
}
func terminalMenu()->[MenuItem] {
    [MenuItem("Copy","⌘C",enabled:activeShell(page)?.selection != nil,action:copySelection),MenuItem("Paste","⌘V",enabled:running && (!fileClip.paths.isEmpty || canPastePicture || !pasteboard.isEmpty)){pasteText(.standard)},
     MenuItem("Dictate Prompt…","⇧⌘D",action:dictateCodex),
     MenuItem("Select All","⌘A",action:selectAll),.divider,MenuItem("Clear to Start","⌘K",enabled:running,action:clearScreen),.divider,symbolsItem]
}
func shellMenu()->[MenuItem] {
    let several=(groups[page]?.slots.count ?? 0)>1
    let choices=terminalProfiles.list.count<2 ? []:terminalProfiles.list.map{profile in
        MenuItem("New Tab · "+profile.name){newTerminal(tab:true,profile:profile)}
    }
    return [MenuItem("New Tab","⌘T"){newTerminal(tab:true)},MenuItem("New Window","⌘N"){newTerminal()}]+choices+[MenuItem("New Window with Claude"){newTerminal("claude")},MenuItem("New Window with Codex"){newTerminal("codex")},.divider,
     MenuItem("Isolated Bash"){select(App("shell","Isolated Bash","terminal"))},MenuItem("Linux Desktop"){openGnome()},.divider]+nodesMenu()+[.divider]+TerminalLaunch.items+[.divider,
     MenuItem("Previous Tab","⌘[",enabled:several){cycleTab(-1)},MenuItem("Next Tab","⌘]",enabled:several){cycleTab(1)},
     MenuItem("Move Tab to New Window",enabled:several){detachTab(page)},.divider,
     MenuItem("Close Tab","⌘W"){if let slot=groups[page]?.active {closeTab(page,slot)}},
     MenuItem("Close Window","⇧⌘W"){closePage(page)}]
}
func terminalViewMenu()->[MenuItem] {
    [MenuItem("Themes & Profiles…","⌘,",action:openTerminalProfiles),.divider,MenuItem("Default Font Size","⌘0"){fontSize(usualFont)},MenuItem("Bigger","⌘+"){fontSize(terminalFont+1)},MenuItem("Smaller","⌘−"){fontSize(terminalFont-1)},.divider,
     MenuItem("Scroll to Top","⌘↖"){scrollTerminal(Int(use(page) ? terminal_history():0))},MenuItem("Scroll to Bottom","⌘↘"){scrollTerminal(-1_000_000)},.divider,fullScreenItem()]
}
func scrollTerminal(_ delta:Int) {
    clearSelection();use(page)
    _=terminal_scroll(Int32(delta))
    dirty()
}
func openGnome() {
    message=terminal_gnome()==0 ? "Linux desktop service unavailable.":"Starting GNOME…"
    dirty()
}
func terminalReply(_ number:Int,_ status:Int) {
    if number == -2 {hydraRequest(String(cString:terminal_news()));return}
    if number == -3 {TerminalLaunch.receiveModels();return}
    if number<0 {
        message=status==1 ? "":status==2 ? "GNOME is open in a separate window.":"Check GNOME Shell, Terminal, Files and Firefox."
        return
    }
    let slot=Int32(number)
    if nodeReply(slot,status) {return}
    guard let shell=sessions[slot],terminal_select(slot) != 0 else {return}
    switch status {
    case 1:
        shell.phase = .running
        if !shell.command.isEmpty {
            _=terminal_paste(shell.command)
            terminal_key(0xff0d,0,0)
        }
    case 3:shell.phase = .finished
    case 4:
        shell.phase = .finished
        terminal_say("Starting folder unavailable. Choose a folder in your home in Themes & Profiles, then open a new tab.\r\n")
    default:
        shell.phase = .finished
        terminal_say("The shell could not be started. Run “pacific-native tools” to refresh the CLI runtime.\r\n")
    }
}
func terminalKey(_ key:Int32,_ scalar:Int32) {
    guard running,use(page) else {return}
    let modifiers=terminal_modifiers()
    // Alt+V arrives as ordinary typing. Control chords reach here through terminalShortcut.
    // Codex has no display connection in this PTY. Its Alt variants request only an image.
    if (key==118 || key==86),modifiers&6 != 0,codex {
        stop_key_repeat()
        pasteText(modifiers&2 != 0 ? .imageOnly:.preferImage)
        dirty()
        return
    }
    if shift_pressed() != 0 && (key==0xff55 || key==0xff56) {
        scrollTerminal((key==0xff55 ? 1 : -1)*((activeShell(page)?.rows ?? 24)-1))
        return
    }
    guard terminal_key(UInt32(bitPattern:key),UInt32(bitPattern:scalar),modifiers) != 0 else {return}
    clearSelection()
    dirty()
}
func terminalShortcut(_ key:Int32,_ scalar:Int32)->Bool {
    let modifiers=terminal_modifiers()
    let command=modifiers&8 != 0
    if modifiers==8,let launch=TerminalLaunch(rawValue:Int(key)-48) {launch.open();return true}
    if modifiers==4 && key==99,let range=activeShell(page)?.selection,range.count>1 {
        copySelection();clearSelection();dirty();return true
    }
    if command || modifiers&1 != 0 {
        if key==99 {copySelection();return true}
        if key==118 {pasteText(.standard);dirty();return true}
    }
    if command {
        switch key {
        case 97:selectAll()
        case 100:dictateCodex()
        case 107:clearScreen()
        case 110:newTerminal()
        case 116:newTerminal(tab:true)
        case 91,123:cycleTab(-1)
        case 93,125:cycleTab(1)
        case 119,87:
            if shift_pressed() != 0 {closePage(page)}
            else if let slot=groups[page]?.active {closeTab(page,slot)}
        case 113:quitTerminal()
        case 0xff50:scrollTerminal(Int(use(page) ? terminal_history():0))
        case 0xff57:scrollTerminal(-1_000_000)
        case 43,61:fontSize(terminalFont+1)
        case 45:fontSize(terminalFont-1)
        case 48:fontSize(usualFont)
        default:return false
        }
        dirty()
        return true
    }
    if [43,61,45].contains(key) {fontSize(terminalFont+(key==45 ? -1:1));return true}
    if key==32 || !running {return false}
    terminalKey(key,scalar)
    return true
}

private func promptSymbol(_ cell:TerminalCell)->String? {
    guard cell.font==9,cell.chars.1==0 else {return nil}
    switch cell.chars.0 {
    case 0x1f4c1:return "prompt-folder"
    case 0x1f33f:return "prompt-git-branch"
    case 0x3e:return "prompt-chevron-right"
    default:return nil
    }
}

private func drawGrid(_ id:String,_ body:Box) {
    guard let shell=activeShell(id) else {return}
    let size=terminalFont,cw=advance,ch=pitch,paper=Int(terminal_paper())
    let inset=TerminalTabs.gutter,top=edge
    let cols=max(4,min(480,(body.w-2*inset)/cw)),lines=max(2,min(200,(body.h-2*top)/ch))
    if shell.columns != cols || shell.rows != lines {shell.anchor=nil;shell.end=nil}
    shell.columns=cols;shell.rows=lines
    shell.grid=Box(body.cx-cols*cw/2,body.y+top,cols*cw,lines*ch)
    terminal_size(Int32(lines),Int32(cols))
    button(body){
        if focusField=="terminalFind" {clearInput()}
        clearSelection();terminalSelecting=true
        terminalPoint(pointerX,pointerY)
    }
    let grid=shell.grid,cursor=Int(terminal_cursor()),range=shell.selection
    let highlight=shell.profile.theme?.accent ?? terminalAccent
    let inFront=page==id && outsideFront==nil && overlay.isEmpty && pending==nil && !asking
    for r in 0..<lines {
        let top=grid.y+r*ch
        if page==id && focusField=="terminalFind" && !query.isEmpty {
            var line=""
            for col in 0..<cols {let cell=terminal_cell(Int32(r),Int32(col));line+=cell.chars.0==0 ? " ":characters(cell)}
            if line.lowercased().contains(query.lowercased()) {gpu.rect(Box(grid.x,top,grid.w,ch),0xe6a128,0,0.38)}
        }
        var c=0
        while c<cols {
            let i=r*cols+c
            let cell=terminal_cell(Int32(r),Int32(c))
            let x=grid.x+c*cw,w=max(1,Int(cell.width))*cw
            let bg=range?.contains(i)==true ? (shell.profile.theme.map{blend($0.paper,$0.accent,0.32)} ?? (dark ? 0x3f638b:0xb3d7ff)):Int(cell.background)
            if bg != paper {gpu.rect(Box(x,top,w,ch),bg)}
            if i==cursor {
                if !inFront {gpu.outline(Box(x,top,w,ch),0,0x8a8a92)}
                else if terminal_busy() != 0 {gpu.rect(Box(x,top,w,ch),0x8a8a92)}
                else {gpu.rect(Box(x,top+1,max(2,cw/5),ch-2),highlight,1)}
            }
            // SGR 18 marks the built-in guide. Keep ordinary ANSI palettes intact.
            let fg=cell.font==8 ? highlight:Int(cell.foreground)
            if let icon=promptSymbol(cell) {
                symbol(icon,x+w/2,top+ch/2,min(ch,cw*2),fg)
            } else if cell.chars.0>32 {
                let text=cell.chars.1==0 ? String(Unicode.Scalar(cell.chars.0) ?? "?"):characters(cell)
                gpu.text(text,x,top+ch/2,size,fg,face:cell.bold != 0 ? .monoBold:.mono)
            }
            if cell.underline != 0 || terminal_link(Int32(r),Int32(c)) != nil {gpu.rect(Box(x,top+ch-2,w,1),fg)}
            c+=max(1,Int(cell.width))
        }
    }
    let offset=Int(terminal_scroll(0)),total=Int(terminal_history())
    if offset>0 {
        let h=max(30,grid.h*lines/(lines+total))
        gpu.rect(Box(body.right-9,grid.y+(grid.h-h)*(total-offset)/max(1,total),6,h),0x8a8a92,3,0.8)
    }
}
func terminalWindow(_ id:String,_ b:Box) {
    let radius=isTiled(id) ? 0:Metric.windowRadius
    guard use(id) else {return}
    setPalette(activeShell(id)?.profile.theme)
    gpu.rect(b,Int(terminal_paper()),radius)
    let bar=b.child(0,0,b.w,Metric.titleHeight)
    gpu.clipped(bar){gpu.paint(b,colors.bar,radius)}
    gpu.bottomHairline(bar,stroke)
    let strip=b.child(0,Metric.titleHeight,b.w,TerminalTabs.height)
    if !nodeStrip(id,strip) {terminalTabs(id,strip)}
    guard use(id) else {return}
    let body=Box(b.x,strip.bottom,b.w,b.bottom-strip.bottom)
    gpu.clipped(body){drawGrid(id,body)}
    let front=page==id && outsideFront==nil
    gpu.text(gpu.fitted(terminalTitle(id),max(0,b.w-160),13,face:.semibold),b.cx,bar.cy,13,front ? ink:muted,center:true,face:.semibold)
}

private struct TabDrag {
    let id:String,slot:Int32,bar:Box,strip:Box,x:Int,y:Int
    func moved(_ px:Int,_ py:Int)->Bool {max(abs(px-x),abs(py-y))>6}
}
private var tabDrag:TabDrag?
var draggingTerminalTab:Bool {tabDrag != nil}
func cancelTerminalTabDrag()->Bool {
    guard tabDrag != nil else {return false}
    tabDrag=nil;dirty();return true
}
private func cycleTab(_ step:Int) {
    groups[page]?.cycle(step);tabChanged()
}
private func detachTab(_ id:String,at point:(Int,Int)?=nil) {
    guard let slot=groups[id]?.active,groups[id]?.take(slot)==true else {return}
    tabChanged()
    showTerminal(slot,at:point)
}
private func finishTab(_ drag:TabDrag,_ x:Int,_ y:Int) {
    tabDrag=nil;dirty()
    guard drag.id==page,drag.moved(x,y),let tabs=groups[page],tabs.active==drag.slot,
          overlay.isEmpty,!asking,pending==nil else {return}
    if !drag.strip.inset(-12).has(x,y) {
        detachTab(page,at:(x,y))
    } else if let target=tabs.layout(drag.bar).first(where:{$0.box.has(x,y)}) {
        groups[page]?.move(drag.slot,to:target.slot)
    }
}
func drawTerminalTabDrag() {
    guard let drag=tabDrag,drag.moved(pointerX,pointerY) else {return}
    let detach = !drag.strip.inset(-12).has(pointerX,pointerY)
    let box=DesktopLayout.constrained(Box(pointerX-79,pointerY+14,158,29),to:desktopWork)
    gpu.rect(box,tint,8,0.94)
    gpu.text(detach ? "Move to New Window":"Reorder Tab",box.cx,box.cy,12,0xffffff,true,center:true)
}
private func terminalTabs(_ id:String,_ strip:Box) {
    guard let group=groups[id] else {return}
    gpu.paint(strip,colors.pane)
    let bar=TerminalLaunch.draw(strip)
    let items=group.layout(bar)
    for (slot,r) in items {
        let selected=slot==group.active
        let over=button(r){
            groups[id]?.select(slot);tabChanged()
            if group.slots.count>1 {tabDrag=TabDrag(id:id,slot:slot,bar:bar,strip:strip,x:pointerX,y:pointerY)}
        }
        if selected {gpu.rect(r,dark ? 0x1b1b1f:0xffffff)}
        else if over {gpu.rect(r,ink,0,0.06)}
        guard terminal_select(slot) != 0 else {continue}
        let title=String(cString:terminal_title()),program=String(cString:terminal_program())
        let runningName:String
        switch program {
        case "codex":runningName="ChatGPT"
        case "claude":runningName="Claude"
        case "nautica-ollama":runningName="Ollama"
        case "":runningName="Terminal"
        default:runningName=program
        }
        let name=title.isEmpty || title=="~" ? runningName:title
        let index=(group.slots.firstIndex(of:slot) ?? 0)+1
        let profile=sessions[slot]?.profile.name ?? "Default"
        let caption=profile=="Default" ? name:name=="Terminal" ? profile:profile+" · "+name
        let slim=group.slots.count>1 && r.w<124
        let label=String(index)+(slim ? " ":"  ")+caption+(sessions[slot]?.phase == .finished ? " · Done":"")
        let face:Typeface=selected ? .semibold:.regular
        let box=slim ? r.child(25,0,r.w-29,r.h):r.child(26,0,r.w-52,r.h)
        let size=slim ? 11:12
        gpu.controlLabel(gpu.fittedMiddle(label,box.w,size,face:face),box,size,selected ? ink:muted,face:face)
        if group.slots.count>1 {
            let close=r.child(4,5,20,20)
            let hover=button(close){closeTab(id,slot)}
            if hover {gpu.rect(close,ink,5,0.11)}
            if selected || over || hover {gpu.text("×",close.cx,close.cy-1,15,muted,center:true)}
        }
    }
    if items.count<group.slots.count {
        let menu=Box(bar.right-63,bar.y+1,30,bar.h-2)
        symbol("down",menu.cx,menu.cy,14,ink)
        button(menu){
            let tabs=group.slots.enumerated().map { i,slot in
                let name=terminal_select(slot) != 0 ? String(cString:terminal_title()):""
                return MenuItem(String(i+1)+"  "+(name.isEmpty ? "Terminal":String(name.prefix(48))),checked:slot==group.active){
                    groups[id]?.select(slot);tabChanged()
                }
            }
            titlePopup(menu,tabs,trailing:true)
        }
    }
    let plus=Box(strip.right-33,bar.y+1,31,bar.h-2)
    let hover=button(plus){newTerminal(tab:true)}
    if hover {gpu.rect(plus.inset(2),ink,6,0.08)}
    gpu.text("+",plus.cx,plus.cy-1,19,tint,center:true)
    gpu.bottomHairline(strip,stroke)
    if page==id,let active=items.first(where:{$0.slot==group.active}) {
        gpu.bottomHairline(active.box,tint)
    }
}
