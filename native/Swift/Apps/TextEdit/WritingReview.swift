import PacificNativeKit

var suggestion:WritingReview?

func writingItems()->[MenuItem] {
    let html=editor.mode == .html,hasText = !editor.buffer.chars.isEmpty
    func item(_ task:String,_ title:String,insert:Bool=false,enabled:Bool=true)->MenuItem {
        MenuItem(title,enabled:enabled && !chatWorking){
            guard isEditor(page),!chatWorking else {return}
            suggestion=WritingReview(editor,task,title,insert)
            overlay="writing"
        }
    }
    if editor.code || (editor.mode == .text && editor.markdown==nil && SourceCode.detected(editor.buffer.chars) != nil) {
        return [item("code","Edit Code with AI…",enabled:hasText),item("explainCode","Ask About Code…",enabled:hasText),.divider,MenuItem("Open Nautica AI"){openPage("assistant")}]
    }
    var items=[MenuItem]()
    if !html {items.append(item("edit",hasText ? "Edit with AI…":"Write with AI…"))}
    if editor.markdown==nil {items.append(item("html","Design HTML…"))}
    if hasText && editor.buffer.selection.isEmpty {
        items.append(html ? item("fragment","Insert HTML at Cursor…",insert:true):item("edit","Write at Cursor…",insert:true))
    }
    if !html {
        items.append(.divider)
        items += writingTools.map{item($0.0,$0.1,enabled:!editor.buffer.selection.isEmpty)}
    }
    return items+[.divider,MenuItem("Open Nautica AI"){openPage("assistant")}]
}

final class WritingReview {
    private let owner:Editor,buffer:TextBuffer,mode:EditorMode,revision:Int,selection:Range<Int>,target:Range<Int>
    private let title,task:String,remainingBytes:Int
    private let prompt=Editor(),source:Editor
    private var result:Editor?,note:Editor?
    private let language:String?
    private var ready:Bool {result != nil || note != nil}
    var error=""
    private var design:Bool {task=="html" || task=="fragment"}
    private var custom:Bool {design || task=="edit" || language != nil}
    private var newPage:Bool {design && mode != .html && (!buffer.chars.isEmpty || !owner.source.isEmpty)}
    private var current:Bool {
        editors[page]===owner && owner.mode==mode && owner.buffer===buffer &&
            buffer.revision==revision && buffer.selection==selection
    }
    private var scope:String {
        if target.isEmpty {return "Request only"}
        return selection.isEmpty ? "Entire document":"Selected text"
    }
    init(_ document:Editor,_ action:String,_ label:String,_ insert:Bool) {
        owner=document;buffer=document.buffer;mode=document.mode
        revision=buffer.revision;selection=buffer.selection
        let whole=0..<buffer.chars.count
        target=selection.isEmpty && !insert ? whole:selection
        task=action=="html" && mode == .html && target != whole ? "fragment":action
        title=label.last=="…" ? String(label.dropLast()):label
        language=(action=="code" || action=="explainCode") ? (document.language ?? SourceCode.detected(buffer.chars) ?? "Code"):nil
        source=Editor(String(buffer.chars[target]))
        if language != nil {source.monoModes.insert(.text);source.highlighting=true}
        remainingBytes=NativeVolume.limit-buffer.text.utf8.count+source.saved.utf8.count
        if mode == .html {source.mode = .html}
        prompt.admits={ [weak self] value in
            guard let self else {return false}
            let b=self.prompt.buffer
            if b.text.utf8.count-b.selected.utf8.count+value.utf8.count<=3500 {return true}
            self.error="Request too long. Use up to 3,500 UTF-8 bytes."
            return false
        }
    }
    func receive(_ text:String,patch:String?) {
        guard current else {error="The document changed. Start a new request.";return}
        if language != nil {
            note=Editor(text.isEmpty ? "Review the proposed changes below.":text)
            guard task=="code",let patch,!patch.isEmpty,patch != source.saved else {return}
            let proposed=Editor(patch)
            proposed.monoModes.insert(.text);proposed.highlighting=true
            let a=source.buffer.chars,b=proposed.buffer.chars
            var start=0,end=0
            while start<min(a.count,b.count) && a[start]==b[start] {start+=1}
            while end<min(a.count,b.count)-start && a[a.count-end-1]==b[b.count-end-1] {end+=1}
            source.buffer.select(start..<(a.count-end));proposed.buffer.select(start..<(b.count-end))
            source.reveal=true
            result=proposed
            return
        }
        result=Editor(text)
        if design {result?.mode = .html}
    }
    private var limitError:String {
        if !current {return "The document changed. Start a new request."}
        if let result {
            if !newPage && result.saved.utf8.count>remainingBytes {
                return "This change would exceed 256 KiB. Copy the suggestion or try a smaller edit."
            }
        } else if source.saved.utf8.count+prompt.buffer.text.utf8.count>3500 {
            return "Request and source exceed 3,500 UTF-8 bytes. Shorten the request or select a smaller passage."
        }
        return ""
    }
    private func generate() {
        guard !chatWorking,!ready,limitError.isEmpty else {return}
        if answererID=="none" {connectAI();return}
        error=sendWriting(source.saved,task:task,instruction:custom ? prompt.buffer.text:nil,
                          language:language,whole:language==nil ? nil:target.count==buffer.chars.count)
    }
    private func apply() {
        guard let result,current,limitError.isEmpty else {return}
        if !newPage && !owner.checkpoint() {
            error="Backup failed. Nothing changed. Check available storage and try again.";return
        }
        if newPage {
            editDocument(in:owner.location,plain:true)
            guard editor !== owner else {return}
        }
        if design {
            editor.changeMode(.html,replacingPage:true)
            guard editor.mode == .html else {error="Couldn’t switch to HTML.";return}
        }
        let destination=editor.buffer
        if !newPage {destination.select(target)}
        destination.breakGroup()
        guard destination.replaceSelection(result.saved) else {
            destination.select(selection);error="Couldn’t insert the suggestion.";return
        }
        destination.breakGroup()
        if language != nil {destination.move(target.lowerBound+result.buffer.selection.lowerBound)}
        editor.findBar?.dismiss();editor.reveal=true
        closeWriting()
    }
    private func preview() {
        guard let result,current,limitError.isEmpty else {return}
        if newPage {previewDesign(result.saved);return}
        var chars=buffer.chars
        chars.replaceSubrange(target,with:result.buffer.chars)
        previewDesign(String(chars))
    }
    func key(_ key:Int32,_ code:Int32,command:Bool=false) {
        defer {dirty()}
        if key==0xff1b {closeWriting();return}
        guard !chatWorking else {return}
        if command && key==99,let copy=result ?? note {pasteboard=copy.saved;return}
        if key==0xff0d && shift_pressed()==0 && !ready {
            if answererOnline {error="Choose Send Online to confirm sharing with "+answererName+"."} else {generate()}
            return
        }
        guard custom,!ready else {
            if key==0xff52 || key==0xff54 {scroll(key==0xff52 ? -1:1)}
            if key==0xff55 || key==0xff56 {scroll((key==0xff55 ? -1:1)*source.visible)}
            return
        }
        error=""
        if command {
            switch key {
            case 97:prompt.edit("Select All")
            case 99:prompt.edit("Copy")
            case 118:prompt.edit("Paste")
            case 120:prompt.edit("Cut")
            case 121,122:prompt.edit(key==121 || shift_pressed() != 0 ? "Redo":"Undo")
            default:break
            }
        } else {prompt.key(key,code)}
    }
    func scroll(_ step:Int) {
        let view:Editor
        if let note,note.area.has(pointerX,pointerY) || result==nil {view=note}
        else if custom && note==nil && prompt.area.has(pointerX,pointerY) {view=prompt}
        else if let result,!source.area.has(pointerX,pointerY) {view=result}
        else {view=source}
        view.offset=max(0,min(view.rows.count-view.visible,view.offset+step))
    }
    private func panel(_ view:Editor,_ box:Box,_ label:String,editable:Bool=false) {
        gpu.text(label,box.x+2,box.y-15,13,ink,face:.semibold)
        card(box,8,colors.pane.rgb,editable ? tint:stroke)
        view.area=box.child(12,9,box.w-26,box.h-16)
        view.drawText(focused:editable,ink:ink,selected:0xffffff,mark:Color(tint))
        if editable {
            button(box){
                view.point(pointerX,pointerY,drag:false)
                slide={x in view.point(x,pointerY,drag:true)}
            }
            if view.buffer.chars.isEmpty {
                let hint=task=="explainCode" ? "Ask a question about this code…":language != nil ? "Describe the change to make…":design ? "Describe a layout, colors and content, or changes to the current design…":
                    target.isEmpty ? "What would you like to write?":"Describe your edit, such as making the opening warmer and more concise…"
                gpu.text(hint,view.area.x+2,view.area.y+8,13,muted,limit:view.area.w-4)
            }
        }
        scrollIndicator(box.inset(3),view.offset*view.rowHeight,(view.rows.count-view.visible)*view.rowHeight,inside:true){
            view.offset=$0/view.rowHeight
        }
    }
    func draw() {
        let w=min(800,width-24),h=min(custom ? 492:420,height-52)
        button(full){};gpu.rect(full,0,0,0.16)
        let b=movableSheet(Box((width-w)/2,(height-h)/2,w,h),53),x=b.x+20,y=b.bottom-44
        gpu.icon("assistant",x+14,b.y+30,29)
        gpu.text(title,x+38,b.y+30,16,ink,true)
        let busy=chatWorking,ready=self.ready,setup=answererID=="none"
        smallButton(Box(b.right-178,b.y+16,158,28),answererName+"   ›",enabled:!busy && !ready){connectAI()}
        var top=b.y+85
        if custom {
            let height=h<390 ? 51:68
            if let note,result != nil {panel(note,Box(x,top,w-40,height),"Explanation")}
            else {panel(prompt,Box(x,top,w-40,height),design ? "Design request":"Request",editable:!ready && !busy)}
            top+=height+38
        }
        let area=Box(x,top,w-40,b.bottom-top-83)
        let split = !target.isEmpty && ready
        if !target.isEmpty {panel(source,area.child(0,0,split ? (area.w-12)/2:area.w,area.h),scope)}
        if let response=result ?? note {
            let start=split ? (area.w+12)/2:0
            let label=language != nil ? (result==nil ? "Reply · read only":"Proposed code"):design ? "Proposed HTML":"Suggestion"
            panel(response,area.child(start,0,area.w-start,area.h),label)
            smallButton(Box(x,y,122,28),custom ? "Edit Request":"Try Again"){self.result=nil;self.note=nil;self.source.buffer.move(0);self.source.reveal=true;self.error=""}
            smallButton(Box(x+131,y,68,28),"Copy"){pasteboard=response.saved}
            if design {smallButton(Box(x+208,y,105,28),"Preview",enabled:limitError.isEmpty){self.preview()}}
        } else if target.isEmpty {
            let hint=design ? "You can preview the design offline before applying it.":"You can review the draft before inserting it."
            gpu.text(hint,area.cx,area.cy,13,muted,center:true,limit:area.w)
        }
        let limit=limitError,provider=answererID
        let problem=limit.isEmpty ? error:limit
        let info:String
        if !problem.isEmpty {info=problem}
        else if task=="explainCode" && ready {info="Read-only review. Your document is unchanged."}
        else if ready && result==nil {info="No code edits to commit. Your document is unchanged."}
        else if ready {info=newPage ? "Create an unsaved HTML document and keep the original unchanged.":"Commit backs up this version and applies the edit. Save writes to disk."}
        else if busy {info="Waiting for "+answererName+"…"}
        else if setup {info="Choose a provider to get started."}
        else {
            let shared=target.isEmpty ? scope:scope+(custom ? " and request":"")
            info=shared+" to "+answererName+(answererOnline ? " (online).":" (local).")
        }
        gpu.text(gpu.fitted(info,w-40,12),x,y-20,12,problem.isEmpty ? muted:ink)
        if ready && result==nil {
            smallButton(Box(b.right-118,y,98,28),"Done",primary:true,closeWriting)
            return
        }
        smallButton(Box(b.right-258,y,88,28),"Cancel",closeWriting)
        let applyLabel=newPage ? "Create HTML":"Commit Changes"
        let requestLabel=setup ? "Set Up AI…":answererOnline ? "Send Online":"Generate"
        let enabled = !busy && limit.isEmpty && (ready || setup || !custom || prompt.buffer.chars.contains{!$0.isWhitespace})
        smallButton(Box(b.right-160,y,140,28),ready ? applyLabel:requestLabel,enabled:enabled,primary:true){
            if ready {self.apply()} else if provider==answererID {self.generate()}
        }
    }
}
