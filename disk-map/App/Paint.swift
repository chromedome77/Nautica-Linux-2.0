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
        let dark=NSApp._isDark,w=bounds.width,h=bounds.height
        let side:CGFloat=184,x=side+26,right=w-26,span=right-x
        func color(_ a:Int,_ b:Int)->NSColor{NSColor(dark ? b:a)}
        let bg=color(0xffffff,0x19202b),rail=color(0xf1f5f9,0x121922),ink=color(0x192c44,0xf0f5ff)
        let muted=color(0x596d83,0xacc0d6),line=color(0xe1e8ef,0x323f51),blue=color(0x115ebf,0x8ec5ff)
        let soft=color(0xe0edff,0x233f60),amber=color(0xa0500b,0xffc88a),white=NSColor(0xffffff)
        let palette=[0x4278ed,0x22b69b,0x946bea,0xee9e3e,0xd95986,dark ? 0x627893:0x94a9bf].map{NSColor($0)}
        func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat)->CGRect{CGRect(x:x,y:y,width:w,height:h)}
        func text(_ value:String,_ x:CGFloat,_ y:CGFloat,_ size:CGFloat,_ tint:NSColor,_ width:CGFloat,_ bold:Bool=false,_ align:NSTextAlignment = .left){
            let font=NSFont.systemFont(ofSize:size,weight:bold ? .semibold:.regular)
            c._text(value.replacingOccurrences(of:"\n",with:" "),font,tint,x:x,baseline:y+font._drop,width:max(1,width),align:align)
        }
        hits=[]
        func control(_ id:String,_ r:CGRect,_ action:@escaping()->Void){
            hits.append(Hit(id:id,rect:r,invoke:action))
            if pressed==id || hover==id{c._fill(r,NSColor(srgbRed:0.28,green:0.56,blue:1,alpha:pressed==id ? 0.2:0.10),radius:7)}
            if focus==id{
                c.setStrokeColor(NSColor(0x4294ff).cgColor);c.setLineWidth(2)
                c.addPath(CGPath(roundedRect:r.insetBy(dx:1,dy:1),cornerWidth:7,cornerHeight:7,transform:nil));c.strokePath()
            }
        }
        func folder(_ x:CGFloat,_ y:CGFloat,_ tone:NSColor){
            c._fill(box(x,y-8,9,6),tone,radius:2)
            c._fill(box(x,y-6,19,13),tone,radius:2)
            c._fill(box(x,y-3,19,10),NSColor(srgbRed:0.86,green:0.96,blue:1,alpha:0.30),radius:2)
        }
        func nav(_ label:String,_ y:CGFloat,_ on:Bool,_ action:@escaping()->Void){
            let r=box(11,y-17,side-22,34)
            if on{c._fill(r,soft,radius:8)}
            let tint=on ? blue:ink
            if on{c._fill(box(17,y-6,3,12),blue,radius:1.5)}
            text(label,28,y,13,tint,side-44,on)
            control(label,r,action)
        }
        c._fill(bounds,bg);c._fill(box(0,0,side,h),rail);c._fill(box(side,0,1,h),line)
        for (i,b) in [13,22,17].enumerated(){
            c._fill(box(22+CGFloat(i)*7,48-CGFloat(b),5,CGFloat(b)),palette[i],radius:2.5)
        }
        text("Disk Map",51,37,19,ink,124,true)
        let place=state.place
        text("LOCATIONS",24,87,11,muted,145,true)
        var ny:CGFloat=119
        func shortcut(_ name:String,_ dest:Location){
            nav(name,ny,dest==place){self.go(dest)};ny+=37
        }
        if hasOS{shortcut("Outside Nautica",Location(root:projects,outside:true))}
        if hasProjects{shortcut("Projects",Location(root:projects))}
        shortcut("Home",Location(root:home))
        shortcut("Downloads",Location(root:home+"/Downloads"))
        nav("Choose Folder…",ny,false){self.choose()}
        c._fill(box(23,ny+34,side-46,1),line)
        text("SHOW",24,ny+66,11,muted,144,true)
        nav("Files & folders",ny+98,!state.images){self.mode(false)}
        nav("Disk images",ny+135,state.images){self.mode(true)}
        if h>ny+222{
            c._fill(box(24,h-34,7,7),palette[1],radius:4)
            text("Read-only scan",40,h-31,12,muted,130,true)
        }
        var titleX=x
        if !history.isEmpty{
            let r=box(x,21,32,32);c._fill(r,rail,radius:8)
            text("‹",r.midX,r.midY-1,24,blue,29,true,.center)
            control("back",r){self.back()};titleX+=42
        }
        text(place.title,titleX,29,21,ink,right-titleX-120,true)
        let path=pretty(place.path)+(place.outside ? "   ·   Active sources excluded":"")
        text(path,titleX,52,12,muted,right-titleX-116)
        let primary=box(right-101,20,101,34)
        c._fill(primary,NSColor(0x1167da),radius:9)
        text(task != nil ? "Stop":"Rescan",primary.midX,primary.midY,14,white,92,true,.center)
        control("scan",primary){if self.task != nil{self.stop()}else{self.scan()}}
        let total=totals.reduce(0,+),busy=task != nil,elapsed=Date().timeIntervalSince(started)
        let mid=x+span/2
        if let r=state.report{
            let value=amount(total)
            let unitX=x+NSFont.systemFont(ofSize:28,weight:.semibold)._width(value)+14
            text(value,x,94,28,ink,240,true)
            let nf=NumberFormatter();nf.numberStyle = .decimal
            let n=nf.string(from:NSNumber(value:files)) ?? "\(files)"
            text("on disk   ·   \(n) \(files==1 ? "file":"files")",unitX,98,13,muted,right-unitX-90)
            if r.skipped>0{text("Partial",right,97,13,amber,82,true,.right)}
            c._fill(box(x,121,span,13),line,radius:4)
            var left=x
            for i in totals.indices where totals[i]>0{
                let width=span*CGFloat(totals[i])/CGFloat(max(1,total))
                c._fill(box(left,121,max(1,width-1),13),palette[i],radius:min(width/3,3))
                left+=width
            }
            let visible=totals.indices.filter{totals[$0]>0}
            let cell=min(123,span/CGFloat(max(1,visible.count)))
            for (j,i) in visible.enumerated(){
                let start=x+CGFloat(j)*cell
                c._fill(box(start,150,8,8),palette[i],radius:4)
                text(r.types[i],start+13,154,12,muted,cell-14)
            }
        }else if busy{
            text("Measuring allocated space…",x,98,19,ink,span-68,true)
            text("\(Int(elapsed))s",right,98,14,muted,60,false,.right)
            c._fill(box(x,121,span,6),line,radius:3)
            c._fill(box(x+(span-82)*CGFloat(0.5-0.5*cos(elapsed*2)),121,82,6),palette[0],radius:3)
        }
        c._fill(box(x,181,286,32),rail,radius:8)
        for (i,label) in ["All ages","Last 7 days","7 days or older"].enumerated(){
            let r=box(x+[2,78,170][i],183,[76,92,114][i],28)
            if state.age==i{c._fill(r,bg,radius:7)}
            text(label,r.midX,r.midY,12,state.age==i ? blue:muted,r.width-3,state.age==i,.center)
            control(label,r){self.state.age=i;self.filter()}
        }
        let barW=min(164,max(60,span*0.185)),sizeX=right-126,barX=sizeX-barW-107
        c._fill(box(x,228,span,1),line)
        text(state.images ? "Image path":"Name",x+5,248,12,state.sort==3 ? blue:muted,150,true)
        control("name",box(x,231,barX-x,31)){self.state.sort=3;self.filter()}
        text("Share",barX,248,12,muted,56,true)
        text(state.sort==0 ? "Size ↓":"Size",sizeX,248,12,state.sort==0 ? blue:muted,90,true,.right)
        control("size",box(sizeX-96,231,102,31)){self.state.sort=0;self.filter()}
        let modified=state.sort==1 ? "Oldest ↑":state.sort==2 ? "Newest ↓":"Modified"
        text(modified,right-22,248,12,[1,2].contains(state.sort) ? blue:muted,98,true,.right)
        control("age",box(sizeX+10,231,116,31)){self.state.sort=self.state.sort==1 ? 2:1;self.filter()}
        c._fill(box(x,265,span,1),line)
        if rows.isEmpty{
            let y=(h+225)/2
            let head=state.report != nil ? "No matches":busy ? "Scanning folders…":problem=="Scan stopped" ? problem:"Couldn’t scan this folder"
            let sub=state.report != nil ? "Try another age, location or search.":busy ? "You can stop the scan or switch locations.":problem=="Scan stopped" ? "Choose a folder or click Rescan.":problem
            text(head,mid,y-7,17,ink,span,true,.center);text(sub,mid,y+19,13,muted,span,false,.center)
        }
        state.offset=min(state.offset,max(0,rows.count-capacity))
        for i in state.offset..<min(rows.count,state.offset+capacity){
            let item=rows[i],y=288+CGFloat(i-state.offset)*44
            let r=box(x-5,y-21,span+10,42)
            if state.selected==i{c._fill(r,soft,radius:7)}
            control("row\(i)",r){self.inspect(i)}
            if item.dir{folder(x+5,y,palette[0])}
            else{
                let tone=item.link ? muted:palette[item.sizes.firstIndex(where:{$0>0}) ?? 5]
                c._fill(box(x+7,y-9,15,18),tone,radius:3)
                c._fill(box(x+10,y+2,9,1.5),white,radius:1)
            }
            let available=barX-x-46
            let label=state.images ? (item.name as NSString).lastPathComponent:item.name
            text(label,x+34,y-(state.images ? 8:0),13,item.gaps>0 ? amber:ink,available,true)
            if state.images{text((item.name as NSString).deletingLastPathComponent,x+34,y+9,11,muted,available)}
            let fraction=CGFloat(item.bytes)/CGFloat(max(1,total))
            c._fill(box(barX,y-3,barW,6),line,radius:3)
            if item.bytes>0{c._fill(box(barX,y-3,max(2,barW*fraction),6),palette[0],radius:3)}
            text(amount(item.bytes),sizeX,y,13,ink,103,true,.right)
            let seconds=(state.report?.now ?? 0)-item.mtime
            let age=seconds<0 ? "Future":seconds<60 ? "Now":seconds<3600 ? "\(seconds/60)m ago":seconds<86400 ? "\(seconds/3600)h ago":"\(seconds/86400)d ago"
            text(item.mtime==0 ? "—":age,right-22,y,13,muted,100,false,.right)
            text(item.dir ? "›":"·",right-4,y,18,muted,16,true,.center)
            c._fill(box(x,y+22,span,1),line)
        }
        if rows.count>capacity{
            let track=h-308,scale=track/CGFloat(rows.count)
            c._fill(box(w-9,267+scale*CGFloat(state.offset),4,max(6,CGFloat(capacity)*scale)),muted,radius:2)
        }
        c._fill(box(side+1,h-36,w-side-1,36),rail)
        let n=state.report?.skipped ?? 0
        let note=busy ? "Scanning · \(Int(elapsed))s":!problem.isEmpty ? "Last scan stopped · previous results":n>0 ? "\(n) skipped · Scan details":state.images ? "Modified age can’t prove disuse · Details":"Scan details"
        if state.report != nil{
            text("\(rows.count) \(rows.count==1 ? "result":"results")",x,h-18,12,muted,114)
            text(note,right,h-18,12,n>0 || !problem.isEmpty ? amber:blue,span-120,true,.right)
            control("details",box(right-min(310,span-120),h-34,min(310,span-120),32)){self.details()}
        }
    }
}
