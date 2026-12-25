import PacificNativeKit
import Glibc

// The clipboard. Clipboard.swift shares it with the other apps.
/// New text takes the place of copied files.
var pasteboard="" {didSet{fileClip=([],false)}}
var editors=[String:Editor]()
var editor=Editor()
private var nextDocument=0
func isEditor(_ id:String)->Bool {editors[id] != nil}
func appID(_ id:String)->String {isEditor(id) ? "textedit":isSticky(id) ? "stickies":isTerminal(id) ? "terminal":id}
var frontEditor:String? {stack.last(where:isEditor) ?? stashed.last(where:isEditor)}
func exitAfterSaving(_ end:@escaping ()->Void) {
    stopFiles()
    if cameraBusy() {_=closeCamera();return}
    if let key=editors.first(where:{$0.value.modified})?.key {
        openPage(key)
        whenSaved {closePage(key);exitAfterSaving(end)}
    } else {end()}
}
var trackingText=false
var inputSheet:NameSheet?
var afterEdit:(()->Void)?
var confirmingEdit=false

struct NameSheet {
    let title:String, detail:String, action:String
    var value:String, error="", selected=true
    let commit:(String)->String?
}
func showPrompt(_ title:String,_ detail:String,_ action:String,_ initial:String,
                _ commit:@escaping (String)->String?) {
    overlay=""
    inputSheet=NameSheet(title:title,detail:detail,action:action,value:initial,commit:commit)
    dirty()
}
func cancelPrompt() {cancelQuit();deletingSticky="";inputSheet=nil;confirmingEdit=false;afterEdit=nil;dirty()}
func acceptName() {
    guard let sheet=inputSheet else {return}
    inputSheet=nil
    if let problem=sheet.commit(sheet.value) {
        inputSheet=sheet
        inputSheet?.selected=false
        inputSheet?.error=problem
        beep()
    }
    dirty()
}
func whenSaved(_ next:@escaping ()->Void) {
    if !editor.modified {next();return}
    afterEdit=next
    confirmingEdit=true
    dirty()
}
func finishEdit() {
    let next=afterEdit
    afterEdit=nil
    confirmingEdit=false
    next?()
    dirty()
}
func promptKey(_ key:Int32,_ code:Int32,command:Bool) {
    if alertQuestion != nil {questionKey(key);return}
    if key==0xff1b {cancelPrompt();return}
    if key==0xff0d {
        if !deletingSticky.isEmpty {exportSticky(deletingSticky,thenDelete:true)}
        else if confirmingEdit {saveEditor()} else {acceptName()}
        return
    }
    guard var sheet=inputSheet else {return}
    if command && key==97 {sheet.selected=true}
    else if key==0xff08 {
        if sheet.selected {sheet.value=""}
        else if !sheet.value.isEmpty {sheet.value.removeLast()}
        sheet.selected=false
    } else if key==0xff51 || key==0xff53 {sheet.selected=false}
    else if (command && key==118) || (!command && code>=32 && code != 127) {
        let add=command ? pasteboard:Unicode.Scalar(Int(code)).map(String.init) ?? ""
        if sheet.selected {sheet.value=""}
        sheet.selected=false
        if sheet.value.utf8.count+add.utf8.count<=215 && !add.contains(where:{$0.isNewline || $0=="\t"}) {sheet.value+=add}
    }
    sheet.error=""
    inputSheet=sheet
    dirty()
}
func promptView() {
    if alertQuestion != nil {questionView();return}
    hits.removeAll(keepingCapacity:true)
    gpu.rect(full,0,0,0.32)
    let b=Box(width/2-213,height/2-92,426,184)
    sheet(b)
    func primary(_ title:String,_ action:@escaping ()->Void) {
        let r=b.child(310,137,96,28)
        let over=button(r,action)
        gpu.rect(r,tint,6,over ? 0.85:1)
        gpu.text(title,r.cx,r.cy,13,0xffffff,center:true,face:.medium)
    }
    action(b.child(211,137,90,28),"Cancel",cancelPrompt)
    if let form=inputSheet {
        gpu.text(form.title,b.x+20,b.y+24,15,ink,true)
        gpu.text(gpu.fitted(form.detail,386,12),b.x+20,b.y+50,12,muted)
        let field=b.child(20,69,386,30)
        card(field,7,colors.field.rgb,tint)
        gpu.clipped(field.inset(4)){
            let w=gpu.measure(form.value,13)
            let x=min(field.x+9,field.right-w-9)
            if form.selected {gpu.rect(Box(x,field.cy-9,w,18),tint,2)}
            else {gpu.rect(Box(x+w,field.cy-9,1,18),tint)}
            gpu.text(form.value,x,field.cy,13,form.selected ? 0xffffff:ink)
        }
        promptArea=field
        button(field){inputSheet?.selected=false}
        gpu.text(form.error,b.x+20,b.y+115,12,0xff5548,limit:386)
        primary(form.action,acceptName)
    } else if let note=stickies[deletingSticky]?.note {
        gpu.icon("stickies",b.x+45,b.y+46,50)
        gpu.text("Do you want to save this note?",b.x+84,b.y+32,15,ink,true)
        gpu.text(gpu.fitted(note.title,310,13),b.x+84,b.y+57,13,muted)
        gpu.text("Save it as a text document, or delete it now for good.",b.x+22,b.y+99,13,ink)
        action(b.child(20,137,99,28),"Delete Note"){
            let id=deletingSticky
            cancelPrompt();dropSticky(id)
        }
        primary("Save…"){exportSticky(deletingSticky,thenDelete:true)}
    } else {
        gpu.icon("textedit",b.x+45,b.y+46,50)
        gpu.text("Save changes to this document?",b.x+84,b.y+32,15,ink,true)
        gpu.text(gpu.fitted(editor.title,310,13),b.x+84,b.y+57,13,muted)
        gpu.text("Unsaved edits will be lost if you discard them.",b.x+22,b.y+99,13,ink)
        action(b.child(20,137,99,28),"Don’t Save"){editor.markSaved(editor.buffer.text);finishEdit()}
        primary("Save"){saveEditor()}
    }
}
func saveEditor(as copy:Bool=false) {
    confirmingEdit=false
    let body=editor.serialized
    guard body.utf8.count<=NativeVolume.limit else {complain("Formatted text exceeds 256 KiB. Shorten it or save as Text.");return}
    let html=editor.mode != .text
    if !copy && !editor.path.isEmpty && html==htmlName(editor.path) {
        if volume.save(body,at:editor.path,previous:editor.saved) {
            editor.markSaved(body)
            refreshNativeFiles()
            finishEdit()
            return
        }
        complain("Save failed or the original changed. Save a copy.")
    }
    let folder=editor.location
    let ext=html ? ".html":".txt"
    var name=editor.title
    if NativeVolume.document(name),htmlName(name) != html,let split=name.lastIndex(of:".") {name=String(name[..<split])}
    if !NativeVolume.document(name) {name+=ext}
    showPrompt("Save As","Pacific-Native  ›  "+folder,"Save",name){ raw in
        let file=NativeVolume.document(raw) ? raw:raw+ext
        guard htmlName(file)==html else {return html ? "Save as HTML or switch to Text first.":"Switch to HTML first or choose a text filename."}
        guard NativeVolume.valid(raw),NativeVolume.valid(file) else {return "Choose a valid document name."}
        let path=folder+"/"+file
        guard volume.save(body,at:path) else {return "Can’t save here. Check the folder or try a different name."}
        editor.path=path;editor.title=file;editor.copyOnly=false;editor.markSaved(body)
        refreshNativeFiles()
        finishEdit()
        return nil
    }
}

func editDocument(_ key:String="",in location:String="Documents") {
    if !key.isEmpty,let existing=editors.first(where:{$0.value.source==key})?.key {
        openPage(existing);return
    }
    let body:String
    if key.isEmpty {body=""}
    else if let contents=documentText(key) {body=contents}
    else {complain("This text document is unavailable.");return}
    if !key.isEmpty,let id=frontEditor,let unused=editors[id],
       unused.source.isEmpty && !unused.modified && !unused.buffer.canRedo {closePage(id)}
    if editors.count>=16 {complain("Close a TextEdit window before opening another.");return}
    let document=Editor(body)
    document.location=location
    document.source=key
    if !key.isEmpty {
        document.title=itemTitle(key)
        document.mode=htmlName(document.title) ? .html:.text
        document.highlighting=NativeVolume.document(document.title) && !document.title.lowercased().hasSuffix(".txt")
        if key.hasPrefix("local:") && !key.hasPrefix("local:Trash/") {
            document.path=String(key.dropFirst(6))
            document.location=NativeVolume.parent(document.path)
        } else {document.copyOnly=true}
    } else if editors.values.contains(where:{$0.title=="Untitled"}) {
        var index=2
        while editors.values.contains(where:{$0.title=="Untitled "+String(index)}) {index+=1}
        document.title="Untitled "+String(index)
    }
    _=showEditor(document)
}
/// Opens a window for the document, a little below the one in front.
func showEditor(_ document:Editor)->String {
    nextDocument+=1
    let id="textedit-"+String(nextDocument)
    if let previous=frontEditor,let frame=frames[previous] {
        let next=frame.offset(22,22)
        if next.right<width && next.bottom<height {frames[id]=next}
    }
    editors[id]=document
    openPage(id)
    return id
}

final class Editor {
    var buffer:TextBuffer
    var mode=EditorMode.text,highlighting=false,tokens=[SyntaxToken]()
    var rendered:TextBuffer?,sourceBuffer:TextBuffer?,renderRevision = -1,htmlRevision = -1
    var serialized:String {
        if mode != .rich {return buffer.text}
        if let source=sourceBuffer,renderRevision==buffer.revision {return source.text}
        return RichText.encode(buffer)
    }
    var source="",title="Untitled",path="",location="Documents",saved:String,copyOnly=false
    var size=13,offset=0,find=false,term="",findIndex=0
    var hits=[Range<Int>]()
    var rows=[Range<Int>](),advances=[Int]()
    var area=Box(0,0,0,0),revision = -1,lastWidth=0
    var reveal=true,lastDown=0.0
    var admits:((String)->Bool)?
    var rowHeight:Int {size+4}
    var visible:Int {max(1,area.h/rowHeight)}
    var checkedRevision=0,changed=false
    var modified:Bool {
        if checkedRevision != buffer.revision {
            changed=(mode != .rich && buffer.chars.count != savedCount) || serialized != saved
            checkedRevision=buffer.revision
        }
        return changed
    }
    private var savedCount=0
    func markSaved(_ text:String) {
        saved=text;savedCount=buffer.chars.count
        checkedRevision=buffer.revision;changed=false
        if !path.isEmpty {source="local:"+path}
        buffer.breakGroup()
    }
    /// The document has been changed since this was saved.
    func restoreSaved(_ text:String) {saved=text;checkedRevision = -1}
    init(_ body:String="") {buffer=TextBuffer(body);saved=body;savedCount=buffer.chars.count}
    func locate(_ step:Int) {
        if step==0 {
            hits=buffer.hits(term)
            findIndex=hits.firstIndex(where:{$0.lowerBound>=buffer.selection.lowerBound}) ?? 0
        }
        guard !hits.isEmpty else {return}
        findIndex=(findIndex+hits.count+step)%hits.count
        buffer.select(hits[findIndex])
        reveal=true
    }
    func line(at pos:Int)->Int {
        var l=0,h=rows.count
        while l<h {
            let m=(l+h)/2
            if rows[m].lowerBound<=pos {l=m+1} else {h=m}
        }
        return max(0,l-1)
    }
    func layout() {
        guard revision != buffer.revision || area.w != lastWidth else {return}
        // Preserve completed lines on single edits. Rewrap one previous
        // line because a deletion can pull a word across a soft break.
        let partial=revision>=0 && revision+1==buffer.revision && area.w==lastWidth && !rows.isEmpty
        let first=partial ? max(0,line(at:buffer.changeStart)-1):0
        var start=partial ? rows[first].lowerBound:0
        revision=buffer.revision;lastWidth=area.w
        rows.removeLast(rows.count-first)
        if start==0 {advances=[0]} else {advances.removeLast(advances.count-start-1)}
        var wrap=start
        tokens=highlighting && mode != .rich ? SyntaxToken.scan(buffer.chars,html:mode == .html):[]
        var widths=[Character:Int]()
        for i in start..<buffer.chars.count {
            let char=buffer.chars[i]
            let font=fontAt(i)
            let next=(font == .regular ? widths[char]:nil) ?? gpu.measure(char=="\t" ? "    ":String(char),size,face:font)
            if font == .regular {widths[char]=next}
            advances.append(advances[i]+next)
            if char.isNewline {rows.append(start..<i);start=i+1;wrap=start;continue}
            if advances[i+1]-advances[start]>area.w && i>start {
                let end=wrap>start ? wrap:i
                rows.append(start..<end);start=end
            }
            if char.isWhitespace {wrap=i+1}
        }
        rows.append(start..<buffer.chars.count)
    }
    func position(_ row:Int,_ x:Int)->Int {
        guard row>=0 else {return 0}
        guard row<rows.count else {return buffer.chars.count}
        let range=rows[row]
        for at in range where (advances[at]+advances[at+1])/2-advances[range.lowerBound]>x {return at}
        return range.upperBound
    }
    func point(_ x:Int,_ y:Int,drag:Bool) {
        let at=position(offset+Int(floor(Double(y-area.y)/Double(rowHeight))),x-area.x)
        if !drag && frame_time()-lastDown<0.38 {buffer.selectWord(at);trackingText=false}
        else {buffer.move(at,extend:drag || shift_pressed() != 0)}
        if !drag {lastDown=frame_time()}
        reveal=true;dirty()
    }
    func insert(_ text:String) {
        if let admits=admits,!admits(text) {return}
        if !buffer.insert(text) {complain("TextEdit supports documents up to 256 KiB.")}
    }
    func edit(_ label:String) {
        switch label {
        case "Undo":buffer.undo()
        case "Redo":buffer.redo()
        case "Select All":buffer.select(0..<buffer.chars.count)
        case "Cut","Copy":
            if !buffer.selection.isEmpty {
                pasteboard=buffer.selected
                if label=="Cut" {buffer.delete()}
            }
        case "Paste":if !pasteboard.isEmpty {insert(pasteboard)}
        case "Find…":
            find=true;term="";hits=[]
            if !buffer.selection.isEmpty && buffer.selection.count<100 && !buffer.selected.contains("\n") {term=buffer.selected;locate(0)}
        case "Larger","Smaller","Actual Size":
            size=label=="Actual Size" ? 13:max(8,min(36,size+(label=="Larger" ? 1:-1)))
            revision = -1
        default:return
        }
        reveal=true;dirty()
    }
    func addTerm(_ text:String) {
        for c in text where !c.isNewline && term.count<100 {term.append(c)}
        locate(0)
    }
    func key(_ key:Int32,_ code:Int32) {
        defer {reveal=true;dirty()}
        let extending=shift_pressed() != 0
        if find {
            switch key {
            case 0xff0d:locate(extending ? -1:1);return
            case 0xff1b:find=false;return
            case 0xff08:if !term.isEmpty {term.removeLast()}
            default:if code>=32 && term.count<100,let c=Unicode.Scalar(Int(code)){term.unicodeScalars.append(c)}
            }
            locate(0);return
        }
        layout()
        let row=line(at:buffer.caret)
        switch key {
        case 0xff1b:buffer.move(buffer.caret)
        case 0xff08:buffer.delete()
        case 0xffff:buffer.delete(false)
        case 0xff0d,0xff8d:insert("\n")
        case 0xff09:insert("\t")
        case 0xff50,0xff57:buffer.move(key==0xff50 ? rows[row].lowerBound:rows[row].upperBound,extend:extending)
        case 0xff51,0xff53:
            let left=key==0xff51
            let to = !extending && !buffer.selection.isEmpty ? (left ? buffer.selection.lowerBound:buffer.selection.upperBound):buffer.caret+(left ? -1:1)
            buffer.move(to,extend:extending)
        case 0xff52,0xff54,0xff55,0xff56:
            let shift=key==0xff52 ? -1:key==0xff54 ? 1:key==0xff55 ? -visible:visible
            let x=advances[buffer.caret]-advances[rows[row].lowerBound]
            buffer.move(position(row+shift,x),extend:extending)
        default:if code>=32 && code != 127,let scalar=Unicode.Scalar(Int(code)) {insert(String(scalar))}
        }
    }
    func draw(_ b:Box) {
        let header=b.child(0,0,b.w,34)
        gpu.paint(b,colors.pane,10)
        gpu.clipped(header){gpu.paint(b,colors.bar,10)}
        gpu.rect(header.child(0,33,b.w,1),stroke)
        let label=title+(copyOnly ? " — Copy":"")+(modified ? " — Edited":"")
        gpu.text(gpu.fitted(label,b.w-140,13,face:.semibold),header.cx,header.cy,13,ink,true,center:true)
        let main=DesktopLayout.editorBody(b)
        drawFormatBar(main.child(0,0,b.w,37))
        let body=main.child(0,37,b.w,main.h-37)
        if find {
            let bar=body.child(0,0,b.w,44)
            gpu.paint(bar,colors.window)
            let field=bar.child(8,8,b.w-302,28)
            card(field,7,colors.field.rgb,tint)
            symbol("search",field.x+15,field.cy)
            gpu.text(term.isEmpty ? "Find":term,field.x+28,field.cy,13,term.isEmpty ? muted:ink,limit:field.w-32)
            let count=hits.isEmpty ? "0":"\(findIndex+1)/\(hits.count)"
            gpu.text(count,field.right+12,bar.cy,12,muted)
            action(bar.child(b.w-228,8,86,28),"Previous"){self.locate(-1)}
            action(bar.child(b.w-134,8,60,28),"Next"){self.locate(1)}
            action(bar.child(b.w-66,8,58,28),"Done"){self.find=false}
            button(field){}
        }
        let top=find ? 56:12
        area=body.child(16,top,body.w-32,body.h-top-12)
        button(area){trackingText=true;self.find=false;self.point(pointerX,pointerY,drag:false)}
        drawText(focused:editors[page]===self,ink:ink,selected:0xffffff,mark:Color(tint))
        if rows.count>visible {
            let h=max(28,area.h*visible/rows.count)
            let y=area.y+offset*(area.h-h)/(rows.count-visible)
            gpu.rect(Box(b.right-10,y,6,h),muted,3,0.5)
        }
    }
    /// The visible lines, selection and cursor in the area. TextEdit and Stickies share it.
    func drawText(focused:Bool,ink:Int,selected:Int,mark:Color) {
        layout()
        let active=line(at:buffer.caret)
        if reveal {
            offset=max(0,min(offset,active))
            offset=max(offset,active-visible+1)
            reveal=false
        }
        offset=min(offset,max(0,rows.count-visible))
        gpu.clipped(area){
            for i in offset..<min(rows.count,offset+visible+1) {
                let row=rows[i],y=area.y+(i-offset)*rowHeight
                let x=area.x-advances[row.lowerBound]
                let range=buffer.selection.clamped(to:row)
                if !range.isEmpty {
                    gpu.rect(Box(x+advances[range.lowerBound],y,advances[range.upperBound]-advances[range.lowerBound],rowHeight),mark.rgb,0,mark.opacity)
                }
                for at in row where buffer.chars[at] != "\t" {
                    let base=tokens.indices.contains(at) ? tokens[at].ink(dark:dark,normal:ink):ink
                    let color=range.contains(at) ? selected:base
                    gpu.text(String(buffer.chars[at]),x+advances[at],y+rowHeight/2,size,color,face:fontAt(at))
                    if mode == .rich && buffer.styles[at] & 4 != 0 {gpu.rect(Box(x+advances[at],y+rowHeight-2,advances[at+1]-advances[at],1),color)}
                    if mode == .rich && buffer.styles[at] & 8 != 0 {gpu.rect(Box(x+advances[at],y+rowHeight/2,advances[at+1]-advances[at],1),color)}
                }
                if i==active && focused && buffer.selection.isEmpty && !find {
                    gpu.rect(Box(x+advances[buffer.caret],y,1,rowHeight),mark.opacity<1 ? ink:mark.rgb)
                }
            }
        }
    }
}
