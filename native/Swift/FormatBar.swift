import PacificNativeKit

enum EditorMode:String, CaseIterable {case text="Text",rich="Rich",html="HTML"}
func htmlName(_ path:String)->Bool {
    let name=path.lowercased()
    return name.hasSuffix(".html") || name.hasSuffix(".htm")
}
extension Editor {
    func changeMode(_ next:EditorMode) {
        guard mode != next else {return}
        if next == .html {
            if sourceBuffer==nil || renderRevision != buffer.revision {
                let markup=RichText.encode(buffer)
                guard markup.utf8.count<=NativeVolume.limit else {complain("HTML source exceeds 256 KiB.");return}
                sourceBuffer=TextBuffer(markup)
            }
            guard let source=sourceBuffer else {return}
            rendered=buffer;renderRevision=buffer.revision;htmlRevision=source.revision
            buffer=source;highlighting=true
        } else if mode == .html {
            if rendered==nil || htmlRevision != buffer.revision {
                guard let doc=RichText.decode(buffer.text) else {
                    complain("Unsupported markup. Edit the HTML source to continue.");return
                }
                rendered=doc
            }
            guard let doc=rendered else {return}
            sourceBuffer=buffer;htmlRevision=buffer.revision;renderRevision=doc.revision
            buffer=doc;highlighting=false
        }
        mode=next
        if mode == .rich {highlighting=false}
        revision = -1;checkedRevision = -1;reveal=true;find=false;offset=0
    }
    func format(_ mask:UInt8) {
        guard mode != .html && !buffer.selection.isEmpty else {return}
        if mode == .text {changeMode(.rich)}
        buffer.format(mask);reveal=true
    }
    func fontAt(_ pos:Int)->Typeface {
        guard mode == .rich else {return .regular}
        switch buffer.styles[pos]&3 {
        case 1:return .bold
        case 2:return .italic
        case 3:return .boldItalic
        default:return .regular
        }
    }
    func drawFormatBar(_ b:Box) {
        gpu.paint(b,colors.bar)
        gpu.rect(b.child(0,b.h-1,b.w,1),stroke)
        let segment=b.child(12,5,162,26)
        gpu.rect(segment,ink,7,0.075)
        for (i,item) in EditorMode.allCases.enumerated() {
            let cell=segment.child(2+i*53,2,52,22)
            let over=button(cell){self.changeMode(item)}
            if item==mode {card(cell,5,colors.key.rgb,colors.keyline.rgb)}
            else if over {gpu.rect(cell,ink,5,0.055)}
            gpu.text(item.rawValue,cell.cx,cell.cy,12,ink,center:true,face:item==mode ? .semibold:.regular)
        }
        if mode == .rich {
            for (i,letter) in ["B","I","U"].enumerated() {
                let cell=b.child(186+30*i,6,28,24)
                let mask=UInt8(1<<i)
                let enabled = !buffer.selection.isEmpty
                let active=enabled && buffer.styles[buffer.selection].allSatisfy{$0 & mask != 0}
                let over=enabled && button(cell){self.format(mask)}
                if over || active {gpu.rect(cell,active ? tint:ink,5,active ? 0.18:0.07)}
                let color=enabled ? ink:muted
                gpu.text(letter,cell.cx,cell.cy,13,color,center:true,face:[Typeface.bold,.italic,.medium][i])
                if i==2 {gpu.rect(Box(cell.cx-5,cell.cy+7,10,1),color)}
            }
        } else {
            let toggle=b.child(188,5,91,26)
            let over=button(toggle){self.highlighting.toggle();self.revision = -1}
            gpu.rect(toggle.child(0,6,14,14),highlighting ? tint:stroke,4)
            if highlighting {symbol("check",toggle.x+7,toggle.cy,12,0xffffff)}
            gpu.text("Syntax",toggle.x+20,toggle.cy,12,over ? tint:ink,face:.medium)
        }
        let tools=Box(b.right-148,b.y+5,136,26)
        let over=button(tools){popup("writingTools",tools.right-235,tools.bottom+2)}
        card(tools,7,over ? hover:colors.key.rgb,colors.keyline.rgb)
        gpu.icon("assistant",tools.x+15,tools.cy,17)
        gpu.text("Writing Tools",tools.x+30,tools.cy,12,ink,face:.medium)
        symbol("down",tools.right-12,tools.cy,11,ink)
    }
}
