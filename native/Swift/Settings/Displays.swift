import PacificNativeKit

private var chosenDisplay="",showAll=false,menuKind="",menuOffset=0
private var order=[Int]()
private var options=[(String,String)](),chosen=""
private var outputIndex:Int {
    machine?.outputs.firstIndex(where:{$0.name==chosenDisplay}) ?? 0
}
private func preview(_ key:String,_ value:String){
    overlay=""
    requestSystem(["preview",String(outputIndex),key,value])
}
func endDisplayPreview(_ keep:Bool) {
    if systemBusy {return}
    requestSystem([keep ? "keep":"revert"])
}
private func picker(_ row:Box,_ title:String,_ value:String,_ kind:String,_ selected:String,_ items:[(String,String)]){
    let canEdit=items.count>1 && !systemBusy
    gpu.text(title,row.x+13,row.cy,13,ink)
    trailing(value,row.right-(canEdit ? 37:13),row.cy,row.w-188,13,canEdit ? ink:muted)
    if canEdit {
        let x=row.right-22
        gpu.rect(Box(x-9,row.cy-9,18,18),ink,9,0.08)
        symbol("up",x,row.cy-3,11,ink);symbol("down",x,row.cy+3,11,ink)
        button(row){
            options=items;chosen=selected;menuKind=kind
            menuOffset=max(0,min(items.count-10,(items.firstIndex(where:{$0.1==selected}) ?? 0)-4))
            popup("displayActions",row.right-6,row.cy)
        }
    }
}
private func scalePresets(_ b:Box,_ screen:DisplayOutput) {
    let steps=DisplayOutput.scales,paper=desktopPapers[parkedDesktop("settings") ?? activeDesktop]
    var shown=screen.scale
    let w=min(108,(b.w-8)/steps.count)
    for (i,factor) in steps.enumerated() {
        let cell=Box(b.cx-steps.count*w/2+i*w,b.y+3,w,91)
        let percent="\(Int(factor*100))%",current=screen.scale==factor
        let over=windowTool(cell,"display.scale."+percent,"Scale "+percent+", "+screen.workspace(at:factor),enabled:!systemBusy,checked:current){
            if !current {preview("scale",String(factor))}
        }
        if over {shown=factor}
        let frame=cell.child(5,5,w-10,58)
        if current || over {gpu.rect(frame.inset(-3),tint,9,current ? 1:0.35)}
        gpu.rect(frame,dark ? 0x254361:0x93c2d6,6)
        gpu.wallpaperPreview(paper,frame,6)
        gpu.outline(frame,6,ink,0.15)
        let k=min(Int(16*factor),(frame.w-6)/2),window=Box(frame.cx-k,frame.cy-k*2/3,2*k,k*4/3)
        gpu.rect(window,0xffffff,3)
        gpu.rect(window.child(0,0,window.w,k/4),0xe0e5ed,2)
        for j in 0..<3 {gpu.rect(window.child(3+4*j,k/8-1,2,2),0x8090a4,1)}
        gpu.text("Aa",window.cx,window.cy+k/8,k*2/3,0x223046,center:true,face:.semibold)
        gpu.text(percent,cell.cx,cell.y+79,12,current ? tint:ink,center:true,face:current ? .bold:.regular)
    }
    let y=b.y+108
    if !systemNotice.isEmpty && !systemBusy && shown==screen.scale {
        gpu.text(gpu.fitted(systemNotice,b.w-16,12),b.cx,y,12,ink,center:true)
        return
    }
    gpu.text("Larger Text",b.x+8,y,12,muted)
    trailing("More Space",b.right-8,y,b.w/3,12,muted)
    let space=screen.workspace(at:shown)
    let hint="Looks like "+space
    gpu.text(gpu.measure(hint,12)<b.w-195 ? hint:space,b.cx,y,12,ink,center:true)
}
func displayPane(_ b:Box){
    let outputs=machine?.outputs ?? []
    let screen=outputs.isEmpty ? nil:outputs[outputIndex]
    let all=screen?.resolutions ?? []
    var list=Array(all.prefix(3))
    if let current=screen?.current,!list.contains(current),!list.isEmpty {list[list.count-1]=current}
    if showAll {list=all}
    let rows=max(1,list.count),cols=min(3,max(1,outputs.count))
    let lines=max(1,(outputs.count+cols-1)/cols)
    let split=142*lines,top=split+(screen==nil ? 0:128)
    let boxHeight=90+rows*26
    let extra=screen?.adaptive == nil ? 0:1
    let required=top+boxHeight+277+extra*41
    settingsScroll(b,required){p in
        for i in 0..<max(1,outputs.count) {
            let s=outputs.isEmpty ? nil:outputs[i]
            let n=min(cols,max(1,outputs.count-i/cols*cols))
            let w=min(174,p.w/n)
            let cell=Box(p.cx-n*w/2+(i%cols)*w,p.y+(i/cols)*142,w,138)
            let portable=s?.builtIn ?? false
            let imageWidth=min(w-25,portable ? 124:132)
            let h=imageWidth*61/100
            let active=i==outputIndex
            machineArtwork(Box(cell.cx-imageWidth/2,cell.y+91-h,imageWidth,h),portable:portable)
            let title=s?.title ?? "Native session"
            let duplicates=outputs.filter{$0.title==title}.count>1
            let label=title+(duplicates ? " (\(i+1))":"")
            gpu.text(gpu.fitted(label,w-6,14,face:.semibold),cell.cx,cell.y+112,14,active ? ink:muted,true,center:true)
            if active && outputs.count>1 {gpu.rect(Box(cell.cx-16,cell.bottom-5,32,3),tint,2)}
            button(cell){chosenDisplay=s?.name ?? "";showAll=false;scroll=0}
        }
        gpu.rect(p.child(-1,split-1,p.w+2,1),colors.s_line.rgb)
        if let screen {scalePresets(p.child(0,split+4,p.w,124),screen)}
        let modes=p.child(0,top+6,p.w,boxHeight)
        card(modes,12,tile,colors.s_line.rgb)
        let r=modes.child(0,0,p.w,43)
        settingValue(r,"Use as",screen==nil ? "Session preview":outputs.count>1 ? "Extended display":"Single display")
        gpu.rect(r.child(12,r.h,r.w-24,1),colors.s_line.rgb)
        for i in 0..<rows {
            let line=modes.child(11,50+i*26,p.w-22,26)
            if let s=screen,!list.isEmpty {
                let id=list[i],m=s.modes[id],active=id==s.current
                let recommended=s.modes.contains{$0.preferred && $0.size==m.size}
                let over = !active && !systemBusy && button(line){preview("mode",String(id))}
                if active || over {gpu.rect(line,active ? tint:ink,6,active ? 0.13:0.06)}
                if active {symbol("check",line.right-14,line.cy,15,tint)}
                gpu.text(m.size+(recommended ? " (Default)":""),line.x+10,line.cy,14,ink)
            } else {gpu.text("\(width*gpu.scale) × \(height*gpu.scale)",line.x+10,line.cy,14,ink)}
        }
        let bottom=modes.child(0,boxHeight-38,p.w,38)
        if all.count>3 {option(bottom,"Show all resolutions",showAll){showAll.toggle()}}
        else {gpu.text(screen==nil ? "Host display modes unavailable.":"All available resolutions shown",bottom.x+14,bottom.cy,12,muted)}
        let properties=SettingsGroup(p,4+extra,pitch:41,offset:top+boxHeight+21)
        properties.draw()
        let transforms=[("Standard","normal"),("90°","90"),("180°","180"),("270°","270")]
        let scales=DisplayOutput.scales.reversed().map{("\(Int($0*100))%",String($0))}
        if let s=screen {
            settingValue(properties.row(0),"Display",s.name+(s.inches>0 ? "  ·  \(s.inches)-inch":""))
            picker(properties.row(1),"Refresh rate",s.active.hertz,"mode",String(s.current),s.rates.map{(s.modes[$0].hertz,String($0))})
            picker(properties.row(2),"Rotation",transforms.first(where:{$0.1==s.transform})?.0 ?? s.transform,"rotate",s.transform,transforms.contains(where:{$0.1==s.transform}) ? transforms:[])
            if let adaptive=s.adaptive {
                let virtual=["HEADLESS-","WL-","X11-"].contains{ s.name.hasPrefix($0) }
                if virtual {settingValue(properties.row(4),"Variable refresh","Managed by host")}
                else if safeMode != nil && !adaptive {settingValue(properties.row(4),"Variable refresh","Off in Safe Mode")}
                else {
                    onOff(properties.row(4),"Variable refresh",adaptive,key:"display.adaptive",enabled:!systemBusy){
                        preview("adaptive",$0 == .on ? "1":"0")
                    }
                }
            }
            picker(properties.row(3),"Scale","\(Int((s.scale*100).rounded()))%","scale",String(s.scale),scales)
        } else {
            for (i,title) in ["Display","Refresh rate","Rotation","Scale"].enumerated() {
                settingValue(properties.row(i),title,["Native session","Managed by host","Managed by host","\(gpu.scale*100)%"][i])
            }
        }
        let y=properties.box.bottom+15
        smallButton(Box(p.right-112,y,112,26),"Night Shift…"){overlay="nightShift"}
        smallButton(Box(p.right-231,y,108,26),"Advanced…"){showDisplayWidget()}
        if outputs.count>1 {
            smallButton(Box(p.x,y,99,26),"Arrange…",enabled:!systemBusy){
                order=outputs.indices.sorted{outputs[$0].x<outputs[$1].x};overlay="displayArrange"
            }
        }
        smallButton(Box(p.x+(outputs.count>1 ? 107:0),y,84,26),"Refresh",enabled:!systemBusy){requestSystem()}
        let note=systemBusy ? "Reading display settings…":!systemNotice.isEmpty ? systemNotice:"Display changes revert after 15 seconds unless you confirm them."
        gpu.text(gpu.fitted(note,p.w-6,12),p.x+4,y+47,12,muted)
    }
}
private func showDisplayWidget(){
    activeWidget = .display
    popup("widget",width-14,30)
}
func displayOverlay(_ name:String){
    if name=="displayPreview" {
        let b=Box(width/2-217,height/2-84,434,168)
        button(full){}
        sheet(b)
        if let end=machine?.vrrDeadline {
            let now=frame_time(),left=Int(min(15,max(0,end-now)).rounded(.up))
            if left>0 {pulse_at(end-Double(left)+1.01)}
            gpu.text("Is variable refresh working?",b.x+24,b.y+32,17,ink,true)
            gpu.text("Move the pointer and click Accept to keep it on.",b.x+24,b.y+66,14,ink)
            let note=left>0 ? "Turning off in \(left) \(left==1 ? "second":"seconds").":"Turning off…"
            gpu.text(note,b.x+24,b.y+86,14,muted)
            smallButton(b.child(191,118,110,27),"Turn Off",enabled:!systemBusy){endDisplayPreview(false)}
            smallButton(b.child(314,118,96,27),"Accept",enabled:!systemBusy && left>0,primary:true){
                if frame_time()<end {requestSystem(["accept-vrr"])}
            }
            return
        }
        gpu.text("Keep these display settings?",b.x+24,b.y+32,17,ink,true)
        gpu.text("The previous settings return after 15 seconds",b.x+24,b.y+66,14,ink)
        gpu.text("unless you choose Keep.",b.x+24,b.y+86,14,ink)
        smallButton(b.child(207,118,94,27),"Revert",enabled:!systemBusy){endDisplayPreview(false)}
        smallButton(b.child(314,118,96,27),"Keep",enabled:!systemBusy,primary:true){endDisplayPreview(true)}
    } else if name=="displayActions" {
        let count=min(10,options.count)
        let box=Box(max(8,menuX-216),max(34,min(height-30-count*27,menuY-18)),216,count*27+10)
        shadow(box);card(box,10,panel,stroke)
        for i in 0..<count {
            let choice=options[i+menuOffset]
            let row=box.child(5,5+i*27,206,27)
            let over=button(row){if choice.1==chosen {overlay=""} else {preview(menuKind,choice.1)}}
            if over {gpu.rect(row,tint,6)}
            if choice.1==chosen {symbol("check",row.x+12,row.cy,13,over ? 0xffffff:ink)}
            gpu.text(choice.0,row.x+28,row.cy,13,over ? 0xffffff:ink)
        }
    } else {
        guard let screens=machine?.outputs,order.count==screens.count else {return}
        let b=Box(width/2-295,height/2-138,590,276)
        sheet(b);button(b){}
        gpu.text("Arrange Displays",b.x+22,b.y+29,16,ink,true)
        gpu.text("Use the arrows to place displays side by side, aligned at the top.",b.x+22,b.y+59,13,muted)
        let w=min(174,(b.w-20)/order.count)
        for (i,id) in order.enumerated() {
            let cell=Box(b.cx-w*order.count/2+i*w,b.y+79,w,131)
            let s=screens[id],size=min(108,w-10)
            machineArtwork(Box(cell.cx-size/2,cell.y+67-size*55/100,size,size*55/100),portable:s.builtIn)
            gpu.text(gpu.fitted(s.name,w-6,12),cell.cx,cell.y+85,12,ink,center:true)
            for step in [-1,1] where order.indices.contains(i+step) {
                let x=cell.cx+step*min(22,w/4)
                symbol(step<0 ? "back":"forward",x,cell.y+111,16,tint)
                button(Box(x-11,cell.y+100,22,22)){order.swapAt(i,i+step)}
            }
        }
        smallButton(b.child(376,228,88,26),"Cancel"){overlay=""}
        smallButton(b.child(475,228,92,26),"Preview",primary:true){preview("arrange",order.map(String.init).joined(separator:","))}
    }
}
func scrollDisplayMenu(_ by:Int){menuOffset=max(0,min(options.count-10,menuOffset+by));dirty()}

func nightShiftSheet() {
    let b=Box(width/2-205,height/2-108,410,216)
    sheet(b);button(b){}
    gpu.text("Night Shift",b.x+20,b.y+24,16,ink,true)
    let group=SettingsGroup(b.child(16,47,b.w-32,112),2,pitch:51);group.draw()
    let enable=resetSpace(group.row(0),on("night"),inOverlay:"nightShift"){prefs["night"]="0"}
    option(enable,"Use warmer colors in Nautica OS Native",on("night")){toggle("night")}
    let value=number("warmth",75)
    let row=resetSpace(group.row(1),value != 75,inOverlay:"nightShift"){prefs["warmth"]="75"}
    let rail=row.child(145,14,row.w-162,24)
    gpu.text("Color temperature",row.x+13,row.cy,13,ink)
    gpu.gradient(Box(rail.x,rail.cy-3,rail.w,6),3,Color(0xa7d6ff),Color(0xfff4df),Color(0xffa854))
    card(Box(rail.x+rail.w*value/100-9,rail.cy-9,18,18),9,0xffffff,stroke)
    slider(rail){x in prefs["warmth"]=String(x*100/rail.w)}
    drawResetBadge(b)
    smallButton(b.child(304,172,88,26),"Done",primary:true){overlay=""}
}
