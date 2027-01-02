import PacificNativeKit
import Glibc
import FoundationEssentials

func typesetReply(_ view:Editor,_ body:String,_ size:Int) {
    let buffer=ReplyText(body).buffer
    view.buffer=buffer
    view.lettering={i in
        let mark=buffer.styles[i]
        if mark & ReplyText.code != 0 {return (.mono,size-1,ChatTheme.current.code)}
        if mark & ReplyText.heading != 0 {return (.semibold,size+3,nil)}
        if mark & ReplyText.bullet != 0 {return (.bold,size+1,tint)}
        return (mark==1 ? .semibold:mark==2 ? .italic:.regular,size,nil)
    }
}

final class ChatMessage {
    var ref="",reportFile="",review:String?
    var destination:ReportDestination?
    let role:String,view:Editor
    let updates:Bool
    private var chart:ChatChart?
    let figure:AnswerFigure?,canIllustrate:Bool
    var change:ChangeCard?
    var extra:Int {change != nil ? ChangeCard.rows:figure != nil ? 12:chart?.rows ?? 0}
    init(_ role:String,_ value:String,points:[InsightPoint]?=nil,figure:AnswerFigure?=nil,facts:Bool=false) {
        self.figure=figure;canIllustrate=role != "You" && !facts && figure==nil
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
            typesetReply(view,body,14)
        }
        let words=value.lowercased()
        updates=words.contains("software update") || words.contains("system update") ||
            (role=="You" && words.split(whereSeparator:{!$0.isLetter}).contains(where:{$0=="updates" || $0=="update"}))
    }
    var text:String {view.saved}
    var speaker:String {role=="You" || role=="On this computer" || role.hasPrefix("What Nautica AI sees") ? role:"Nautica Assistant"}

    func header(_ b:Box,latest:Bool) {
        let mine=role=="You",label=mine ? 0xffffff:ink
        var right=b.right-5
        func tool(_ title:String,menu:Bool=false,enabled:Bool=true,primary:Bool=false,_ run:@escaping (Box)->Void) {
            let gap=menu ? 16:0,w=gpu.measure(title,12,face:.medium)+20+gap
            let box=Box(right-w,b.cy-12,w,24)
            right=box.x-5
            let hover=enabled && button(box){run(box)}
            if primary && enabled {gpu.rect(box,tint,6)}
            if hover {gpu.rect(box,label,6,0.14)}
            if on("contrast") {gpu.outline(box,6,label,0.5)}
            // Quiet until pointed at. The message is what matters.
            let color=primary && enabled ? 0xffffff:mine || hover ? label:muted
            let alpha:Float=enabled ? 1:0.45
            gpu.controlLabel(title,box.child(0,0,box.w-gap,box.h),12,color,alpha:alpha)
            if menu {gpu.icon("pk-down",box.right-16,box.cy,14,color,alpha)}
        }
        if destination != nil {
            if !reportFile.isEmpty {
                tool("Show in Finder",primary:latest){_ in
                    guard volume.permissions(self.reportFile) != nil else {complain("The report has moved or was removed.");return}
                    navigate(NativeVolume.parent(self.reportFile))
                    selectedItem="local:"+self.reportFile
                }
            }
            tool("Save As…",enabled:!insightBusy,primary:latest && reportFile.isEmpty){_ in saveChatReport(self,choose:true)}
            tool("Preview",enabled:!insightBusy){_ in inspectRef(self.ref)}
        } else {
            tool("Copy"){_ in pasteboard=self.text}
            if updates {tool("Software Update…"){_ in settingsPage("update")}}
            else if role=="You" {tool("Edit"){_ in editQuestion(self.text)}}
            else if !ref.isEmpty {tool("Preview"){_ in inspectRef(self.ref)}}
            if latest,review != nil,answererID=="codex",aiFacts,!on("aiPrivate") {
                tool("Check online…",enabled:!chatWorking){_ in checkNetworkSources(self)}
            }
            if canIllustrate {tool("Illustrate",menu:true,enabled:!chatWorking){titlePopup($0,figureItems(self))}}
        }
        let available=max(1,right-b.x-15)
        gpu.text(gpu.fitted(speaker,available,13,face:.semibold),b.x+11,b.cy,13,label,face:.semibold)
    }
    func visual(_ box:Box,large:Bool,latest:Bool) {
        if let change {change.draw(box,latest:latest);return}
        if let chart {chart.draw(box);return}
        figure?.preview(box,large:large)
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
    private func selectable(_ view:Editor,in box:Box,editable:Bool,mine:Bool=false) {
        button(box) {
            self.focus(editable ? nil:view)
            view.point(pointerX,pointerY,drag:false)
            slide={x in view.point(x,pointerY,drag:true)}
        }
        view.drawText(focused:editable && page=="assistant" && selected==nil,ink:mine ? 0xffffff:ink,selected:0xffffff,mark:mine ? Color(0,0.4):Color(tint))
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
            total+=view.rows.count+4+message.extra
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
            let view=message.view,top=y+height*3
            y=top+(view.rows.count+message.extra+1)*height
            if y<=body.y || top-54>=body.bottom {continue}
            gpu.clipped(body){
                let box=Box(view.area.x-11,top-54,view.area.w+22,y-top+49)
                let theme=ChatTheme.current
                gpu.rect(box,message.role=="You" ? theme.mine:theme.reply,13)
                if message.role != "You" || on("contrast") {gpu.outline(box,13,on("contrast") ? ink:stroke,on("contrast") ? 0.6:1)}
                if message.extra>0 {
                    let visual=Box(view.area.x,top+view.rows.count*height+6,view.area.w,message.extra*height-5)
                    if visual.bottom>body.y && visual.y<body.bottom {
                        message.visual(visual,large:message===messages.last && page=="assistant" && overlay.isEmpty,latest:message===messages.last)
                    }
                }
            }
            let header=Box(view.area.x-5,top-48,view.area.w+10,34)
            if header.y>=body.y && header.bottom<=body.bottom {message.header(header,latest:message===messages.last && draft.buffer.chars.isEmpty && !chatWorking)}
            let skip=max(0,(body.y+6-top)/height)
            let start=top+skip*height
            let count=min(view.rows.count-skip,(body.bottom-start-4)/height)
            if count<=0 {continue}
            view.area=Box(view.area.x,start,view.area.w,height*count)
            view.offset=skip;view.reveal=false
            shown.append(view)
            selectable(view,in:view.area.child(-8,-3,view.area.w+8,view.area.h+6),editable:false,mine:message.role=="You")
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
