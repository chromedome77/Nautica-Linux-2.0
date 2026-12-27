import PacificNativeKit
import Glibc
import FoundationEssentials

func typesetReply(_ view:Editor,_ body:String,_ size:Int) {
    let buffer=ReplyText(body).buffer
    view.buffer=buffer
    view.lettering={i in
        let mark=buffer.styles[i]
        if mark & ReplyText.code != 0 {return (.mono,size-1,dark ? 0xc0adff:0x6040a2)}
        if mark & ReplyText.heading != 0 {return (.semibold,size+3,nil)}
        if mark & ReplyText.bullet != 0 {return (.bold,size+1,tint)}
        return (mark==1 ? .semibold:mark==2 ? .italic:.regular,size,nil)
    }
}

final class ChatMessage {
    var ref=""
    let role:String,view:Editor
    let updates:Bool
    private var chart:ChatChart?,illustration:String?,savedImage:String?
    var extra:Int {illustration != nil ? 14:chart?.rows ?? 0}
    init(_ role:String,_ value:String,points:[InsightPoint]?=nil,image:String?=nil,facts:Bool=false) {
        self.role=role;view=Editor(value)
        view.size=16
        if role=="You" {
            view.lettering={_ in (.regular,14,nil)}
        } else {
            var body=value
            if facts,prefs["aiCharts"] != "off",let days=DailyReadings(value) {
                chart=ChatChart(days)
                body=days.body
            } else if let points,let series=ChatChart(points) {
                chart=series
                let lines=value.split(separator:"\n",omittingEmptySubsequences:false)
                if lines.count>=points.count {
                    body=lines.dropLast(points.count).joined(separator:"\n")
                    while body.last?.isNewline==true {body.removeLast()}
                    if body.isEmpty {body="Chart"}
                }
            }
            if let image,image.utf8.count==24,image.allSatisfy(\.isHexDigit) {illustration="/run/insights/"+image+".png"}
            typesetReply(view,body,14)
        }
        let words=value.lowercased()
        updates=words.contains("software update") || words.contains("system update") ||
            (role=="You" && words.split(whereSeparator:{!$0.isLetter}).contains(where:{$0=="updates" || $0=="update"}))
    }
    var text:String {view.saved}
    func visual(_ box:Box,large:Bool) {
        if let chart {chart.draw(box);return}
        guard let path=illustration else {return}
        let picture=box.child(0,0,box.w,box.h-38)
        gpu.rect(picture,ink,9,0.04)
        guard access(path,R_OK)==0 else {
            gpu.text("Image preview expired.",picture.cx,picture.cy,13,muted,center:true);return
        }
        if !large || !gpu.photo(path,filling:picture,corner:9) {
            if let (w,h)=gpu.photoSize(path),w>0 {gpu.photo(path,CameraLayout.fit(picture,w,h),9,1)}
        }
        smallButton(Box(box.right-142,box.bottom-30,142,27),savedImage==nil ? "Save to Pictures":"Open Picture"){
            if let saved=self.savedImage {quickLook("local:"+saved);return}
            let target="Pictures/"+volume.unused("Illustration.png",in:"Pictures")
            guard let data=try? Data(contentsOf:URL(filePath:path)),data.count<volume.free,volume.saveNew(Array(data),at:target)
            else {complain("Couldn’t save this picture.");return}
            self.savedImage=target;refreshNativeFiles()
            postNotice("Picture saved",target,"files")
        }
    }
}

final class ChatText {
    var draft=Editor(),search=Editor(),selected:Editor?
    var messages=[ChatMessage]()
    var offset=0,limit=0,fromStart=false
    private var shown=[Editor]()
    var input:Editor {browsingChats ? search:draft}
    var active:Editor {selected ?? input}
    var reply:ChatMessage? {messages.last{$0.role != "You"}}

    func focus(_ view:Editor?=nil) {
        if selected !== view {
            if let b=selected?.buffer {b.move(b.caret)}
            selected=view
        }
        if view != nil {let b=input.buffer;b.move(b.caret)}
    }
    func context(_ x:Int,_ y:Int) {
        focus(browsingChats ? nil:shown.first{$0.area.has(x,y)})
    }
    func resetDraft(_ value:String) {
        draft=Editor(value)
        draft.buffer.move(value.count)
        draft.admits={ [weak self] text in
            guard let b=self?.draft.buffer else {return false}
            if b.text.utf8.count-b.selected.utf8.count+text.utf8.count>3500 {
                complain("The message would exceed 3,500 UTF-8 bytes. Try a shorter passage.")
                return false
            }
            return true
        }
    }
    init() {resetDraft("")}
    private func selectable(_ view:Editor,in box:Box,editable:Bool) {
        button(box) {
            self.focus(editable ? nil:view)
            view.point(pointerX,pointerY,drag:false)
            slide={x in view.point(x,pointerY,drag:true)}
        }
        view.drawText(focused:editable && page=="assistant" && selected==nil,ink:ink,selected:0xffffff,mark:Color(tint))
    }
    func field(_ box:Box,_ hint:String) {
        let view=input
        card(box,9,colors.pane.rgb,page=="assistant" && selected==nil ? tint:stroke)
        view.area=box.child(12,(box.h-(browsingChats ? 1:2)*view.rowHeight)/2,box.w-24,browsingChats ? view.rowHeight:2*view.rowHeight)
        if view.buffer.chars.isEmpty {gpu.text(hint,view.area.x+2,view.area.y+view.rowHeight/2,13,muted)}
        selectable(view,in:box,editable:true)
    }
    func display(_ body:Box,earlier:Bool,load:@escaping ()->Void) {
        let height=20,visible=max(1,(body.h-12)/height)
        var total=earlier ? 3:0,last=0
        for message in messages {
            let view=message.view
            let pad=message.role=="You" ? max(44,body.w/7):24
            view.area=Box(body.x+pad,0,body.w-pad-30,0)
            view.layout()
            last=total
            total+=view.rows.count+3+message.extra
        }
        limit=max(0,total-visible)
        if fromStart {fromStart=false;offset=max(0,limit-last)}
        offset=min(offset,limit)
        let first=limit-offset
        var y=body.y+6-first*height
        shown.removeAll(keepingCapacity:true)
        if earlier {
            if first<2 {smallButton(Box(body.cx-74,max(body.y+3,y+4),148,26),"Load Earlier"){load()}}
            y+=3*height
        }
        for message in messages {
            let view=message.view,top=y+height*2
            y=top+(view.rows.count+message.extra+1)*height
            if y<=body.y || top>body.bottom {continue}
            gpu.clipped(body){
                let box=Box(view.area.x-11,top-31,view.area.w+22,y-top+26)
                gpu.rect(box,message.role=="You" ? tint:ink,13,message.role=="You" ? 0.11:0.035)
                if message.extra>0 {
                    let visual=Box(view.area.x,top+view.rows.count*height+6,view.area.w,message.extra*height-5)
                    if visual.bottom>body.y && visual.y<body.bottom {
                        message.visual(visual,large:message===messages.last && page=="assistant" && overlay.isEmpty)
                    }
                }
            }
            if top-height*2>=body.y {
                gpu.text(message.role,view.area.x,top-17,13,muted,true,limit:body.w-(message.updates ? 262:134))
                if message.updates {
                    smallButton(Box(body.right-230,top-29,141,23),"Software Update…"){settingsPage("update")}
                }
                if !message.updates {
                    if message.role=="You" {smallButton(Box(body.right-152,top-29,62,23),"Edit"){editQuestion(message.text)}}
                    else if !message.ref.isEmpty {smallButton(Box(body.right-162,top-29,73,23),"Preview"){inspectRef(message.ref)}}
                }
                smallButton(Box(body.right-81,top-29,56,23),"Copy"){pasteboard=message.text}
            }
            let skip=max(0,(body.y+6-top)/height)
            let start=top+skip*height
            let count=min(view.rows.count-skip,(body.bottom-start-4)/height)
            if count<=0 {continue}
            view.area=Box(view.area.x,start,view.area.w,height*count)
            view.offset=skip;view.reveal=false
            shown.append(view)
            selectable(view,in:view.area.child(-8,-3,view.area.w+8,view.area.h+6),editable:false)
        }
        if limit>0 {
            let h=max(22,body.h*visible/total)
            gpu.rect(Box(body.right-9,body.y+(body.h-h)*first/limit,5,h),muted,3,0.6)
            button(Box(body.right-14,body.y,14,body.h)){
                slide={_ in self.offset=self.limit-max(0,min(self.limit,(pointerY-body.y-h/2)*self.limit/max(1,body.h-h)))}
                slide?(pointerX)
            }
        }
    }
}
