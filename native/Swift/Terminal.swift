import Glibc
import PacificNativeKit

private enum Phase { case idle, starting, running, finished }
private var phase=Phase.idle
private var initialCommand=""
private var grid=Box(0,0,0,0),columns=100,rows=30
private var anchor:Int?,end:Int?
var terminalSelecting=false
private var terminalFont:Int {Int(prefs["terminalFont"] ?? "") ?? 16}
private var advance:Int {max(7,(terminalFont*6+5)/10)}
private var pitch:Int {terminalFont+5}
private var selection:ClosedRange<Int>? {
    guard let a=anchor,let b=end else {return nil}
    return min(a,b)...max(a,b)
}
private func clearSelection() {anchor=nil;end=nil;terminalSelecting=false}
func terminalPoint(_ x:Int,_ y:Int) {
    let column=max(0,min(columns-1,(x-grid.x)/advance))
    let row=max(0,min(rows-1,(y-grid.y)/pitch))
    let cell=row*columns+column
    if anchor==nil {anchor=cell}
    end=cell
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
    guard let range=selection else {return}
    var result="",line=""
    for i in range {
        let cell=terminal_cell(Int32(i/columns),Int32(i%columns))
        if cell.width>0 {line+=cell.chars.0==0 ? " ":characters(cell)}
        if i%columns==columns-1 || i==range.upperBound {
            while line.last==" " {line.removeLast()}
            result+=line
            if i<range.upperBound {result+="\n"}
            line=""
        }
    }
    pasteboard=result
}
func terminalMenu()->[MenuItem] {
    [MenuItem("Copy","⌘C",enabled:selection != nil){copySelection()},MenuItem("Paste","⌘V",enabled:phase == .running && !pasteboard.isEmpty){
        clearSelection()
        if terminal_paste(pasteboard)==0 {complain("Paste unavailable or selection too large.")}
    },.divider,MenuItem("Bigger","⌘+"){_=terminalShortcut(43,0)},MenuItem("Smaller","⌘−"){_=terminalShortcut(45,0)},.divider,symbolsItem]
}
func scrollTerminal(_ delta:Int) {
    clearSelection()
    _=terminal_scroll(Int32(delta))
    dirty()
}
func askGnome() {
    pending=App("gnome","Linux Desktop","terminal")
    dirty()
}
func openGnome() {
    message=terminal_request(1)==0 ? "Linux desktop service unavailable.":"Starting GNOME…"
    dirty()
}
func startTerminal(_ cmd:String="") {
    guard phase != .running && phase != .starting else {return}
    terminal_close()
    clearSelection()
    phase = .idle
    if terminal_request(0)==0 {complain("Terminal service unavailable.");return}
    initialCommand=cmd
    phase = .starting
    dirty()
}
func endTerminal() {
    clearSelection()
    terminal_close()
    initialCommand=""
    phase = .idle
}
func terminalReply(_ desktop:Int,_ status:Int) {
    if desktop==1 {
        message=status==1 ? "":status==2 ? "GNOME is open in a separate window.":"Check GNOME Shell, Terminal, Files and Firefox."
        return
    }
    switch status {
    case 1:
        phase = .running
        if !initialCommand.isEmpty {
            _=terminal_paste(initialCommand)
            terminal_key(0xff0d,0,0)
        }
    case 3:phase = .finished
    default:
        phase = .idle
        message=status==2 ? "The last shell is still closing. Try again.":"Run pacific-native tools to refresh the CLI runtime."
    }
    initialCommand=""
}
func terminalKey(_ key:Int32,_ scalar:Int32) {
    if phase == .idle || phase == .finished {
        if key==0xff0d {startTerminal()}
        else if key==0xff1b {closePage("terminal")}
        return
    }
    guard phase == .running else {return}
    if shift_pressed() != 0 && (key==0xff55 || key==0xff56) {
        scrollTerminal((key==0xff55 ? 1 : -1)*(rows-1))
        return
    }
    clearSelection()
    terminal_key(UInt32(bitPattern:key),UInt32(bitPattern:scalar),terminal_modifiers())
    dirty()
}
func terminalShortcut(_ key:Int32,_ scalar:Int32)->Bool {
    let modifiers=terminal_modifiers()
    let command=modifiers&8 != 0
    if command || modifiers&1 != 0 {
        if key==99 {copySelection();return true}
        if key==118 {
            clearSelection()
            if terminal_paste(pasteboard)==0 {complain("Paste unavailable or selection too large.")}
            dirty()
            return true
        }
    }
    if [43,61,45,48].contains(key) {
        let size=key==48 ? 16:terminalFont+(key==45 ? -1:1)
        prefs["terminalFont"]=String(min(28,max(12,size)))
        dirty()
        return true
    }
    if command || key==32 || phase != .running {return false}
    terminalKey(key,scalar)
    return true
}

private func drawGrid(_ body:Box) {
    let size=terminalFont,cw=advance,ch=pitch
    let cols=max(4,min(480,(body.w-32)/cw)),lines=max(2,min(200,(body.h-16)/ch))
    if columns != cols || rows != lines {clearSelection()}
    columns=cols;rows=lines
    grid=Box(body.cx-cols*cw/2,body.cy-lines*ch/2,cols*cw,lines*ch)
    terminal_size(Int32(lines),Int32(cols))
    if phase == .idle || phase == .starting {
        let y=body.cy
        gpu.icon("terminal",body.cx,y-83,64)
        gpu.text(phase == .starting ? "Starting shell…":"Pacific Terminal",body.cx,y-19,24,0xf2f5ff,true,center:true)
        gpu.text("Run commands with your Linux account, files and network.",body.cx,y+17,15,0xb4bfd3,center:true)
        if phase == .idle {
            for (i,label) in ["Open Shell","Codex","Claude"].enumerated() {
                let buttonBox=Box(body.cx-192+132*i,y+51,120,39)
                let over=button(buttonBox) {startTerminal(["","codex","claude"][i])}
                gpu.rect(buttonBox,i==0 ? 0x286de4:0x2a3345,9)
                if over {gpu.rect(buttonBox,0xffffff,9,0.14)}
                gpu.text(label,buttonBox.cx,buttonBox.cy,15,0xffffff,true,center:true)
            }
        }
        return
    }
    button(body){
        clearSelection();terminalSelecting=true
        terminalPoint(pointerX,pointerY)
    }
    let cursor=Int(terminal_cursor()),range=selection
    for r in 0..<lines {
        let top=grid.y+r*ch
        var c=0
        while c<cols {
            let i=r*cols+c
            let cell=terminal_cell(Int32(r),Int32(c))
            let x=grid.x+c*cw,w=max(1,Int(cell.width))*cw
            let selected=range?.contains(i)==true
            let bg=selected ? 0x385883:Int(cell.background)
            if bg != 0x10141d {gpu.rect(Box(x,top,w,ch),bg)}
            let fg=selected ? 0xffffff:Int(cell.foreground)
            if cell.chars.0>32 {
                let text=cell.chars.1==0 ? String(Unicode.Scalar(cell.chars.0) ?? "?"):characters(cell)
                gpu.text(text,x,top+ch/2,size,fg,face:cell.bold != 0 ? .monoBold:.mono)
            }
            if cell.underline != 0 {gpu.rect(Box(x,top+ch-2,w,1),fg)}
            if i==cursor {
                if page=="terminal" && overlay.isEmpty && pending==nil {
                    gpu.rect(Box(x,top+1,2,ch-2),0x8edbff)
                } else {gpu.outline(Box(x,top+1,cw,ch-2),1,0x8293ab)}
            }
            c+=max(1,Int(cell.width))
        }
    }
    let offset=Int(terminal_scroll(0)),total=Int(terminal_history())
    if offset>0 {
        let h=max(30,grid.h*lines/(lines+total))
        gpu.rect(Box(body.right-8,grid.y+(grid.h-h)*(total-offset)/max(1,total),4,h),0x8598b3,2)
    }
}
func terminalWindow(_ b:Box) {
    let radius=expanded.contains("terminal") ? 0:Metric.windowRadius
    gpu.rect(b,0x10141d,radius)
    gpu.clipped(b.child(0,0,b.w,52)){gpu.rect(b,panel,radius)}
    gpu.rect(b.child(0,51,b.w,1),stroke)
    gpu.text("Terminal",b.x+94,b.y+26,16,ink,true)
    if b.w>=780 {
        gpu.text("Pacific Native",b.x+178,b.y+27,13,muted)
    }
    smallButton(b.child(b.w-277,11,119,30),"Isolated Bash…"){select(App("shell","Isolated Bash","terminal"))}
    smallButton(b.child(b.w-147,11,131,30),"GNOME Desktop…"){askGnome()}
    let body=b.child(1,52,b.w-2,b.h-86)
    gpu.clipped(body){drawGrid(body)}
    let y=b.bottom-17
    gpu.rect(b.child(1,b.h-34,b.w-2,1),0x263043)
    let live=phase == .running
    gpu.rect(Box(b.x+18,y-4,8,8),live ? 0x60dca6:0x8995ac,4)
    gpu.text(live ? "Bash":phase == .finished ? "Session ended":"Terminal",b.x+34,y,13,0xdce4f4,true)
    if phase == .finished {
        smallButton(Box(b.x+150,y-12,112,24),"New Shell"){startTerminal()}
    } else if live && b.w>740 {
        gpu.text("Ctrl+Shift+C   Copy     Ctrl+Shift+V   Paste",b.x+94,y,12,0x97a6bf)
    }
    gpu.text("\(columns) × \(rows)",b.right-210,y,12,0xacb9d0,face:.mono)
    for (i,label) in ["−","\(terminalFont)","+"].enumerated() {
        let r=Box(b.right-114+i*33,y-12,32,24)
        if button(r,{_=terminalShortcut([45,48,43][i],0)}) {gpu.rect(r,0x2c3546,5)}
        gpu.text(label,r.cx,r.cy,i==1 ? 13:18,0xdce4f4,center:true)
    }
}
