import PacificNativeKit
import Glibc

var machine:MachineInfo?
var systemBusy=false,systemNotice=""
private var lastSection="",requestedSystem=0.0
private let systemPages=["general","about","displays","storage"]
var reportOffset=0,reportLimit=0
private var category="hardware",unfolded=Set(["hardware"])
private var versionDetail=false
private var processor:String {prefs["cpu"] ?? "Unknown"}
private var graphics:String {String(cString:graphics_card()).split(separator:"/").first.map(String.init) ?? "Unknown"}
private var memory:String {(prefs["ram"] ?? "—")+" GB"}
private var computerName:String {
    let board=machine?["hardware","Model Name"] ?? ""
    if board.isEmpty {return "Nautica OS"}
    return String(board.prefix(while:{$0 != "("}).reversed().drop(while:{$0==" "}).reversed())
}
private var laptop:Bool {machine?["hardware","Computer Type"]=="Notebook"}
func systemNavigation(){
    let section=page=="settings" && systemPages.contains(pane) ? "settings:"+pane:
        ["about","report"].contains(page) ? page:""
    if systemBusy && frame_time()-requestedSystem>12 {systemBusy=false;systemNotice="The system service didn’t respond."}
    if section==lastSection {return}
    lastSection=section
    if !section.isEmpty && machine?.preview != true {requestSystem()}
}
func requestSystem(_ fields:[String]=[]){
    if systemBusy {return}
    let packet=fields.isEmpty ? "refresh":([machine?.token ?? ""]+fields).joined(separator:"\t")
    systemBusy=sendSetting("system",packet)
    requestedSystem=frame_time()
    systemNotice=systemBusy ? "":"System information is unavailable."
}
func receiveSystem(){
    systemBusy=false
    guard let next=MachineInfo(readRows("/run/system/status")) else {
        systemNotice="Some system information is unavailable."
        return
    }
    machine=next
    systemNotice=next.message
    if next.preview {overlay="displayPreview"}
    else if overlay=="displayPreview" {overlay=""}
}
func scrollIndicator(_ b:Box,_ offset:Int,_ extra:Int,inside:Bool=false,_ change:@escaping (Int)->Void) {
    guard extra>0,b.h>32 else {return}
    let h=max(23,b.h*b.h/(b.h+extra))
    let y=b.y+(b.h-h)*min(offset,extra)/extra,x=b.right+(inside ? -8:6)
    gpu.rect(Box(x,y,6,h),muted,3,0.5)
    button(Box(x-3,b.y,11,b.h)){
        slide={_ in change(min(extra,max(0,(pointerY-b.y-h/2)*extra/max(1,b.h-h))))}
        slide?(pointerX)
    }
}
func settingsScroll(_ b:Box,_ height:Int,_ draw:(Box)->Void) {
    let extra=max(0,height-b.h),offset=min(extra,scroll*24)
    maxScroll=(extra+23)/24
    gpu.clipped(b){draw(b.offset(0,-offset))}
    scrollIndicator(b,offset,extra){scroll=($0+23)/24}
}
extension SettingsGroup {
    func draw(){
        guard count>0 else {return}
        card(box,8,tile,colors.s_line.rgb)
        for i in 1..<count {gpu.rect(separator(i),colors.s_line.rgb)}
    }
}
func trailing(_ value:String,_ edge:Int,_ y:Int,_ maxWidth:Int,_ size:Int=13,_ color:Int?=nil) {
    let fitted=gpu.fitted(value,maxWidth,size)
    gpu.text(fitted,edge-gpu.measure(fitted,size),y,size,color ?? muted)
}
func settingValue(_ r:Box,_ key:String,_ value:String,_ route:(()->Void)?=nil) {
    if let route=route {
        if button(r,route){gpu.rect(r.inset(2),ink,6,0.045)}
        symbol("forward",r.right-18,r.cy,15)
    }
    gpu.text(key,r.x+14,r.cy,14,ink)
    trailing(value,r.right-(route==nil ? 14:36),r.cy,r.w-gpu.measure(key,14)-70,14)
}
func capacity(_ bytes:Int)->String {
    if bytes<1000 {return "\(bytes) bytes"}
    let (unit,name)=bytes>=1000000000000 ? (1000000000000,"TB"):bytes>=1000000000 ? (1000000000,"GB"):bytes>=1000000 ? (1000000,"MB"):(1000,"KB")
    let n=Int64((Double(bytes)*100/Double(unit)).rounded())
    return "\(n/100)."+(n%100<10 ? "0":"")+String(n%100)+" "+name
}
func machineArtwork(_ b:Box,portable:Bool){
    let d=max(1,b.w/90)
    let foot=b.h/9
    let device=portable ? b.child(b.w/9,0,b.w*7/9,b.h-foot):b.child(0,0,b.w,b.h-foot)
    let bevel=max(1,b.w/46),radius=max(2,b.w/36)
    let black=Color(0x121316),aluminum=Color(0xc7c8cb),edge=Color(0x58585e)
    gpu.rect(Box(b.cx-b.w*4/10,b.bottom-d,b.w*8/10,d*3),0,3*d,0.10)
    if portable {
        let lip=Box(b.x,b.bottom-foot,b.w,foot*2/3+1)
        gpu.gradient(lip,lip.h/2,edge,aluminum,edge)
        gpu.rect(lip.child(b.w/3,0,b.w/3,lip.h/3),0x76767a,d)
        gpu.rect(Box(b.x+d,lip.bottom-1,b.w-2*d,d),0x202125,d)
    } else {
        let base=b.child(b.w/3,b.h-foot,b.w/3,foot)
        gpu.gradient(base.child(base.w/3,0,base.w/3,foot),0,black,edge,black)
        gpu.gradient(base.child(0,foot/2,base.w,max(1,foot/2)),foot/3,edge,aluminum,edge)
    }
    gpu.rect(device.offset(0,d),0, radius,0.22)
    gpu.rect(device,0x151519,radius)
    gpu.thumbnail(gpu.wallpaperID,device.inset(bevel),radius/2)
    gpu.outline(device,radius,0,0.7)
    if portable && b.w>72 {gpu.rect(Box(b.cx-b.w/16,b.y,b.w/8,bevel+d),0x141418,d)}
}
private var distribution:String {machine?["software","Operating System"] ?? "Linux"}
private var kernel:String {"Kernel "+(prefs["kernel"] ?? "—")}
private var display:String {
    guard let first=machine?.outputs.first else {return "\(width*gpu.scale) × \(height*gpu.scale)"}
    return (9..<100).contains(first.inches) ? "\(first.inches)-inch":first.summary
}
/// Hybrid's About, with the facts of this session. The colours are those of its style sheet.
func about(_ b:Box) {
    let l=AboutLayout(b),left=b.x+Metric.aboutInset,right=b.right-Metric.aboutInset,value=left+Metric.aboutValue
    let strong=dark ? 0xeceeef:0x1b2732,soft=on("contrast") ? strong:dark ? 0xa6abb2:0x56646f,accent=dark ? 0x7bd8e4:0x0a7587
    let rule=dark ? 0x34383e:0xcfdbe2,faint=dark ? 0x2b2f35:0xdee7ec
    gpu.gradient(b,20,Color(dark ? 0x202226:0xf6f9fa),Color(dark ? 0x222529:0xf2f6f8),Color(dark ? 0x232c31:0xe6f1f3))
    gpu.clipped(b.child(0,0,b.w,43)){gpu.rect(b,dark ? 0x202428:0xf9fdfd,20)}
    gpu.rect(b.child(0,43,b.w,1),faint)
    gpu.text("About Nautica OS",b.x+88,b.y+21,14,strong,face:.semibold)
    gpu.text(laptop ? "Nautica Laptop":"Nautica Desktop",left,l.title.cy-1,44,dark ? 0xf6f7f9:0x14202c,face:.display)
    let release=Box(left,b.y+126,right-left,26)
    if button(release,{versionDetail.toggle()}) {gpu.rect(release.child(-4,0,gpu.measure(releaseText,18)+8,26),accent,6,0.08)}
    gpu.text(releaseText,left+1,release.cy,18,accent)
    let rows=[("processor","Processor",processor,""),("graphics","Graphics",graphics,""),("memory","Memory",memory,""),
              ("system","Operating system",distribution,kernel),("display","Display",display,"")]
    for (i,row) in rows.enumerated() {
        let r=l.key(i)
        if i>0 {gpu.rect(Box(r.x,r.y-1,right-r.x,1),faint)}
        gpu.sketch(row.0,Box(left,r.cy-13,27,27),dark ? 0xe4e9eb:0x33424f)
        gpu.text(row.1,r.x,r.cy,14,soft)
        gpu.text(gpu.fitted(row.2,right-value,14),value,r.cy-(row.3.isEmpty ? 0:8),14,strong)
        if !row.3.isEmpty {gpu.text(gpu.fitted(row.3,right-value,11),value,r.cy+10,11,soft)}
    }
    if b.h>=560 {
        let tone=dark ? "dark":"light"
        gpu.rect(b.child(27,358,b.w-54,1),rule)
        gpu.text("PacificKit",left,b.y+387,23,accent,face:.display)
        for (i,part) in [("layers","Swift desktop and apps"),("box","Linux apps in windows of their own")].enumerated() {
            let y=b.y+411+i*47
            gpu.sketch("kit-"+part.0+"-"+tone,Box(left+2,y+1,33,33))
            gpu.rect(Box(left+62,y+1,1,33),rule)
            gpu.text(part.1,left+88,y+18,15,strong)
        }
    }
    gpu.rect(Box(left,l.details.y-14,right-left,1),rule)
    let more=Box(right-169,l.details.y,169,38)
    let over=button(more){closePage("about");settingsPage("about")}
    gpu.rect(more,dark ? 0x24586a:0x93cbd6,11)
    gpu.gradient(more.inset(1),10,Color(dark ? 0x133543:0xc5e7ed),Color(dark ? 0x194552:0xb3dfe7),Color(dark ? 0x11303d:0xc9e8ee))
    if over {gpu.rect(more,accent,11,0.14)}
    let press=dark ? 0xeef6f7:0x0d4451,label=gpu.measure("System details",15,face:.medium)
    gpu.text("System details",more.cx-(label+29)/2,more.cy,15,press,face:.medium)
    gpu.sketch("forward",Box(more.cx+(label+29)/2-18,more.cy-9,18,18),press)
}
private var releaseText:String {versionDetail ? "Nautica OS Native "+Metric.nativeVersion:Metric.nativeVersion}

func generalPane(_ b:Box) {
    settingsScroll(b,722){p in
        let summary=SettingsGroup(p,7,pitch:41)
        summary.draw()
        settingValue(summary.row(0),"About","Nautica OS"){settingsPage("about")}
        settingValue(summary.row(1),"Desktop","Nautica OS Native")
        settingValue(summary.row(2),"Processor",processor)
        settingValue(summary.row(3),"Memory",memory)
        settingValue(summary.row(4),"Kernel",prefs["kernel"] ?? "—")
        settingValue(summary.row(5),"Runtime","Swift")
        settingValue(summary.row(6),"Graphics",graphics)
        let links=SettingsGroup(p,3,pitch:42,offset:301)
        links.draw()
        settingValue(links.row(0),"Storage",machine.map{capacity($0.available)+" available"} ?? ""){settingsPage("storage")}
        settingValue(links.row(1),"System Report",""){openPage("report")}
        settingValue(links.row(2),"Software Update",""){settingsPage("update")}
        for (offset,ids) in [(441,["login","apps","extensions"]),(581,["datetime","language","sharing"])] {
            let block=SettingsGroup(p,ids.count,pitch:42,offset:offset)
            block.draw()
            for (i,id) in ids.enumerated(){
                let title=panes.first{$0.first==id}?[1] ?? id
                settingValue(block.row(i),title,""){settingsPage(id)}
            }
        }
    }
}
/// The first page of Settings, laid out like Hybrid's.
func aboutPane(_ b:Box) {
    let year=machine?["hardware","Firmware Date"].suffix(4) ?? ""
    let inches=machine?.outputs.first.map{(9..<100).contains($0.inches) ? "\($0.inches)-inch":""} ?? ""
    let detail=[laptop ? "Laptop":"Desktop",inches,year.allSatisfy{$0.isNumber} ? String(year):""].filter{!$0.isEmpty}.joined(separator:", ")
    let facts=[("Processor",processor),("Graphics",graphics),("Memory",memory),("Startup disk","Pacific HD"),
               ("Motherboard",machine?["hardware","Main Board"] ?? ""),("Cores",machine?["hardware","Logical Processors"] ?? "")].filter{!$0.1.isEmpty}
    settingsScroll(b,10+282+14+facts.count*45+14+199+14){p in
        let head=p.child(0,10,p.w,282)
        card(head,7,tile,colors.s_line.rgb)
        gpu.text("Nautica OS",head.x+20,head.y+30,24,ink,face:.semibold)
        gpu.text(Metric.nativeVersion,head.x+30+gpu.measure("Nautica OS",24,face:.semibold),head.y+30,15,dark ? 0x449bfc:0x0861c1,face:.medium)
        trailing(detail,head.right-20,head.y+30,head.w-260,12)
        let words=head.x+head.w/2+6
        gpu.sketch("layers-"+(dark ? "dark":"light"),Box(max(head.x+4,words-272),head.y+51,262,216))
        for (i,layer) in [("Nautica OS Native","Desktop, menu bar and Dock"),("PacificKit","App framework and Swift runtime"),
                          ("Wayland / labwc","Display and window management"),(distribution,kernel)].enumerated() {
            let y=head.y+87+i*48
            gpu.text(gpu.fitted(layer.0,head.right-words-12,14,face:.semibold),words,y-8,14,ink,face:.semibold)
            gpu.text(gpu.fitted(layer.1,head.right-words-12,12),words,y+11,12,muted)
        }
        let group=SettingsGroup(p,facts.count,pitch:45,offset:306)
        group.draw()
        for (i,row) in facts.enumerated() {
            let r=group.row(i)
            gpu.text(row.0,r.x+13,r.cy,13,ink)
            trailing(row.1,r.right-13,r.cy,r.w-gpu.measure(row.0,13)-50)
        }
        let links=p.child(0,306+group.box.h+14,p.w,199)
        card(links,7,tile,colors.s_line.rgb)
        func link(_ i:Int,_ title:String,_ label:String,_ act:@escaping ()->Void) {
            let w=gpu.measure(label,13,face:.medium)+26,h=i==3 ? 58:47,r=links.child(0,i*47,links.w,h)
            if i>0 {gpu.rect(r.child(13,0,r.w-26,1),colors.s_line.rgb)}
            gpu.text(title,r.x+13,r.cy-(i==3 ? 9:0),13,ink)
            if i==3 {gpu.text("Every device, driver and package",r.x+13,r.cy+9,12,muted)}
            smallButton(Box(r.right-13-w,r.cy-14,w,28),label,act)
        }
        gpu.text("Name",links.x+13,links.y+23,13,ink)
        trailing(machine?["software","Computer Name"] ?? "",links.right-13,links.y+23,links.w-120)
        link(1,"Displays","Display Settings…"){settingsPage("displays")}
        link(2,"Storage","Storage Settings…"){settingsPage("storage")}
        link(3,"System report","Open System Report…"){openPage("report")}
    }
}

func storagePane(_ b:Box) {
    let folders=["Documents","Downloads","Desktop","Pictures","Music","Videos","Trash"]
    let affected=itemInfo.filter{$0.key.hasPrefix("local:")}
    var sizes=[String:Int]()
    for (key,info) in affected {
        let name=String(key.dropFirst(6).prefix(while:{$0 != "/"}))
        sizes[name,default:0]+=info.bytes
    }
    let entries=[("Documents","tag-folder-Blue","Review Documents","See your largest Native documents first."),
                 ("Downloads","tag-folder-Green","Review Downloads","Check saved downloads and move files you no longer need to Trash."),
                 ("Trash","trash","Review Trash","Inspect or restore files you’ve moved to Trash.")]
    settingsScroll(b,710){p in
        let header=p.child(0,0,p.w,96)
        card(header,8,tile,colors.s_line.rgb)
        gpu.text("Pacific HD",p.x+12,p.y+21,13,ink)
        if let volume=machine {
            trailing(capacity(volume.used)+" of "+capacity(volume.total)+" used",p.right-12,p.y+21,p.w-158)
            let bar=p.child(12,40,p.w-24,20)
            let parts=[("In use",volume.used,0xf16645),("Reserved",volume.total-volume.available-volume.used,0x96989e),("Available",volume.available,dark ? 0x535459:0xc9cace)]
            gpu.rect(bar,parts[2].2,4)
            var x=bar.x
            for (i,part) in parts.enumerated() {
                let w=i==2 ? bar.right-x:Int(Double(part.1)/Double(volume.total)*Double(bar.w))
                if i<2 && w>0 {gpu.rect(Box(x,bar.y,w,bar.h),part.2,2)}
                if i>0 && w>0 && x>bar.x {gpu.rect(Box(x,bar.y,1,bar.h),tile)}
                let left=p.x+13+i*106
                gpu.rect(Box(left,p.y+72,8,8),part.2,4)
                gpu.text(part.0,left+13,p.y+76,11,muted)
                let label=capacity(part.1)
                if w>gpu.measure(label,11)+20 {gpu.text(label,x+w/2,bar.cy,11,i==2 ? ink:0xffffff,center:true)}
                x+=w
            }
        } else {gpu.text(systemBusy ? "Checking volume…":systemNotice,p.x+12,p.y+59,13,muted)}
        gpu.text("Recommendations",p.x+10,p.y+131,14,ink,true)
        let rec=SettingsGroup(p,entries.count,pitch:65,offset:151);rec.draw()
        for (i,e) in entries.enumerated() {
            let row=rec.row(i)
            gpu.icon(e.1,row.x+28,row.cy,34)
            gpu.text(e.2,row.x+54,row.cy-10,13,ink,face:.medium)
            gpu.text(gpu.fitted(e.3,row.w-71,12),row.x+54,row.cy+11,12,muted)
            smallButton(row.child(row.w-103,9,90,23),"Review…"){
                if e.0 != "Trash" {fileSort="Size"}
                navigate(e.0)
            }
        }
        gpu.text("Native Workspace",p.x+10,p.y+380,14,ink,true)
        smallButton(p.child(p.w-84,367,84,24),"Refresh",enabled:!systemBusy){refreshNativeFiles();requestSystem()}
        let list=SettingsGroup(p,folders.count,pitch:38,offset:400);list.draw()
        for (i,name) in folders.enumerated() {
            let row=list.row(i)
            itemIcon(name,name=="Trash" ? "trash":"folder",row.x+23,row.cy,24)
            gpu.text(name,row.x+45,row.cy,13,ink)
            trailing(capacity(sizes[name] ?? 0),row.right-36,row.cy,168)
            symbol("forward",row.right-16,row.cy,15)
            button(row){navigate(name)}
        }
        gpu.text("Folder sizes count indexed Native files. The bar shows the entire volume.",p.x+8,p.y+688,12,muted)
    }
}

private let reportSections:[(String,String,[(String,String)])]=[
    ("hardware","Hardware",[("audio","Audio"),("bluetooth","Bluetooth"),("camera","Camera"),("graphics","Graphics/Displays"),("memory","Memory"),("nvme","NVMExpress"),("pci","PCI"),("power","Power"),("storage","Storage"),("thunderbolt","Thunderbolt/USB4"),("usb","USB")]),
    ("network","Network",[("ethernet","Ethernet"),("wifi","Wi-Fi")]),
    ("software","Software",[("runtime","Application Runtime"),("session","Desktop Session"),("diagnostics","Diagnostics")]),
    ("preferences","Preferences",PacificPreferences.domains.map{($0,String($0.dropFirst(12)))})]
private func reportRows(_ key:String)->[(String,String)] {
    var rows=machine?.fields[key] ?? []
    if key=="hardware" {
        rows.insert(("Processor",processor),at:min(3,rows.count))
        rows.insert(("Memory",memory),at:min(4,rows.count))
        rows.append(("Graphics",graphics))
    }
    if key=="graphics" {
        rows.insert(("GPU",graphics),at:0)
        for output in (machine?.outputs ?? []).reversed() {rows.insert((output.title,output.summary+"  ·  "+output.active.hertz),at:1)}
    }
    if key=="runtime" {rows=[("Application Runtime","Swift"),("Framework","PacificKit"),("Renderer",String(cString:graphics_card())),("Display Protocol","Wayland")]}
    if key=="preferences" {rows=[("Format","Binary property lists · schema 1"),("Reading order","Runtime, app, global, defaults"),("Domains","Expand Preferences to see active values. Private entries are hidden.")]}
    if key=="diagnostics" {
        rows=[("Renderer core limit","0 bytes"),("Session events","SQLite · up to 512 records"),("Database size limit","256 KiB"),("Retention","Oldest minutes expire first")]+rows
    }
    if key=="session" {rows=[("Desktop","Nautica OS Native "+Metric.nativeVersion),("Session size","\(width*gpu.scale) × \(height*gpu.scale)"),("Buffer scale","\(gpu.scale)×"),("Theme",dark ? "Dark":"Light")]}
    if key=="storage",let volume=machine {rows+=[("Volume","Pacific HD"),("Capacity",capacity(volume.total)),("Used",capacity(volume.used)),("Available",capacity(volume.available))]}
    return rows
}
func systemReport(_ b:Box){
    let layout=ReportLayout(b),tree=layout.tree,top=layout.header,body=layout.content,foot=layout.footer
    var nodes=[(String,String,Bool)]()
    for (key,title,children) in reportSections {
        nodes.append((key,title,true))
        if unfolded.contains(key) {nodes+=children.map{($0.0,$0.1,false)}}
    }
    reportLimit=max(0,nodes.count*21-tree.h)
    reportOffset=min(reportOffset,reportLimit)
    gpu.clipped(tree){
        for (index,node) in nodes.enumerated() {
            let r=layout.node(index,offset:reportOffset)
            let selected=category==node.0
            if selected {gpu.rect(r,tint,6)}
            let color=selected ? 0xffffff:ink
            gpu.text(node.1,r.x+(node.2 ? 24:46),r.cy,14,color)
            button(r){category=node.0;scroll=0}
            if node.2 {
                symbol(unfolded.contains(node.0) ? "down":"forward",r.x+11,r.cy,14,color)
                button(r.child(0,0,23,21)){
                    if unfolded.contains(node.0) {
                        unfolded.remove(node.0)
                        if reportSections.first(where:{$0.0==node.0})?.2.contains(where:{$0.0==category})==true {category=node.0;scroll=0}
                    } else {unfolded.insert(node.0)}
                }
            }
        }
    }
    scrollIndicator(tree,reportOffset,reportLimit,inside:true){reportOffset=$0}
    let title=nodes.first(where:{$0.0==category})?.1 ?? "Hardware"
    gpu.rect(Box(top.x,top.bottom-1,top.w,1),stroke)
    gpu.text(gpu.fitted(computerName,top.w-96,17,face:.semibold),top.cx,top.cy,17,ink,true,center:true)
    symbol("rotate",top.right-21,top.cy,17)
    button(top.child(top.w-41,0,41,top.h)){requestSystem()}
    if category.hasPrefix("org.pacific.") {
        preferenceInspector(body,category)
    } else {
        reportDetails(body,title)
    }
    gpu.rect(foot,ink,0,0.035);gpu.rect(foot.child(0,0,foot.w,1),stroke)
    machineArtwork(foot.child(21,13,20,14),portable:laptop)
    let caption=gpu.fitted(computerName,foot.w/2-42,14)
    gpu.text(caption,foot.x+48,foot.cy,14,muted)
    let end=foot.x+60+gpu.measure(caption,14)
    symbol("forward",end,foot.cy,13)
    gpu.text(gpu.fitted(title,foot.right-end-20,14),end+13,foot.cy,14,muted)
}
private func reportDetails(_ body:Box,_ title:String) {
    let rows=reportRows(category)
    let split=min(229,body.w*39/100)
    let details=rows.map{item -> (String,[String]) in
        var parts=[String](),part=""
        for ch in item.1 {
            if gpu.measure(part+String(ch),14)>body.w-split-25 {parts.append(part);part=""}
            part.append(ch)
        }
        return (item.0,parts+[part])
    }
    settingsScroll(body.inset(6),64+details.reduce(0){$0+$1.1.count*19}) {r in
        gpu.text(title+(category=="hardware" || category=="software" || category=="network" ? " Overview":""),r.x+15,r.y+17,15,ink,true)
        var y=r.y+54
        if details.isEmpty {gpu.text(systemBusy ? "Reading…":"No information reported.",r.x+23,y,14,muted)}
        for (label,lines) in details {
            gpu.text(gpu.fitted(label,split-40,14),r.x+23,y,14,ink)
            for line in lines {gpu.text(line,body.x+split,y,14,ink);y+=19}
        }
    }
}

private func preferenceInspector(_ body:Box,_ name:String){
    let rows=nativePrefs.inspect(name)
    let area=body.inset(12)
    gpu.text(gpu.fitted(name+".plist",area.w,15,face:.semibold),area.x+5,area.y+16,15,ink,true)
    let columns=[12,area.w*42/100,area.w*68/100,area.w]
    gpu.paint(area.child(0,35,area.w,28),colors.fill,5)
    for (i,title) in ["Key","Type","Value"].enumerated() {gpu.text(title,area.x+columns[i],area.y+49,13,ink,true)}
    let list=area.child(0,63,area.w,area.h-63)
    settingsScroll(list,max(46,rows.count*26)){p in
        if rows.isEmpty {gpu.text("No active overrides",p.x+12,p.y+21,13,muted)}
        for (i,row) in rows.enumerated() {
            let r=p.child(0,i*26,p.w,26)
            if i%2==1 {gpu.rect(r,ink,4,0.035)}
            for (j,field) in [row.0,row.1,row.2].enumerated(){
                gpu.text(gpu.fitted(field,columns[j+1]-columns[j]-10,13),r.x+columns[j],r.cy,13,j==1 ? muted:ink)
            }
        }
    }
}
