import PacificNativeKit

enum EditorMode:String, CaseIterable {case text="Text",rich="Rich",html="HTML"}
func htmlName(_ path:String)->Bool {
    let name=path.lowercased()
    return name.hasSuffix(".html") || name.hasSuffix(".htm")
}
extension Editor {
    func changeMode(_ next:EditorMode,replacingPage:Bool=false) {
        guard mode != next else {return}
        if next == .html {
            if replacingPage {
                sourceBuffer=TextBuffer()
            } else if renderRevision != buffer.revision || sourceBuffer.map({EditorPage.isDocument($0.text)}) != true {
                let page=sourceBuffer.flatMap{EditorPage($0.text)} ?? EditorPage(title:title,mono:monoModes.contains(mode))
                let markup=page.encode(buffer)
                guard markup.utf8.count<=NativeVolume.limit else {complain("HTML source exceeds 256 KiB.");return}
                sourceBuffer=TextBuffer(markup)
                sourceBuffer?.move(page.header.count)
            }
            guard let source=sourceBuffer else {return}
            rendered=buffer;renderRevision=buffer.revision;htmlRevision=source.revision
            buffer=source
        } else if mode == .html {
            if rendered==nil || htmlRevision != buffer.revision {
                guard let doc=EditorPage.decode(buffer.text) else {
                    complain("Unsupported markup. Edit the HTML source to continue.");return
                }
                rendered=doc
            }
            guard let doc=rendered else {return}
            sourceBuffer=buffer;htmlRevision=buffer.revision;renderRevision=doc.revision
            buffer=doc
        }
        viewSizes[mode]=size;size=viewSizes[next] ?? 13
        mode=next
        revision = -1;checkedRevision = -1;reveal=true;findBar?.dismiss();offset=0
    }
    func format(_ mask:UInt8) {
        if let webView {webView.format(mask);return}
        if reading || code {return}
        if mode == .html {
            if let tag=Self.marks.first(where:{$0.mask==mask})?.tag {wrap(tag)}
            return
        }
        if mode == .text,markdown != nil {
            guard mask==1 || mask==2 else {return}
            let mark=mask==1 ? "**":"*",start=buffer.selection.lowerBound+mark.count
            let value=buffer.selected
            if buffer.insert(mark+value+mark) {buffer.select(start..<(start+value.count))}
            else {complain("Markdown exceeds 256 KiB.")}
            reveal=true;dirty();return
        }
        if mode == .text {changeMode(.rich)}
        buffer.format(mask);reveal=true;dirty()
    }
    func fontAt(_ pos:Int)->Typeface {
        guard mode == .rich else {return monoModes.contains(mode) ? .mono:.regular}
        switch buffer.styles[pos]&3 {
        case 1:return .bold
        case 2:return .italic
        case 3:return .boldItalic
        default:return .regular
        }
    }
    private static let marks:[(name:String,key:String,tag:String,mask:UInt8)]=[
        ("Bold","⌘B","strong",1),("Italic","⌘I","em",2),("Underline","⌘U","u",4),("Strikethrough","","s",8)]
    private func wrap(_ tag:String) {
        let selection=buffer.selection
        if selection==0..<buffer.chars.count,let page=EditorPage(buffer.text) {
            buffer.select(page.header.count..<(buffer.chars.count-EditorPage.footer.count))
        }
        if !buffer.wrapHTML(tag) {buffer.select(selection);complain("The markup would exceed 256 KiB.")}
        reveal=true;dirty()
    }
    func lines(_ operation:TextBuffer.LineFormat) {
        if !buffer.formatLines(operation) {complain("The formatted text would exceed 256 KiB.")}
        reveal=true;dirty()
    }
    private func changeCase(_ upper:Bool) {
        let before=buffer.selection,s=buffer.selected
        if buffer.insert(upper ? s.uppercased():s.lowercased()) {buffer.select(before.lowerBound..<buffer.caret)}
        else {complain("The converted text would exceed 256 KiB.")}
        reveal=true
    }
    func syntax() {highlighting.toggle();revision = -1;dirty()}
    private func mono() {
        if !monoModes.insert(mode).inserted {monoModes.remove(mode)}
        revision = -1;reveal=true;dirty()
    }
    private func readerItems()->[MenuItem] {
        [MenuItem(reading ? "Edit Markdown":"Read Markdown","⌘E"){self.showReader(!self.reading)},
         MenuItem("Copy Markdown"){pasteboard=self.buffer.text}]
    }
    func modeItems()->[MenuItem] {
        if code {return codeCommands()}
        if let webView {return webView.items}
        if reading {return readerItems()}
        switch mode {
        case .text:
            let selected = !buffer.selection.isEmpty
            return [MenuItem("Uppercase",enabled:selected){self.changeCase(true)},
                    MenuItem("Lowercase",enabled:selected){self.changeCase(false)},.divider]+listItems()
        case .rich:return listItems()
        case .html:
            return [MenuItem("Paragraph  <p>"){self.wrap("p")},MenuItem("Preformatted  <pre>"){self.wrap("pre")},
                    MenuItem("Division  <div>"){self.wrap("div")},MenuItem("Line Break  <br>"){self.insert("<br>");self.reveal=true}]
        }
    }
    private func listItems()->[MenuItem] {
        [MenuItem("Bulleted List"){self.lines(.bullets)},MenuItem("Numbered List"){self.lines(.numbers)},
         MenuItem("Remove List"){self.lines(.plain)},.divider,
         MenuItem("Indent"){self.lines(.indent)},MenuItem("Outdent"){self.lines(.outdent)}]
    }
    func formatItems()->[MenuItem] {
        if code {return codeCommands()}
        if let webView {return webView.items}
        if reading {return readerItems()+[.divider]+["Larger","Smaller","Actual Size"].map{label in MenuItem(label){self.edit(label)}}}
        let active:UInt8=mode == .rich ? buffer.activeMarks:0
        var entries=Self.marks.map { mark in
            let title=mode == .html ? mark.name+"  <"+mark.tag+">":mark.name
            return MenuItem(title,mark.key,checked:active & mark.mask != 0){self.format(mark.mask)}
        }
        if mode == .text {
            if markdown != nil {
                entries=Array(entries.prefix(2))
                if source.isEmpty {
                    entries += [.divider,MenuItem("Plain Text"){self.title=String(self.title.prefix(upTo:self.title.lastIndex(of:".") ?? self.title.endIndex))+".txt"},
                                MenuItem("Rich Text"){self.changeMode(.rich)}]
                }
            } else {entries=[MenuItem("Apply Rich Style",children:entries)]}
        }
        if mode == .rich {entries.append(MenuItem("Clear Formatting"){self.format(0)})}
        else {
            entries += [.divider,MenuItem("Monospaced",checked:monoModes.contains(mode)){self.mono()},
                        MenuItem("Syntax Highlighting",checked:highlighting){self.syntax()}]
        }
        if mode == .text {entries.append(MenuItem("Code Mode"){self.codeMode(true)})}
        return (markdown != nil && mode == .text ? readerItems()+[.divider]:[])+entries+[.divider]+modeItems()
    }
    /// Document tools leave Find first. The keyboard and Edit menu still follow field focus.
    func selectionTools(from left:Int,before tools:Box)->Int {
        let room=tools.x-left
        guard room>=74 else {return tools.x}
        let both=room>=132
        let x=tools.x-(both ? 132:74)
        func command(_ r:Box,_ label:String,_ enabled:Bool) {
            let over=windowTool(r,"document."+label,label,enabled:enabled){
                self.findBar?.documentFocus()
                self.edit(label)
            }
            if over {gpu.rect(r,ink,6,0.08)}
            gpu.controlLabel(label,r,12,enabled ? ink:muted)
        }
        command(Box(x,tools.y,68,26),"Select All",!buffer.chars.isEmpty)
        if both {
            gpu.rect(Box(x+71,tools.cy-7,1,14),stroke)
            command(Box(x+75,tools.y,49,26),"Copy",!buffer.selection.isEmpty)
        }
        return x
    }
    func drawFormatBar(_ b:Box) {
        gpu.paint(b,colors.bar)
        gpu.rect(b.child(0,b.h-1,b.w,1),stroke)
        if let webView {webView.toolbar(b);webToggle(b);return}
        if let language {codeBar(b,language);return}
        let md=markdown != nil && mode == .text
        let plain=mode == .text && !md
        let labels=md ? ["Read","Edit"]:plain ? ["Text","Rich","Markdown"]:EditorMode.allCases.map(\.rawValue)
        let step=md ? 62:plain ? 74:(b.w<481 ? 44:53)
        let segment=b.child(12,5,labels.count*step+3,26)
        gpu.rect(segment,ink,7,0.075)
        for (i,label) in labels.enumerated() {
            let selected=md ? reading==(i==0):mode.rawValue==label
            let cell=segment.child(2+i*step,2,step-1,22)
            let over=windowTool(cell,"mode."+label,label,checked:selected){
                if md {self.showReader(i==0)}
                else if plain && i==2 {self.markdownCopy()}
                else {self.changeMode(EditorMode.allCases[i])}
            }
            if selected {card(cell,5,colors.key.rgb,colors.keyline.rgb)}
            else if over {gpu.rect(cell,ink,5,0.055)}
            gpu.text(label,cell.cx,cell.cy,12,ink,center:true,face:selected ? .semibold:.regular)
        }
        var x=segment.right+8
        let blue=colors.accent("blue")
        func tool(_ label:String,_ width:Int,_ active:Bool=false,_ face:Typeface = .medium,_ run:@escaping ()->Void) {
            let r=Box(x,b.y+6,width,24)
            let name=["B":"Bold","I":"Italic","U":"Underline","S":"Strikethrough","−":"Smaller","+":"Larger"][label] ?? label
            let over=windowTool(r,"format."+label,name,checked:active,run)
            if active || over {gpu.rect(r,active ? blue:ink,5,active ? 0.17:0.07)}
            let color=active && !dark ? 0x0057bd:active ? 0x89c6ff:ink
            gpu.text(label,r.cx,r.cy,12,color,center:true,face:face)
            if label=="U" || label=="S" {gpu.rect(Box(r.cx-5,r.cy+(label=="U" ? 7:0),10,1),color)}
            x+=width
        }
        func menu(_ label:String,_ w:Int) {
            let left=x
            tool(label,w){popup("editorOptions",left,b.bottom-2)}
            symbol("down",left+w-8,b.cy,10,muted)
        }
        if reading,let reader=markdown {
            gpu.text("Markdown",x+6,b.cy,12,muted,limit:max(0,b.right-x-112),face:.medium)
            x=b.right-104
            tool("−",28){reader.zoom("Smaller")}
            tool(String(reader.size),36){reader.zoom("Actual Size")}
            tool("+",28){reader.zoom("Larger")}
            return
        }
        if mode == .text {
            menu("Aa  ",46)
            if md && b.w>=430 {
                tool("B",26,false,.bold){self.format(1)}
                tool("I",26,false,.italic){self.format(2)}
            } else if b.w>=540 {
                tool("⇤",28){self.lines(.outdent)}
                tool("⇥",28){self.lines(.indent)}
            }
            if md && b.w>=390 {gpu.text("Markdown",x+5,b.cy,12,muted,limit:max(0,b.right-x-55));x+=80}
            else if b.w>=420 {tool("Mono",51,monoModes.contains(mode)){self.mono()}}
        } else {
            let active:UInt8=mode == .rich ? buffer.activeMarks:0
            if mode != .html || b.w>=585 {
                for (i,item) in Self.marks.enumerated() {
                    tool(["B","I","U","S"][i],26,active & item.mask != 0,[Typeface.bold,.italic,.medium,.medium][i]){self.format(item.mask)}
                }
            }
            if mode == .rich {
                if b.w>=510 {tool("Clear",49){self.format(0)}}
                menu("Lists  ",55)
            } else if b.right-194-x>=55+86+74 {menu("Tags  ",55)}
        }
        let html=mode == .html
        if html {webToggle(b)}
        let right=b.right-(html ? 194:12)
        let wideWidth=html ? 86:135
        let wide=right-x>=wideWidth+74
        let toolWidth=wide ? wideWidth:31
        let tools=Box(right-toolWidth,b.y+5,toolWidth,26)
        let end=selectionTools(from:x,before:tools)
        if mode != .rich && (end-x>=136 || (56..<80).contains(end-x)) {tool("Syntax",56,highlighting){self.syntax()}}
        if end-x>=80 {
            x+=6
            gpu.rect(Box(x-3,b.cy-8,1,16),stroke)
            tool("−",24){self.edit("Smaller")}
            tool(String(size),26){self.edit("Actual Size")}
            tool("+",24){self.edit("Larger")}
        }
        let over=windowTool(tools,"writing","Writing Tools"){popup("writingTools",tools.right-235,tools.bottom+2)}
        gpu.rect(tools,blue,7)
        if over {gpu.rect(tools,0xffffff,7,0.12)}
        let label=wide ? (html ? "AI Design":"Writing Tools"):"AI"
        gpu.text(label,tools.cx-(wide ? 7:0),tools.cy,12,0xffffff,center:true,face:.semibold)
        if wide {symbol("down",tools.right-14,tools.cy,11,0xffffff)}
    }
}
