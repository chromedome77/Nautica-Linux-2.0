import PacificNativeKit

extension Editor {
    var language:String? {mode == .text ? sourceLanguage:nil}
    var code:Bool {language != nil}
    func configureSource() {
        let next=SourceCode.language(source) ?? SourceCode.language(title)
        if next != sourceLanguage {
            sourceLanguage=next
            if code {highlighting=true;monoModes.insert(.text)}
            revision = -1;reveal=true
        }
    }
    func codeMode(_ enabled:Bool) {
        sourceLanguage=enabled ? SourceCode.detected(buffer.chars) ?? "Code":nil
        highlighting=enabled
        if enabled {monoModes.insert(.text)} else {monoModes.remove(.text)}
        revision = -1;reveal=true;dirty()
    }
    func goToLine() {
        let lines=buffer.lineStarts()
        showPrompt("Go to Line","Enter a line from 1 to "+String(lines.count)+".","Go","",label:"Line"){[weak self] value in
            guard let self,let n=Int(value),n>0,n<=lines.count else {return "Enter a valid line number."}
            self.findBar?.documentFocus()
            self.buffer.move(lines[n-1]);self.reveal=true;return nil
        }
    }
    func comment() {
        guard let language,let token=SourceCode.comment(language),findBar?.field==nil else {return}
        if !buffer.toggleComment(token) {complain("The change would exceed 256 KiB.")}
        reveal=true;dirty()
    }
    func codeCommands()->[MenuItem] {
        var items=[MenuItem("Go to Line…","⌘L"){self.goToLine()},
                   MenuItem("Toggle Line Comment","⌘/",enabled:SourceCode.comment(language ?? "") != nil && findBar?.field==nil){self.comment()},
                   MenuItem("Indent","Tab"){self.lines(.indent)},MenuItem("Outdent","⇧Tab"){self.lines(.outdent)},
                   .divider,MenuItem("Syntax Highlighting",checked:highlighting){self.syntax()}]
        if SourceCode.language(source)==nil && SourceCode.language(title)==nil {
            items += [MenuItem("Code Mode",checked:true){self.codeMode(false)}]
        }
        return items
    }
    func codeBar(_ b:Box,_ language:String) {
        let menu=b.child(10,5,106,26)
        let over=windowTool(menu,"code.options","Code Options"){popup("editorOptions",menu.x,menu.bottom)}
        if over {gpu.rect(menu,ink,5,0.07)}
        gpu.text(language,menu.x+6,b.cy,13,ink,face:.semibold)
        symbol("down",menu.right-12,b.cy,11,muted)
        let tools=b.child(b.w-127,5,115,26)
        var x=menu.right+6
        let end=selectionTools(from:x,before:tools)
        func action(_ name:String,_ label:String,_ w:Int,_ run:@escaping ()->Void) {
            guard x+w<end-8 else {return}
            let r=Box(x,b.y+6,w,24)
            if windowTool(r,"code."+name,name,run) {gpu.rect(r,ink,5,0.07)}
            gpu.text(label,r.cx,r.cy,12,ink,center:true,face:.medium)
            x+=w
        }
        action("Outdent","⇤",31){self.lines(.outdent)}
        action("Indent","⇥",31){self.lines(.indent)}
        if SourceCode.comment(language) != nil {action("Toggle Line Comment","Comment",76){self.comment()}}
        action("Go to Line","Go to Line",79){self.goToLine()}
        if x+90<end {
            gpu.rect(Box(x+3,b.cy-8,1,16),stroke);x+=8
            action("Smaller","−",24){self.edit("Smaller")}
            action("Actual Size",String(size),26){self.edit("Actual Size")}
            action("Larger","+",24){self.edit("Larger")}
        }
        let hover=windowTool(tools,"writing","Edit Code with AI"){popup("writingTools",tools.right-224,tools.bottom+2)}
        gpu.rect(tools,colors.accent("blue"),7)
        if hover {gpu.rect(tools,0xffffff,7,0.12)}
        gpu.text("Code Tools",tools.cx-6,b.cy,12,0xffffff,center:true,face:.semibold)
        symbol("down",tools.right-14,b.cy,11,0xffffff)
    }
    func sourceMargin(_ b:Box,_ top:Int) {
        if lineRevision != buffer.revision {
            starts=buffer.lineStarts();lineRevision=buffer.revision
        }
        let digits=String(starts.count).count
        let margin=max(42,18+digits*gpu.measure("0",min(size,14),face:.mono))
        area=b.child(margin+10,top,b.w-margin-23,b.h-top-30)
        layout()
        let gutter=b.child(0,top,margin,area.h)
        gpu.rect(gutter,ink,0,0.025)
        gpu.rect(gutter.child(margin-1,0,1,gutter.h),stroke)
        let footer=b.child(0,b.h-24,b.w,24)
        gpu.rect(footer.child(0,0,b.w,1),stroke)
        let active=physicalLine(buffer.caret)
        let location="Ln \(active+1), Col \(buffer.caret-starts[active]+1)"
        gpu.text(location,footer.x+14,footer.cy,11,muted,face:.mono)
        let end=starts.count>1 && buffer.chars[starts[1]-1]=="\r\n" ? "CRLF":"LF"
        let status="\(starts.count) lines    UTF-8    "+end
        gpu.text(status,footer.right-14-gpu.measure(status,11),footer.cy,11,muted)
        button(footer){self.goToLine()}
        button(gutter){ [self] in
            let row=offset+(pointerY-area.y)/rowHeight
            guard rows.indices.contains(row) else {return}
            findBar?.documentFocus()
            let n=physicalLine(rows[row].lowerBound)
            buffer.select(starts[n]..<(n+1<starts.count ? starts[n+1]:buffer.chars.count));dirty()
        }
    }
    private func physicalLine(_ position:Int)->Int {
        var lo=0,hi=starts.count
        while lo+1<hi {
            let m=(lo+hi)/2
            if starts[m]<=position {lo=m} else {hi=m}
        }
        return lo
    }
    func drawNumbers() {
        let active=physicalLine(buffer.caret),points=min(size,14)
        for i in offset..<min(rows.count,offset+visible) {
            let start=rows[i].lowerBound,n=physicalLine(start)
            let y=area.y+(i-offset)*rowHeight
            if active==n && buffer.selection.isEmpty {gpu.rect(Box(area.x-8,y,area.w+8,rowHeight),tint,0,dark ? 0.13:0.055)}
            guard start==starts[n] else {continue}
            let label=String(n+1)
            gpu.text(label,area.x-19-gpu.measure(label,points,face:.mono),y+rowHeight/2,points,n==active ? tint:muted,face:.mono)
        }
    }
}
