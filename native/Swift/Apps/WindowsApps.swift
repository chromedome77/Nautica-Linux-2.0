import Glibc
import PacificNativeKit

/// Windows apps. windows_service.py runs each in a sealed folder of its own. This program only knows names and choices.
private struct Bottle {let id,name,state:String;let internet,sound,mic,system:Bool;let size:Int;var programs=[App]()}
private struct Offer {let key,name:String;let size:Int}
private var bottles=[Bottle](),offers=[Offer](),wine:String?
private var chosen:Offer?,ticket="",online=false,waiting="",waitingSince=0.0,armed="",armedAt=0.0
let windowsSetup="windows-setup"

func isWindowsApp(_ id:String)->Bool {id.hasPrefix("win-")}
/// Apps that are not a view of Native: they open in a window of their own.
func opensOutside(_ id:String)->Bool {isException(id) || isWindowsApp(id)}
/// This page has buttons of its own.
func asksItself(_ id:String)->Bool {id==windowsSetup}

@discardableResult func windowsRequest(_ packet:String)->Bool {
    guard waiting.isEmpty || frame_time()-waitingSince>12 else {return false}
    guard sendSetting("windows",packet) else {complain("The service for Windows apps isn’t available.");return false}
    waiting=packet;waitingSince=frame_time()
    return true
}
func openWindowsApp(_ item:App) {if windowsRequest("open "+item.id) {message="Opening \(item.name)…"}}

func receiveWindows() {
    let rows=readRows("/run/windows/status")
    guard let first=rows.first,first.count==2 else {waiting="";return}
    let before=bottles
    var found=[Bottle](),files=[Offer]()
    for r in rows.dropFirst() {
        switch r[0] {
        case "wine" where r.count==2:wine=r[1]
        case "app" where r.count==9:found.append(Bottle(id:r[1],name:r[2],state:r[3],internet:r[4]=="1",sound:r[5]=="1",mic:r[7]=="1",system:r[8]=="1",size:Int(r[6]) ?? 0))
        case "program" where (3...4).contains(r.count) && isWindowsApp(r[1]) && !found.isEmpty:
            let drawn=access("/run/windows/icons/"+r[1]+".png",R_OK)==0
            found[found.count-1].programs.append(App(r[1],r[2],r[1],fallback:drawn ? nil:r.count==4 ? r[3]:r[2]))
        case "file" where r.count==4:files.append(Offer(key:r[1],name:r[2],size:Int(r[3]) ?? 0))
        default:break
        }
    }
    bottles=found;offers=files
    apps.removeAll{isWindowsApp($0.id)}
    apps+=found.flatMap{$0.programs}
    if stack.contains("iconpreview") || stashed.contains("iconpreview") {refreshInstalledIcons()}
    waiting=""
    if first[0]=="review" {ticket=first[1];return}
    if ["added","nothing","failed","closed"].contains(first[0]),message.hasPrefix("Windows is being")||message.hasPrefix("Opening ") {message=""}
    let fresh=found.first{new in new.state != "setup" && !before.contains{$0.id==new.id && $0.state != "setup"}}
    switch first[0] {
    case "added":
        if let app=fresh {postNotice(app.programs.count==1 ? app.programs[0].name:app.name,"Ready. You find it in Applications.","settings:windows")}
    case "nothing":postNotice("Windows Apps","Nothing was installed, so nothing was kept.","settings:windows")
    case "failed":postNotice("Windows Apps","Wine couldn’t prepare a folder for this app.","settings:windows")
    case "full":complain("There isn’t enough free space for this app.")
    case "running":message="Already open in a separate window."
    case "changed":message="This takes effect when the app opens the next time."
    case "removed":message="Moved to the Trash of your Linux account."
    case "denied":complain("That didn’t work. Look at the list and try again.")
    default:break
    }
}

private func review(_ offer:Offer) {
    guard windowsRequest("review "+offer.key) else {return}
    clearInput();chosen=offer;ticket="";online=false
    pending=App(windowsSetup,offer.name,"windowsapp")
}
private func start() {
    guard let offer=chosen,!ticket.isEmpty else {return}
    let proof=ticket;ticket="";pending=nil
    if windowsRequest("setup \(offer.key) \(proof) "+(online ? "internet":"offline")) {message="Windows is being prepared. The setup opens in a few seconds."}
}
/// Before a file from the internet runs for the first time.
func windowsDialog() {
    guard let offer=chosen else {pending=nil;return}
    let b=movableSheet(Box(width/2-245,height/2-157,490,314),82,key:"windowsSetup")
    gpu.icon("windowsapp",b.x+48,b.y+48,52)
    gpu.text(gpu.fitted("Set up “\(offer.name)”?",b.w-120,17,face:.semibold),b.x+90,b.y+39,17,ink,true)
    gpu.text("Windows app  ·  \(offer.size) MB",b.x+90,b.y+62,13,muted)
    for (i,line) in ["It gets a Windows folder of its own and can’t see your files,","passwords or other apps. You share files with it through",
                     "the folder “Windows Files” in your home folder.","Nobody has checked this file. Only open what you trust."].enumerated() {
        gpu.text(line,b.x+23,b.y+101+i*22,14,ink)
    }
    let row=b.child(12,193,b.w-24,42)
    gpu.rect(row,dark ? 0xffffff:0,9,0.06)
    gpu.text("Allow internet",row.x+13,row.cy,14,ink)
    gpu.text("Some setups need it",row.x+118,row.cy,12,muted)
    option(row.child(row.w-62,0,62,row.h),"",online){online.toggle()}
    smallButton(b.child(b.w-250,257,98,31),"Cancel"){pending=nil;ticket="";chosen=nil}
    smallButton(b.child(b.w-141,257,118,31),"Set Up",enabled:!ticket.isEmpty && waiting.isEmpty,primary:true){start()}
}

private func size(_ megabytes:Int)->String {megabytes>=1000 ? "\(megabytes/1000).\(megabytes%1000/100) GB":"\(megabytes) MB"}
private func programRow(_ app:App,_ bottle:Bottle)->PrefRow {
    { r in
        gpu.icon(app.icon,r.x+28,r.cy,30)
        gpu.text(gpu.fitted(app.name,r.w-190,14,face:.medium),r.x+54,r.cy,14,ink,face:.medium)
        smallButton(r.child(r.w-77,10,64,25),"Open",enabled:waiting.isEmpty && bottle.state=="ready"){openWindowsApp(app)}
        if bottle.state=="open" {gpu.text("Open",r.right-128,r.cy,12,muted)}
    }
}
/// A Windows app and its folder are one thing: programs that were set up together go together.
func removeWindowsApp(_ id:String) {
    guard let b=bottles.first(where:{$0.programs.contains{$0.id==id}}) else {return}
    guard b.state=="ready",waiting.isEmpty else {complain("Quit “"+b.name+"” first.");return}
    let others=b.programs.filter{$0.id != id}.map{$0.name}
    ask("Move “"+gpu.fitted(b.name,220,13,face:.bold)+"” to the Trash?",(others.isEmpty ? "":"This also removes "+others.joined(separator:", ")+". ")+"The app goes with its own Windows folder and settings. Your files in “Windows Files” stay.",
        icon:app(id).icon,["Move to Trash","Cancel"],destroys:true){answer,_ in
        if answer==0 {windowsRequest("remove "+b.id)}
    }
}
private func bottleRows(_ b:Bottle)->[PrefRow] {
    if b.state=="setup" {return [readout("The setup is running","Close its window when it is done")]}
    let ready=armed==b.id && frame_time()-armedAt<5
    return b.programs.map{programRow($0,b)}+[
        prefSwitch("Internet",b.internet){windowsRequest("set \(b.id) internet "+(b.internet ? "off":"on"))},
        prefSwitch("Sound playback",b.sound){windowsRequest("set \(b.id) sound "+(b.sound ? "off":"on"))},
        windowsAudioSwitch(b,"mic","Microphone"),
        windowsAudioSwitch(b,"system","System audio recording"),
        readout("Files, drive D in the app","Windows Files/"+b.name),
        prefAction("Uses "+size(b.size),ready ? "Click Again to Remove":"Remove…",enabled:b.state=="ready" && waiting.isEmpty){
            if ready {armed="";windowsRequest("remove "+b.id)} else {armed=b.id;armedAt=frame_time()}
        }]
}
func windowsSections()->[PrefSection] {
    guard let version=wine else {return [("",[prefAction("Looking for Windows apps…","Retry"){windowsRequest("list")}])]}
    if version.isEmpty {return [("",[readout("Wine isn’t installed","Install the package “wine”"),prefAction("Look again","Retry"){windowsRequest("list")}])]}
    var rows=[PrefSection]()
    let files:[PrefRow]=offers.prefix(12).map{offer in { r in
        gpu.icon("windowsapp",r.x+28,r.cy,30)
        gpu.text(gpu.fitted(offer.name,r.w-220,14,face:.medium),r.x+54,r.cy,14,ink,face:.medium)
        gpu.text(size(offer.size),r.right-160,r.cy,12,muted)
        smallButton(r.child(r.w-95,10,82,25),"Set Up…",enabled:waiting.isEmpty){review(offer)}
    }}
    rows.append(("Installers in Downloads",(files.isEmpty ? [readout("No .exe or .msi files in Downloads","")]:files)+[prefAction("Check for installers","Refresh",enabled:waiting.isEmpty){windowsRequest("list")}]))
    for b in bottles {rows.append((b.programs.count==1 ? b.programs[0].name:b.name,bottleRows(b)))}
    rows.append(("Compatibility",[readout("Wine version",version),readout("Unsupported","Drivers, .NET and games with anti-cheat")]))
    return rows
}

private func windowsAudioSwitch(_ b:Bottle,_ source:String,_ label:String)->PrefRow {
    let value=source=="mic" ? b.mic:b.system
    return prefSwitch(label,value){windowsRequest("set \(b.id) \(source) "+(value ? "off":"on"))}
}
func windowsAudioRows(_ source:String)->[PrefRow] {
    bottles.filter{$0.state != "setup"}.map{windowsAudioSwitch($0,source,$0.name+"  ·  Windows")}
}
