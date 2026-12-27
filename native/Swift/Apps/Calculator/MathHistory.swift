import PacificNativeKit

private var searchEnabled=false
private var canSearch:Bool { !on("aiPrivate") && installedModels.contains{models[$0].0=="codex"} }
private var valueInk:Int {dark ? 0xff6961:0xc52828}
private var notationInk:Int {dark ? 0x58adff:0x0063cf}

func markedFormula(_ chars:[Character],_ marks:[FormulaChange.Mark],_ range:Range<Int>,x:Int,y:Int,size:Int) {
    var start=range.lowerBound,left=x
    while start<range.upperBound {
        let mark=marks[start]
        var end=start+1
        while end<range.upperBound && marks[end]==mark {end+=1}
        let part=String(chars[start..<end])
        gpu.text(part,left,y,size,mark == .value ? valueInk:mark == .notation ? notationInk:ink)
        left+=gpu.measure(part,size);start=end
    }
}

final class MathHistory {
    private var tape=MathTape()
    private var query="",ticket:Int?
    private var bounds=Box(0,0,0,0),offset=0,limit=0
    private struct Line {
        let text:String
        var marks=[FormulaChange.Mark](),bold=false,link="",restore=[String]()
    }
    private struct Block {
        var title:String,tag:String,lines=[Line]()
        var height:Int {32+lines.count*18}
    }
    private var blocks=[Block](),cacheWidth=0,showChat=false
    private var latest:[FormulaChange] {tape.entries.last{!$0.formulas.isEmpty}?.formulas ?? []}
    var hasChat:Bool {tape.entries.contains{!$0.question.isEmpty}}
    var status:String {tape.entries.last{!$0.question.isEmpty}?.search ?? ""}
    func marks(_ row:Int,_ text:String)->[FormulaChange.Mark]? {
        let changes=latest
        guard changes.indices.contains(row),changes[row].text==text else {return nil}
        return changes[row].marks
    }
    func record(_ question:String,_ reply:String,before:[String]=[],after:[String]=[],topic:String="Calculation",searchable:Bool=true) {
        tape.record(question,reply,before:before,after:after,topic:topic)
        offset=0;cacheWidth=0
        guard !question.isEmpty else {return}
        query=searchable ? question:""
        if searchable && !after.isEmpty {query+="\nGraph: "+String(after.joined(separator:"\n").prefix(400))}
        if searchEnabled && canSearch {search()}
    }
    func webButton(_ b:Box,show:@escaping ()->Void={}) {
        let enabled=canSearch && searchEnabled
        smallButton(b,enabled ? "✓ Web on":"Web examples") {
            if enabled {searchEnabled=false;dirty();return}
            if on("aiPrivate") {complain("Web examples are off in Private mode.");return}
            guard canSearch else {complain("Install and sign in to Codex to look up public math examples.");return}
            ask("Search for examples online?",
                "Codex will search the web for this and future Calculator questions and graph formulas during this session. PDF notes and chat history stay out of searches. Click Web on to stop.",over:"math",icon:"assistant",["Enable Search","Cancel"]) { choice,_ in
                if choice==0 && canSearch {searchEnabled=true;self.search();show();dirty()}
            }
        }
    }
    private func search() {
        guard !query.isEmpty,let id=tape.entries.last(where:{!$0.question.isEmpty})?.id,ticket != id else {return}
        func complete(_ text:String,_ error:String) {
            let sources=MathTutor.Source.read(text)
            let status = !error.isEmpty ? error:sources.isEmpty ? "No sourced examples found.":"\(sources.count) web example"+(sources.count==1 ? "":"s")
            tape.searched(id,sources:sources,status:status)
            if ticket==id {ticket=nil}
            cacheWidth=0;dirty()
        }
        ticket=id
        tape.searched(id,status:"Looking up examples…");cacheWidth=0
        let error=askModel(query,task:"examples",complete)
        if !error.isEmpty {complete("",error)}
    }
    func scroll(_ step:Int)->Bool {
        guard bounds.has(pointerX,pointerY) else {return false}
        offset=max(0,min(limit,offset+step*36));dirty();return true
    }
    func hide() {bounds=Box(0,0,0,0)}
    private func layout(_ width:Int,chat:Bool) {
        guard width != cacheWidth || chat != showChat else {return}
        if chat != showChat {offset=0}
        cacheWidth=width;showChat=chat;blocks=[]
        let entries=tape.entries.filter{chat ? !$0.question.isEmpty:!$0.formulas.isEmpty}
        for i in entries.indices.reversed() {
            let e=entries[i],previous=i>0 ? entries[i-1].family:nil
            if blocks.last?.title != e.family {
                let tag=previous==nil ? "":previous==e.family ? "Same family":"New family"
                blocks.append(Block(title:e.family,tag:tag))
            }
            let j=blocks.count-1
            func paragraph(_ text:String,bold:Bool=false,link:String="") {
                let t=TextBuffer(text)
                for r in mathLines(t,width-30) {
                    blocks[j].lines.append(Line(text:String(t.chars[r]),bold:bold,link:link))
                }
            }
            if !blocks[j].lines.isEmpty {blocks[j].lines.append(Line(text:""))}
            if chat {
                if e.rows != [e.question] {paragraph(e.question,bold:true)}
                if !e.reply.isEmpty && (e.formulas.isEmpty || e.reply != "Plotted "+e.question) {paragraph(e.reply)}
            }
            for f in e.formulas {
                let t=TextBuffer(f.text)
                for r in mathLines(t,width-26) {
                    blocks[j].lines.append(Line(text:String(t.chars[r]),marks:Array(f.marks[r]),restore:e.rows))
                }
            }
            if chat {
                if e.sources.isEmpty && !e.search.isEmpty {paragraph(e.search)}
                for source in e.sources {
                    paragraph(source.example)
                    paragraph(source.title+" ↗",link:source.url)
                }
            }
        }
    }
    func draw(_ b:Box,chat:Bool,restore:(([String])->Void)?=nil) {
        bounds=b
        let area=b.child(0,0,b.w-6,b.h)
        layout(area.w,chat:chat)
        if blocks.isEmpty {
            gpu.text(chat ? "Ask a question to start a chat.":"Graph changes will appear here.",area.x+4,area.y+16,12,muted,limit:area.w-8)
            return
        }
        let total=blocks.reduce(-8){$0+$1.height+8}
        limit=max(0,total-area.h);offset=min(offset,limit)
        gpu.clipped(area) {
            var y=area.y-offset
            for block in blocks {
                if y>=area.bottom {break}
                let r=Box(area.x,y,area.w,block.height)
                y=r.bottom+8
                if r.bottom<=area.y {continue}
                card(r,10,colors.pane.rgb,stroke)
                let tag=gpu.measure(block.tag,11)
                gpu.text(gpu.fitted(block.title,r.w-tag-28,12,face:.semibold),r.x+10,r.y+14,12,ink,face:.semibold)
                gpu.text(block.tag,r.right-tag-10,r.y+14,11,muted)
                for (i,line) in block.lines.enumerated() {
                    let row=r.child(4,26+i*18,r.w-8,18)
                    if row.bottom<=area.y || row.y>=area.bottom {continue}
                    if line.text.isEmpty {gpu.rect(row.child(6,8,row.w-12,1),stroke);continue}
                    if !line.marks.isEmpty {
                        if let restore,button(row,{restore(line.restore)}) {gpu.rect(row,tint,5,0.09)}
                        markedFormula(Array(line.text),line.marks,0..<line.marks.count,x:row.x+6,y:row.cy,size:13)
                    } else {
                        if !line.link.isEmpty {
                            button(row){offerLink(line.link)}
                        }
                        gpu.text(line.text,row.x+6,row.cy,13,line.link.isEmpty ? ink:notationInk,line.bold,limit:row.w-10)
                    }
                }
            }
        }
        if limit>0 {
            let h=max(12,b.h*b.h/total)
            gpu.rect(Box(b.right-4,b.y+(b.h-h)*offset/limit,3,h),muted,2,0.55)
        }
    }
    static func legend(_ b:Box) {
        gpu.text("Values",b.x+3,b.cy,12,valueInk,face:.semibold)
        gpu.text("Notation",b.x+55,b.cy,12,notationInk,face:.semibold)
        gpu.text("Click to restore",b.x+154,b.cy,12,muted)
    }
}
