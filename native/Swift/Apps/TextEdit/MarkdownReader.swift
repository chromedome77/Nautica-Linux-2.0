import PacificNativeKit

/// Geometry is cached separately from colors. The same page can be drawn in Quick Look or TextEdit.
final class MarkdownReader {
    var reading=true,size=15,offset=0
    private var revision = -1,width=0,points=0,height=0,viewport=0
    private var typography=InterfaceFont()
    private var blocks=[Markdown.Block]()
    private enum Paint {case normal,link,mono,quote,accent}
    private struct Piece {
        let text:String,x:Int,y:Int,width:Int,size:Int,face:Typeface,paint:Paint
    }
    private struct Band {
        let y:Int,h:Int
        var pieces:[Piece]
        var shade:Float=0,rule=false,quote=false,columns:[Int]=[],code:String?
    }
    private var bands=[Band]()
    var maximum:Int {max(0,height-viewport)}
    func move(_ dy:Int) {offset=max(0,min(maximum,offset+dy));dirty()}
    func key(_ k:Int32) {
        switch k {
        case 0xff50:move(-height)
        case 0xff57:move(height)
        case 0xff52:move(-size*2)
        case 0xff54:move(size*2)
        case 0xff55:move(-max(size,viewport-size*2))
        case 0xff56,32:move(max(size,viewport-size*2)*(k==32 && shift_pressed() != 0 ? -1:1))
        default:break
        }
    }
    func zoom(_ label:String) {
        size=label=="Actual Size" ? 15:max(11,min(28,size+(label=="Larger" ? 1:-1)))
        dirty()
    }
    private func layout() {
        var y=18,pieces=[Piece]()
        bands.removeAll(keepingCapacity:true)
        func finish(_ h:Int,gap:Int=10,shade:Float=0,rule:Bool=false,quote:Bool=false,columns:[Int]=[],code:String?=nil) {
            bands.append(Band(y:y,h:h,pieces:pieces,shade:shade,rule:rule,quote:quote,columns:columns,code:code))
            y+=h+gap;pieces=[]
        }
        func flow(_ text:String,_ left:Int,_ top:Int,_ span:Int,_ pt:Int,bold:Bool=false,code:Bool=false,quote:Bool=false)->Int {
            let line=pt+max(6,pt/2),right=left+max(1,span)
            var x=left,dy=top
            func wrap() {x=left;dy+=line}
            func put(_ s:String,_ face:Typeface,_ paint:Paint) {
                var slice=s[...]
                while !slice.isEmpty {
                    var end=slice.startIndex,w=0
                    while end<slice.endIndex {
                        let next=gpu.measure(String(slice[end]),pt,face:face)
                        if w+next>right-x && end>slice.startIndex {break}
                        w+=next;end=slice.index(after:end)
                    }
                    pieces.append(Piece(text:String(slice[..<end]),x:x,y:dy+line/2,width:w,size:pt,face:face,paint:paint))
                    x+=w;slice=slice[end...]
                    if !slice.isEmpty {wrap()}
                }
            }
            if code {
                for (n,row) in text.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}).enumerated() {
                    if n>0 {wrap()}
                    put(row.split(separator:"\t",omittingEmptySubsequences:false).joined(separator:"    "),.mono,.normal)
                }
            } else {
                for run in Markdown.inline(text) {
                    let strong=bold || run.bold
                    let face:Typeface=run.code ? .mono:run.italic ? (strong ? .boldItalic:.italic):(strong ? .bold:.regular)
                    let paint:Paint=run.code ? .mono:run.link ? .link:quote ? .quote:.normal
                    var s=run.text[...]
                    while !s.isEmpty {
                        if s.first!.isWhitespace {
                            if x>left {x+=gpu.measure(" ",pt,face:face)}
                            s.removeFirst();continue
                        }
                        let part=s.prefix(while:{!$0.isWhitespace}),word=String(part)
                        if x>left && x+gpu.measure(word,pt,face:face)>right {wrap()}
                        put(word,face,paint);s=s[part.endIndex...]
                    }
                }
            }
            return dy+line-top
        }
        for block in blocks {
            switch block {
            case let .heading(level,text):
                if !bands.isEmpty {y+=level==1 ? 14:8}
                let pt=size+[12,6,3,1,0,0][level-1]
                finish(flow(text,0,0,width,pt,bold:true),gap:level==1 ? 10:6)
            case let .paragraph(text):finish(flow(text,0,0,width,size))
            case let .quote(text):finish(flow(text,16,4,width-24,size,quote:true)+8,quote:true)
            case let .item(marker,indent,text):
                let start=min(width/4,indent*8)+4,w=max(size+6,gpu.measure(marker,size,face:.semibold)+8)
                pieces.append(Piece(text:marker,x:start,y:(size+max(6,size/2))/2,width:w,size:size,face:.semibold,paint:.accent))
                finish(flow(text,start+w,0,width-start-w,size),gap:5)
            case .rule:finish(1,gap:14,rule:true)
            case let .code(text):
                finish(flow(text,14,11,width-64,max(11,size-1),code:true)+22,gap:14,shade:0.065,code:text)
            case let .table(rows):
                let count=rows.map(\.count).max() ?? 1,pt=max(11,size-1)
                // Stack very wide tables. Keep even sparse and header-only tables intact.
                if count>max(2,width/(pt*7)) {
                    for (n,row) in rows.enumerated() {
                        var top=8
                        for (i,value) in row.enumerated() {
                            if n>0,rows[0].indices.contains(i),rows[0][i].utf8.count<=64 {
                                top+=flow(rows[0][i],12,top,width-24,pt,bold:true)
                            }
                            top+=flow(value,12,top,width-24,pt,bold:n==0)+4
                        }
                        finish(top+4,shade:n==0 ? 0.09:0.05)
                    }
                    continue
                }
                // Reserve the longest word in each column if the table fits, then share spare space.
                let base=width/(count*2)
                var minima=Array(repeating:base,count:count),weights=Array(repeating:1,count:count)
                for (n,row) in rows.prefix(40).enumerated() {
                    for (i,s) in row.enumerated() {
                        weights[i]=max(weights[i],min(48,s.count))
                        for word in s.split(whereSeparator:{$0.isWhitespace}) {
                            minima[i]=max(minima[i],20+gpu.measure(String(word),pt,face:n==0 ? .bold:.regular))
                        }
                    }
                }
                if minima.reduce(0,+)>width {minima=Array(repeating:base,count:count)}
                let total=weights.reduce(0,+),extra=width-minima.reduce(0,+)
                var edges=[0],sum=0,reserved=0
                for (i,w) in weights.enumerated() {
                    reserved+=minima[i];sum+=w;edges.append(reserved+extra*sum/total)
                }
                for (n,row) in rows.enumerated() {
                    var h=0
                    for (i,s) in row.enumerated() {
                        h=max(h,flow(s,edges[i]+10,7,edges[i+1]-edges[i]-20,pt,bold:n==0))
                    }
                    finish(h+14,gap:0,shade:n==0 ? 0.09:n%2==0 ? 0.035:0,columns:edges)
                }
                y+=14
            }
        }
        height=y+14
    }
    func draw(_ box:Box,_ version:Int,followEnd:Bool=false,_ source:()->String) {
        let w=min(max(120,box.w-(box.w<520 ? 40:64)),max(780,size*48))
        if revision != version || width != w || points != size || typography != gpu.typography {
            typography=gpu.typography
            if revision != version {blocks=Markdown.parse(source());revision=version}
            width=w;points=size;layout()
        }
        viewport=box.h;offset=followEnd ? maximum:max(0,min(offset,maximum))
        let left=box.cx-width/2
        gpu.clipped(box) {
            var lo=0,hi=bands.count
            while lo<hi {
                let mid=(lo+hi)/2
                if bands[mid].y+bands[mid].h<offset {lo=mid+1} else {hi=mid}
            }
            for band in bands[lo...] {
                if band.y>offset+box.h {break}
                let b=Box(left,box.y+band.y-offset,width,band.h)
                if band.shade>0 {gpu.rect(b,ink,band.columns.isEmpty ? 8:0,band.shade)}
                if band.quote {gpu.rect(b.child(0,0,3,b.h),tint,1)}
                if band.rule {gpu.rect(b,stroke)}
                if !band.columns.isEmpty {
                    for x in band.columns {gpu.rect(b.child(x,0,1,b.h),stroke)}
                    gpu.rect(b.child(0,0,width,1),stroke)
                    gpu.rect(b.child(0,b.h,width,1),stroke)
                }
                for p in band.pieces where b.y+p.y+p.size>=box.y && b.y+p.y-p.size<=box.bottom {
                    let x=left+p.x,y=b.y+p.y
                    let color:Int
                    switch p.paint {
                    case .accent,.link:color=dark ? 0x82bcff:0x075cb9
                    case .quote:color=muted
                    case .normal:color=ink
                    case .mono:
                        gpu.rect(Box(x-2,y-p.size/2-2,p.width+4,p.size+5),ink,3,0.075)
                        color=ink
                    }
                    gpu.text(p.text,x,y,p.size,color,face:p.face)
                }
                if let code=band.code {
                    let copy=b.child(b.w-46,6,41,26)
                    if copy.y>=box.y && copy.bottom<=box.bottom {
                        if button(copy,{pasteboard=code;message="Code copied"}) {gpu.rect(copy,ink,6,0.08)}
                        gpu.text("Copy",copy.cx,copy.cy,11,muted,center:true,face:.medium)
                    }
                }
            }
        }
        scrollIndicator(box,offset,maximum,inside:true){self.offset=$0;dirty()}
    }
}
