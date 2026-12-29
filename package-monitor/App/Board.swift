import Foundation
import AppKit

extension NSColor{
    convenience init(_ rgb:Int){
        self.init(srgbRed:CGFloat(rgb>>16&255)/255,green:CGFloat(rgb>>8&255)/255,blue:CGFloat(rgb&255)/255,alpha:1)
    }
}
@MainActor extension Board {
    func paint(){
        guard let c=NSGraphicsContext.current?.cgContext else{return}
        hits=[]
        let w=bounds.width,h=bounds.height,dark=NSApp._isDark
        func color(_ a:Int,_ b:Int)->NSColor{NSColor(dark ? b:a)}
        let bg=color(0xf0f3f7,0x131a24),paper=color(0xffffff,0x1e2836),ink=color(0x182d45,0xf4f7ff)
        let muted=color(0x566b80,0xabbcd1),line=color(0xdde4ec,0x364356),blue=color(0x115cbe,0x8cc5ff)
        let accent=NSColor(0x0967da),white=NSColor(0xffffff),soft=color(0xf1f4f8,0x293648),selectBg=color(0xe3efff,0x233f60)
        let amber=color(0x99520b,0xffce89),gold=color(0xfff3de,0x473622),red=color(0xb32332,0xffa7b1),rose=color(0xffe9eb,0x482933)
        let teal=color(0x047369,0x70d7c2),mint=color(0xe1f6f1,0x173f3c)
        func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat)->CGRect{CGRect(x:x,y:y,width:w,height:h)}
        func text(_ value:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ tint:NSColor,_ width:CGFloat,_ bold:Bool=false,_ align:NSTextAlignment = .left){
            let font=NSFont.systemFont(ofSize:size,weight:bold ? .semibold:.regular)
            c._text(value.replacingOccurrences(of:"\n",with:" "),font,tint,x:x,baseline:y+font._drop,width:max(1,width),align:align)
        }
        func center(_ label:String,_ r:CGRect,_ size:CGFloat,_ tint:NSColor,_ bold:Bool=true){text(label,r.midX,r.midY,size,tint,r.width-6,bold,.center)}
        func control(_ id:String,_ r:CGRect,_ f:@escaping()->Void){
            hits.append(Hit(id:id,rect:r,invoke:f))
            if pressed==id || hover==id{c._fill(r,NSColor(srgbRed:0.33,green:0.59,blue:1,alpha:pressed==id ? 0.24:0.11),radius:8)}
            if focus==id{
                c.setStrokeColor(NSColor(0x4294ff).cgColor);c.setLineWidth(2)
                c.addPath(CGPath(roundedRect:r.insetBy(dx:1,dy:1),cornerWidth:8,cornerHeight:8,transform:nil));c.strokePath()
            }
        }
        func button(_ title:String,_ r:CGRect,_ primary:Bool=false,_ enabled:Bool=true,_ f:@escaping()->Void){
            c._fill(r,primary ? accent:soft,radius:9)
            center(title,r,13,primary ? white:enabled ? ink:muted)
            if enabled{control(title,r,f)}
        }
        func destructive(_ label:String,_ rect:CGRect,_ enabled:Bool=true,_ action:@escaping()->Void){
            c._fill(rect,enabled ? NSColor(0xb72735):soft,radius:9)
            center(label,rect,13,enabled ? white:muted)
            if enabled{control(label,rect,action)}
        }
        func panel(_ r:CGRect){c._fill(r,line,radius:14);c._fill(r.insetBy(dx:1,dy:1),paper,radius:13)}
        func cube(_ x:CGFloat,_ y:CGFloat,_ scale:CGFloat,_ tone:NSColor){
            func draw(_ points:[(CGFloat,CGFloat)],_ opacity:CGFloat){
                c.setFillColor(NSColor(srgbRed:tone.redComponent,green:tone.greenComponent,blue:tone.blueComponent,alpha:opacity).cgColor)
                for (i,pt) in points.enumerated(){let p=CGPoint(x:x+pt.0*scale,y:y+pt.1*scale);if i==0{c.move(to:p)}else{c.addLine(to:p)}}
                c.closePath();c.fillPath()
            }
            draw([(12,0),(23,5.7),(12,11),(1,5.7)],0.62)
            draw([(0.6,7.4),(11,12.7),(11,24),(0.6,18.2)],0.86)
            draw([(23.4,7.4),(13,12.7),(13,24),(23.4,18.2)],1)
        }
        var x:CGFloat=24,rw=w-48,y:CGFloat=103-scroll
        func wrap(_ value:String,_ size:CGFloat,_ tint:NSColor,_ bold:Bool=false,_ inset:CGFloat=0){
            let f=NSFont.systemFont(ofSize:size,weight:bold ? .semibold:.regular)
            var str=""
            func flush(){text(str,x+inset,y,size,tint,rw-inset*2,bold);y+=size+6;str=""}
            for word in value.split(separator:" "){
                let next=str.isEmpty ? String(word):str+" "+word
                if f._width(next)>rw-inset*2 && !str.isEmpty{flush()}
                if f._width(String(word))>rw-inset*2{
                    for ch in word{if f._width(str+String(ch))>rw-inset*2{flush()};str.append(ch)}
                }else{str=str.isEmpty ? String(word):str+" "+word}
            }
            if !str.isEmpty{flush()}
        }
        if let d=detail{
            let p=d.item
            c._fill(bounds,paper);c._fill(box(0,0,w,78),bg);c._fill(box(0,77,w,1),line)
            c._fill(box(x,16,46,46),selectBg,radius:12);cube(x+10,25,1.12,blue)
            text(p.name,x+60,28,19,ink,rw-153,true)
            text(p.scope+"   ·   "+p.version+"   ·   "+stamp(d.at)+(d.stale ? "   ·   Earlier report":""),x+60,52,13,d.stale ? amber:muted,rw-60)
            let view=box(0,80,w,h-144)
            c.saveGState();c.addPath(CGPath(rect:view));c.clip()
            for (i,l) in d.lines.enumerated(){
                switch l.style{
                case .warning:
                    y+=10;wrap(l.text,15,red,true);y+=5
                case .title:
                    if i>0{y+=12}
                    wrap(l.text,15,ink,true);y+=4
                case .body:wrap(l.text,14,ink);y+=5
                case .note:wrap(l.text,13,muted);y+=6
                case .jump,.link,.prompt:
                    let jump=l.style != .link
                    let r=box(x-4,y-12,rw+8,27)
                    if r.intersects(view){
                        if jump{c._fill(r,soft,radius:6)}
                        text(l.text,x+7,y+1,13,blue,rw-28,true)
                        text(jump ? "›":"↗",w-x-8,y,16,blue,20,true,.right)
                        if view.contains(r){control("detail-\(i)",r){if l.style == .prompt{self.ask(l.text)}else if jump{self.jump(l.target)}else{self.open(l.target)}}}
                    }
                    y+=32
                }
            }
            c.restoreGState()
            maxScroll=max(0,y+scroll-view.maxY+8)
            if maxScroll>0{
                let thumb=max(24,view.height*view.height/(view.height+maxScroll))
                c._fill(box(w-10,view.minY+(view.height-thumb)*scroll/maxScroll,5,thumb),muted,radius:3)
            }
            if scroll>maxScroll{scroll=maxScroll;needsDisplay=true}
            if maxScroll>0{
                let step=max(50,view.height-48)
                button("↑",box(w-101,14,34,28),false,scroll>0){self.scroll=max(0,self.scroll-step)}
                button("↓",box(w-60,14,34,28),false,scroll<maxScroll){self.scroll=min(self.maxScroll,self.scroll+step)}
            }
            c._fill(box(0,h-63,w,63),bg);c._fill(box(0,h-63,w,1),line)
            if d.section==Details.advisor{
                button(copied ? "Copied":"Copy",box(w-175,h-48,71,33),false,!busy){self.copy(d.copyText)}
                let label=busy ? "\(Int(Date().timeIntervalSince(scanStart)))s":"Ask"
                button(label,box(w-94,h-48,76,33),true,!busy && !d.stale){self.ask()}
                return
            }
            button(copied ? "Copied":"Copy report",box(20,h-48,111,33)){self.copy(d.copyText)}
            let cmd=box(144,h-48,158,33)
            if !p.config && d.section==1 && p.pending{
                button("Verify plan…",cmd,false,!d.stale){[weak self] in
                    guard let host=self?.parentBoard,!host.busy,host.sheet==nil else{return}
                    host.window?.makeKeyAndOrderFront(nil);host.verify()
                }
            }else if !p.config && d.section==2 && !p.missing.isEmpty{
                button("Copy build list",cmd){self.copy(p.missing.joined(separator:"\n"))}
            }else if !p.config && d.section==3 && !p.before.isEmpty{
                button("Show installed",cmd,false,!d.stale){self.jump("Installed/"+p.name)}
            }else if !p.digest.isEmpty{
                button("Copy SHA-256",cmd){self.copy(p.digest)}
            }
            button("Done",box(w-115,h-48,95,33),true){self.window?.close()}
            return
        }
        c._fill(bounds,bg);c._fill(box(0,0,w,74),paper);c._fill(box(0,73,w,1),line)
        c._fill(box(22,16,42,42),color(0x1559b3,0x214b7c),radius:12)
        cube(30,23,1.12,white)
        text("Package Monitor",77,26,21,ink,265,true)
        control("About",box(18,12,252,47)){Monitor.showAbout()}
        let weekly=schedule ? "Weekly on Monday":"On demand"
        let last=report.map{$0.full ? "Checked "+stamp($0.at):"Local preview"} ?? "Reading packages…"
        text(last+"   ·   "+weekly,78,50,12,muted,w-547)
        button("Verify Archives",box(w-447,20,135,34),false,!busy && !groups[0].isEmpty){self.verify()}
        button("Review & Install…",box(w-301,20,149,34),false,!busy && !groups[0].isEmpty){self.install()}
        let elapsed=Int(Date().timeIntervalSince(scanStart))
        button(installing ? "Reviewing":busy ? "Checking \(elapsed)s":"Check Now",box(w-141,20,119,34),true,!busy){self.load(true)}
        let labels=["Pending","Installed","Review","CVEs","Changes","Config","Cleanup","32-bit"]
        let tw=min(w-44-search.frame.width-18,750)
        let widths:[CGFloat]=[0.14,0.156,0.121,0.09,0.134,0.117,0.125,0.117]
        var tx:CGFloat=22
        for (i,name) in labels.enumerated(){
            let n=groups[i].count,r=box(tx,88,floor(tw*widths[i])-3,32)
            if i==group {c._fill(r,paper,radius:9)}
            let title=name+(n>0 && tw>732 ? "  \(n)":"")
            center(title,r,tw<610 ? 11:12,i==group ? blue:muted)
            control(name,r){self.switchGroup(i)}
            tx+=floor(tw*widths[i])
        }
        let left=box(20,135,column,h-180),right=box(34+column,135,w-54-column,h-180)
        panel(left);panel(right)
        let count=shown.count,cap=capacity
        offset=max(0,min(offset,count-cap))
        let top=left.minY+24
        let sum=shown.reduce(0){$0+(group==6 ? ($1.cleanupBytes ?? 0):$1.bytes)}
        let total=(group==0 || group==6) && sum>0 ? String(format:"%.2f MiB",Double(sum)/1048576):count==1 ? "1 item":"\(count) items"
        let heading=["Upgrade plan","Installed packages","Needs review","CVE matches","Revision history","Configuration","Removal candidates","32-bit support"][group]
        text(heading,left.minX+17,top,15,ink,column-126,true)
        if group==7{
            let action=box(left.maxX-128,top-15,115,30)
            c._fill(action,selectBg,radius:8);center("Processes  ›",action,13,blue)
            if !busy{control("Processes",action){self.processes()}}
        }else{text(total,left.maxX-16,top,12,muted,104,false,.right)}
        let first=left.minY+46
        for i in offset..<min(count,offset+cap){
            let item=shown[i],r=box(left.minX+8,first+CGFloat(i-offset)*53,column-16,50)
            if selected==i{c._fill(r,selectBg,radius:9)}
            let code=item.label,shade=item.level>1 ? red:item.level>0 ? amber:teal
            let mark=item.level>1 ? rose:item.level>0 ? gold:mint
            let use=code.isEmpty ? 0.0:68.0
            c._fill(box(r.minX+11,r.midY-4,8,8),code.isEmpty ? muted:shade,radius:4)
            let short=item.config ? item.name.components(separatedBy:"/").last ?? item.name:item.name
            text(short,r.minX+30,r.midY-10,14,selected==i ? blue:ink,r.width-43-use,true)
            let subtitle=group==7 ? item.scope+"  ·  "+item.formatNote:item.disabled ? "Repository   ·   Disabled":group==6 ? String(format:"%.2f MiB   ·   No declared users",Double(item.cleanupBytes ?? 0)/1048576):item.config ? item.base:(group>1 ? item.scope+"   ·   ":"")+item.versions
            text(subtitle,r.minX+30,r.midY+11,12,muted,r.width-42)
            if !code.isEmpty{let tag=box(r.maxX-68,r.midY-19,60,20);c._fill(tag,mark,radius:6);center(code,tag,11,shade)}
            control("row-\(i)",r){self.select(i)}
        }
        if count==0{
            text(busy ? "Reading packages…":!search.stringValue.isEmpty ? "No matches":group==0 && report?.plan==false ? "Plan unavailable":"Nothing to show",left.midX,left.midY,14,muted,column-32,false,.center)
        }
        if count>cap {
            let y=left.maxY-22
            text("\(offset+1)–\(min(count,offset+cap)) of \(count)",left.minX+17,y,12,muted,column-123)
            button("‹",box(left.maxX-88,y-14,32,27),false,offset>0){self.select(max(0,self.offset-cap))}
            button("›",box(left.maxX-48,y-14,32,27),false,offset+cap<count){self.select(min(count-1,self.offset+cap))}
        }
        let status:String
        if !problem.isEmpty{status=problem}
        else if busy{status="Checking the package plan, installed files and advisory sources…"}
        else if let r=report{
            let outdated=Date().timeIntervalSince1970-r.at>604800
            if group==7,let live{status=live.summary+"   ·   "+String(live.unknown)+" unclassified   ·   "+stamp(live.at)}
            else if !r.full{status="Local preview   ·   Run Check Now for file integrity, CVEs and CISA alerts."}
            else if r.lock || outdated{status=r.lock ? "Pacman was busy. Recheck after the transaction finishes.":"Over a week old. Run Check Now."}
            else if !r.gaps.isEmpty{status="Incomplete   ·   "+r.gaps.joined(separator:", ")+" unavailable"}
            else{status="Arch mirror    /    Arch CVEs    /    CISA KEV "+r.feeds.kev+"    /    Arch news    /    Local files"}
        }else{status="Waiting for a report"}
        let good=problem.isEmpty && report?.gaps.isEmpty==true && report?.lock==false
        c._fill(box(25,h-26,8,8),busy ? blue:good ? teal:amber,radius:4)
        text(status,42,h-22,12,problem.isEmpty || installing ? muted:red,w-190)
        text("Check coverage  ›",w-24,h-22,12,blue,130,true,.right)
        control("Coverage",box(w-153,h-38,134,30)){self.coverage()}
        defer{
            if let sheet{
                hits=[]
                c._fill(bounds,NSColor(srgbRed:0.035,green:0.065,blue:0.12,alpha:0.48))
                let width:CGFloat=480
                let font=NSFont.systemFont(ofSize:14)
                var lines=[String]()
                for paragraph in sheet.body.components(separatedBy:"\n"){
                    var line=""
                    for word in paragraph.split(separator:" "){
                        let next=line.isEmpty ? String(word):line+" "+word
                        if font._width(next)>width-54 && !line.isEmpty{lines.append(line);line=String(word)}else{line=next}
                    }
                    lines.append(line)
                }
                let height=CGFloat(lines.count)*21+129
                let frame=box((w-width)/2,(h-height)/2,width,height)
                panel(frame)
                text(sheet.title,frame.minX+26,frame.minY+32,19,ink,width-52,true)
                for (i,str) in lines.enumerated(){text(str,frame.minX+26,frame.minY+68+CGFloat(i)*21,14,ink,width-52)}
                if sheet.proceed != nil{button("Cancel",box(frame.maxX-246,frame.maxY-56,100,34)){self.dismiss()}}
                let confirm=box(frame.maxX-136,frame.maxY-56,110,34)
                let action={self.dismiss();sheet.proceed?();return}
                if sheet.destructive{destructive(sheet.button,confirm,true,action)}
                else{button(sheet.button,confirm,true,true,action)}
            }
        }
        guard let p=active,let r=report else{
            let empty=group==7 ? "Check Now refreshes installed files. Processes reads a live snapshot.":group==6 ? (report?.cleanupChecked==true ? "No removal candidates in this view.":"Run Check Now with full coverage to check for orphans."):group==4 ? "Version and source changes appear after a later check.":group==3 ? "Check coverage before drawing conclusions.":"Choose another view or change the search."
            text(!problem.isEmpty ? "Unable to load report":busy ? "Preparing report…":"No item selected",right.midX,right.midY-14,19,ink,right.width-30,true,.center)
            text(empty,right.midX,right.midY+16,13,muted,right.width-30,false,.center)
            return
        }
        x=right.minX+21;rw=right.width-42
        let badge=box(x,155,49,49)
        c._fill(badge,selectBg,radius:13)
        if trail.isEmpty{cube(x+10,164,1.22,blue)}
        else{
            text("←",badge.midX,170,19,blue,44,true,.center)
            text("Back",badge.midX,192,11,blue,44,true,.center)
            control("Back",badge){self.goBack()}
        }
        let title=p.config ? p.name.components(separatedBy:"/").last ?? p.name:p.name
        text(title,x+63,166,rw<445 ? 17:21,ink,rw-191,true)
        button(p.context(section),box(right.maxX-138,149,117,28)){self.inspect()}
        let ask=box(right.maxX-138,181,117,28)
        c._fill(ask,selectBg,radius:8);center("Ask AI",ask,13,blue)
        control("Ask AI",ask){self.inspect(Details.advisor)}
        text(p.config ? p.base:p.scope+"    ·    "+p.versions,x+64,192,13,muted,rw-191)
        let titles=p.config ? ["Overview","Policy","File details","History"]:["Overview","Security","Source & build","History"]
        let sw=rw/4
        c._fill(box(x,253,rw,1),line)
        for i in 0..<4{
            let tab=box(x+sw*CGFloat(i),216,sw,36)
            center(titles[i],tab,rw<417 ? 11:13,i==section ? blue:muted)
            if i==section{c._fill(box(tab.minX+4,251,sw-8,3),blue,radius:1.5)}
            control("tab\(i)",tab){self.section=i;self.scroll=0}
        }
        let view=box(x-5,260,rw+10,right.maxY-271)
        c.saveGState();c.addPath(CGPath(rect:view));c.clip()
        y=278-scroll
        func sub(_ name:String){text(name.uppercased(),x,y,11,muted,rw,true);y+=23}
        func field(_ name:String,_ value:String,_ tone:NSColor?=nil){
            guard !value.isEmpty else{return}
            let label=min(142,rw*0.34)
            text(name,x,y,13,muted,label-7);text(value,x+label,y,13,tone ?? ink,rw-label,true);y+=29
        }
        func link(_ label:String,_ target:String){
            let r=box(x-3,y-13,rw+6,28)
            text(label+"   ↗",x,y,13,blue,rw,true)
            if view.contains(r){control(label+"\(Int(y))",r){self.open(target)}}
            y+=32
        }
        func dependents(){
            guard !p.users.isEmpty else{return}
            let font=NSFont.systemFont(ofSize:13,weight:.semibold)
            var left=x
            y+=5
            func chip(_ name:String,_ id:String,_ action:@escaping()->Void){
                let width=min(rw,ceil(font._width(name))+34)
                if left>x && left+width>x+rw{left=x;y+=33}
                let rect=box(left,y-12,width,27)
                c._fill(rect,selectBg,radius:7)
                text(name,left+10,y+1,13,blue,width-27,true)
                text("›",rect.maxX-10,y,16,blue,13,true,.center)
                let visible=rect.intersection(view)
                if visible.height>=12{control(id,visible,action)}
                left+=width+7
            }
            for name in p.users.prefix(4){
                let key=p.dependentKey(name)
                chip(name,key){self.jump(key)}
            }
            if p.users.count>4{chip("+\(p.users.count-4) more","All dependents"){self.inspect(Details.dependents)}}
            y+=29
        }
        func advice(){
            let tint=p.level>1 ? red:p.level>0 ? amber:blue
            let fill=p.level>1 ? rose:p.level>0 ? gold:selectBg
            let r=box(x,y-9,rw,35)
            c._fill(r,fill,radius:8)
            let reason=p.level>1 ? "Priority review":p.level>0 ? "Review recommended":!p.alerts.isEmpty ? "Advisory information available":"No warning from completed checks"
            text(reason,x+12,y+8,14,tint,rw-24,true);y+=45
            for item in p.reasons{wrap(item,14,ink);y+=5}
            if p.reasons.isEmpty{wrap("Missing evidence can still leave risks undetected.",13,muted)}
            y+=10
        }
        let kev=p.alerts.filter{$0.kev}.count
        switch section{
        case 0:
            if group==6{
                let remove=box(x,y-10,122,32),repo=box(x+132,y-10,min(222,rw-132),32)
                if view.contains(remove){destructive("Uninstall…",remove,!busy){self.removal(p)}}
                if view.contains(repo){button("Repository ["+p.repo+"]  ›",repo,false,!busy){self.jump("Config/["+p.repo+"]")}}
                y+=46
                wrap("Consider removing only if unused",15,amber,true);wrap(p.cleanupNote,14,ink);y+=12
                wrap("Pacman’s preview lists this package alone. Local scripts can still use it. Confirm the final list before removing it.",13,muted);y+=12
            }else{
                if p.repository{
                    let action=box(x,y-10,168,32)
                    if view.contains(action){destructive(p.disabled ? "Enable repository…":"Disable repository…",action,!busy){self.repoChange(p)}}
                    let n=groups[1].filter{$0.repo==p.repo}.count
                    text(p.disabled ? "Disabled":"\(n) installed matches",x+181,y+6,13,muted,rw-182)
                    y+=46
                }
                advice()
            }
            if p.compatibility{
                wrap("32-bit support  ·  64-bit system",15,ink,true)
                wrap(p.binaryStatus,13,muted)
                if let first=p.elf?.examples.first{wrap("/"+first,13,muted)}
                if let deps=p.compat,!deps.isEmpty{
                    wrap("Uses "+String(deps.count)+" lib32 dependencies. Check Source & build for the full list.",13,ink)
                }
                if !p.pending && !p.name.hasPrefix("lib32-"){
                    wrap("This can include tools or libraries. Use 32-bit → Processes to check what is running.",13,muted)
                }
                y+=12
            }
            if !p.config{
                if !p.added{wrap(p.need,15,ink,true)}
                else if !p.users.isEmpty{wrap("Requested by",15,ink,true)}
                dependents()
                y+=10
            }
            sub(p.config ? "Role":"Why it matters")
            wrap(p.desc.isEmpty ? "No package description available.":p.desc,15,ink,true)
            if !p.config {
                if !p.impact.isEmpty {wrap(p.impact,14,ink);y+=3}
            }
            y+=15
            if p.config{
                field("Type",p.base);field("Checks",p.files);wrap(p.signature,13,ink)
                if p.repository && !p.disabled{wrap(p.directory ?? "Run Check Now to look up mirror hosts.",13,muted)}
                wrap(p.name,13,muted)
            }
            else{
                field("Package target",p.arch ?? "Unknown")
                field("Runtime",p.runStatus,(p.runtimeMissing ?? []).isEmpty ? nil:red)
                field("CVEs / CISA","\(p.alerts.count) related  ·  \(kev) KEV"+(r.feeds.arch && !r.feeds.kev.isEmpty ? "":"  ·  incomplete"))
                field("Rebuild only",p.readiness(r.tools))
                field(p.pending ? "Archive":"Files",p.pending ? p.archive:p.files)
                if !p.change.isEmpty{field("Revision",p.change)}
            }
        case 1:
            if p.config{
                advice();wrap(p.signature,14,ink,true);wrap(p.files,14,muted)
                for u in p.users{wrap(u,13,ink)}
                if p.users.isEmpty{wrap("Only content fingerprints and findings are stored. Configuration commands are never run.",13,muted)}
            }else{
                sub("Integrity");wrap(p.signature,14,ink,true);wrap(p.pending ? p.archive:p.files,13,muted)
                if let signer=p.signer{wrap("Signed by "+signer,14,ink,true)}
                if p.pending{wrap(p.recipeResult,13,p.tagDigest==nil ? muted:p.recipe==p.tagDigest ? teal:red)}
                if let verified=p.verifiedAt{wrap("Verified this digest on "+stamp(verified)+".",13,teal)}
                y+=14
                sub("Vulnerabilities and CISA KEV")
                if !r.feeds.arch || r.feeds.kev.isEmpty {wrap("Coverage incomplete. See Check coverage.",14,amber,true)}
                if p.alerts.isEmpty {wrap("No matches in the loaded sources. The tracker may omit recent issues.",14,ink)}
                for a in p.alerts{
                    link(a.id+(a.kev ? "   ·   CISA KEV":"")+(a.possible ? "   ·   Possible match":""),"https://www.cve.org/CVERecord?id="+a.id)
                    wrap(a.title,13,a.fixed ? teal:amber);y+=12
                }
                for n in p.news{wrap(n,14,ink)}
                y+=9
                if kev>0{link("CISA catalog","https://www.cisa.gov/known-exploited-vulnerabilities-catalog")}
                link("Arch Security Tracker","https://security.archlinux.org/package/"+p.name)
                link("Arch Linux news","https://archlinux.org/news/")
            }
        case 2:
            if p.config{wrap(p.name,14,ink,true);wrap(p.files,13,muted);y+=12}
            else{
                sub("Using the compiled package");wrap(p.runStatus,15,ink,true)
                if let covered=p.covered,!covered.isEmpty{wrap(covered.joined(separator:", "),13,muted)}
                if let unresolved=p.runtimeMissing,!unresolved.isEmpty{wrap(unresolved.joined(separator:", "),13,red)}
                y+=12
                sub("Rebuilding from source");wrap(p.readiness(r.tools),15,ink,true)
                wrap("You only need build tools to compile from source. Open Rebuild plan for the checklist.",13,muted)
                if p.pending{wrap(p.recipeResult,13,ink,true)}
                y+=14;sub("Binary formats")
                wrap(p.binaryStatus,13,ink)
                if let elf=p.elf{for path in elf.examples{wrap("/"+path,13,muted)}}
                if let deps=p.compat,!deps.isEmpty{wrap("32-bit requirements",14,ink,true);wrap(deps.joined(separator:", "),13,muted)}
                y+=10
                if let url=p.recipeLink{y+=8;link("Review versioned PKGBUILD",url)}
                if ["core","extra","multilib"].contains(p.repo){y+=8;link("View "+p.base+" packaging","https://gitlab.archlinux.org/archlinux/packaging/packages/"+p.base)}
                y+=8;field("Packager",p.packager);field("Repository",p.repo)
            }
            if !p.config && groups[5].contains(where:{$0.repository && $0.repo==p.repo}){
                let rect=box(x,y-11,min(rw,211),30)
                if view.contains(rect){button("Repository ["+p.repo+"]  ›",rect){self.jump("Config/["+p.repo+"]")}}
                y+=40
            }
            if !p.source.isEmpty{wrap("First configured mirror",13,muted);wrap(p.source,14,ink,true);wrap("Pacman can fall back to another server.",12,muted);y+=14}
            if !p.digest.isEmpty{sub(p.config ? "File SHA-256":"Repository SHA-256");wrap(String(p.digest.prefix(32)),13,ink);wrap(String(p.digest.dropFirst(32)),13,ink)}
        default:
            sub("Current observation");if !p.digest.isEmpty{wrap("SHA-256  "+String(p.digest.prefix(24))+"…",12,muted)}
            wrap(p.version+"   ·   "+p.repo,15,ink,true);wrap(p.source,13,muted);y+=18
            sub("Earlier revisions")
            if p.history.isEmpty{wrap("First observation. Later version, origin or file changes will appear here.",14,muted)}
            for v in p.history{wrap(stamp(v.at)+"   ·   "+v.version+"   ·   "+v.repo,14,ink,true);wrap(v.source,13,muted);if let d=v.digest,!d.isEmpty{wrap("SHA-256  "+String(d.prefix(24))+"…",12,muted)};y+=9}
        }
        c.restoreGState()
        maxScroll=max(0,y+scroll-view.maxY+5)
        if maxScroll>0 {
            let track=view.height,thumb=max(22,track*track/(track+maxScroll))
            c._fill(box(right.maxX-10,view.minY+(track-thumb)*scroll/maxScroll,4,thumb),line,radius:2)
            if scroll>maxScroll{scroll=maxScroll;needsDisplay=true}
        }
    }
}
extension Package{
    func readiness(_ tools:Bool)->String{
        if !build{return "Exact build requirements unknown"}
        if !tools{return "Build tools needed"}
        if !buildChecked{return "Dependencies unchecked"}
        return missing.isEmpty ? "Build requirements present":"\(missing.count) build or test requirements absent"
    }
}
extension Package{
    var impact:String{
        switch base {
        case "debugedit":return "Build tools use it to rewrite source paths in debugging information so a debugger can find the matching source files."
        case "base-devel":return "This package brings in standard tools for building Arch packages locally."
        case "cpio":return "Packs and unpacks file archives. Build tools use it to collect files for packaging."
        case "resvg":return "Converts SVG artwork to pixels. Rendering bugs can affect programs that open unfamiliar graphics."
        case "fcft","fontconfig","lib32-fontconfig":return "Controls how apps find or render fonts. A regression can make text disappear or change its layout."
        case "gstreamer":return name.contains("plugins-bad") ? "GStreamer calls this plugin group “Bad” for its maturity level. The libraries support media playback and processing." : "Apps use this media framework to decode audio and video, including media from the web."
        case "ngtcp2","lib32-ngtcp2","s2n-tls","openssl","gnutls":return "Handles encrypted network traffic. Bugs can affect connections in every program that links to it."
        case "seatd":return "Controls access to displays and input devices. A failed update can interfere with desktop login."
        case "libnvme","nvme-cli":return "Storage tools use this library to communicate with NVMe drives."
        case "archlinux-appstream-data":return "Provides software catalog descriptions and icons used when browsing apps."
        case "fzf":return "Shell shortcuts use it to search history and files. Its selections can become command arguments."
        case "inotify-tools":return "Scripts rely on it to detect file changes and trigger follow-up work."
        case "libimobiledevice-glue":return "Utilities share this code when communicating with connected phones and tablets."
        case "librist":return "Video tools use it to recover lost packets while receiving streams."
        case "python-numpy":return "A shared numerical library. Changes can affect performance and compatibility across scientific applications."
        case "python-filelock":return "Prevents separate processes from writing the same resource at the same time."
        case "python-jaraco.collections","python-jaraco.functools":return "Shared Python utilities used by packaging tools. Incompatible changes can stop dependent programs from starting."
        case "pacman","archlinux-keyring","gnupg":return "Part of the package trust chain. Check unexpected changes before accepting other updates."
        case "linux","linux-lts","systemd","glibc":return "Core system software. A regression can affect startup or many running programs."
        case "sudo","polkit","openssh":return "Controls access or privileges. Review security notices before accepting an unexpected change."
        default:return users.count>=10 ? "Widely shared on this computer. Changes may affect \(users.count) direct dependents.":""
        }
    }
}
