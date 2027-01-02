import PacificNativeKit
import Glibc

// Every note is a window of its own in the shared stack. Quitting or hiding keeps them all.
final class Sticky {
    var note:StickyNote
    let editor:Editor
    var revision=0,typing:UInt8?,smaller:(Int,Int)?,lastStrip=0.0
    var id:String {"sticky-"+note.id}
    init(_ note:StickyNote) {
        self.note=note
        editor=Editor(note.text)
        editor.buffer=TextBuffer(note.text,styles:note.styles)
        editor.mode = .rich
        editor.size=note.size
        revision=editor.buffer.revision
        editor.admits={ text in
            let used=stickies.values.reduce(0){$0+StickyNote.weight($1.note.text)}
            if used+StickyNote.weight(text)<=StickyNote.capacity {return true}
            complain("Stickies is full. Export or delete a note first.")
            return false
        }
    }
    func save() {nativePrefs.saveNotes([note.key:note.property])}
    func insert(_ text:String) {
        guard let style=typing,editor.admits?(text) != false else {editor.insert(text);return}
        editor.buffer.insert(text,styles:Array(repeating:style,count:text.count))
        typing=nil
    }
    func key(_ key:Int32,_ code:Int32) {
        guard !note.collapsed else {
            if key==0xff0d {collapse()}
            return
        }
        defer {editor.reveal=true;dirty()}
        let buffer=editor.buffer
        let enter=key==0xff0d || key==0xff8d
        if buffer.selection.isEmpty && shift_pressed()==0 && (enter || code==32),
           let (range,text)=StickyNote.list(buffer.chars,caret:buffer.caret,space:!enter) {
            if !range.isEmpty {buffer.select(range)}
            insert(text);return
        }
        if typing != nil && code>=32 && code != 127 && !enter,let c=Unicode.Scalar(Int(code)) {insert(String(c));return}
        // Shift arrives as a key of its own. Only moving or deleting ends a pending style.
        if (0xff50...0xff57).contains(key) || key==0xff08 || key==0xffff {typing=nil}
        editor.key(key,code)
    }
    func format(_ mask:UInt8) {
        let buffer=editor.buffer
        if buffer.selection.isEmpty {
            let before=buffer.caret-1
            typing=(typing ?? (buffer.styles.indices.contains(before) ? buffer.styles[before]:0)) ^ mask
        } else {buffer.format(mask)}
        dirty()
    }
    func resizeText(_ step:Int) {
        let i=StickyNote.sizes.firstIndex(of:note.size) ?? 3
        note.size=StickyNote.sizes[max(0,min(StickyNote.sizes.count-1,i+step))]
        editor.size=note.size;editor.revision = -1;editor.reveal=true
        save();dirty()
    }
    func collapse() {note.collapsed.toggle();save();dirty()}
    /// Large enough for the text, and back.
    func fit() {
        if note.collapsed {collapse();return}
        if let old=smaller {
            (note.frame.w,note.frame.h)=old;smaller=nil
        } else {
            smaller=(note.frame.w,note.frame.h)
            let work=desktopWork
            let widest=note.text.split(whereSeparator:{$0.isNewline}).map{gpu.measure(String($0),note.size,face:.bold)}.max() ?? 0
            note.frame.w=min(work.w*3/5,max(note.frame.w,widest+34))
            editor.area=body(Box(0,0,note.frame.w,note.frame.h));editor.layout()
            note.frame.h=min(work.h*4/5,max(note.frame.h,editor.rows.count*editor.rowHeight+(compactFrames ? 36:StickyNote.strip)+14))
        }
        save();dirty()
    }
    func body(_ b:Box)->Box {compactFrames ? DiminutiveTitleBar.content(b).inset(5):b.child(7,StickyNote.strip+5,b.w-14,b.h-StickyNote.strip-9)}
    func draw() {
        // A drag or resize wrote a new frame. A smaller screen only moves what is shown.
        if placed.remove(id) != nil,let moved=frames[id] {
            note.frame.x=moved.x;note.frame.y=moved.y
            if let new=customSize.removeValue(forKey:id) {
                note.frame.w=new.w;smaller=nil
                if !note.collapsed {note.frame.h=new.h}
            }
            save()
        }
        let work=desktopWork
        var b=note.frame
        if note.collapsed {b.h=compactFrames ? 36:StickyNote.strip}
        b=DesktopLayout.constrained(b,to:work)
        frames[id]=b
        let color=note.color,corner=compactFrames ? DiminutiveTitleBar.corner:StickyNote.corner
        let opacity:Float=note.translucent ? (on("contrast") ? 0.71:0.57):1
        managedFrame(id,b,corner,title:StickyNote.strip,edges:note.collapsed ? [.left,.right]:.all,doublePress:{ [self] in
            let now=frame_time()
            if now-lastStrip<doubleClickTime {lastStrip=0;collapse();return true}
            lastStrip=now;return false
        }) { active in
            gpu.acrylic(b,corner,color.paper,opacity)
            let strip=b.child(0,0,b.w,StickyNote.strip)
            let area=compactFrames ? DiminutiveTitleBar.content(b):b.child(0,strip.h,b.w,b.h-strip.h)
            if !note.collapsed {
                gpu.clipped(area) {
                    editor.area=body(b)
                    button(area){[self] in
                        if editor.lift(id) {return}
                        typing=nil;trackingText=true;editor.point(pointerX,pointerY,drag:false)
                    }
                    editor.drawText(focused:active,ink:0,selected:0,mark:Color(0,0.2))
                    if !compactFrames && editor.rows.count>editor.visible {
                        let r=editor.area,h=max(16,r.h*editor.visible/editor.rows.count)
                        gpu.rect(Box(b.right-5,r.y+editor.offset*(r.h-h)/(editor.rows.count-editor.visible),3,h),0,1,0.28)
                    }
                }
            }
            if let theme=titleTheme {
                let light=MenuColors.luminance(frameAppearance.material.text)>0.5
                let rim=light ? Color(blend(0x101016,color.strip,0.19),0.95):Color(color.strip,0.55)
                windowHeader(id).draw(b,theme,id:id,active:active,rim:rim)
            } else {
                gpu.clipped(strip) {
                    let tint=blend(color.paper,color.strip,0.64)
                    gpu.rect(b,tint,corner,on("reduceTransparency") ? 1:opacity)
                    let mark=blend(tint,0,0.73)
                    if note.collapsed {
                        let title=note.title.isEmpty ? "New Note":note.title
                        gpu.text(title,strip.x+29,strip.cy,12,mark,limit:strip.w-60,face:.medium)
                    }
                    if active || note.text.isEmpty || strip.has(pointerX,pointerY) {controls(strip,mark)}
                }
                if on("contrast") {gpu.outline(b,corner,0,0.65)}
            }
        }
    }
    private func controls(_ bar:Box,_ ink:Int) {
        func tool(_ x:Int,_ icon:String,_ label:String,_ run:@escaping ()->Void) {
            let hit=bar.child(x,0,20,bar.h)
            if windowTool(hit,"sticky."+icon,label,run) {gpu.rect(hit.inset(2),0,5,0.1)}
            symbol(icon,hit.cx,hit.cy,13,ink)
        }
        tool(4,"close","Close Note"){[self] in closePage(id)}
        if !note.collapsed {tool(bar.w-44,"fine-look-full",smaller==nil ? "Fit to Content":"Restore Size"){[self] in fit()}}
        tool(bar.w-24,note.collapsed ? "down":"up",note.collapsed ? "Expand Note":"Collapse Note"){[self] in collapse()}
    }
}

var stickies=[String:Sticky]()
private var stickyOrder=[String](),usualNote:StickyNote?,restored=false
func isSticky(_ id:String)->Bool {id.hasPrefix("sticky-")}
func isText(_ id:String)->Bool {isEditor(id) || isSticky(id)}
func windowTitle(_ id:String)->String {
    if id=="aifigure" {return currentFigure?.title ?? "Illustration"}
    if id=="aibrief" {return aiReportTitle}
    if let s=stickies[id] {return s.note.title.isEmpty ? "New Note":gpu.fitted(s.note.title,240,13)}
    if isFinder(id) {let place=finderFolder(id);return place=="home" ? user:NativeVolume.name(place)}
    return editors[id]?.title ?? (isTerminal(id) ? terminalTitle(id):app(id).name)
}
private func restoreStickies()->Bool {
    if restored {return true}
    guard let values=nativePrefs.loadNotes() else {
        complain("Stickies can’t read its saved notes. The file was left unchanged.")
        return false
    }
    restored=true
    for note in StickyNote.restore(values,now:time(nil)) {
        let s=Sticky(note)
        stickies[s.id]=s;stickyOrder.append(s.id)
    }
    if let usual=values["usual"] {usualNote=StickyNote(key:"note.0",usual,now:time(nil))}
    return true
}
private func saveOrder() {
    nativePrefs.saveNotes(["order":.array(stickyOrder.compactMap{stickies[$0].map{.string($0.note.id)}})])
}
/// All notes come to the front, the last one used on top.
func openStickies() {
    if requestNotes(false) {return}
    guard restoreStickies() else {dirty();return}
    if stickies.isEmpty {newSticky();return}
    if !stack.contains(where:isSticky) {_=sendRecord("health","notes opened")}
    overlay="";clearInput()
    let ids=stickyOrder
    stack.removeAll(where:isSticky);stashed.removeAll(where:isSticky)
    stack+=ids
    focus(ids.last!)
    dirty()
}
func newSticky() {
    if requestNotes(true) {return}
    guard restoreStickies() else {dirty();return}
    if !stickies.isEmpty && !stack.contains(where:isSticky) {openStickies()}
    guard stickies.count<StickyNote.maximum else {complain("Delete a note before adding another.");return}
    var note=StickyNote(now:time(nil))
    if let usual=usualNote {
        note.color=usual.color;note.size=usual.size;note.floating=usual.floating;note.translucent=usual.translucent
        note.frame.w=usual.frame.w;note.frame.h=usual.frame.h
    }
    if let front=frames[page],isSticky(page) {
        note.frame.x=front.x+24;note.frame.y=front.y+24
    } else {
        note.frame.x=60+24*(stickies.count%12);note.frame.y=Metric.barHeight+40+24*(stickies.count%12)
    }
    let s=Sticky(note)
    stickies[s.id]=s;stickyOrder.append(s.id)
    s.save();saveOrder()
    openPage(s.id)
}
func focusedSticky(_ id:String) {
    guard let s=stickies[id] else {return}
    editor=s.editor
    if stickyOrder.last != id {
        stickyOrder.removeAll{$0==id};stickyOrder.append(id);saveOrder()
    }
}
/// Float on Top keeps a note above the other windows without taking their keys.
func raiseFloating() {
    let above={stickies[$0]?.note.floating==true}
    guard stack.contains(where:above) else {return}
    stack=stack.filter{!above($0)}+stack.filter(above)
}
private func leaveStickies() {
    page=stack.last ?? ""
    if let active=editors[page] {editor=active}
    focusedSticky(page)
    overlay="";clearInput();dirty()
}
func hideStickies() {hideApp("stickies")}
func quitStickies() {
    collectStickies()
    if noteProcess {
        guard nativePrefs.commitNotes() else {complain("Couldn’t save Stickies. Copy or export your changes before quitting.");return}
        leave();return
    }
    for id in stickyOrder {frames[id]=nil}
    stack.removeAll(where:isSticky);stashed.removeAll(where:isSticky)
    leaveStickies()
}
/// Store what was typed since the last frame.
func collectStickies() {
    for s in stickies.values where s.revision != s.editor.buffer.revision {
        s.revision=s.editor.buffer.revision
        s.note.text=s.editor.buffer.text
        s.note.styles=s.editor.buffer.styles
        s.note.changed=time(nil)
        s.save()
    }
}
func dropSticky(_ id:String) {
    guard let s=stickies.removeValue(forKey:id) else {return}
    stickyOrder.removeAll{$0==id}
    stack.removeAll{$0==id};stashed.removeAll{$0==id}
    paneIDs.forget(id);forgetDesktop(id);forgetPosition(id);staged.remove(id)
    frames[id]=nil;customSize[id]=nil;placed.remove(id)
    nativePrefs.saveNotes([s.note.key:nil]);saveOrder()
    leaveStickies()
    if !s.note.title.isEmpty {hear(.trash)}
    if noteProcess && stickies.isEmpty {quitStickies()}
}
func deleteSticky(_ id:String) {
    collectStickies()
    guard let s=stickies[id] else {return}
    if s.note.title.isEmpty {dropSticky(id);return}
    openPage(id)
    ask("Do you want to save this note?","Save it as a text document, or delete it now for good.",over:id,["Save…","Delete Note","Cancel"]) {answer,_ in
        if answer==0 {exportSticky(id,thenDelete:true)} else if answer==1 {dropSticky(id)}
    }
}
func exportSticky(_ id:String,thenDelete:Bool=false) {
    collectStickies()
    guard let s=stickies[id] else {return}
    showPrompt("Export Text","Nautica OS Native  ›  Documents","Save",s.note.filename+".txt",over:id){ raw in
        let name=raw.lowercased().hasSuffix(".txt") ? raw:raw+".txt"
        guard NativeVolume.valid(raw),NativeVolume.valid(name) else {return "Choose a valid document name."}
        guard nativePrefs.exportNote(name,s.note.text+"\n") else {return "Can’t save here. Try a different name."}
        if !noteProcess {refreshNativeFiles()}
        if thenDelete {dropSticky(id)}
        return nil
    }
}
private func stamp(_ seconds:Int)->String {
    var t=time_t(seconds),local=tm(),buffer=[CChar](repeating:0,count:64)
    localtime_r(&t,&local)
    strftime(&buffer,buffer.count,"%b %-d, %Y at %-I:%M %p",&local)
    return String(cString:buffer)
}
func stickyMenu(_ name:String)->[MenuItem]? {
    guard let s=stickies[page] else {return nil}
    let id=page
    let colors=StickyColor.allCases.map { color in
        var item=MenuItem(color.title,checked:s.note.color==color){s.note.color=color;s.save()}
        item.swatch=color.strip
        return item
    }
    let looks=[MenuItem("Float on Top",checked:s.note.floating){s.note.floating.toggle();s.save();focus(id)},
               MenuItem("Translucent",checked:s.note.translucent){s.note.translucent.toggle();s.save()}]
    let delete=MenuItem("Delete Note…","⌘W"){deleteSticky(id)}
    let new=MenuItem("New Note","⌘N",action:newSticky)
    switch name {
    case "File":return [new,.divider,MenuItem("Export Text…","⇧⌘S"){exportSticky(id)},.divider,delete]
    case "Font":
        let range=s.editor.buffer.selection,styles=s.editor.buffer.styles
        let names=[("Bold","⌘B",1),("Italic","⌘I",2),("Underline","⌘U",4),("Strikethrough","",8)]
        return names.map { title,hint,bit in
            let mask=UInt8(bit)
            let on=range.isEmpty ? (s.typing ?? 0) & mask != 0:styles[range].allSatisfy{$0 & mask != 0}
            return MenuItem(title,hint,enabled:!s.note.collapsed,checked:on){s.format(mask)}
        }+[.divider,MenuItem("Bigger","⌘+"){s.resizeText(1)},MenuItem("Smaller","⌘−"){s.resizeText(-1)}]
    case "Color":return colors
    case "Window":
        let usual=MenuItem("Use as Default") {
            var note=s.note
            note.text="";note.styles=[]
            usualNote=note
            nativePrefs.saveNotes(["usual":note.property])
        }
        var rows=[MenuItem("Minimize","⌘M"){closePage(id,true)},MenuItem("Zoom"){s.fit()},
                  MenuItem(s.note.collapsed ? "Expand":"Collapse"){s.collapse()},.divider]
        rows += looks
        rows += [usual,.divider]
        rows += menuWindows().map{key in MenuItem(windowTitle(key),checked:key==id){openPage(key)}}
        return rows
    case "sticky":
        let edit=s.note.collapsed ? []:commandMenu("contextEdit",["Cut","Copy","Paste","Paste and Match Style"])+[symbolsItem,.divider]
        return colors+[.divider]+edit+looks+[.divider,new,delete,.divider,
            MenuItem("Created "+stamp(s.note.made),enabled:false),MenuItem("Modified "+stamp(s.note.changed),enabled:false)]
    default:return nil
    }
}
func stickyShortcut(_ key:Int32,_ shift:Bool)->Bool {
    guard let s=stickies[page] else {return false}
    switch key {
    case 110:newSticky()
    case 115:if shift {exportSticky(page)}
    case 49...54:s.note.color=StickyColor.allCases[Int(key)-49];s.save()
    case 98,105,117:if !s.note.collapsed {s.format(key==98 ? 1:key==105 ? 2:4)}
    case 61,43:s.resizeText(1)
    case 45:s.resizeText(-1)
    case 122,121,120,99,118,97:
        if s.note.collapsed {return true}
        s.typing=nil
        editor.edit(key==122 ? (shift ? "Redo":"Undo"):key==121 ? "Redo":key==120 ? "Cut":key==99 ? "Copy":key==118 ? (shift ? "Paste and Match Style":"Paste"):"Select All")
    case 102:break
    default:return false
    }
    dirty();return true
}

private var noteExcerpt:String?
func invalidateNoteWidget() {noteExcerpt=nil}
extension WidgetSurface {
    var widgetNote:String {
        if separateNotes {
            if let text=noteExcerpt {return text}
            let notes=StickyNote.restore(nativePrefs.loadNotes() ?? [:],now:time(nil))
            let text=String((notes.last?.text ?? "").prefix(800))
            noteExcerpt=text
            return text
        }
        if mode == .desktop && !restored {_=restoreStickies()}
        return stickyOrder.last.flatMap{stickies[$0]}?.note.text ?? ""
    }
    func notePaper(_ box:Box,_ corner:Int) {
        if usesInk || (mode == .desktop || mode == .drag) && ["Color","Glass"].contains(prefs["widgetTheme"]) {desktopMaterial(box,corner)}
        else {gpu.rect(box,night ? 0x594923:0xffeb9e,corner)}
    }
    func notePreview() {
        let text=sample ? "Weekend plans\n• Pick up the prints\n• Pack the camera\n• Walk the coastal trail":widgetNote
        let lines=text.prefix(800).split(maxSplits:4,omittingEmptySubsequences:false,whereSeparator:{$0.isNewline})
        notePaper(b,radius)
        widgetEdge(b,radius)
        type("Notes",28,44,28,.bold)
        if mode != .desktop || !layout.rect(0,0,600,78).has(pointerX,pointerY) {type("Stickies",568,44,24,.medium,dim,2)}
        for i in 0..<4 {
            let line=lines.indices.contains(i) ? String(lines[i]):""
            lineText(i==0 && text.isEmpty ? "Write a note…":line,28,108+50*i,544,i==0 ? 28:25,i==0 ? .semibold:.regular)
        }
        if !sample {control(b){openStickies()}}
        footer("New Note",347){newSticky()}
    }
}
