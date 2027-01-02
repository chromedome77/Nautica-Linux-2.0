import PacificNativeKit
import Glibc

extension UIFix {
    private func id(_ key:String)->ControlID {ControlID(windowScope("uifix"),"uifix."+key)}
    func draw(_ b:Box) {
        gpu.text("UI Fix",b.cx,b.y+22,15,ink,true,center:true)
        let root=b.child(16,48,b.w-32,b.h-64)
        let w=max(306,min(392,root.w*38/100))
        let left=root.child(0,0,root.w-w-12,root.h)
        let right=Box(left.right+12,root.y,w,root.h)
        card(left,12,colors.card.rgb,stroke)
        card(right,12,colors.card.rgb,stroke)
        gpu.clipped(left){canvas(left.inset(14))}
        gpu.clipped(right){discussion(right.inset(14))}
    }
    private func canvas(_ b:Box) {
        let area=b.child(0,42,b.w,b.h-143)
        let bar=b.child(0,0,b.w,28)
        gpu.text(before==nil ? "Selection":"Review",b.x,bar.cy,15,ink,true)
        if before != nil {
            smallButton(Box(b.x+64,b.y,64,28),zoom ? "Fit":"Zoom",id:id("zoom")){
                self.zoom.toggle();self.panX=0;self.panY=0;dirty()
            }
            smallButton(Box(b.right-218,b.y,110,28),"Select Area…",enabled:!busy,id:id("before")){self.select()}
            let more=Box(b.right-100,b.y,100,28)
            smallButton(more,"Add…",menu:.down,enabled:!busy,id:id("add")){
                titlePopup(more,[
                    MenuItem("Open Before…"){self.open(false)},
                    MenuItem("Capture After…"){self.select(true)},
                    MenuItem("Open After…"){self.open(true)}])
            }
        }
        gpu.rect(area,ink,9,dark ? 0.05:0.035)
        if let before {
            let names=["Before"]+(hasSketch ? ["AI sketch"]:[])+(after==nil ? []:["Compare","After"])
            let modes=[0]+(hasSketch ? [1]:[])+(after==nil ? []:[3,2])
            let segment=Box(area.cx-min(150,area.w/2-10),area.y+10,min(300,area.w-20),28)
            if names.count>1 {
                segmentedControl(segment,names,modes.firstIndex(of:current) ?? 0,key:"uiFix.preview"){self.current=modes[$0];dirty()}
            } else {
                gpu.text("Before",area.cx,segment.cy,13,ink,center:true,face:.semibold)
            }
            let view=area.child(10,46,area.w-20,area.h-84)
            let item=current==2 ? (after ?? before):before
            gpu.clipped(view){preview(view,before,item)}
            let text=zoom ? "2×  ·  Drag the image to pan":current==3 ? "Before    ·    Drag the divider    ·    After":current==1 ? "Proposed layout  ·  No changes applied":item.context
            gpu.text(gpu.fitted(text,area.w-18,12),area.cx,area.bottom-17,12,muted,center:true)
        } else {
            let cy=area.cy
            if area.h>=220 {
                let example=Box(area.cx-78,cy-95,156,72)
                card(example,10,tile,stroke)
                gpu.rect(example.child(14,16,78,7),muted,3,0.68)
                gpu.rect(example.child(14,31,50,5),muted,2,0.4)
                gpu.rect(example.child(14,46,110,5),muted,2,0.4)
                let cut=example.child(101,6,68,35)
                gpu.rect(cut,tint,6,0.12);gpu.outline(cut,6,tint)
                gpu.rect(cut.inset(7),tint,5)
                for x in [cut.x,cut.right] {for y in [cut.y,cut.bottom] {card(Box(x-3,y-3,7,7),2,tile,tint)}}
            }
            let top=cy+(area.h>=220 ? 8:-44)
            gpu.text("What would you change?",area.cx,top,17,ink,true,center:true)
            gpu.text("Select a control, a panel or a whole window.",area.cx,top+25,13,muted,center:true)
            smallButton(Box(area.cx-117,top+50,118,30),"Select Area…",enabled:!busy,primary:true,id:id("before")){self.select()}
            smallButton(Box(area.cx+9,top+50,108,30),"Open Image…",enabled:!busy,id:id("open")){self.open(false)}
        }
        let labels=Box(b.x,area.bottom+12,b.w,28)
        gpu.text("Scope",labels.x,labels.cy,13,ink,face:.semibold)
        segmentedControl(Box(b.right-168,labels.y,168,28),scopes,scope,enabled:!waiting,key:"uiFix.scope"){i in
            self.scope=i;self.notice="";dirty()
        }
        let heading=scope==0 ? "One control or detail":"A screen or shared pattern"
        gpu.text(heading,b.x,b.bottom-34,13,ink,face:.medium)
        let hint=scope==0 ? "Padding, alignment, size or color":"Layout, navigation or behavior"
        gpu.text(gpu.fitted(hint,b.w-(before==nil ? 0:136),12),b.x,b.bottom-12,12,muted)
        if before != nil {
            smallButton(Box(b.right-128,b.bottom-40,128,30),after==nil ? "Capture After…":"Retake After…",enabled:!busy,id:id("after")){self.select(true)}
        }
    }
    private func preview(_ view:Box,_ before:Snapshot,_ item:Snapshot) {
        for loaded in loader.take() {
            guard let shot=snapshots.first(where:{$0.image==loaded.path}) else {continue}
            shot.texture=gpu.loadReviewPhoto(loaded)
            shot.w=Int(loaded.width);shot.h=Int(loaded.height)
        }
        let targets=current==3 ? snapshots:[item]
        guard targets.allSatisfy({$0.texture != 0}) else {
            let loading=targets.allSatisfy{access($0.image,R_OK)==0}
            gpu.text(loading ? "Preparing preview…":"Reopen the image to preview it.",view.cx,view.cy,13,muted,center:true)
            return
        }
        func frame(_ snap:Snapshot)->Box {
            let fit=CameraLayout.fit(view,snap.w,snap.h)
            guard zoom else {return fit}
            func clamp(_ n:Int,_ range:Int)->Int {max(-max(0,range),min(max(0,range),n))}
            let x=clamp(panX,fit.w-view.w/2),y=clamp(panY,fit.h-view.h/2)
            return Box(view.cx-fit.w+x,view.cy-fit.h+y,fit.w*2,fit.h*2)
        }
        if zoom {
            button(view){
                let origin=frame(item),x=pointerX,y=pointerY
                slide={p in
                    self.panX=origin.cx-view.cx+p-x
                    self.panY=origin.cy-view.cy+pointerY-y
                }
            }
        }
        func show(_ snap:Snapshot){gpu.rect(frame(snap),0xffffff,4,1,snap.texture,V(0,0,1,1))}
        if current==1,let proposal {sketch(proposal,frame(before));return}
        guard current==3,let after else {show(item);return}
        let a=frame(before),b=frame(after)
        let box=Box(min(a.x,b.x),min(a.y,b.y),max(a.right,b.right)-min(a.x,b.x),max(a.bottom,b.bottom)-min(a.y,b.y)).intersection(view)
        let x=box.x+box.w*split/1000
        gpu.clipped(Box(box.x,box.y,x-box.x,box.h)){show(before)}
        gpu.clipped(Box(x,box.y,box.right-x,box.h)){show(after)}
        gpu.rect(Box(x-2,box.y,4,box.h),0xffffff,1,0.75)
        gpu.rect(Box(x-1,box.y,2,box.h),tint,1)
        gpu.rect(Box(x-14,box.cy-14,28,28),tint,14)
        for d in [-1,1] {symbol(d<0 ? "back":"forward",x+d*5,box.cy,13,0xffffff)}
        button(zoom ? Box(x-14,box.y,28,box.h):box.inset(-5)){
            let move:(Int)->Void={p in self.split=max(0,min(1000,(p-box.x)*1000/max(1,box.w)));dirty()}
            move(pointerX);slide=move
        }
    }
    private func sketch(_ proposal:FixProposal,_ frame:Box) {
        gpu.rect(frame,panel,6)
        gpu.clipped(frame){
            for e in proposal.elements {
                let r=frame.child(e.x*frame.w/1000,e.y*frame.h/1000,max(1,e.w*frame.w/1000),max(1,e.h*frame.h/1000))
                let radius=min(7,min(r.w,r.h)/3)
                switch e.kind {
                case "card":card(r,radius,tile,stroke)
                case "line","bar":gpu.rect(r,e.kind=="line" ? stroke:tint,radius)
                case "primary","button":
                    if e.kind=="primary" {gpu.rect(r,tint,radius)} else {card(r,radius,tile,stroke)}
                    let s=max(8,min(13,r.h*2/3))
                    gpu.clipped(r){gpu.controlLabel(gpu.fitted(e.text,r.w-4,s,face:.medium),r,s,e.kind=="primary" ? 0xffffff:ink)}
                default:
                    let s=max(8,min(e.kind=="title" ? 16:13,r.h*3/4))
                    let face:Typeface=e.kind=="title" ? .semibold:.regular
                    gpu.clipped(r){gpu.text(gpu.fitted(e.text,r.w,s,face:face),r.x,r.cy,s,e.kind=="detail" ? muted:ink,face:face)}
                }
            }
        }
    }
    private func discussion(_ b:Box) {
        gpu.text("Design chat",b.x,b.y+14,15,ink,true)
        smallButton(Box(b.right-100,b.y,100,28),"Copy Brief",enabled:before != nil && (ready || !turns.isEmpty),id:id("copy")){self.copyBrief()}
        let estimate=b.child(0,41,b.w,54)
        gpu.rect(estimate,tint,8,0.085)
        gpu.text("Difficulty & time",estimate.x+12,estimate.y+15,12,muted)
        let label=proposal?.estimate ?? (scope==0 ? "Easy   ·   10–30 min":"Moderate   ·   1–4 hr")
        gpu.text(label,estimate.x+12,estimate.bottom-17,14,ink,face:.semibold)
        let badge=proposal==nil ? "Rough guide":"AI estimate"
        gpu.text(badge,estimate.right-12-gpu.measure(badge,11),estimate.y+15,11,muted)
        let sendBox=Box(b.right-110,b.bottom-30,110,30)
        let field=Box(b.x,sendBox.y-84,b.w,74)
        let status=waiting ? "Codex is reviewing…":insightBusy ? "Preparing the image locally…":notice
        let statusLines=Array(assistantWrap(status,b.w).prefix(3))
        let space=status.isEmpty ? 0:statusLines.count*17+8
        let body=Box(b.x,estimate.bottom+8,b.w,max(1,field.y-estimate.bottom-16-space))
        gpu.clipped(body){transcript(body)}
        if !status.isEmpty {
            for (i,line) in statusLines.enumerated() {gpu.text(line,b.x,body.bottom+9+i*17,13,muted)}
        }
        let active=page=="uifix" && overlay.isEmpty && !waiting && !alerting && !asking
        card(field,9,colors.pane.rgb,active ? tint:stroke)
        draft.area=field.child(10,(field.h-draft.rowHeight*3)/2,field.w-20,draft.rowHeight*3)
        if prompt.isEmpty {gpu.text(turns.isEmpty ? "Describe the change…":"Refine the proposal…",draft.area.x+2,draft.area.y+draft.rowHeight/2,13,muted)}
        windowTool(field,"uifix.message","Change request",enabled:!waiting){
            self.draft.point(pointerX,pointerY,drag:false)
            slide={x in self.draft.point(x,pointerY,drag:true)}
        }
        draft.drawText(focused:active,ink:ink,selected:0xffffff,mark:Color(tint))
        gpu.text(on("aiPrivate") ? "Private mode":"Codex  ·  Read-only",b.x,sendBox.cy,12,muted)
        if waiting {smallButton(sendBox,"Stop",id:id("stop")){self.stop()}}
        else {smallButton(sendBox,"Ask Codex…",enabled:ready && !insightBusy,primary:true,id:id("send")){self.send()}}
    }
    private func transcript(_ b:Box) {
        if turns.isEmpty {
            let text=before==nil ? "Select an area to discuss with Codex. Captures are saved in Screenshots. Only Send shares a copy online.":"Describe what feels off or try a suggestion. Review the image before sending."
            let lines=assistantWrap(text,b.w-8)
            for (i,line) in lines.enumerated(){gpu.text(line,b.x+2,b.y+15+i*18,13,muted)}
            let examples=scope==0 ? ["Center the label and check padding","Move this action to the top right"]:["Simplify the layout and navigation","Review spacing across this screen"]
            for (i,title) in examples.enumerated() {
                let r=b.child(0,lines.count*18+20+38*i,b.w,30)
                if r.bottom>b.bottom {break}
                let over=windowTool(r,"uifix.idea.\(i)",title,enabled:!waiting){
                    self.draft.insert((self.prompt.isEmpty ? "":" ")+title+".");self.draft.reveal=true;dirty()
                }
                gpu.rect(r,tint,7,over ? 0.12:0.055)
                gpu.controlLabel(gpu.fitted(title,r.w-20,12,face:.medium),r,12,dark ? 0x85c3ff:0x005aba,x:r.x+10)
            }
            return
        }
        if wrappedWidth != b.w {
            wrapped=[];wrappedWidth=b.w
            for turn in turns {
                for (role,body) in [("You",turn.request),("Codex",turn.answer)] {
                    wrapped.append((role,true))
                    wrapped+=assistantWrap(body,b.w-16).map{($0,false)}
                    wrapped.append(("",false))
                }
            }
        }
        let lines=wrapped
        let count=max(1,b.h/18)
        limit=max(0,lines.count-count);offset=min(offset,limit)
        for (i,line) in lines.dropFirst(limit-offset).prefix(count).enumerated() {
            gpu.text(line.0,b.x+2,b.y+10+i*18,13,line.1 ? tint:ink,face:line.1 ? .semibold:.regular)
        }
        if limit>0 {
            let h=max(18,b.h*count/lines.count)
            gpu.rect(Box(b.right-5,b.y+(b.h-h)*(limit-offset)/limit,4,h),muted,2,0.48)
        }
    }
}
