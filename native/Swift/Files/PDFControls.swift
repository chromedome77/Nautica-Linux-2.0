import PacificNativeKit

extension PDFReader {
    private func icon(_ b:Box,_ name:String,_ label:String,_ selected:Bool=false,enabled:Bool=true,_ run:@escaping ()->Void) {
        let live=enabled && !busy && loaded,over=live && button(b,run)
        if over && !pointerDown {hover=(b,label)}
        if over || selected {gpu.rect(b.inset(2),selected ? tint:ink,7,selected ? 0.15:0.07)}
        let id=name.hasPrefix("fine-") ? name:"pdf-"+name
        gpu.icon("pk-"+id,b.cx,b.cy,16,selected ? tint:ink,live ? (over || selected ? 1:0.82):0.25)
    }
    private func label(_ b:Box,_ text:String,selected:Bool=false,enabled:Bool=true,red:Bool=false,_ run:@escaping ()->Void) {
        let live=enabled && !busy,over=live && button(b,run)
        if over || selected {gpu.rect(b,selected ? tint:ink,7,selected ? 0.13:0.06)}
        let color=red ? (dark ? 0xff7569:0xc9362a):selected ? tint:ink
        gpu.text(text,b.cx,b.cy,12,color,center:true,limit:b.w-3,alpha:live ? 1:0.4,face:.medium)
    }
    private func toolbar(_ bar:Box) {
        let step=max(23,min(34,(bar.w-128)/14)),y=bar.cy
        var x=bar.x+9
        func slot()->Box {defer{x+=step};return Box(x,y-14,step,28)}
        func rule() {
            gpu.rect(Box(x+6,y-8,1,16),ink,0,0.14);x+=13
        }
        icon(slot(),"prev","Previous page  ←",enabled:previous){self.send("prev")}
        let n=count>999 ? 80:68
        label(Box(x,y-12,n,24),loaded ? "\(at+1)  /  \(count)":"—",selected:panel == .jump,enabled:loaded){self.open(.jump)}
        x+=n
        icon(slot(),"next","Next page  →",enabled:next){self.send("next")}
        rule()
        icon(slot(),"spread",view.spread ? "Single page":"Two pages",view.spread,enabled:count>1){self.send("spread")}
        icon(slot(),"width",wide ? "Fit page":"Fit width",wide){self.wide.toggle();self.offset=0}
        rule()
        icon(slot(),"fine-turn-left","Rotate left  ⇧⌘R"){self.send("left")}
        icon(slot(),"fine-turn-right","Rotate right  ⌘R"){self.send("right")}
        icon(slot(),"fine-undo","Undo  ⌘Z",enabled:undo){self.send("undo")}
        x=bar.right-9-7*step-13
        let marked=view.marks.contains(at)
        icon(slot(),"bookmark",marked ? "Remove bookmark  ⌘D":"Bookmark this page  ⌘D",marked){self.send("bookmark")}
        icon(slot(),"marks","Bookmarks",panel == .marks){self.open(.marks)}
        rule()
        icon(slot(),"find","Find in PDF  ⌘F",panel == .find){self.open(.find)}
        icon(slot(),"scan","Recognize text (OCR)",panel == .ocr){self.open(.ocr)}
        icon(slot(),"pen","Annotate",panel == .markup){self.open(.markup)}
        icon(slot(),"print","Print to PDF  ⌘P",panel == .print){self.open(.print)}
        icon(slot(),"fine-more","Organize pages",panel == .more){self.open(.more)}
    }
    private func input(_ b:Box,_ placeholder:String) {
        gpu.rect(b,ink,7,0.055)
        gpu.outline(b,7,tint,0.52)
        if entry.value.isEmpty {gpu.text(placeholder,b.x+10,b.cy,12,muted,limit:b.w-12)}
        let from=drawEntry(entry,b.child(5,0,b.w-9,b.h),12,active:true)
        if !busy {button(b){
            var x=b.x+8-from,i=0
            for c in self.entry.value {
                let w=gpu.measure(String(c),12)
                if pointerX<x+w/2 {break}
                x+=w;i+=1
            }
            self.entry.move(i)
        }}
    }
    private func options(_ r:Box) {
        let y=r.cy,left=r.x+13,right=r.right-45
        var x=left
        func cell(_ w:Int)->Box {defer{x+=w+4};return Box(x,y-12,w,24)}
        func title(_ text:String,_ w:Int) {gpu.text(text,cell(w).x,y,12,muted,face:.medium)}
        func detail(_ text:String) {gpu.text(gpu.fitted(text,right-x-6,12),x+4,y,12,muted)}
        var close=true
        switch panel {
        case .find:
            input(cell(min(300,max(100,r.w-290))),"Find in document")
            label(cell(50),"Find"){self.find()}
            let info=searchVisible ? (view.total==0 ? "No matches":"\(view.match+1) of \(view.total)"):"Return to find"
            gpu.text(info,cell(100).cx,y,12,muted,center:true)
            icon(cell(28),"prev","Previous match",enabled:searchVisible && view.total>0){self.find(true)}
            icon(cell(28),"next","Next match",enabled:searchVisible && view.total>0){self.find()}
            if searchVisible && view.total==0 && r.w>740 {detail("For a scan, use OCR first")}
        case .jump:
            title("Go to page",80);input(cell(72),"Page")
            label(cell(48),"Go"){self.applyEntry()}
        case .print:
            title("Pages",42);input(cell(88),"1-5")
            label(cell(40),"All"){self.entry=NameEntry("1-\(self.count)")}
            label(cell(72),"Current"){self.entry=NameEntry(String(self.at+1))}
            if r.w>605 {detail("New copy in Documents")}
            if !busy {smallButton(Box(right-111,y-12,111,24),"Print to PDF",primary:true){self.applyEntry()}}
        case .more:
            label(cell(103),"Move earlier",enabled:at>0){self.send("earlier")}
            label(cell(93),"Move later",enabled:at+1<count){self.send("later")}
            label(cell(107),"Remove page",enabled:count>1,red:true){self.send("remove")}
            if r.w>625 {detail("Changes apply to page \(at+1)")}
        case .markup:
            for (id,name,w) in [("highlight","Highlight",80),("box","Box",47),("note","Note",53)] {
                label(cell(w),name,selected:tool==id){self.tool=id;self.hint=""}
            }
            x+=6
            if tool=="note" {
                input(cell(min(275,max(90,r.w-372))),"Type a note")
                detail("Click to place")
            } else {detail(tool=="box" ? "Drag to outline an area":"Drag over text to highlight")}
        case .ocr:
            title("OCR",34)
            if busy && operation=="ocr" {
                if scanAll {
                    close=false
                    let cancel=Box(right-26,y-12,52,24)
                    gpu.text("Stop",cancel.cx,y,12,tint,center:true)
                    button(cancel){self.stopScan()}
                }
                detail("Recognizing page \(scanPage+1) of \(count)…")
            } else {
                label(cell(83),"This page"){self.scanPage=self.at;self.send("ocr\t\(self.at)")}
                label(cell(83),"All pages"){self.scanAll=true;self.scanPage=0;self.send("ocr\t0")}
                label(cell(85),"Copy text",enabled:!view.text.isEmpty){pasteboard=self.view.text;self.hint="Page text copied"}
                if !view.text.isEmpty {detail(view.text)}
                else if view.scanned>0 {detail("\(view.scanned) scanned  ·  Use Find to search")}
                else {detail("English  ·  On device")}
            }
        case .marks:
            title("Bookmarks",77)
            if view.marks.isEmpty {detail("Use the bookmark icon to save a page")}
            else {
                let limit=max(1,(right-x-66)/57)
                bookmarkTop=min(bookmarkTop,max(0,view.marks.count-limit))
                icon(cell(26),"prev","Earlier bookmarks",enabled:bookmarkTop>0){self.bookmarkTop=max(0,self.bookmarkTop-limit)}
                for p in view.marks.dropFirst(bookmarkTop).prefix(limit) {
                    label(cell(53),String(p+1),selected:p==at){self.send("goto\t\(p)")}
                }
                icon(cell(26),"next","Later bookmarks",enabled:bookmarkTop+limit<view.marks.count){self.bookmarkTop+=limit}
            }
        case .none:break
        }
        if close {icon(Box(r.right-37,y-14,28,28),"close","Close tools  Esc"){self.open(.none)}}
    }
    private func paper(_ b:Box,_ i:Int,_ uv:V) {
        let index=view.first+i
        gpu.rect(b.inset(-7).offset(0,2),0,1,0.15,-1)
        gpu.rect(b,0xffffff,0,1,5,uv)
        if view.sizes.count>1 && index==at {
            gpu.rect(Box(b.cx-9,b.bottom+5,18,2),tint,1)
        }
        if !busy {
            button(b){
                self.hint=""
                if self.panel == .markup {self.mark(b,index)}
                else if index != self.at {self.send("goto\t\(index)")}
            }
            if panel == .markup {hits[hits.count-1].pointer="crosshair"}
        }
        if searchVisible {
            gpu.clipped(b) {
                for mark in view.hits where mark.count==5 && mark[0]==Double(i) {
                    let r=b.child(Int(Double(b.w)*mark[1]),Int(Double(b.h)*mark[2]),max(2,Int(Double(b.w)*mark[3])),max(2,Int(Double(b.h)*mark[4])))
                    let current=mark==view.focus
                    gpu.rect(r.inset(-1),current ? 0xff9421:0xffdc27,2,current ? 0.52:0.38)
                    if current {gpu.outline(r.inset(-2),3,0xf58a16)}
                }
            }
        }
    }
    private func canvas(_ area:Box) {
        gpu.rect(area,dark ? 0x242527:0xe1e3e6,10)
        guard size.0>0,size.1>0 else {return}
        let gap=14,slot=(area.w-14)/view.sizes.count
        func dimensions(_ pair:[Int])->(Int,Int) {
            let factor=Double(slot-gap)/Double(pair[0])
            let scale=wide ? factor:min(factor,Double(area.h-32)/Double(pair[1]))
            return (max(1,Int(Double(pair[0])*scale)),max(1,Int(Double(pair[1])*scale)))
        }
        let sizes=view.sizes.map(dimensions)
        overflow=max(0,(sizes.map{$0.1}.max() ?? 0)+32-area.h)
        if reveal,let focus=view.focus,focus.count==5,let i=Int(exactly:focus[0]),sizes.indices.contains(i) {
            offset=Int(Double(sizes[i].1)*focus[2])-area.h/3
        }
        reveal=false;offset=max(0,min(overflow,offset))
        var x=0
        gpu.clipped(area) {
            for (i,pair) in view.sizes.enumerated() {
                let (w,h)=sizes[i]
                let left=area.x+7+i*slot+(slot-w)/2
                let top=area.y+max(16,(area.h-h)/2)-(h+32>area.h ? offset:0)
                let uv=V((Float(x)+0.5)/Float(size.0),0.5/Float(size.1),Float(pair[0]-1)/Float(size.0),Float(pair[1]-1)/Float(size.1))
                paper(Box(left,top,w,h),i,uv)
                x+=pair[0]
            }
            if let b=dragBox {
                if tool=="highlight" {gpu.rect(b,0xffd300,1,0.38)}
                else {gpu.outline(b,1,0xe83929)}
            }
        }
        scrollIndicator(area,offset,overflow,inside:true){self.offset=$0}
    }
    func draw(_ body:Box,_ waiting:Bool)->Box {
        let old=hover?.0,now=frame_time()
        if !hint.isEmpty {if now>=hintEnds {hint=""} else {pulse_at(hintEnds)}}
        hover=nil;busy=waiting
        button(body){self.hint=""}
        let bar=body.child(0,0,body.w,36),h=panel == .none ? 36:71
        toolbar(bar)
        if panel != .none {
            gpu.rect(bar.child(11,35,bar.w-22,1),ink,0,0.08)
            options(body.child(0,36,body.w,35))
        }
        let area=body.child(0,h,body.w,body.h-h)
        canvas(area)
        if old != hover?.0 {hoverAt=now+0.48}
        if hover != nil && now<hoverAt {pulse_at(hoverAt)}
        if let (b,label)=hover,now>=hoverAt,hint.isEmpty {
            let w=gpu.measure(label,11)+20
            let r=Box(min(body.right-w,max(body.x,b.cx-w/2)),area.y+3,w,23)
            gpu.rect(r,0x191a1c,7,0.94)
            gpu.text(label,r.cx,r.cy,11,0xffffff,center:true)
        } else if !hint.isEmpty || (busy && loaded && operation != "ocr") {
            let text=busy ? (operation=="find" ? "Searching…":writing ? "Preparing PDF…":"Loading…"):hint
            let w=min(area.w-20,gpu.measure(text,12)+26)
            let r=Box(area.cx-w/2,area.bottom-40,w,27)
            gpu.rect(r,0x191a1c,9,0.90)
            gpu.text(gpu.fittedMiddle(text,w-18,12),r.cx,r.cy,12,0xffffff,center:true)
        }
        return area
    }
}
