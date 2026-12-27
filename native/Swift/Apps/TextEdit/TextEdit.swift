import PacificNativeKit
import Glibc

var editors=[String:Editor]()
var editor=Editor()
private var nextDocument=0
func isEditor(_ id:String)->Bool {editors[id] != nil}
var frontEditor:String? {stack.last(where:isEditor) ?? stashed.last(where:isEditor)}
func exitAfterSaving(_ end:@escaping ()->Void) {
    stopFiles()
    if cameraBusy() {_=closeCamera();return}
    if let key=editors.first(where:{$0.value.modified})?.key {
        openPage(key)
        whenSaved(key) {closePage(key);exitAfterSaving(end)}
    } else {end()}
}
var trackingText=false
/// Asks as TextEdit does: a new document can get its name right in the question.
func whenSaved(_ id:String,_ next:@escaping ()->Void) {
    guard let document=editors[id],document.modified else {next();return}
    func drop() {document.markSaved(document.serialized);next()}
    if document.path.isEmpty {saveEditor(closing:drop,then:next);return}
    ask("Do you want to save the changes made to the document “"+gpu.fitted(document.title,200,13,face:.bold)+"”?",
        "Your changes will be lost if you don’t save them.",over:id,["Save","Don’t Save","Cancel"]) {answer,_ in
        if answer==0 {saveEditor(then:next)} else if answer==1 {drop()}
    }
}
func openEditorPanel() {
    FinderSheet.present(format:"Text Documents",accepts:NativeVolume.document){path,_ in
        if OtherPlace.has(path) {fetchOther("other:"+path,open:true)} else {editDocument("local:"+path)}
        return nil
    }
}
func saveEditor(as copy:Bool=false,closing drop:(()->Void)?=nil,then next:@escaping ()->Void={}) {
    let body=editor.serialized
    guard body.utf8.count<=NativeVolume.limit else {complain("Formatted text exceeds 256 KiB. Shorten it or save as Text.");return}
    let html=editor.mode != .text
    if !copy,isOtherFile(editor.source),!editor.copyOnly,html==htmlName(editor.source) {
        let document=editor,revision=document.buffer.revision,count=document.buffer.chars.count
        saveOther(document.source,old:document.saved,new:body) {problem in
            if let problem=problem {
                complain(problem+" Save a copy.")
                if editor===document {saveEditor(as:true,then:next)}
                return
            }
            if document.buffer.revision==revision {document.markSaved(body);next()}
            else {document.restoreSaved(body,count:count)}       // more was written meanwhile, so it stays open
        }
        return
    }
    if !copy && !editor.path.isEmpty && html==htmlName(editor.path) {
        if volume.save(body,at:editor.path,previous:editor.saved) {
            editor.markSaved(body)
            refreshNativeFiles()
            next()
            return
        }
        complain("Save failed or the original changed. Save a copy.")
    }
    let folder=editor.location
    let ext=html ? ".html":".txt"
    var name=editor.title
    if NativeVolume.document(name),htmlName(name) != html,let split=name.lastIndex(of:".") {name=String(name[..<split])}
    if !NativeVolume.document(name) {name+=ext}
    if drop==nil {
        let document=editor
        FinderSheet.present(in:folder,name:name,format:html ? "HTML Document":"Text Document",ending:ext,accepts:NativeVolume.document){target,previous in
            let file=NativeVolume.name(target)
            guard htmlName(file)==html else {return html ? "Choose an HTML filename.":"Choose a text filename."}
            guard volume.save(body,at:target,previous:previous) else {return "Can’t save here. Check the folder or try a different name."}
            document.path=target;document.source="local:"+target;document.location=NativeVolume.parent(target);document.title=file
            document.markSaved(body)
            refreshNativeFiles();next()
            return nil
        }
        return
    }
    showPrompt("Do you want to keep this new document “"+gpu.fitted(editor.title,150,13,face:.bold)+"”?",
               "You can choose to save your changes in "+folder+", or delete this document immediately. You can’t undo this action.",
               "Save",name,label:"Save As:",extra:drop.map{("Delete",$0)}){ raw in
        let file=NativeVolume.document(raw) ? raw:raw+ext
        guard htmlName(file)==html else {return html ? "Save as HTML or switch to Text first.":"Switch to HTML first or choose a text filename."}
        guard NativeVolume.valid(raw),NativeVolume.valid(file) else {return "Choose a valid document name."}
        let path=folder+"/"+file
        guard volume.save(body,at:path) else {return "Can’t save here. Check the folder or try a different name."}
        editor.path=path;editor.title=file;editor.markSaved(body)
        refreshNativeFiles()
        next()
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
    var rich=false
    document.location=location
    document.source=key
    if !key.isEmpty {
        document.title=itemTitle(key)
        document.mode=htmlName(document.title) ? .html:.text
        // A formatted document of TextEdit itself opens as one. Any other HTML shows its source.
        if document.mode == .html,!body.isEmpty,let doc=RichText.decode(body),doc.styles.contains(where:{$0 != 0}),RichText.encode(doc)==body {rich=true}
        document.highlighting=NativeVolume.document(document.title) && !document.title.lowercased().hasSuffix(".txt")
        if key.hasPrefix("local:") && !key.hasPrefix("local:Trash/") && !NativeVolume.previewOnly(key) {
            document.path=String(key.dropFirst(6))
            document.location=NativeVolume.parent(document.path)
        }
    } else if editors.values.contains(where:{$0.title=="Untitled"}) {
        var index=2
        while editors.values.contains(where:{$0.title=="Untitled "+String(index)}) {index+=1}
        document.title="Untitled "+String(index)
    }
    if rich {document.changeMode(.rich)}
    _=showEditor(document)
}
func showEditor(_ document:Editor)->String {
    nextDocument+=1
    let id="textedit-"+String(nextDocument)
    editors[id]=document
    openPage(id)
    return id
}

final class Editor {
    var webView:WebView?
    var buffer:TextBuffer
    var mode=EditorMode.text,tokens=[SyntaxToken]()
    var syntaxModes:Set<EditorMode>=[.html],monoModes:Set<EditorMode>=[.html]
    var highlighting:Bool {
        get {syntaxModes.contains(mode)}
        set {if newValue {syntaxModes.insert(mode)} else {syntaxModes.remove(mode)}}
    }
    var viewSizes=[EditorMode:Int]()
    var rendered:TextBuffer?,sourceBuffer:TextBuffer?,renderRevision = -1,htmlRevision = -1
    var serialized:String {
        if mode != .rich {return buffer.text}
        if let source=sourceBuffer,renderRevision==buffer.revision {return source.text}
        return RichText.encode(buffer)
    }
    var source="",path="",location="Documents",saved:String
    var markdown:MarkdownReader?
    var title="Untitled" {
        didSet {
            if !Markdown.matches(title) {markdown=nil}
            else if markdown==nil {markdown=MarkdownReader();find=false}
        }
    }
    var reading:Bool {mode == .text && markdown?.reading==true}
    func showReader(_ read:Bool) {
        guard mode == .text,let markdown else {return}
        markdown.reading=read;find=false;trackingText=false
        buffer.breakGroup();dirty()
    }
    /// Its original can't be written, so Save makes a new document.
    var copyOnly:Bool {path.isEmpty && !source.isEmpty && (NativeVolume.previewOnly(source) || !(isOtherFile(source) && otherMode=="write"))}
    var size=13,offset=0,find=false,term="",findIndex=0
    var hits=[Range<Int>]()
    var rows=[Range<Int>](),advances=[Int]()
    var area=Box(0,0,0,0),revision = -1,lastWidth=0
    var reveal=true,lastDown=0.0
    var admits:((String)->Bool)?
    var lettering:((Int)->(face:Typeface,points:Int,color:Int?))?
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
    func restoreSaved(_ text:String,count:Int?=nil) {saved=text;if let n=count {savedCount=n};checkedRevision = -1}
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
            let style=lettering?(i),simple=mode != .rich && style==nil
            let next=(simple ? widths[char]:nil) ?? gpu.measure(char=="\t" ? "    ":String(char),style?.points ?? size,face:style?.face ?? fontAt(i))
            if simple {widths[char]=next}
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
    func insert(_ text:String,_ styles:[UInt8]?=nil) {
        if let admits=admits,!admits(text) {return}
        if !buffer.insert(text,styles:styles) {complain("TextEdit supports documents up to 256 KiB.")}
    }
    func edit(_ label:String) {
        if let webView {webView.edit(label);return}
        if reading {
            switch label {
            case "Find…","Select All":showReader(false)
            case "Larger","Smaller","Actual Size":markdown?.zoom(label);return
            default:return
            }
        }
        switch label {
        case "Undo":buffer.undo()
        case "Redo":buffer.redo()
        case "Select All":buffer.select(0..<buffer.chars.count)
        case "Cut","Copy":
            if !buffer.selection.isEmpty {
                let marks=mode == .rich ? Array(buffer.styles[buffer.selection]):[]
                Pasteboard.general.writeObjects([PasteboardItem(text:buffer.selected,styles:marks)])
                if label=="Cut" {buffer.delete()}
            }
        case "Paste","Paste and Match Style":
            let text=pasteboard,board=Pasteboard.general
            guard !text.isEmpty else {return}
            if mode == .rich,label=="Paste",typedText==nil,board.types.contains(.marks) {
                let document=buffer,revision=buffer.revision,selection=buffer.selection,version=board.changeCount
                board.loadStyles(for:text){[weak self] marks in
                    guard let self,isText(page),editor===self,self.mode == .rich,self.buffer===document,document.revision==revision,
                          document.selection==selection,board.changeCount==version else {return}
                    self.insert(text,marks)
                    self.reveal=true;dirty()
                }
            } else {insert(text)}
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
        if let webView {webView.key(key);return}
        if reading {markdown?.key(key);return}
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
        let header=b.child(0,0,b.w,Metric.titleHeight)
        gpu.paint(b,colors.pane,Metric.windowRadius)
        gpu.clipped(header){gpu.paint(b,colors.bar,Metric.windowRadius)}
        gpu.rect(header.child(0,header.h-1,b.w,1),stroke)
        let label=title+(copyOnly ? " — Copy":"")+(modified ? " — Edited":"")
        gpu.text(gpu.fitted(label,b.w-140,13,face:.semibold),header.cx,header.cy,13,ink,true,center:true)
        let main=DesktopLayout.editorBody(b)
        drawFormatBar(main.child(0,0,b.w,37))
        let body=main.child(0,37,b.w,main.h-37)
        if let webView {webView.draw(body);return}
        if reading,let markdown {
            markdown.draw(body,buffer.revision){buffer.text}
            return
        }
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
        button(area){[self] in if lift(page) {return};trackingText=true;self.find=false;self.point(pointerX,pointerY,drag:false)}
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
                    let style=lettering?(at)
                    let base=style?.color ?? (tokens.indices.contains(at) ? tokens[at].ink(dark:dark,normal:ink):ink)
                    let color=range.contains(at) ? selected:base
                    gpu.text(String(buffer.chars[at]),x+advances[at],y+rowHeight/2,style?.points ?? size,color,face:style?.face ?? fontAt(at))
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
