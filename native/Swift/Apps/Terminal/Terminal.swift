import Glibc
import PacificNativeKit

// Terminal windows as on a Mac: each opens straight into a shell of its own, 80 by 24 characters.
// Terminal.c keeps the shells and their screens by number; the window "terminal-3" shows number 3.
private enum Phase { case starting, running, finished }
private struct Shell {
    var phase=Phase.starting,command=""
    let opened=frame_time()
    var grid=Box(0,0,0,0),columns=80,rows=24
    var anchor:Int?,end:Int?
    var selection:ClosedRange<Int>? {
        guard let a=anchor,let b=end else {return nil}
        return min(a,b)...max(a,b)
    }
}
private var shells=[String:Shell]()
var terminalSelecting=false
private var pressedLink:(id:String,cell:Int,target:String)?
private let usualFont=13
private var terminalFont:Int {Int(prefs["terminalFont"] ?? "") ?? usualFont}
private var advance:Int {max(5,(terminalFont*6+5)/10)}
private var pitch:Int {terminalFont+3}
/// Room around the characters.
private let edge=5
private var paper:Int {dark ? 0x1b1b1f:0xffffff}

func isTerminal(_ id:String)->Bool {shells[id] != nil}
var frontTerminal:String? {stack.last(where:isTerminal) ?? stashed.last(where:isTerminal)}
/// The calls to Terminal.c that follow are about this window.
@discardableResult private func use(_ id:String)->Bool {
    terminal_light(dark ? 0:1)
    return terminal_select(Int32(id.split(separator:"-").last.flatMap{Int($0)} ?? -1)) != 0
}
private func clearSelection() {shells[page]?.anchor=nil;shells[page]?.end=nil;terminalSelecting=false}
private func frame(_ columns:Int,_ rows:Int)->(w:Int,h:Int) {(columns*advance+2*edge,Metric.titleHeight+rows*pitch+2*edge)}

/// The command is typed into the new window’s shell.
func newTerminal(_ command:String="",at folder:String="") {
    let number=terminal_open(24,80,folder)
    guard number>=0 else {complain(shells.count>=16 ? "Close a Terminal window before opening another.":"Terminal service unavailable.");return}
    let id="terminal-"+String(number),size=frame(80,24)
    customSize[id]=Box(0,0,size.w,size.h)
    shells[id]=Shell(command:command)
    openPage(id)
}
/// What the title bar and the Window menu say: the folder or what a program calls itself, the program, and the size.
func terminalTitle(_ id:String)->String {
    guard let shell=shells[id],use(id) else {return "Terminal"}
    let title=String(cString:terminal_title()),program=String(cString:terminal_program())
    let folder=title.isEmpty || title=="~" ? user:title
    return folder+" — "+(program.isEmpty ? "bash":program)+" — \(shell.columns)×\(shell.rows)"
}
/// Closes the window, or asks first while a program runs in it. Returns whether it is closed.
func closeTerminal(_ id:String,_ then:@escaping ()->Void)->Bool {
    guard use(id) else {return true}
    if terminal_busy() != 0 {
        openPage(id)
        let program=String(cString:terminal_program())
        ask("Do you want to terminate running processes in this window?",
            "Closing this window will terminate the running process"+(program.isEmpty ? ".":": "+program+"."),over:id,["Terminate","Cancel"]) { answer,_ in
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
    if use(id) {terminal_close()}
    if contextLink?.id==id {contextLink=nil}
    shells[id]=nil;terminalSelecting=false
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
func endTerminals() {for id in Array(shells.keys) {dropTerminal(id)}}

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

func terminalLinkHovered()->Bool {
    guard let s=shells[page],s.grid.has(pointerX,pointerY),overlay.isEmpty,!asking,
          !terminalSelecting,use(page) else {return false}
    return destination(page,s,(pointerY-s.grid.y)/pitch*s.columns+(pointerX-s.grid.x)/advance) != nil
}

func liftTerminal(_ x:Int,_ y:Int) {
    defer {pressedLink=nil;terminalSelecting=false}
    guard terminalSelecting,let link=pressedLink,link.id==page,let shell=shells[page],
          shell.grid.has(x,y),link.cell==(y-shell.grid.y)/pitch*shell.columns+(x-shell.grid.x)/advance,
          shell.anchor==link.cell,shell.end==link.cell,overlay.isEmpty,!asking,
          destination(page,shell,link.cell)==link.target else {return}
    clearSelection()
    offerLink(link.target)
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
    guard let shell=shells[page] else {return}
    let column=max(0,min(shell.columns-1,(x-shell.grid.x)/advance))
    let row=max(0,min(shell.rows-1,(y-shell.grid.y)/pitch))
    let cell=row*shell.columns+column
    if shell.anchor==nil {
        shells[page]?.anchor=cell
        pressedLink=nil
        if shell.grid.has(x,y),shift_pressed()==0,let target=destination(page,shell,cell) {
            pressedLink=(page,cell,target)
        }
    } else if cell != shell.anchor {pressedLink=nil}
    shells[page]?.end=cell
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
    guard let shell=shells[page],let range=shell.selection,use(page) else {return}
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
    guard let shell=shells[id],shell.phase == .running,let box=windowBox(id),
          overlay.isEmpty,!asking,pending==nil,bundleStamp(app)==stamp else {return nil}
    return DropArea(box:box.inset(2),folder:"",radius:Metric.windowRadius-2,window:id,tab:nil) {
        openPage(id)
        requestBundle(app,stamp) { text in
            guard page==id,shells[id]?.opened==shell.opened,overlay.isEmpty,!asking,pending==nil,
                  running,terminalPaste(text) else {complain("Terminal couldn’t take the app path. Try again.");return}
        }
    }
}
func terminalPasteFiles(_ paths:[String])->Bool {
    let root=codex ? String(validatingCString:terminal_files()):nil
    return terminalFilePaths(paths,imageRoot:root).map(terminalPaste) == true
}
private func pasteText(preferImage:Bool) {
    clearSelection()
    let paths=fileClip.paths
    if !paths.isEmpty {
        if !terminalPasteFiles(paths) {complain("Terminal couldn’t paste these files.")}
    } else if canPastePicture && (preferImage || pasteboard.isEmpty) {
        let opened=shells[page]?.opened,program=codex
        loadClipboardMedia {path in
            guard running,shells[page]?.opened==opened,program==codex,overlay.isEmpty,pending==nil else {return}
            if !terminalPasteFiles([path]) {complain("Terminal couldn’t paste this picture.")}
        }
    } else if pasteboard.isEmpty {
        complain("Copy a screenshot or text first, then paste it into Terminal.")
    } else if !terminalPaste(pasteboard) {complain("Paste unavailable or selection too large.")}
}
func terminalPaste(_ text:String)->Bool {use(page) && terminal_paste(text) != 0}
private func selectAll() {
    guard let shell=shells[page] else {return}
    shells[page]?.anchor=0;shells[page]?.end=shell.columns*shell.rows-1
}
private func clearScreen() {clearSelection();use(page);terminal_clear()}
private func fontSize(_ size:Int) {
    prefs["terminalFont"]=String(min(28,max(9,size)))
    // As on a Mac the window grows with its characters, and keeps the number of them.
    let work=desktopWork
    for (id,shell) in shells where !isTiled(id) {
        guard let old=frames[id] else {continue}
        let size=frame(shell.columns,shell.rows),next=DesktopLayout.constrained(Box(old.x,old.y,size.w,size.h),to:work)
        frames[id]=next;customSize[id]=next
    }
    dirty()
}
private var running:Bool {shells[page]?.phase == .running}
private var contextLink:(id:String,target:String)?
func terminalContext(_ x:Int,_ y:Int) {
    contextLink=nil
    guard let s=shells[page],s.grid.has(x,y),let target=destination(page,s,(y-s.grid.y)/pitch*s.columns+(x-s.grid.x)/advance) else {return}
    contextLink=(page,target)
}
func terminalContextMenu()->[MenuItem] {
    guard let link=contextLink,link.id==page else {return terminalMenu()}
    return [MenuItem("Open Link…"){offerLink(link.target)},MenuItem("Copy Link"){pasteboard=link.target},.divider]+terminalMenu()
}
func terminalMenu()->[MenuItem] {
    [MenuItem("Copy","⌘C",enabled:shells[page]?.selection != nil,action:copySelection),MenuItem("Paste","⌘V",enabled:running && (!fileClip.paths.isEmpty || canPastePicture || !pasteboard.isEmpty)){pasteText(preferImage:false)},
     MenuItem("Select All","⌘A",action:selectAll),.divider,MenuItem("Clear to Start","⌘K",enabled:running,action:clearScreen),.divider,symbolsItem]
}
func shellMenu()->[MenuItem] {
    [MenuItem("New Window","⌘N"){newTerminal()},MenuItem("New Window with Claude"){newTerminal("claude")},MenuItem("New Window with Codex"){newTerminal("codex")},.divider,
     MenuItem("Isolated Bash"){select(App("shell","Isolated Bash","terminal"))},MenuItem("Linux Desktop"){openGnome()},.divider,
     MenuItem("Close Window","⌘W"){closePage(page)}]
}
func terminalViewMenu()->[MenuItem] {
    [MenuItem("Default Font Size","⌘0"){fontSize(usualFont)},MenuItem("Bigger","⌘+"){fontSize(terminalFont+1)},MenuItem("Smaller","⌘−"){fontSize(terminalFont-1)},.divider,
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
    if number<0 {
        message=status==1 ? "":status==2 ? "GNOME is open in a separate window.":"Check GNOME Shell, Terminal, Files and Firefox."
        return
    }
    let id="terminal-"+String(number)
    guard let shell=shells[id],use(id) else {return}
    switch status {
    case 1:
        shells[id]?.phase = .running
        if !shell.command.isEmpty {
            _=terminal_paste(shell.command)
            terminal_key(0xff0d,0,0)
        }
    case 3:shells[id]?.phase = .finished
    default:
        shells[id]?.phase = .finished
        terminal_say("The shell could not be started. Run “pacific-native tools” to refresh the CLI runtime.\r\n")
    }
}
func terminalKey(_ key:Int32,_ scalar:Int32) {
    guard running,use(page) else {return}
    if shift_pressed() != 0 && (key==0xff55 || key==0xff56) {
        scrollTerminal((key==0xff55 ? 1 : -1)*((shells[page]?.rows ?? 24)-1))
        return
    }
    guard terminal_key(UInt32(bitPattern:key),UInt32(bitPattern:scalar),terminal_modifiers()) != 0 else {return}
    clearSelection()
    dirty()
}
func terminalShortcut(_ key:Int32,_ scalar:Int32)->Bool {
    let modifiers=terminal_modifiers()
    let command=modifiers&8 != 0
    // Bash uses ^V to quote the next character. Codex tries a display clipboard unavailable in this PTY.
    if key==118 && modifiers==4 && codex {pasteText(preferImage:true);dirty();return true}
    if modifiers==4 && key==99,let range=shells[page]?.selection,range.count>1 {
        copySelection();clearSelection();dirty();return true
    }
    if command || modifiers&1 != 0 {
        if key==99 {copySelection();return true}
        if key==118 {pasteText(preferImage:false);dirty();return true}
    }
    if command {
        switch key {
        case 97:selectAll()
        case 107:clearScreen()
        case 110:newTerminal()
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

private func drawGrid(_ id:String,_ body:Box) {
    guard var shell=shells[id] else {return}
    let size=terminalFont,cw=advance,ch=pitch
    let inset=compactFrames ? 0:edge,top=compactFrames ? edge-1:edge
    let cols=max(4,min(480,(body.w-2*inset)/cw)),lines=max(2,min(200,(body.h-2*top)/ch))
    if shell.columns != cols || shell.rows != lines {shell.anchor=nil;shell.end=nil}
    shell.columns=cols;shell.rows=lines
    shell.grid=Box(body.x+inset,body.y+top,cols*cw,lines*ch)
    shells[id]=shell
    terminal_size(Int32(lines),Int32(cols))
    button(body){
        if focusField=="terminalFind" {clearInput()}
        clearSelection();terminalSelecting=true
        terminalPoint(pointerX,pointerY)
    }
    let grid=shell.grid,cursor=Int(terminal_cursor()),range=shell.selection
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
            let bg=range?.contains(i)==true ? (dark ? 0x3f638b:0xb3d7ff):Int(cell.background)
            if bg != paper {gpu.rect(Box(x,top,w,ch),bg)}
            // A block, as on a Mac: filled in the window that takes the keys, an outline in the others.
            if i==cursor {
                if inFront {gpu.rect(Box(x,top,w,ch),0x8a8a92)} else {gpu.outline(Box(x,top,w,ch),0,0x8a8a92)}
            }
            let fg=Int(cell.foreground)
            if cell.chars.0>32 {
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
    gpu.rect(b,paper,radius)
    let bar=b.child(0,0,b.w,Metric.titleHeight)
    gpu.clipped(bar){gpu.paint(b,colors.bar,radius)}
    gpu.paint(b.child(0,Metric.titleHeight-1,b.w,1),colors.line)
    let body=b.child(0,Metric.titleHeight,b.w,b.h-Metric.titleHeight)
    gpu.clipped(body){drawGrid(id,body)}
    let front=page==id && outsideFront==nil
    gpu.text(gpu.fitted(terminalTitle(id),max(0,b.w-160),13,face:.semibold),b.cx,bar.cy,13,front ? ink:muted,center:true,face:.semibold)
}
