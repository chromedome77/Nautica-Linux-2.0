import PacificNativeKit

extension Editor {
    func search(_ command:String) {
        if drawer.overlay {drawer.visible=false}
        if reading {showReader(false)}
        if webView != nil {webView=nil;trackingText=false}
        if findBar==nil {findBar=FindBar(self)}
        findBar?.perform(command)
    }
    var inputBuffer:TextBuffer {findBar?.field?.buffer ?? buffer}
    func findTool(_ r:Box) {
        let over=windowTool(r,"find","Find",checked:findBar?.shown==true){self.search("Find…")}
        if findBar?.shown==true || over {gpu.rect(r,tint,6,0.14)}
        symbol("search",r.cx,r.cy,16,findBar?.shown==true ? tint:ink)
    }
}

/// Kept by one document. The search fields use ordinary Editor selection, clipboard and undo.
final class FindBar {
    unowned let owner:Editor
    private let query=Editor(),replacement=Editor()
    private var replace=false,matchCase=false,wholeWords=false
    private var origin=0,revision = -1,queryRevision = -1
    private var matches=[Range<Int>]()
    private var report=""
    private var findBox=Box(0,0,0,0),replaceBox=Box(0,0,0,0)
    private(set) var shown=false
    private(set) var field:Editor?
    private var document:TextBuffer {owner.buffer}
    private var empty:Bool {query.buffer.chars.isEmpty}
    private var height:Int {replace ? 106:72}

    init(_ owner:Editor) {
        self.owner=owner
        for view in [query,replacement] {
            view.admits={ [weak view] text in
                guard let b=view?.buffer else {return false}
                guard !text.contains(where:\.isNewline),text.utf8.count<=4096,
                      b.text.utf8.count-b.selected.utf8.count+text.utf8.count<=4096 else {
                    complain("Use a single line of up to 4 KiB.");return false
                }
                return true
            }
        }
    }
    func dismiss() {
        shown=false;field=nil;matches=[];revision = -1;report=""
        owner.reveal=true;dirty()
    }
    func documentFocus() {field=nil;report=""}
    func context(_ x:Int,_ y:Int) {
        guard shown else {return}
        if findBox.has(x,y) {field=query}
        else if replace && replaceBox.has(x,y) {field=replacement}
        else {documentFocus()}
    }
    private func focus(_ next:Editor) {
        field=next
        next.buffer.select(0..<next.buffer.chars.count)
        origin=document.selection.lowerBound
    }
    func perform(_ command:String) {
        let step=command=="Find Next" ? 1:command=="Find Previous" ? -1:0
        let opening = !shown
        shown=true;trackingText=false;report=""
        document.breakGroup()
        if command=="Find and Replace…" {replace=true}
        if step==0 || empty {
            if (opening || field==nil),!document.selection.isEmpty,document.selection.count<=4096 {
                let text=document.selected
                if text.utf8.count<=4096 && !text.contains(where:\.isNewline) {
                    query.buffer=TextBuffer(text);query.revision = -1;queryRevision = -1
                }
            }
            focus(query)
            refresh()
            select(0)
        } else {
            refresh()
            select(step)
        }
        dirty()
    }
    /// First match starting at or after the given document position.
    private func index(_ at:Int)->Int {
        var lo=0,hi=matches.count
        while lo<hi {
            let m=(lo+hi)/2
            if matches[m].lowerBound<at {lo=m+1} else {hi=m}
        }
        return lo
    }
    private var current:Int? {
        let i=index(document.selection.lowerBound)
        return matches.indices.contains(i) && matches[i]==document.selection ? i:nil
    }
    private func select(_ step:Int) {
        guard !matches.isEmpty else {return}
        let i=index(step==0 ? origin:document.selection.lowerBound)
        let next=step<0 ? i-1:step>0 && current != nil ? i+1:i
        let wrapped=next<0 || next==matches.count
        if step != 0 {report=wrapped ? (step<0 ? "Wrapped to end":"Wrapped to start"):""}
        let hit=matches[(next+matches.count)%matches.count]
        document.select(hit)
        if step != 0 {origin=hit.lowerBound}
        owner.reveal=true
    }
    private func refresh() {
        let changed=queryRevision != query.buffer.revision
        guard changed || revision != document.revision else {return}
        if revision != document.revision {origin=document.selection.lowerBound}
        revision=document.revision;queryRevision=query.buffer.revision
        matches=document.hits(query.buffer.text,caseSensitive:matchCase,wholeWords:wholeWords)
        report=""
        if changed {
            if matches.isEmpty {document.move(origin);owner.reveal=true}
            else {select(0)}
        }
    }
    private func substitute(all:Bool) {
        refresh()
        guard !matches.isEmpty else {return}
        if !all && current==nil {origin=document.selection.lowerBound;select(0)}
        guard all || current != nil else {return}
        let targets=all ? matches:[document.selection]
        guard document.replace(targets,with:replacement.buffer.text,rich:owner.mode == .rich) else {
            complain("The replacement would exceed the document limit of 256 KiB.");return
        }
        origin=document.caret;field=nil
        refresh()
        if all {report="Replaced "+String(targets.count)}
        else {select(0)}
        owner.reveal=true;dirty()
    }
    func key(_ key:Int32,_ code:Int32)->Bool {
        guard shown else {return false}
        if key==0xff1b {dismiss();return true}
        guard let field else {return false}
        switch key {
        case 0xff09,0xfe20:
            if field===query {replace=true;focus(replacement)} else {focus(query)}
        case 0xff0d,0xff8d,0xff52,0xff54:
            refresh();select(key==0xff52 || shift_pressed() != 0 ? -1:1)
        default:field.key(key,code);refresh()
        }
        dirty();return true
    }
    func edit(_ label:String)->Bool {
        guard let field,["Undo","Redo","Cut","Copy","Paste","Paste and Match Style","Select All"].contains(label) else {return false}
        field.edit(label);refresh();dirty();return true
    }
    func highlight(_ row:Range<Int>,_ x:Int,_ y:Int) {
        guard shown,!matches.isEmpty,!row.isEmpty else {return}
        var i=max(0,index(row.lowerBound)-1)
        while i<matches.count && matches[i].lowerBound<row.upperBound {
            let part=matches[i].clamped(to:row)
            if !part.isEmpty {
                let left=owner.advances[part.lowerBound],right=owner.advances[part.upperBound]
                gpu.rect(Box(x+left,y,right-left,owner.rowHeight),0xffbf32,3,dark ? 0.32:0.50)
            }
            i+=1
        }
    }
    private func input(_ view:Editor,_ box:Box,_ hint:String,_ count:String="") {
        let search=view===query,active=field===view && editors[page]===owner
        let b=view.buffer,clear=box.child(box.w-26,2,24,24)
        card(box,7,colors.field.rgb,active ? tint:colors.keyline.rgb)
        if active {gpu.outline(box.inset(-1),8,tint,0.38)}
        if search {symbol("search",box.x+16,box.cy,15,active ? tint:muted)}
        let left=search ? 31:10
        var end=b.chars.isEmpty ? box.right-9:clear.x-4
        if !count.isEmpty {
            let width=gpu.measure(count,12)
            gpu.text(count,end-width,box.cy,12,muted)
            end-=width+10
        }
        let clip=box.child(left,5,max(1,end-box.x-left),view.rowHeight)
        view.area=Box(clip.x,clip.y,1<<22,clip.h);view.layout()
        view.area.x-=max(0,view.advances[b.caret]-clip.w+2)
        gpu.clipped(clip) {
            if b.chars.isEmpty {gpu.text(hint,clip.x+2,box.cy,13,muted)}
            view.drawText(focused:active,ink:ink,selected:active ? 0xffffff:ink,mark:Color(tint,active ? 1:0))
        }
        button(box) {
            self.field=view;self.origin=self.document.selection.lowerBound
            view.point(pointerX,clip.cy,drag:false)
            slide={x in view.point(x,clip.cy,drag:true)}
        }
        if !b.chars.isEmpty {
            let over=button(clear){
                self.focus(view);b.delete();self.refresh();dirty()
            }
            gpu.rect(clear.inset(5),muted,7,over ? 1:0.78)
            symbol("close",clear.cx,clear.cy,9,colors.field.rgb)
        }
    }
    func draw(_ body:Box)->Int {
        guard shown else {return 0}
        refresh()
        let bar=body.child(0,0,body.w,height)
        gpu.rect(bar,panel);gpu.rect(bar.child(0,height-1,bar.w,1),stroke)
        let done=bar.child(bar.w-72,9,60,28)
        let arrows=done.offset(-76,0).child(0,0,68,28)
        findBox=bar.child(12,9,arrows.x-bar.x-20,28)
        let count=empty ? "":matches.isEmpty ? "No matches":current.map{"\($0+1) of \(matches.count)"} ?? "\(matches.count) found"
        input(query,findBox,"Find in document",count)
        card(arrows,7,colors.key.rgb,colors.keyline.rgb)
        gpu.rect(Box(arrows.cx,arrows.y+5,1,18),stroke)
        for i in 0...1 {
            let half=arrows.child(i*34,0,34,28)
            if !matches.isEmpty && button(half,{self.select(i==0 ? -1:1);dirty()}) {gpu.rect(half,ink,6,0.07)}
            symbol(i==0 ? "up":"down",half.cx,half.cy,14,matches.isEmpty ? muted:ink)
        }
        smallButton(done,"Done"){self.dismiss()}
        let y=bar.y+54
        func check(_ x:Int,_ label:String,_ on:Bool,_ toggle:@escaping ()->Void) {
            let box=Box(bar.x+x,y-7,14,14)
            if on {gpu.rect(box,tint,4);symbol("check",box.cx,box.cy,12,0xffffff)}
            else {card(box,4,colors.field.rgb,colors.keyline.rgb)}
            gpu.text(label,box.right+6,y,12,ink)
            button(box.child(-3,-5,gpu.measure(label,12)+29,24)){
                toggle();self.queryRevision = -1;self.refresh();dirty()
            }
        }
        check(14,"Match Case",matchCase){self.matchCase.toggle()}
        check(124,"Whole Words",wholeWords){self.wholeWords.toggle()}
        let fold=Box(done.right-84,y-12,84,24)
        let over=button(fold){
            self.replace.toggle()
            self.focus(self.replace && !self.empty ? self.replacement:self.query);dirty()
        }
        if over {gpu.rect(fold,ink,6,0.07)}
        symbol(replace ? "down":"forward",fold.x+10,y,12,ink)
        gpu.text("Replace",fold.x+22,y,12,ink,face:.medium)
        let room=fold.x-bar.x-250
        if room>0 {gpu.text(gpu.fitted(report,room,12),bar.x+244,y,12,muted)}
        if replace {
            let all=bar.child(bar.w-112,69,100,28),one=all.offset(-90,0).child(0,0,82,28)
            replaceBox=bar.child(12,69,one.x-bar.x-20,28)
            input(replacement,replaceBox,"Replace with")
            smallButton(one,"Replace",enabled:!matches.isEmpty,primary:true){self.substitute(all:false)}
            smallButton(all,"Replace All",enabled:!matches.isEmpty){self.substitute(all:true)}
        }
        return height
    }
}
