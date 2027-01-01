import PacificNativeKit
import Glibc
import FoundationEssentials

var machine:MachineInfo?
var systemBusy=false,systemNotice=""
private var lastSection="",requestedSystem=0.0
private let systemPages=["general","about","displays","storage"]
var reportOffset=0,reportLimit=0
private var category="hardware",unfolded=Set(["hardware","network","software"])
private var nextVersionCheck=0.0
private(set) var installedUpdate:String?
private func checkVersion(_ now:Double) {
    guard shownStack.contains("about") || (shownStack.contains("settings") && ["about","update"].contains(pane)) else {
        nextVersionCheck=0
        return
    }
    if now>=nextVersionCheck {
        if let current=NativeRelease.running,let installed=NativeRelease.read("/usr/lib/pacific-native/Info.plist") {
            installedUpdate=installed.newer(than:current) ? installed.package:nil
        }
        nextVersionCheck=now+5
    }
    pulse_at(nextVersionCheck)
}
private var processor:String {prefs["cpu"] ?? "Unknown"}
private var graphics:String {String(cString:graphics_card()).split(separator:"/").first.map(String.init) ?? "Unknown"}
private var memory:String {(prefs["ram"] ?? "—")+" GB"}
private var computerName:String {
    let board=machine?["hardware","Model Name"] ?? ""
    if board.isEmpty {return "Nautica OS"}
    return String(board.prefix(while:{$0 != "("}).reversed().drop(while:{$0==" "}).reversed())
}
private var laptop:Bool {machine?["hardware","Computer Type"]=="Notebook"}
private var livePage:HardwareReport?,revision="",requestedPage="",refreshAt=0.0
private let deviceKeys=Set(["ethernet","wifi","network","diagnostics"]+hardwarePages.map{$0.0})
func openPreferences() {
    lockPreferences()
    unfolded=["preferences"]
    reportOffset=0
    category="org.pacific.network"
    openPage("report")
    nativePrefs.readSaved(category)
}
func rescheduleReport() {refreshAt=0}
func systemNavigation(){
    if pane != "about" || !stack.contains("settings") {stackOpened=nil}
    let now=frame_time()
    checkVersion(now)
    storageNavigation()
    let settings=page=="settings" && systemPages.contains(pane) ? "settings:"+pane:page=="about" ? page:""
    let visible=shownStack.contains("report") && !showingOverview
    let section=visible && settings.isEmpty ? "report:"+category:page=="settings" && pane=="sharing" ? "lan":settings
    if systemBusy && now-requestedSystem>12 {
        systemBusy=false;systemNotice="The system service didn’t respond."
        livePage=nil;revision="";formatted=nil
    }
    if !visible {livePage=nil;revision="";formatted=nil}
    let live=visible && settings.isEmpty && (deviceKeys.contains(category) || category.hasPrefix("org.pacific."))
    if live {pulse_at(now>=refreshAt ? now+0.5:refreshAt)}
    guard !systemBusy,machine?.preview != true,section != lastSection || live && now>=refreshAt else {return}
    lastSection=section
    if section=="lan" {requestSharing("lan")}
    else if !settings.isEmpty {requestSystem()}
    else if visible {refreshReport(automatic:true)}
}
private func refreshReport(automatic:Bool=false) {
    refreshAt=frame_time()+Double(preferenceNumber("reportSeconds"))
    if category.hasPrefix("org.pacific.") {nativePrefs.readSaved(category)}
    if category=="applications" && !automatic && !applicationBusy {applicationRequest("list")}
    if deviceKeys.contains(category) {requestSystem(report:category)}
    else if machine==nil || category=="hardware" || category=="software" {requestSystem()}
}
func requestSystem(_ fields:[String]=[],report:String=""){
    if systemBusy {return}
    requestedPage=report
    let packet=report.isEmpty ? (fields.isEmpty ? "refresh":([machine?.token ?? ""]+fields).joined(separator:"\t")):"report\t"+report
    systemBusy=sendSetting("system",packet)
    requestedSystem=frame_time()
    systemNotice=systemBusy ? "":"System information is unavailable."
}
private var sharingEnabled:Bool?
private func requestSharing(_ packet:String) {
    if systemBusy {return}
    requestedPage=""
    sharingEnabled=nil
    systemBusy=sendSetting("system",packet)
    requestedSystem=frame_time()
}
func lanSection()->PrefSection {
    let row:PrefRow
    if let enabled=sharingEnabled {
        row=prefSwitch("LAN network sharing",enabled,key:"lanSharing",default:false){
            requestSharing(enabled ? "lan-off":"lan-on")
        }
    } else {
        row=prefAction("LAN network sharing",systemBusy ? "Checking…":"Retry",enabled:!systemBusy){requestSharing("lan")}
    }
    return ("Nautica Link",[row,readout("Text transfers","Manual only"),paneLink("appaccess","Requires Network access")])
}
private var linkedDevices=[(String,String)]()
func pairedSection()->PrefSection {
    let status=linkedDevices.map{readout($0.0,$0.1)}
    let check=prefAction("Paired devices",systemBusy ? "Checking…":"Check Devices",enabled:!systemBusy && machine?.preview != true,primary:true){
        linkedDevices=[]
        requestedPage=""
        systemBusy=sendSetting("system","paired")
        requestedSystem=frame_time()
        if !systemBusy {linkedDevices=[("Service","Unavailable")]}
    }
    return ("KDE Connect",[check]+status)
}
func receiveSystem(){
    systemBusy=false
    let rows=readRows("/run/system/status")
    let reply=rows.first ?? []
    if reply.first=="lan" {
        sharingEnabled=reply==["lan","1"] ? true:reply==["lan","0"] ? false:nil
        return
    }
    if reply.first=="paired" {
        linkedDevices=rows.dropFirst().filter{$0.count==2}.map{($0[0],$0[1])}
        return
    }
    if reply.first=="report" || !requestedPage.isEmpty {
        defer {requestedPage=""}
        let simple=reply.count==3 && reply.first=="report" && reply[1]==requestedPage
        let stamp=simple ? reply[2]:""
        if stamp.isEmpty || stamp != revision || livePage?.Categories[requestedPage]==nil {
            let data=try? Data(contentsOf:URL(filePath:"/run/system/Report.plist"))
            livePage=data.flatMap(HardwareReport.read)
            if !simple && reply.first != "status" || livePage?.Categories[requestedPage]==nil {livePage=nil}
            revision=stamp
            formatted=nil
        }
        if livePage==nil {systemNotice="Report unavailable. Retrying…";return}
        if simple {systemNotice="";return}
    }
    guard let next=MachineInfo(rows) else {
        systemNotice="Some system information is unavailable."
        return
    }
    formatted=nil
    machine=next
    systemNotice=next.message
    if next.preview {overlay="displayPreview"}
    else if overlay=="displayPreview" {overlay=""}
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
private let toolkit=("PacificNativeKit","Swift toolkit for the desktop and built-in apps")
private let compositor=("Wayland / labwc","Display and window management")
private func aboutComponent(_ part:(String,String),_ x:Int,_ y:Int,_ room:Int,_ alpha:Float=1) {
    gpu.text(gpu.fitted(part.0,room,14,face:.semibold),x,y-8,14,ink,alpha:alpha,face:.semibold)
    gpu.text(gpu.fitted(part.1,room,12),x,y+11,12,muted,alpha:alpha)
}
@discardableResult private func aboutHeading(_ title:String,_ x:Int,_ y:Int,_ edge:Int)->Int {
    gpu.text(title,x,y,24,ink,face:.semibold)
    let start=x+10+gpu.measure(title,24,face:.semibold)
    let version=gpu.fitted(Metric.nativeVersion,edge-start,15,face:.medium)
    let box=Box(start-5,y-13,gpu.measure(version,15,face:.medium)+10,26)
    if button(box,{ask("About Nautica OS",builtInDetails,icon:"about",["OK"]){_,_ in}}) {gpu.rect(box,tint,6,0.1)}
    gpu.text(version,start,y,15,dark ? 0x449bfc:0x0861c1,face:.medium)
    return box.right
}
private func aboutFact(_ label:String,_ value:String,_ x:Int,_ edge:Int,_ y:Int,_ detail:String="") {
    let room=edge-x-gpu.measure(label,13)-20
    gpu.text(label,x,y,13,ink)
    trailing(value,edge,y-(detail.isEmpty ? 0:9),room)
    if !detail.isEmpty {trailing(detail,edge,y+9,room,12)}
}

private var stackOpened:Double?
private func aboutStack(_ head:Box) {
    let now=frame_time()
    if stackOpened==nil {stackOpened=now}
    if on("reduceMotion") || on("lowPower") {stackOpened=now-1}
    let t=min(1,max(0,(now-stackOpened!-0.10)/0.72))
    if t<1 {pulse_at(now+1/60.0)}
    let spread=t*t*(3-2*t)
    let words=head.x+max(270,head.w/2+6),art=Box(words-272,head.y+51,262,216)
    let name=dark ? "layers-dark":"layers-light"
    let inset=Int((1-spread)*94)
    gpu.clipped(art.child(0,inset,art.w,art.h-2*inset)){gpu.sketch(name,art)}
    let layers=[("Nautica OS Native","Desktop, menu bar and Dock"),toolkit,compositor,(distribution,kernel)]
    for i in layers.indices.reversed() {
        let reveal=min(1,max(0,(t-0.59-0.04*Double(i))/0.29))
        let y=108+Int(((Double(i)-1.5)*(8+40*spread)).rounded())
        let plate=art.child(0,y-36,262,72)
        gpu.clipped(plate.child(0,0,207+Int(55*reveal),72)){gpu.sketch(name+"-\(i)",plate)}
        let x=words+Int(8*(1-reveal)),room=head.right-words-12
        aboutComponent(layers[i],x,art.y+y,room,Float(reveal))
    }
}

func about(_ b:Box) {
    let left=b.x+Metric.aboutInset,right=b.right-Metric.aboutInset
    let footer=b.bottom-60
    gpu.rect(b,panel,compactFrames ? 0:20)
    if !compactFrames {
        gpu.text("About Nautica OS",b.x+88,b.y+21,14,ink,face:.semibold)
        gpu.paint(b.child(0,43,b.w,1),colors.line)
    }
    let top=b.y+76
    aboutHeading(laptop ? "Nautica Laptop":"Nautica Desktop",left,top,right)
    let rows=[("processor","Processor",processor,""),("graphics","Graphics",graphics,""),("memory","Memory",memory,""),
              ("system","Operating system",distribution,kernel),("display","Display",display,"")]
    let pitch=max(29,min(42,(footer-top-92)/8))
    var y=top+24
    for (i,row) in rows.enumerated() {
        let height=pitch+(row.3.isEmpty ? 0:16),cy=y+height/2
        if i>0 {gpu.paint(Box(left+40,y,right-left-40,1),colors.line)}
        gpu.sketch(row.0,Box(left,cy-13,27,27),muted)
        aboutFact(row.1,row.2,left+40,right,cy,row.3)
        y+=height
    }
    if y+96<=footer {
        let step=min(66,(footer-y-4)/2)
        gpu.paint(Box(left,y+4,right-left,1),colors.line)
        for (i,part) in [("layers",toolkit),("box",compositor)].enumerated() {
            let cy=y+4+step/2+i*step
            gpu.sketch("kit-"+part.0,Box(left,cy-12,25,25),muted)
            aboutComponent(part.1,left+40,cy,right-left-40)
        }
    }
    gpu.paint(Box(left,footer,right-left,1),colors.line)
    if let installedUpdate {
        gpu.text("Installed "+installedUpdate,left,footer+21,12,ink,limit:right-left-138,face:.medium)
        gpu.text("Sign in again to use this version.",left,footer+39,12,muted,limit:right-left-138)
    }
    smallButton(Box(right-128,footer+15,128,30),"System details",primary:true){closePage("about");settingsPage("about")}
}

func generalPane(_ b:Box) {
    let groups=settingsCatalog.general,pitch=43,gap=14
    let height=groups.reduce(42){$0+$1.count*pitch+gap}
    settingsScroll(b,height){p in
        var y=0
        for ids in groups {
            let group=SettingsGroup(p,ids.count,pitch:pitch,offset:y)
            group.draw()
            for (i,id) in ids.enumerated() {
                let r=group.row(i)
                guard r.bottom>b.y,r.y<b.bottom else {continue}
                if id=="report" {
                    gpu.rect(Box(r.x+13,r.cy-12,24,24),0x647589,6)
                    gpu.icon("info-system",r.x+25,r.cy,16,0xffffff)
                    settingValue(r,"System Report","",leading:46){openPage("report")}
                    continue
                }
                let value:String
                switch id {
                case "about":value="Nautica OS "+Metric.nativeVersion
                case "storage":value=machine.map{capacity($0.available)+" available"} ?? ""
                case "screenshots":value="Save to "+captureFolder
                case "datetime":value=timeLabel()
                default:value=""
                }
                paneLink(id,value)(r)
            }
            y+=group.box.h+gap
        }
        smallButton(p.child(p.w-178,y+1,178,28),"Customize Settings…",primary:true){settingsPage("customize")}
    }
}
func aboutPane(_ b:Box) {
    let year=machine?["hardware","Firmware Date"].suffix(4) ?? ""
    let inches=machine?.outputs.first.map{(9..<100).contains($0.inches) ? "\($0.inches)-inch":""} ?? ""
    let detail=[laptop ? "Laptop":"Desktop",inches,year.allSatisfy{$0.isNumber} ? String(year):""].filter{!$0.isEmpty}.joined(separator:", ")
    var facts=[("Processor",processor),("Graphics",graphics),("Memory",memory),("Startup disk","Pacific HD"),
               ("Kernel",prefs["kernel"] ?? "—"),("Runtime","Swift"),
               ("Motherboard",machine?["hardware","Main Board"] ?? ""),("Cores",machine?["hardware","Logical Processors"] ?? "")].filter{!$0.1.isEmpty}
    if let installedUpdate {facts.insert(("After next sign-in",installedUpdate),at:0)}
    settingsScroll(b,10+282+14+facts.count*45+14+199+14){p in
        let head=p.child(0,10,p.w,282)
        card(head,7,tile,colors.s_line.rgb)
        let end=aboutHeading("Nautica OS",head.x+20,head.y+30,head.right-20)
        trailing(detail,head.right-20,head.y+30,max(0,head.right-end-30),12)
        aboutStack(head)
        let group=SettingsGroup(p,facts.count,pitch:45,offset:306)
        group.draw()
        for (i,row) in facts.enumerated() {
            let r=group.row(i)
            aboutFact(row.0,row.1,r.x+13,r.right-13,r.cy)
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
    if diskDetail(b) {return}
    let folders=["Documents","Downloads","Desktop","Pictures","Music","Videos","Trash"]
    let affected=itemInfo.filter{$0.key.hasPrefix("local:")}
    var sizes=[String:Int]()
    for (key,info) in affected {
        let name=String(key.dropFirst(6).prefix(while:{$0 != "/"}))
        sizes[name,default:0]+=info.bytes
    }
    let entries=[("Documents","tag-folder-Blue","Review Documents","See your largest documents first."),
                 ("Downloads","tag-folder-Green","Review Downloads","Check saved downloads and move files you no longer need to Trash."),
                 ("Trash","trash","Review Trash","Inspect or restore files you’ve moved to Trash.")]
    settingsScroll(b,815+driveListHeight+folderUsage.height){area in
        let p=area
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
        folderUsage.draw(p)
        driveList(p.offset(0,folderUsage.height))
        let cleanup=p.child(0,driveListHeight+folderUsage.height+116,p.w,90)
        card(cleanup,8,tile,colors.s_line.rgb)
        let automatic=cleanup.child(0,0,cleanup.w,44)
        option(automatic,"Automatically clear old app caches",on("autoClearCaches"),control:(ControlID(ControlScope("settings","storage"),"autoClearCaches"),"Automatically clear old app caches")){
            toggle("autoClearCaches")
        }
        let note="At sign-in, clear caches unused for 30 days. No backup."
        gpu.text(gpu.fitted(note,cleanup.w-158,12),cleanup.x+13,cleanup.y+61,12,muted)
        smallButton(cleanup.child(cleanup.w-139,48,126,26),"Review Caches…",id:ControlID(ControlScope("settings","storage"),"reviewCaches")){CleanupScope.caches.open()}
        let lower=p.offset(0,driveListHeight+folderUsage.height+105)
        gpu.text("Recommendations",lower.x+4,lower.y+131,14,ink,face:.semibold)
        let rec=SettingsGroup(lower,entries.count,pitch:65,offset:151);rec.draw()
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
        gpu.text("Finder Folders",lower.x+4,lower.y+380,14,ink,face:.semibold)
        smallButton(lower.child(lower.w-84,367,84,24),"Refresh",enabled:!systemBusy){refreshNativeFiles();requestSystem()}
        let ranked=folders.sorted{(sizes[$0] ?? 0)>(sizes[$1] ?? 0)}
        let list=SettingsGroup(lower,ranked.count,pitch:38,offset:400);list.draw()
        for (i,name) in ranked.enumerated() {
            let row=list.row(i)
            itemIcon(name,name=="Trash" ? "trash":"folder",row.x+23,row.cy,24)
            gpu.text(name,row.x+45,row.cy,13,ink)
            trailing(capacity(sizes[name] ?? 0),row.right-36,row.cy,168)
            symbol("forward",row.right-16,row.cy,15)
            button(row){navigate(name)}
        }
        gpu.text("Finder totals include indexed files only.",lower.x+8,lower.y+688,12,muted)
    }
}

private let hardwarePages=[("processor","Processor"),("memory","Memory"),("graphics","Graphics/Displays"),("audio","Audio"),("bluetooth","Bluetooth"),("camera","Camera"),("nvme","NVMExpress"),("pci","PCI"),("power","Power"),("storage","Storage"),("thermal","Temperatures & Fans"),("thunderbolt","Thunderbolt/USB4"),("usb","USB")]
private let reportSections:[(String,String,[(String,String)])]=[
    ("hardware","Hardware",hardwarePages),
    ("network","Network",[("ethernet","Ethernet"),("wifi","Wi-Fi")]),
    ("software","Software",[("applications","Applications"),("runtime","Application Runtime"),("session","Desktop Session"),("diagnostics","Diagnostics")]),
    ("preferences","Preferences",PacificPreferences.domains.map{($0,String($0.dropFirst(12)))})]
private func reportRows(_ key:String)->[(String,String)] {
    var rows=machine?.fields[key] ?? []
    if key=="hardware" {
        rows.insert(("Processor",processor),at:min(3,rows.count))
        rows.insert(("Memory",memory),at:min(4,rows.count))
        rows.append(("Graphics",graphics))
    }
    if key=="processor" {
        rows=[("Processor",processor)]+(machine?.fields["hardware"] ?? []).filter{["Physical Cores","Logical Processors","Architecture"].contains($0.0)}
    }
    if key=="graphics" {
        rows.insert(("In use",graphics),at:0)
        for output in (machine?.outputs ?? []).reversed() {rows.insert((output.title,output.summary+"  ·  "+output.active.hertz),at:1)}
    }
    if key=="runtime" {rows=[("Application Runtime","Swift"),("Framework","PacificKit"),("Renderer",String(cString:graphics_card())),("Display Protocol","Wayland")]}
    if key=="preferences" {rows=[("Editing","Select a domain, then Unlock. Save & Lock applies your changes. Cancel discards them. Restore Defaults resets only the controls in this domain."),("Format","Binary property lists · schema 1"),("Reading order","Runtime, app, global, defaults"),("Domains","Saved values come from the selected file. Inherited values come from global settings, the host or defaults. Private entries are hidden.")]}
    if key=="session" {rows=[("Desktop","Nautica OS Native "+Metric.nativeVersion),("Session size","\(width*gpu.scale) × \(height*gpu.scale)"),("Buffer scale","\(gpu.scale)×"),("Theme",dark ? "Dark":"Light")]}
    if key=="storage",let volume=machine {rows+=[("Volume","Pacific HD"),("Capacity",capacity(volume.total)),("Used",capacity(volume.used)),("Available",capacity(volume.available))]}
    if let page=livePage {rows+=page.rows(key).map{$0.1.isEmpty ? ("",$0.0):$0}}
    return rows
}
func systemReport(_ b:Box){
    let layout=ReportLayout(b,compact:compactFrames),tree=layout.tree,top=layout.header,body=layout.content,foot=layout.footer
    var nodes=[(String,String,Bool)]()
    for (key,title,children) in reportSections {
        nodes.append((key,title,true))
        if unfolded.contains(key) {nodes+=children.map{($0.0,$0.1,false)}}
    }
    reportLimit=max(0,nodes.count*ReportLayout.rowHeight-tree.h)
    reportOffset=min(reportOffset,reportLimit)
    gpu.clipped(tree){
        for (index,node) in nodes.enumerated() {
            let r=layout.node(index,offset:reportOffset)
            let selected=category==node.0
            if selected {gpu.rect(r,tint,6)}
            let color=selected ? 0xffffff:ink
            gpu.text(node.1,r.x+(node.2 ? 24:46),r.cy,14,color)
            button(r){
                if category != node.0 {lockPreferences()}
                category=node.0;scroll=0
                if category.hasPrefix("org.pacific.") {nativePrefs.readSaved(category)}
            }
            if node.2 {
                symbol(unfolded.contains(node.0) ? "down":"forward",r.x+11,r.cy,14,color)
                button(r.child(0,0,23,r.h)){
                    if unfolded.contains(node.0) {
                        unfolded.remove(node.0)
                        if reportSections.first(where:{$0.0==node.0})?.2.contains(where:{$0.0==category})==true {lockPreferences();category=node.0;scroll=0}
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
    button(top.child(top.w-41,0,41,top.h)){if !systemBusy {refreshReport()}}
    if category.hasPrefix("org.pacific.") {
        preferenceInspector(body,category)
    } else if category=="applications" {
        reportApplications(body)
    } else {
        reportDetails(body,title)
    }
    gpu.rect(foot,ink,0,0.035);gpu.rect(foot.child(0,0,foot.w,1),stroke)
    machineArtwork(foot.child(21,13,20,14),portable:laptop)
    let caption=gpu.fitted(computerName,foot.w/2-42,14)
    gpu.text(caption,foot.x+48,foot.cy,14,muted)
    let end=foot.x+60+gpu.measure(caption,14)
    symbol("forward",end,foot.cy,13)
    let live=deviceKeys.contains(category)
    let note=live ? (systemNotice.isEmpty ? "Live · \(preferenceNumber("reportSeconds")) s":systemNotice):""
    let room=min(foot.w/3,gpu.measure(note,12)+16)
    gpu.text(gpu.fitted(title,max(20,foot.right-end-room-24),14),end+13,foot.cy,14,muted)
    trailing(note,foot.right-14,foot.cy,room,12)
}
private struct ReportLine {
    let label:String,lines:[String],y:Int
}
private var formatted:(key:String,width:Int,height:Int,rows:[ReportLine])?
private func reportDetails(_ body:Box,_ title:String) {
    let split=min(218,body.w*38/100)
    if formatted?.key != category || formatted?.width != body.w {
        var y=48
        let details=reportRows(category).map{label,value -> ReportLine in
            let heading=label.isEmpty
            let lines=wrapped(value,body.w-(heading ? 54:split+25)){gpu.measure($0,14,face:heading ? .semibold:.regular)}
            if heading {y+=10}
            defer {y+=max(1,lines.count)*20+(heading ? 5:1)}
            return ReportLine(label:label,lines:lines,y:y)
        }
        formatted=(category,body.w,y+16,details)
    }
    guard let details=formatted else {return}
    settingsScroll(body.inset(6),details.height) {r in
        gpu.text(title+(["hardware","software","network"].contains(category) ? " Overview":""),r.x+15,r.y+17,15,ink,true)
        if details.rows.isEmpty {
            let note = !systemNotice.isEmpty ? systemNotice:systemBusy ? "Reading…":"No devices reported."
            gpu.text(note,r.x+18,r.y+54,14,muted)
        }
        for row in details.rows {
            var y=r.y+row.y
            if y>body.bottom+12 {break}
            if y+row.lines.count*20<body.y {continue}
            let header=row.label.isEmpty
            if header {gpu.rect(Box(r.x+12,y-14,r.w-24,1),stroke)}
            else {gpu.text(gpu.fitted(row.label,split-32,14),r.x+17,y,14,muted)}
            for line in row.lines {
                gpu.text(line,header ? r.x+15:body.x+split,y,14,ink,header)
                y+=20
            }
        }
    }
}
