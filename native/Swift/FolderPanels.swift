import PacificNativeKit
import Glibc

var toolbarFromRow=false
let toolGlyphs=["Path":"list","Group":"arrange","Action":"more-circle","Eject":"up","Burn":"disk","New Folder":"folder","Delete":"trash","Connect":"computer","Get Info":"more-circle","Search":"search","Quick Look":"eye","Share":"share","Edit Tags":"tag","Preview":"columns","AirDrop":"airdrop","iCloud":"cloud"]
func runTool(_ name:String,_ r:Box) {
    // A search may have hidden what was chosen before. Only what can be seen is meant.
    choose(Set(chosenKeys))
    switch name {
    case "Path":popup("path",r.x,r.bottom)
    case "Group":popup("sort",r.x,r.bottom)
    case "Action":contextFolder=folder;popup("item",r.x,r.bottom)
    case "New Folder":newFolder(targetFolder)
    case "Delete":fileAction(folder.hasPrefix("Trash") ? "Delete Immediately…":"Move to Trash",chosenItem)
    case "Connect":serverDialog()
    case "Get Info":inspect(selectedItem)
    case "Search":focusField="files";query="";scroll=0
    case "Quick Look":if canPreview(selectedItem) {quickLook(selectedItem)}
    case "Share":if !selectedItem.isEmpty {popup("share",r.x,r.bottom)}
    case "Edit Tags":if isOther(selectedItem) {complain("Tags belong to files in Nautica OS Native. Copy the file first.")} else if !selectedItem.isEmpty {popup("tags",r.x,r.bottom)}
    case "Preview":showPreview.toggle()
    case "AirDrop":openWidget(.airdrop,r.x)
    case "Space","Flexible Space":break
    default:message=name+" is unavailable in this session."
    }
}
func toolFace(_ name:String,_ b:Box) {
    if name=="Back/Forward" {
        symbol("back",b.cx-11,b.cy,16)
        symbol("forward",b.cx+11,b.cy,16)
    } else if name=="View" {
        for (i,s) in ["grid","list","columns","gallery"].enumerated() {symbol(s,b.cx+(b.w>=112 ? -48+32*i:-30+20*i),b.cy,16)}
    } else if name=="Space" || name=="Flexible Space" {
        gpu.outline(Box(b.cx-15,b.cy-13,30,26),1,muted,0.55)
        if name=="Flexible Space" {gpu.text("↔",b.cx,b.cy,15,muted,center:true)}
    } else if name=="Search" && b.w>100 {
        let field=Box(b.cx-61,b.cy-11,122,22)
        card(field,6,colors.field.rgb,stroke)
        symbol("search",field.x+14,b.cy,15)
        gpu.text("Search",field.x+28,b.cy,13,muted)
    } else if name=="Get Info" {
        gpu.outline(Box(b.cx-7,b.cy-7,14,14),7,muted)
        gpu.text("i",b.cx,b.cy,11,muted,true,center:true)
    } else if let icon=toolGlyphs[name] {symbol(icon,b.cx,b.cy,18)}
}
func customTools(_ b:Box,_ title:String) {
    let mid=b.cy
    let room=b.w-110
    let fixed=toolbar.items.filter{$0 != "Flexible Space"}
    let unit=min(48,max(15,room/max(1,fixed.count)))
    var x=b.x+8
    for name in toolbar.items {
        let w=name=="Flexible Space" ? max(0,room-fixed.count*unit):unit
        if name=="Back/Forward" {
            for i in 0...1 {
                let row=Box(x+i*w/2,mid-15,w/2,30)
                symbol(i==0 ? "back":"forward",row.cx,mid,15)
                button(row){folderStep(i==0 ? -1:1)}
            }
        } else if name=="View" {
            let row=Box(x,mid-16,w,32)
            symbol(["grid","list","columns","gallery"][finderView.rawValue],row.cx,mid,18)
            button(row){popup("viewMode",row.x,row.bottom)}
        } else if name=="Search" && focusField=="files" {
            searchBox(Box(b.right-170,b.y+14,158,28),"files")
            return
        } else {
            let row=Box(x,mid-16,w,32)
            toolFace(name,row)
            button(row){runTool(name,row)}
        }
        x+=w
    }
    gpu.text(gpu.fitted(title,88,13),b.right-94,mid,13,ink,true)
}
func customizeToolbar() {
    let finder=expanded.contains("files") ? DesktopLayout.workArea(full,dock:dockSize,hidden:autoHide):frames["files"]
    let layout=ToolbarLayout(in:full,parent:finder),box=layout.bounds
    shadow(box,11);card(box,11,panel,stroke);button(box){}
    gpu.text("Drag your favorite items into the toolbar…",box.x+30,box.y+27,13,ink)
    for (i,item) in FolderToolbar.available.enumerated() {
        let r=layout.choice(i)
        if button(r,{toolbarDrag=item;toolbarFromRow=false}) {gpu.rect(r,hover,8)}
        let y=r.y+20
        gpu.clipped(r) {
            if !["Space","Flexible Space","Search"].contains(item) {
                let width=item=="View" ? 124:item=="Back/Forward" || item=="Path" ? 49:29
                gpu.rect(Box(r.cx-width/2,y-11,width,22),tile,5)
            }
            toolFace(item,Box(r.x,y-14,r.w,28))
            gpu.text(gpu.fitted(item,r.w-4,11),r.cx,min(r.bottom-8,y+24),11,ink,center:true)
        }
    }
    gpu.text("Drag an item out to remove it, or drag to rearrange.",box.x+30,box.bottom-168,13,ink)
    let rail=layout.tray
    toolbarArea=rail
    gpu.rect(rail,tile,7)
    toolbarSlots=[]
    for (i,item) in toolbar.items.enumerated() {
        let r=layout.slot(i,items:toolbar.items)
        toolbarSlots.append(r)
        if button(r,{toolbarDrag=item;toolbarFromRow=true}) {gpu.rect(r,hover,7)}
        gpu.clipped(r) {
            toolFace(item,r.offset(0,-4))
            gpu.text(gpu.fitted(item,r.w-4,11),r.cx,r.bottom-15,11,ink,center:true)
        }
    }
    gpu.rect(box.child(30,box.h-59,box.w-60,1),stroke)
    action(box.child(30,box.h-44,148,26),"Restore Defaults"){toolbar=FolderToolbar()}
    let done=layout.done
    gpu.rect(done,tint,5);gpu.text("Done",done.cx,done.cy,13,0xffffff,center:true);button(done){overlay=""}
    if let item=toolbarDrag {
        let moving=Box(pointerX-46,pointerY-18,92,36)
        card(moving,7,tile,tint);toolFace(item,moving)
    }
}

func folderOptions() {
    let b=Box((width-378)/2,(height-486)/2,378,486)
    shadow(b,12);card(b,12,panel,stroke);button(b){}
    gpu.light(0,"on",b.x+15,b.y+16,14)
    button(b.child(3,4,24,24)){overlay=""}
    gpu.text(gpu.fitted(folder=="home" ? user:NativeVolume.name(folder),265,16),b.cx,b.y+16,16,ink,true,center:true)
    for y in [32,121,282,403] {gpu.rect(b.child(0,y,b.w,1),stroke)}
    func selector(_ r:Box,_ value:String,_ pick:@escaping ()->Void) {
        card(r,6,colors.field.rgb,colors.keyline.rgb)
        gpu.text(value,r.x+10,r.cy,16,ink)
        for i in 0...1 {symbol(i==0 ? "up":"down",r.right-13,r.cy-3+i*6,11,ink)}
        button(r,pick)
    }
    for (i,name) in ["Group by","Sort by"].enumerated() {
        let y=56+i*38
        gpu.text(name,b.x+32,b.y+y,17,ink)
        let field=b.child(154,y-13,190,27)
        selector(field,i==0 ? fileGroup:fileSort){popup(i==0 ? "groupBy":"sort",field.x,field.bottom)}
    }
    for (i,name) in ["Icon size","Grid spacing"].enumerated() {
        let y=146+68*i
        gpu.text(i==0 ? "\(name):  \(iconSize) × \(iconSize)":name,b.x+32,b.y+y,17,ink)
        let rail=b.child(71,y+15,208,27)
        let icon=i==0 ? "file":"pk-grid"
        gpu.icon(icon,b.x+45,rail.cy,24,i==0 ? 0xffffff:muted)
        gpu.icon(icon,b.x+319,rail.cy,46,i==0 ? 0xffffff:muted)
        gpu.rect(Box(rail.x,rail.cy-2,rail.w,5),muted,2,0.24)
        for tick in 0...8 {gpu.rect(Box(rail.x+rail.w*tick/8-1,rail.cy-6,3,12),muted,1,0.36)}
        let offset=i==0 ? (iconSize-32)*rail.w/92:fileSpacing*rail.w/36
        card(Box(rail.x+offset-7,rail.cy-13,14,26),7,0xffffff,colors.keyline.rgb)
        slider(rail){pos in
            if i==0 {iconSize=32+pos*92/rail.w} else {fileSpacing=pos*36/rail.w}
            scroll=0
        }
    }
    gpu.text("Text size",b.x+32,b.y+308,17,ink)
    selector(b.child(123,295,104,27),String(fileFont)){fileFont=fileFont>=18 ? 10:fileFont+1}
    gpu.text("Label position",b.x+32,b.y+346,17,ink)
    for (i,name) in ["Bottom","Right"].enumerated() {
        let x=b.x+41+107*i
        card(Box(x-10,b.y+369,20,20),10,colors.field.rgb,colors.keyline.rgb)
        if on("rightLabel")==((i==1)) {gpu.rect(Box(x-5,b.y+374,10,10),ink,5)}
        gpu.text(name,x+16,b.y+379,16,ink)
        button(Box(x-10,b.y+364,105,30)){prefs["rightLabel"]=String(i)}
    }
    for (i,key) in ["itemInfo","noPreview","background"].enumerated() {
        let r=i==2 ? b.child(215,413,155,30):b.child(32,413+i*33,175,30)
        let checked=key=="noPreview" ? !on(key):on(key)
        card(Box(r.x,r.cy-9,18,18),4,checked ? tint:colors.field.rgb,colors.keyline.rgb)
        if checked {symbol("check",r.x+9,r.cy,17,0xffffff)}
        gpu.text(["Show item info","Show icon preview","Background"][i],r.x+25,r.cy,16,ink)
        button(r){toggle(key)}
    }
}

func downloadsPanel() {
    let source=localItems("Downloads")
    let layout=DownloadLayout(mode:stackStyle,items:source.count,anchorX:menuX,dockTop:menuY,screen:full)
    let entries=Array(source.prefix(layout.count-1))+[("Open in Finder","folder")]
    let b=layout.bounds,fan=stackStyle == .fan,grid=stackStyle == .grid
    if !fan {
        shadow(b,7);gpu.frost(b,7);gpu.paint(b,colors.menu,7);rim(b,7);button(b){}
        for n in 0..<10 {
            let half=10-n
            let line=Box(layout.tipX-half,b.bottom+n,2*half,1)
            gpu.frost(line,0);gpu.paint(line,colors.menu)
        }
        gpu.text("Downloads",b.cx,b.y+(grid ? 13:17),grid ? 11:13,ink,center:true,face:.medium)
    }
    for (i,entry) in entries.enumerated() {
        let open=i+1==entries.count
        let r=layout.cell(i)
        let more=source.count-entries.count+1
        let title=open ? (fan && more>0 ? "\(more) More in Finder":"Open in Finder"):itemTitle(entry.0)
        let cx=fan ? r.right-31:grid ? r.cx:r.x+18
        let cy=grid ? r.y+49:r.cy
        let size=fan ? 60:grid ? 74:22
        let angle=layout.angle(i)
        let text=stackLabel(title,fan ? 192:r.w-5,fan ? 12:10)
        let labelW=gpu.measure(text,12)+20
        let label=Box(cx-labelW-39,cy-14,labelW,28)
        let target=fan ? Box(label.x,cy-31,cx+31-label.x,62):r
        let hit=Hit(box:target,window:drawing,action:{
            overlay=""
            if open {navigate("Downloads")} else {enterFolder(entry.0)}
        },pivot:fan ? (cx,cy,angle):nil)
        hits.append(hit)
        let over=hit.contains(pointerX,pointerY)
        let fg=over ? 0xffffff:ink
        gpu.rotated(cx,cy,angle) {
            if !fan && over {gpu.rect(r,tint,6,0.78)}
            if fan {
                gpu.rect(label.offset(0,1).inset(-1),0,5,0.12)
                card(label,4,over ? tint:dark ? 0x343437:0xf4f4f4,over ? tint:dark ? 0x69696b:0xd4d4d4)
                gpu.text(text,label.cx,label.cy,12,fg,center:true)
            }
            if open {
                let radius=grid ? 25:fan ? 29:10
                let ring=Box(cx-radius,cy-radius,radius*2,radius*2)
                if fan {card(ring,radius,over ? tint:tile,stroke)}
                else {gpu.outline(ring,radius,fg);if grid {gpu.outline(ring.inset(1),radius-1,fg)}}
                symbol("finder-arrow",cx,cy,radius*5/4,fan && !over ? muted:fg)
            } else {
                if fan || grid {shadow(Box(cx-size/2+6,cy-size/3,size-12,size*2/3),5)}
                fileIcon(entry.0,cx,cy,size)
            }
            if grid {gpu.text(text,r.cx,r.y+96,10,fg,center:true)}
            else if !fan {gpu.text(gpu.fitted(title,r.w-43,13),r.x+37,r.cy,13,fg)}
        }
    }
}
private func stackLabel(_ name:String,_ width:Int,_ size:Int)->String {
    guard gpu.measure(name,size)>width else {return name}
    var n=min(name.count-1,width/4)
    while n>1 {
        let s=String(name.prefix((n+1)/2))+"…"+String(name.suffix(n/2))
        if gpu.measure(s,size)<=width {return s}
        n-=1
    }
    return "…"
}
