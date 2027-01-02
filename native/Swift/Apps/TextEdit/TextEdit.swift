import PacificNativeKit
import Glibc

var editors=[String:Editor]()
var editor=Editor()
var trackingText=false
private var nextDocument=0
func isEditor(_ id:String)->Bool {editors[id] != nil}
var frontEditor:String? {stack.last(where:isEditor) ?? stashed.last(where:isEditor)}
func exitAfterSaving(_ end:@escaping ()->Void) {
    stopFiles()
    if cameraBusy() {_=closeCamera();return}
    if keepDrafts(now:true) {end()}
}
func openEditorPanel() {
    FinderSheet.present(format:"Text Documents",accepts:NativeVolume.document){path,_ in
        if OtherPlace.has(path) {fetchOther("other:"+path,open:true)} else {editDocument("local:"+path)}
        return nil
    }
}
func saveEditor(as copy:Bool=false) {
    let body=editor.serialized
    guard body.utf8.count<=NativeVolume.limit else {complain("Formatted text exceeds 256 KiB. Shorten it or save as Text.");return}
    let html=editor.mode != .text
    if !copy,isOtherFile(editor.source),!editor.copyOnly,html==htmlName(editor.source) {
        let document=editor,revision=document.buffer.revision,count=document.buffer.chars.count
        saveOther(document.source,old:document.saved,new:body) {problem in
            if let problem=problem {
                complain(problem+" Save a copy.")
                if editor===document {saveEditor(as:true)}
                return
            }
            if document.buffer.revision==revision {document.markSaved(body)}
            else {document.restoreSaved(body,count:count)}       // more was written meanwhile, so it stays open
        }
        return
    }
    if !copy && !editor.path.isEmpty && html==htmlName(editor.path) {
        if volume.save(body,at:editor.path,previous:editor.saved) {
            editor.markSaved(body)
            refreshNativeFiles()
            return
        }
        let locked=volume.permissions(editor.path).map{$0.bits & 0o200==0}==true
        complain(locked ? "This file is read only. Save a copy, or change it in Get Info.":"Save failed or the original changed. Save a copy.")
    }
    let folder=editor.location
    let md = !html && editor.markdown != nil && !editor.code
    let ext=html ? ".html":md ? ".md":".txt"
    var name=editor.title
    if NativeVolume.document(name),htmlName(name) != html,let split=name.lastIndex(of:".") {name=String(name[..<split])}
    if !NativeVolume.document(name) {name+=ext}
    let document=editor
    FinderSheet.present(in:folder,name:name,format:html ? "HTML Document":md ? "Markdown":"Text Document",ending:ext,accountSave:true,accepts:NativeVolume.document){target,previous in
        let file=NativeVolume.name(target)
        guard htmlName(file)==html else {return html ? "Choose an HTML filename.":"Choose a text filename."}
        if OtherPlace.has(target) {
            let key="other:"+target,revision=document.buffer.revision,count=document.buffer.chars.count
            saveOther(key,old:"",new:body,create:true){problem in
                if let problem {complain(problem);return}
                document.carryBackup(to:key,title:file)
                document.path="";document.source=key;document.location=NativeVolume.parent(target);document.title=file
                if document.buffer.revision==revision {document.markSaved(body)}
                else {document.restoreSaved(body,count:count)}
            }
            return nil
        }
        guard volume.save(body,at:target,previous:previous) else {return "Can’t save here. Check the folder or try a different name."}
        document.carryBackup(to:"local:"+target,title:file)
        document.path=target;document.source="local:"+target;document.location=NativeVolume.parent(target);document.title=file
        document.markSaved(body)
        refreshNativeFiles()
        return nil
    }
}

func editDocument(_ key:String="",in location:String="Documents",plain:Bool=false) {
    if key.isEmpty,OtherPlace.has(location),!otherWritable(location) {complain("This folder is read only.");return}
    if !key.isEmpty,let existing=editors.first(where:{$0.value.source==key})?.key {
        openPage(existing);return
    }
    if resumeFileDraft(key) {return}
    let body:String
    if key.isEmpty {body=""}
    else if let contents=documentText(key) {body=contents}
    else {complain("This text document is unavailable.");return}
    if !key.isEmpty,let id=frontEditor,let unused=editors[id],
       unused.source.isEmpty && !unused.modified && !unused.buffer.canRedo {closePage(id)}
    if editors.count>=16 {complain("Close an Editor window before opening another.");return}
    let document=Editor(body)
    var rich=false
    document.location=location=="home" ? "Documents":location
    document.source=key
    if !key.isEmpty {
        document.title=itemTitle(key)
        if isOtherFile(key) {document.location=NativeVolume.parent(String(key.dropFirst(6)))}
        document.mode=htmlName(document.title) ? .html:.text
        // Preserve editable rich text. Other HTML files start in the offline renderer.
        if document.mode == .html,!body.isEmpty,let doc=RichText.decode(body),doc.styles.contains(where:{$0 != 0}),RichText.encode(doc)==body {rich=true}
        document.configureDocumentText()
        if key.hasPrefix("local:") && !key.hasPrefix("local:Trash/") && !NativeVolume.previewOnly(key) {
            document.path=String(key.dropFirst(6))
            document.location=NativeVolume.parent(document.path)
        }
    } else {
        if plain {document.title=unusedDraftTitle()} else {document.newMarkdown()}
        document.drawer.visible=editors.isEmpty && !draftRows.isEmpty
    }
    if rich {document.changeMode(.rich)}
    else if document.mode == .html {document.webView=WebView(document.buffer)}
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
        if let source=sourceBuffer {
            let html=source.text
            if renderRevision==buffer.revision {return html}
            if let page=EditorPage(html) {return page.encode(buffer)}
        }
        return RichText.encode(buffer)
    }
    var hasDraftBackup=false
    var sourceLanguage:String?,starts=[0],lineRevision = -1
    var source="",path="",location="Documents",saved:String
    var markdown:MarkdownReader?
    var previewArea:Box?
    func newMarkdown() {
        title=unusedDraftTitle()+".md"
        markdown?.reading=false
    }
    func markdownCopy() {
        guard editors.count<16 else {complain("Close an Editor window before opening another.");return}
        let copy=Editor()
        copy.newMarkdown()
        guard copy.buffer.insert(buffer.text) else {complain("Markdown exceeds 256 KiB.");return}
        _=showEditor(copy)
    }
    private var plainFile=false
    var title="Untitled" {
        didSet {
            plainFile=title.lowercased().hasSuffix(".txt")
            configureSource()
            if !Markdown.matches(title) {markdown=nil}
            else if markdown==nil {markdown=MarkdownReader();findBar?.dismiss()}
        }
    }
    // Apply file defaults only on open or recovery. Saving must preserve a manual Mono choice.
    func configureDocumentText() {
        if plainFile {monoModes.insert(.text)}
        highlighting=code || NativeVolume.document(title) && !plainFile
    }
    var reading:Bool {mode == .text && markdown?.reading==true}
    func showReader(_ read:Bool) {
        guard mode == .text,let markdown else {return}
        markdown.reading=read;findBar?.dismiss();trackingText=false
        buffer.breakGroup();dirty()
    }
    /// Its original can't be written, so Save makes a new document.
    var copyOnly:Bool {path.isEmpty && !source.isEmpty && (NativeVolume.previewOnly(source) || !(isOtherFile(source) && otherMode=="write"))}
    var size=13,offset=0
    var findBar:FindBar?
    let draft=DraftState(),drawer=DraftDrawer()
    var rows=[Range<Int>](),advances=[Int]()
    var area=Box(0,0,0,0),revision = -1,lastWidth=0
    var reveal=true,lastDown=0.0
    var admits:((String)->Bool)?
    var lettering:((Int)->(face:Typeface,points:Int,color:Int?))?
    var rowHeight:Int {size+(plainFile && mode == .text ? 6:4)}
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
        if !path.isEmpty {source="local:"+path;title=NativeVolume.name(path)}
        buffer.breakGroup()
        if draft.number != nil,editors.values.contains(where:{$0===self}) {draft.save(self,closing:true)}
    }
    /// The document has been changed since this was saved.
    func restoreSaved(_ text:String,count:Int?=nil) {saved=text;if let n=count {savedCount=n};checkedRevision = -1}
    init(_ body:String="") {buffer=TextBuffer(body);saved=body;savedCount=buffer.chars.count}
    func line(at pos:Int)->Int {
        var l=0,h=rows.count
        while l<h {
            let m=(l+h)/2
            if rows[m].lowerBound<=pos {l=m+1} else {h=m}
        }
        return max(0,l-1)
    }
    private var typography=InterfaceFont()
    func layout() {
        if typography != gpu.typography {revision = -1;typography=gpu.typography}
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
        tokens=highlighting && mode != .rich ? SyntaxToken.scan(buffer.chars,html:mode == .html,language:language):[]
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
        if !buffer.insert(text,styles:styles) {complain("Editor supports documents up to 256 KiB.")}
    }
    func edit(_ label:String) {
        if label=="Show Drafts" || label=="Hide Drafts" {drawer.toggle();return}
        if ["Find…","Find in Code…","Find and Replace…","Find Next","Find Previous"].contains(label) {search(label);return}
        if findBar?.edit(label)==true {return}
        if let webView {webView.edit(label);return}
        if reading {
            switch label {
            case "Select All":showReader(false)
            case "Larger","Smaller","Actual Size":markdown?.zoom(label);return
            default:return
            }
        }
        switch label {
        case "Undo":buffer.undo()
        case "Redo":buffer.redo()
        case "Select All":buffer.select(0..<buffer.chars.count);reveal=false;dirty();return
        case "Cut","Copy":
            if !buffer.selection.isEmpty {
                let marks=mode == .rich ? Array(buffer.styles[buffer.selection]):[]
                Pasteboard.general.writeObjects([PasteboardItem(text:buffer.selected,styles:marks)])
                if label=="Cut" {buffer.delete()} else {return}
            }
        case "Paste","Paste and Match Style":
            let text=pasteboard,board=Pasteboard.general
            guard !text.isEmpty else {return}
            if mode == .rich,label=="Paste",typedText==nil,board.types.contains(.marks) {
                let document=buffer,revision=buffer.revision,selection=buffer.selection,version=board.changeCount
                board.loadStyles(for:text){[weak self] marks in
                    guard let self,isText(page),editor===self,self.mode == .rich,self.buffer===document,document.revision==revision,
                          self.findBar?.field==nil,document.selection==selection,board.changeCount==version else {return}
                    self.insert(text,marks)
                    self.reveal=true;dirty()
                }
            } else {insert(text)}
        case "Larger","Smaller","Actual Size":
            size=label=="Actual Size" ? 13:max(8,min(36,size+(label=="Larger" ? 1:-1)))
            revision = -1
        default:return
        }
        reveal=true;dirty()
    }
    func key(_ key:Int32,_ code:Int32) {
        if drawer.visible && key==0xff1b && findBar?.shown != true {drawer.toggle();return}
        if let webView {webView.key(key);return}
        if reading {markdown?.key(key);return}
        defer {reveal=true;dirty()}
        let extending=shift_pressed() != 0
        if findBar?.key(key,code)==true {return}
        layout()
        let row=line(at:buffer.caret),mods=terminal_modifiers()
        let command=mods&8 != 0,option=mods&2 != 0
        func edge(_ left:Bool)->Int? {
            if command {return left ? rows[row].lowerBound:rows[row].upperBound}
            return option ? buffer.wordEdge(backward:left):nil
        }
        switch key {
        case 0xff1b:buffer.move(buffer.caret)
        case 0xff08:buffer.delete(to:edge(true))
        case 0xffff:buffer.delete(false,to:edge(false))
        case 0xff0d,0xff8d:insert(language.map{buffer.newline($0)} ?? "\n")
        case 0xff09 where self.code,0xfe20 where self.code:
            if extending || key==0xfe20 {lines(.outdent)}
            else if !buffer.selection.isEmpty {lines(.indent)}
            else {insert("    ")}
        case 0xff09:insert("\t")
        case 0xff50,0xff57:buffer.move(key==0xff50 ? rows[row].lowerBound:rows[row].upperBound,extend:extending)
        case 0xff51,0xff53:
            let left=key==0xff51
            if let at=edge(left) {buffer.move(at,extend:extending);return}
            let to = !extending && !buffer.selection.isEmpty ? (left ? buffer.selection.lowerBound:buffer.selection.upperBound):buffer.caret+(left ? -1:1)
            buffer.move(to,extend:extending)
        case 0xff52,0xff54,0xff55,0xff56:
            if command {buffer.move(key==0xff52 ? 0:buffer.chars.count,extend:extending);return}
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
        let label=title+(copyOnly ? " — Copy":"")+(modified ? " — "+draft.status(self):"")
        gpu.text(gpu.fitted(label,b.w-274,13,face:.semibold),header.cx,header.cy,13,ink,true,center:true)
        if !compactFrames {
            drawer.tool(header.child(70,4,64,header.h-8))
            findTool(header.child(header.w-43,4,31,header.h-8))
        }
        let contents=DesktopLayout.editorBody(b)
        let main=drawer.prepare(contents)
        defer {if drawer.visible {drawer.draw(contents,self)}}
        drawFormatBar(main.child(0,0,main.w,37))
        var body=main.child(0,37,main.w,main.h-37)
        previewArea=nil
        if let webView {webView.draw(body);return}
        if reading,let markdown {
            markdown.draw(body,buffer.revision){buffer.text}
            return
        }
        if let markdown,mode == .text,!code,!buffer.chars.isEmpty {
            let side=body.w>=580
            let split=side ? body.w/2:body.h/2
            let preview=side ? body.child(split,0,body.w-split,body.h):body.child(0,split,body.w,body.h-split)
            body=side ? body.child(0,0,split-1,body.h):body.child(0,0,body.w,split-1)
            previewArea=preview
            gpu.rect(side ? Box(body.right,body.y,1,body.h):Box(body.x,body.bottom,body.w,1),stroke)
            markdown.draw(preview,buffer.revision,followEnd:reveal && buffer.caret==buffer.chars.count){buffer.text}
        }
        let top=(findBar?.draw(body) ?? 0)+12
        if code {sourceMargin(body,top)} else {area=body.child(16,top,body.w-32,body.h-top-12)}
        button(area){[self] in findBar?.documentFocus();if lift(page) {return};trackingText=true;self.point(pointerX,pointerY,drag:false)}
        drawText(focused:editors[page]===self,ink:ink,selected:0xffffff,mark:Color(tint))
        if rows.count>visible {
            let h=max(28,area.h*visible/rows.count)
            let y=area.y+offset*(area.h-h)/(rows.count-visible)
            gpu.rect(Box(body.right-10,y,6,h),muted,3,0.5)
        }
    }
    /// The visible lines, selection and cursor in the area. Editor and Stickies share it.
    func drawText(focused:Bool,ink:Int,selected:Int,mark:Color) {
        layout()
        let active=line(at:buffer.caret)
        if reveal {
            offset=max(0,min(offset,active))
            offset=max(offset,active-visible+1)
            reveal=false
        }
        offset=min(offset,max(0,rows.count-visible))
        if code && !starts.isEmpty {drawNumbers()}
        gpu.clipped(area){
            for i in offset..<min(rows.count,offset+visible+1) {
                let row=rows[i],y=area.y+(i-offset)*rowHeight
                let x=area.x-advances[row.lowerBound]
                findBar?.highlight(row,x,y)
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
                if i==active && focused && buffer.selection.isEmpty && findBar?.field==nil {
                    gpu.rect(Box(x+advances[buffer.caret],y,1,rowHeight),mark.opacity<1 ? ink:mark.rgb)
                }
            }
        }
    }
}
