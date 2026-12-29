import AppKit
import Foundation

extension NSColor {
    convenience init(_ rgb:Int) {
        self.init(srgbRed:CGFloat(rgb>>16&255)/255,green:CGFloat(rgb>>8&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
    }
}

extension Machine {
    var system:String {disk ? (media.isEmpty ? "UEFI disk":"ISO installer") : (kind=="primary" ? "Linux 7.3.11":"Linux 6.18.71 LTS")}
    var subtitle:String {system+"   /   "+(disk ? "Private QCOW2 disk":"RAM session")}
}

@MainActor extension Board {
    func paint(){
        guard let c=NSGraphicsContext.current?.cgContext else{return}
        hits=[]
        let l=layout,w=l.width,h=l.height,p=l.pad,hero=l.banner,list=l.list,hw=l.hardware
        let dark=NSApp._isDark
        func tone(_ light:Int,_ night:Int)->NSColor {NSColor(dark ? night:light)}
        let white=NSColor(0xffffff),bg=tone(0xf2f5fa,0x111c2c),paper=tone(0xffffff,0x1c2a3f)
        let ink=tone(0x172c48,0xecf3ff),muted=tone(0x596e89,0xa8bcd6),border=tone(0xdee6f0,0x324561)
        let soft=tone(0xedf2f8,0x2b405b),active=tone(0xeaf2ff,0x243e64),accent=tone(0x205eac,0x90c6ff)
        let ok=tone(0x0b725b,0x76e8cf),mint=tone(0xddf7ef,0x173f42),red=tone(0xb33836,0xffaaa1)
        let blue=NSColor(0x1065ed),aqua=NSColor(0x87dbfa)
        func rect(_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,_ height:CGFloat)->CGRect {
            CGRect(x:x,y:y,width:width,height:height)
        }
        func text(_ string:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor,_ width:CGFloat=180,_ bold:Bool=false,_ align:NSTextAlignment = .left){
            let font=NSFont.systemFont(ofSize:size,weight:bold ? .semibold:.regular)
            c._text(string.replacingOccurrences(of:"\n",with:" "),font,color,x:x,baseline:y+font._drop,width:max(1,width),align:align)
        }
        func symbol(_ name:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ color:NSColor){
            NSImage(systemSymbolName:name,accessibilityDescription:nil)?._draw(rect(x,y,size,size),
                [Double(color.redComponent),Double(color.greenComponent),Double(color.blueComponent),1])
        }
        func control(_ id:String,_ box:CGRect,_ action:@escaping()->Void){
            hits.append(Hit(id:id,rect:box,invoke:action))
            if hover==id || pressed==id {
                c._fill(box,NSColor(srgbRed:0.35,green:0.63,blue:1,alpha:pressed==id ? 0.23:0.12),radius:9)
            }
            if focus==id {
                c.setStrokeColor(NSColor(0x55a1ff).cgColor);c.setLineWidth(2)
                c.addPath(CGPath(roundedRect:box.insetBy(dx:-2,dy:-2),cornerWidth:10,cornerHeight:10,transform:nil))
                c.strokePath()
            }
        }
        func button(_ title:String,_ x:CGFloat,_ y:CGFloat,_ width:CGFloat,primary:Bool=false,enabled:Bool=true,action:@escaping()->Void){
            let box=rect(x,y,width,34)
            c._fill(box,primary && enabled ? blue:soft,radius:9)
            text(title,box.midX,box.midY,13,enabled ? (primary ? white:ink):muted,width-8,true,.center)
            if enabled {control(title,box,action)}
        }
        func pill(_ title:String,_ right:CGFloat,_ cy:CGFloat,_ color:NSColor,_ fill:NSColor) {
            let width=ceil(NSFont.systemFont(ofSize:12,weight:.semibold)._width(title))+33
            c._fill(rect(right-width,cy-13,width,26),fill,radius:13)
            c._fill(rect(right-width+10,cy-3,6,6),color,radius:3)
            text(title,right-width+22,cy,12,color,width-28,true)
        }
        func panel(_ box:CGRect){
            c._fill(box,border,radius:16)
            c._fill(box.insetBy(dx:1,dy:1),paper,radius:15)
        }
        let bar=l.header/2
        c._fill(bounds,bg)
        c._fill(rect(0,0,w,l.header),paper)
        c._fill(rect(0,l.header-1,w,1),border)
        c._fill(rect(p,bar-15,31,31),NSColor(0x1f69f7),radius:10)
        text("N",p+15.5,bar,19,white,27,true,.center)
        text("Nautica OS",p+41,bar,16,ink,108,true)
        c._fill(rect(p+149,bar-10,1,20),border)
        text("VM Manager",p+167,bar,15,ink,145,true)
        control("About",rect(p-4,bar-18,142,36)){Manager.showAbout()}
        button("Firmware Lab",w-p-218,bar-17,121){self.lab()}
        button("Refresh",w-p-87,bar-17,87,enabled:canAct){self.request()}
        let titleY=(hero.minY+l.header)/2
        text("Virtual machines",p,titleY-11,26,ink,w-240,true)
        if let r=info {
            text("Local session    /    libvirt "+r.session+"    /    QEMU "+r.qemu,p+1,titleY+16,13,muted,w-230)
            pill(r.kvm ? "KVM available":"KVM unavailable",w-p,titleY,r.kvm ? ok:red,r.kvm ? mint:soft)
        } else {
            text("Local session",p+1,titleY+16,13,muted)
        }
        c.saveGState()
        c.addPath(CGPath(roundedRect:hero,cornerWidth:18,cornerHeight:18,transform:nil));c.clip()
        if let gradient=CGGradient(colorsSpace:nil,colors:[0x10213b,0x173662,0x0e2349].map{NSColor($0).cgColor},locations:nil) {
            c.drawLinearGradient(gradient,start:hero.origin,end:CGPoint(x:hero.maxX,y:hero.maxY),options:[])
        } else {c._fill(hero,NSColor(0x10213b))}
        let art=min(hero.width*0.46,hero.height*2.2)
        chip?._draw(rect(hero.maxX-art,hero.midY-art/4.4,art,art/2.2),nil)
        c.restoreGState()
        let left=hero.minX+(w<860 ? 21:29),space=hero.maxX-art-left-6
        let top=hero.minY+(hero.height<160 ? 21:28)
        let buttons=hero.maxY-(hero.height<160 ? 49:58)
        guard let r=info,let m=machine else {
            let failed = !problem.isEmpty
            text("LOCAL SESSION",left,top,11,aqua,space,true)
            text(failed ? "Connection interrupted":info==nil ? "Connecting to libvirt…":"Your library is empty",left,hero.midY-8,24,white,space,true)
            if failed {button("Reconnect",left,buttons,120,primary:true){self.request()}}
            else if info != nil {button("New or Import…",left,buttons,146,primary:true){self.add()}}
            text(problem,p+1,hero.maxY+27,14,red,hero.width)
            return
        }
        text("Q35    /    "+m.state.uppercased(),left,top,12,m.state=="Running" ? NSColor(0x7af4ce):aqua,space,true)
        text(m.name,left,top+(hero.height<160 ? 27:34),hero.height<160 ? 25:30,white,space,true)
        text(m.subtitle,left,top+(hero.height<160 ? 53:65),13,NSColor(0xc5d8f1),space)
        if m.off {
            button("Start VM",left,buttons,106,primary:true,enabled:r.kvm && canAct){self.request("start")}
            button("Check",left+116,buttons,77,enabled:canAct){self.request("check")}
        } else if m.state=="Running" || m.state=="Paused" {
            let pause=m.state=="Paused"
            button(pause ? "Resume":"Pause",left,buttons,97,primary:true,enabled:canAct){self.request(pause ? "resume":"pause")}
            if !pause {button("Shut Down",left+107,buttons,101,enabled:canAct){self.request("shutdown")}}
        }
        let extraX=left+(m.off ? 203:m.state=="Running" ? 218:m.state=="Paused" ? 107:0)
        if !m.disk {button("Login Code",extraX,buttons,104){self.code()}}
        else if !m.media.isEmpty && m.off {button("Eject ISO",extraX,buttons,100,enabled:canAct){self.request("eject")}}
        panel(list);panel(hw)
        let x=list.minX+19,head=list.minY+25
        text("Library",x,head,17,ink,120,true)
        let count=r.machines.count,cap=l.capacity
        if cap != lastCapacity,let i=r.machines.firstIndex(where:{$0.id==m.id}) {
            offset=l.reveal(i,offset:offset,count:count)
        }
        lastCapacity=cap
        let first=l.start(offset,count:count)
        let range=first..<min(first+cap,count)
        let total=count>cap ? "\(first+1)–\(range.upperBound) of \(count)" : "\(count) machines"
        text(total,list.maxX-19,head,12,muted,list.width-143,false,.right)
        for i in range {
            let item=r.machines[i],selected=item.id==m.id
            let row=rect(list.minX+10,list.minY+47+CGFloat(i-first)*l.rowHeight,list.width-20,l.rowHeight-4)
            if selected {c._fill(row,active,radius:10)}
            c._fill(rect(row.minX+10,row.midY-16,32,32),selected ? paper:soft,radius:9)
            symbol(item.disk ? "externaldrive":"desktopcomputer",row.minX+16,row.midY-10,20,accent)
            let tx=row.minX+53
            text(item.name,tx,row.midY-9,14,ink,row.width-152,true)
            text(item.system,tx,row.midY+10,12,muted,row.width-147)
            let running=item.state=="Running"
            pill(item.state,row.maxX-9,row.midY,running ? ok:muted,running ? mint:selected ? paper:soft)
            if canAct {control(item.id,row){self.choose(i)}}
        }
        button("+   New or Import…",x,list.maxY-49,159,enabled:canAct){self.add()}
        if count>cap {
            button("‹",list.maxX-100,list.maxY-49,35,enabled:first>0){self.offset=max(0,first-cap)}
            button("›",list.maxX-57,list.maxY-49,35,enabled:range.upperBound<count){self.offset=min(count-cap,first+cap)}
        }
        let hx=hw.minX+19,right=hw.maxX-19
        text("Virtual hardware",hx,head,17,ink,181,true)
        text(m.off ? "Select a value":"Locked",right,head,12,muted,hw.width-218,false,.right)
        let rh=min(46,floor((hw.height-80)/4))
        let settings=[("Processors","\(m.cpus) vCPU","cpus"),("Memory","\(m.ram) GB","ram"),("Network",m.net ? "User NAT":"Offline","net"),("Auto Arc",m.arc ? "On":"Off","arc")]
        for (i,setting) in settings.enumerated(){
            let y=hw.minY+47+CGFloat(i)*rh,cy=y+rh/2
            let editable=m.off && (i != 2 || m.disk) && canAct
            c._fill(rect(hx,y,right-hx,1),border)
            text(setting.0,hx,cy,13,ink,135)
            text(setting.1,right-(editable ? 16:0),cy,13,editable ? accent:muted,118,true,.right)
            if editable {
                text("›",right,cy,18,accent,13,true,.right)
                control(setting.2,rect(hx-7,y+2,hw.width-24,rh-4)){self.request(setting.2)}
            }
        }
        let end=hw.minY+47+4*rh
        c._fill(rect(hx,end,right-hx,1),border)
        text(m.attached ? "Intel Arc A380 and audio attached":r.gpu,hx,(hw.maxY+end)/2,12,r.ready ? ok:muted,right-hx)
        let note=problem.isEmpty ? message:problem
        let footer=note.isEmpty ? (m.arc ? "Auto Arc uses virtual graphics until both devices are ready.":"Virtual graphics    /    Clipboard sharing off    /    Automatic reconnect"):note
        text(footer,p+1,h-l.footer/2,12,problem.isEmpty ? muted:red,hero.width)
    }
}
