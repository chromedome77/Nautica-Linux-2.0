import PacificNativeKit

private let netNames=["isolated":"Offline","local":"Local only","internet":"Internet only","network":"Unrestricted"]
private let lifetime=["once":"Once","quit":"Until quit","session":"Until logout","always":"Always"]
private let folderChoices=["selected","saves","Pictures","Documents","Downloads","Videos","Music"]
private let clipboardChoices=[("off","Off"),("out","Copy out only"),("on","Copy and paste")]
private struct AccessRow {
    let app:App, mode:String, stamp:String, program:String
    let graphics:Bool, trusted:Bool, enabled:Bool, running:Bool
    let choice:String, gpuLife:String, networkLife:String, folder:String, folderLife:String, clipboard:String,clipboardLife:String
    let devices:[String:Bool]?      // the camera and the microphone, for the access levels that can have them
    let pages:Bool?     // nil: not an app folder, so there is nothing to allow
    let pageReview:String?
    var network:String {pageReview ?? mode}
    var paused:Bool {pageReview != nil && network != "isolated"}
    var broad:Bool {netNames[mode]==nil}
    var files:String {mode=="build" ? "Account":broad ? accessTitle(mode):folder=="selected" ? "Selected":folder=="saves" ? "Own folder":folder}
    var target:String {app.id+"\t"+stamp}
}
private var entries=[AccessRow](),automatic=false,shareClipboard=false
private var selection="",filterBefore="",listPosition=0,duration=2
private var metrics=[String](),lastPoll=0.0
var viewingAppPermissions:Bool {pane=="appaccess" && !selection.isEmpty}

func refreshAppPermissions(_ data:[[String]],_ apps:[App],_ states:[String:(mode:String,stamp:String)]) {
    var info=[String:[String]](),program=[String:String](),pages=[String:Bool](),review=[String:String](),devices=[String:[String:Bool]]()
    var graphics=Set<String>(),trusted=Set<String>(),enabled=Set<String>(),busy=Set<String>()
    automatic=false;shareClipboard=false
    for row in data where row.count>=2 {
        let key=row[1]
        switch row[0] {
        case "permission" where row.count==9:info[key]=row
        case "program" where row.count==3:program[key]=row[2]
        case "pages" where row.count==3:pages[key]=row[2]=="1"
        case "pageReview" where row.count==3 && netNames[row[2]] != nil:review[key]=row[2]
        case "devices" where row.count==4:devices[key]=["camera":row[2]=="1","microphone":row[3]=="1"]
        case "shareClipboard":shareClipboard=key=="1"
        case "automaticGPU":automatic=key=="1"
        case "graphics":graphics.insert(key)
        case "directGPU":enabled.insert(key)
        case "busyApp":busy.insert(key)
        case "trustedGPU":trusted.insert(key)
        default:break
        }
    }
    entries=apps.compactMap{app -> AccessRow? in
        let k=app.id
        guard let state=states[k],let row=info[k] else {return nil}
        return AccessRow(app:app,mode:state.mode,stamp:state.stamp,program:program[k] ?? k,
            graphics:graphics.contains(k),trusted:trusted.contains(k),enabled:enabled.contains(k),running:busy.contains(k),
            choice:row[2],gpuLife:row[3],networkLife:row[4],folder:row[5],folderLife:row[6],clipboard:row[7]=="1" ? "on":row[7]=="2" ? "out":"off",clipboardLife:row[8],devices:devices[k],pages:pages[k],pageReview:review[k])
    }.sorted{$0.app.name.lowercased()<$1.app.name.lowercased()}
    if !selection.isEmpty {
        if !entries.contains(where:{$0.app.id==selection}) {leaveAppPermissions()}
        else if !entries.contains(where:{$0.app.id==selection && $0.running}) {metrics=[]}
    }
}
func appPermissionTick() {
    guard viewingAppPermissions,page=="settings",overlay.isEmpty,!applicationBusy,
          frame_time()-lastPoll>=2,entries.contains(where:{$0.app.id==selection && $0.running}) else {return}
    lastPoll=frame_time();pulse_at(lastPoll+2.01)
    applicationRequest("activity",selection)
}
func receiveAppActivity(_ data:[[String]]) {
    if let row=data.first(where:{$0.count==9 && $0[0]=="metrics" && $0[1]==selection}) {
        metrics=Array(row.dropFirst(2));dirty()
    }
}
func leaveAppPermissions() {
    guard !selection.isEmpty else {return}
    selection="";metrics=[];scroll=listPosition
    if !filterBefore.isEmpty {focusField="accessFilter";query=filterBefore;cursor = -1}
    dirty()
}
func appPermissionsItem(_ id:String)->MenuItem? {
    guard entries.contains(where:{$0.app.id==id}) else {return nil}
    return MenuItem("App Permissions…"){
        settleLayer()
        guard let row=entries.first(where:{$0.app.id==id}) else {return}
        frontChosen();settingsPage("appaccess");details(row)
    }
}
private func details(_ row:AccessRow) {
    filterBefore=focusField=="accessFilter" ? query:""
    listPosition=scroll;clearInput();scroll=0;selection=row.app.id
    duration=2;lastPoll=0;metrics=[];dirty()
}
private func change(_ row:AccessRow,_ field:String,_ value:String,_ life:String) {
    guard !applicationBusy || requestingAppActivity else {return}
    let removing=["isolated","off","selected"].contains(value)
    let grant=removing || value=="auto" ? "always":life
    let packet=[row.target,field,value,grant].joined(separator:"\t")
    func apply(){applicationRequest("permit",packet)}
    if removing {apply();return}
    if row.running && grant != "always" {complain(quitFirst);return}
    ask("Change access for "+row.app.name+"?",meaning(row,field,value)+" "+lasting(grant),icon:row.app.icon,["Allow","Cancel"],cautious:true){i,_ in if i==0 {apply()}}
}
private let quitFirst="Quit the app before granting temporary access."
private func lasting(_ grant:String)->String {
    grant=="once" ? "For the next launch only.":grant=="quit" ? "For the next run, until all copies quit.":"Saved for future launches. Reopen the app to apply."
}
private func meaning(_ row:AccessRow,_ field:String,_ value:String)->String {
    switch field {
    case "gpu":return value=="auto" ? "Use the trusted graphics apps setting.":"Allow direct access to the graphics driver for drawing and computing."
    case "clipboard" where value=="out":return "While focused, this app can send copies to the desktop. It can’t read copies from other apps."
    case "clipboard":return "While focused, this app can read or replace copied text and images before you paste."
    case "camera":return "Allow the app to take pictures and video with every camera on this computer, whenever it runs."
    case "microphone":return "Allow the app to record the microphone and the sound that other apps play, whenever it runs."
    case "pages":
        let resume=row.paused ? " Network access resumes with “"+netNames[row.network]!+"”." : ""
        return "This build can create sandboxes for web pages, which gives it more access to the Linux kernel. If the app changes, it goes offline until you approve it again."+resume
    case "network":
        switch value {
        case "local":return "Allow private IPv4 destinations. Use a local address. Public DNS and internet connections stay blocked."
        case "internet":return "Allow public IPv4 destinations and DNS. Private and directly connected networks stay blocked."
        default:return "Allow the internet and local network. The app can send data it has already saved."
        }
    case "folder" where value=="saves":return "Let the app save into its own new folder inside your Downloads. It can’t see or change anything else there."
    default:return "Allow read-only access to your Native "+value+" folder at /shared/"+value+". The app can keep copies."
    }
}
/// A single permission that Nautica AI proposes, by the same rules as the controls on this page.
func permissionPlan(_ id:String,_ field:String,_ value:String,_ life:String)->ChangePlan? {
    func current()->AccessRow? {entries.first{$0.app.id==id}}
    func read(_ row:AccessRow)->(value:String,life:String)? {
        switch field {
        case "network":return (row.network,row.networkLife)
        case "gpu":return (row.choice=="auto" && !row.trusted ? "off":row.choice,row.gpuLife)
        case "folder":return (row.folder,row.folderLife)
        case "clipboard":return (row.clipboard,row.clipboardLife)
        case "pages":return row.pages.map{($0 ? "on":"off","always")}
        case "camera","microphone":return row.devices?[field].map{($0 ? "on":"off","always")}
        case "all":
            let bare=row.network=="isolated" && !row.enabled && row.folder=="selected" && row.clipboard=="off" && row.pages != true
            return (bare ? "off":"on","always")
        default:return nil
        }
    }
    func label(_ v:String)->String {
        switch field {
        case "network":return netNames[v] ?? accessTitle(v)
        case "clipboard":return clipboardChoices.first{$0.0==v}?.1 ?? "Off"
        case "folder":return v=="selected" ? "Selected files":v=="saves" ? "Own folder in Downloads":v+", read only"
        case "all":return v=="off" ? "Offline, private storage":"Current access"
        default:return v=="auto" ? "Automatic":v=="on" ? "On":"Off"
        }
    }
    guard let row=current(),let now=read(row) else {return nil}
    let names=["network":"Network","gpu":"Direct GPU","folder":"Files","clipboard":"Clipboard","pages":"Page sandbox","camera":"Camera","microphone":"Microphone","all":"Revoke all access"]
    let removing=["isolated","off","selected"].contains(value),grant=removing || value=="auto" || ["pages","camera","microphone"].contains(field) ? "always":life
    func named(_ v:String,_ l:String)->String {label(v)+(l=="always" ? "":" ("+(lifetime[l] ?? l).lowercased()+")")}
    var plan=ChangePlan(title:row.app.name+"  ·  "+(names[field] ?? field),icon:row.app.icon,from:named(now.value,now.life),to:named(value,grant),
        note:removing ? "Saved for future launches. Quit running copies to end their access.":meaning(row,field,value)+" "+lasting(grant))
    if field=="clipboard" && !shareClipboard {plan.problem="Clipboard sharing is off in App Permissions."}
    else if now.value==value && (now.life==grant || removing) {plan.problem="It is already set this way."}
    else if row.broad && field != "all" && row.devices?[field]==nil {plan.problem=accessTitle(row.mode)+" access already includes more than this. Choose Isolated for the app first."}
    else if row.running && grant != "always" {plan.problem=quitFirst}
    else if field=="gpu" && value=="auto" && !row.trusted {plan.problem="Automatic is only for trusted graphics apps."}
    plan.waits=true
    plan.apply={
        guard let row=current() else {return false}
        return field=="all" ? requestAppChange("revoke",row.target):requestAppChange("permit",[row.target,field,value,grant].joined(separator:"\t"))
    }
    plan.holds={current().flatMap(read)?.value==value}
    // A temporary grant that was replaced has no way back to its own duration.
    if field != "all" && now.life=="always" && (netNames[row.mode] != nil || row.devices?[field] != nil) {
        plan.undo=ChangeRequest(kind:"app",id:id,field:field,value:now.value,life:"always")
    }
    return plan
}
private func sharingRow(_ b:Box) {
    let title="Share clipboard between apps"
    card(b,10,tile,colors.s_line.rgb)
    gpu.text(title,b.x+13,b.cy-9,13,ink,limit:b.w-78,face:.medium)
    let detail=shareClipboard ? "Swift and Rust apps can paste. Other Linux apps can copy out.":"Sharing is off for isolated apps. Your app choices are saved."
    gpu.text(detail,b.x+13,b.cy+10,12,muted,limit:b.w-71)
    option(b,"",shareClipboard,control:(ControlID(ControlScope(drawing,pane),"shareClipboard"),title)){
        guard !applicationBusy else {return}
        if shareClipboard {applicationRequest("shareClipboard","0");return}
        ask("Share the clipboard between apps?","Focused Swift and Rust apps can read or replace copied text and images before you paste. Other Linux apps can send copies. Your saved choices apply when apps reopen.",icon:"settings",["Enable","Cancel"],cautious:true){i,_ in
            if i==0 {applicationRequest("shareClipboard","1")}
        }
    }
}
private func automaticRow(_ b:Box) {
    card(b,10,tile,colors.s_line.rgb)
    gpu.text("Automatic GPU for trusted graphics apps",b.x+13,b.cy-9,13,ink,limit:b.w-78,face:.medium)
    gpu.text("System graphics apps only. Other apps need your approval.",b.x+13,b.cy+10,12,muted,limit:b.w-78)
    let id=ControlID(ControlScope(drawing,pane),"autoGPU")
    option(b,"",automatic,control:(id,"Automatic GPU for trusted graphics apps")){
        guard !applicationBusy else {return}
        if automatic {applicationRequest("automaticGPU","0");return}
        ask("Enable automatic GPU access?","Blender, mpv, Photos, Image Capture and Video Player can use the GPU when their setting is Automatic. Individual choices take priority.",icon:"settings",["Enable","Cancel"],cautious:true){i,_ in
            if i==0 {applicationRequest("automaticGPU","1")}
        }
    }
}
func appAccessPane(_ b:Box) {
    if let row=entries.first(where:{$0.app.id==selection}) {accessDetails(b,row);return}
    let text=focusField=="accessFilter" ? query.lowercased():""
    let items=entries.filter{text.isEmpty || $0.app.name.lowercased().contains(text) || $0.program.lowercased().contains(text)}
    let groups=[("Graphics & Video",true),("Other Apps",false)].map {title,graphics in
        (title,items.filter{$0.graphics==graphics})
    }.filter{!$0.1.isEmpty}
    searchBox(b.child(0,0,b.w,30),"accessFilter","Search apps")
    sharingRow(b.child(0,40,b.w,55))
    automaticRow(b.child(0,103,b.w,55))
    let gx=b.right-252,nx=b.right-164,fx=b.right-75
    gpu.text("Apps",b.x+13,b.y+180,13,ink,face:.semibold)
    for (label,x) in [("Direct GPU",gx),("Network",nx),("Files",fx)] {
        gpu.text(label,x,b.y+180,13,ink,center:true,face:.semibold)
    }
    let body=b.child(0,195,b.w,b.h-227),pitch=52
    let height=groups.reduce(0){$0+37+$1.1.count*pitch}
    settingsScroll(body,height){area in
        var y=0
        for (title,list) in groups {
            gpu.text(title,area.x+4,area.y+y+13,12,muted,face:.medium)
            let group=SettingsGroup(area,list.count,pitch:pitch,offset:y+28)
            group.draw()
            for (i,row) in list.enumerated(){
                let r=group.row(i),item=row.app
                guard r.bottom>body.y,r.y<body.bottom else {continue}
                let size=gx-r.x-100,id=ControlScope(drawing,pane)
                let name=r.child(0,0,gx-r.x-32,r.h)
                if controlButton(name,ControlID(id,"detail."+item.id),.button,item.name+" permissions",{details(row)}) {
                    gpu.rect(name.inset(3),tint,6,0.07)
                }
                gpu.icon(item.icon,r.x+27,r.cy,30)
                gpu.text(gpu.fitted(item.name,size,14,face:.medium),r.x+52,r.cy-8,14,ink,face:.medium)
                let description=row.running ? "Running · "+row.program:row.program
                gpu.text(gpu.fitted(description,size,12),r.x+52,r.cy+10,12,row.running ? tint:muted)
                let right=r.child(nx-r.x+32,0,r.right-nx-32,r.h)
                if button(right,{details(row)}) {gpu.rect(right.inset(3),tint,6,0.07)}
                gpu.text(gpu.fitted(row.files,75,12),fx,r.cy,12,ink,center:true)
                symbol("forward",r.right-17,r.cy,14,muted)
                if row.broad {
                    settingValue(Box(gx-46,r.y,nx-gx+75,r.h),"Both included",""){details(row)}
                    continue
                }
                func toggle(_ x:Int,_ label:String,_ active:Bool,_ note:String,_ run:@escaping ()->Void) {
                    let box=Box(x-29,r.cy-18-(note.isEmpty ? 0:7),58,36)
                    option(box,"",active,control:(ControlID(id,label+"."+item.id),label+" for "+item.name),run)
                    if !note.isEmpty {gpu.text(note,x,r.cy+14,10,muted,center:true)}
                }
                let gpuNote=row.gpuLife != "always" ? (lifetime[row.gpuLife] ?? ""):row.trusted && row.choice=="auto" && automatic ? "Auto":""
                let netNote=row.paused ? "Paused":row.mode=="local" ? "Local only":row.mode=="internet" ? "Internet":row.networkLife=="always" ? "":lifetime[row.networkLife] ?? ""
                toggle(gx,"Direct GPU",row.enabled,gpuNote){change(row,"gpu",row.enabled ? "off":"on","always")}
                toggle(nx,"Network",row.network != "isolated",netNote){change(row,"network",row.network=="isolated" ? "network":"isolated","always")}
            }
            y+=group.box.h+37
        }
        if groups.isEmpty {gpu.text(entries.isEmpty ? "Looking for apps…":"No matching apps",body.cx,body.cy,13,muted,center:true)}
    }
    gpu.text("Select an app for exceptions. Quit and reopen apps to apply changes.",b.x+4,b.bottom-12,12,muted,limit:b.w-8)
}

private func accessDetails(_ b:Box,_ row:AccessRow) {
    let app=row.app
    let top=b.child(0,0,b.w,52)
    let back=top.child(0,8,90,30)
    if controlButton(back,ControlID(ControlScope(drawing,pane),"permissions.back"),.button,"All Apps",{leaveAppPermissions()}) {
        gpu.rect(back,tint,6,0.08)
    }
    symbol("back",back.x+10,back.cy,16,tint)
    gpu.text("All Apps",back.x+24,back.cy,13,tint,face:.medium)
    gpu.icon(app.icon,top.x+117,top.cy-2,38)
    gpu.text(gpu.fitted(app.name,b.w-240,16,face:.semibold),top.x+147,top.cy-11,16,ink,face:.semibold)
    gpu.text(gpu.fitted(row.program,b.w-240,12),top.x+147,top.cy+10,12,muted)
    trailing(row.running ? "Running":"Closed",top.right-5,top.cy,83,12,row.running ? tint:muted)
    let life=["once","quit","always"][duration]
    let available = !applicationBusy || requestingAppActivity
    func accessSwitch(_ title:String,_ field:String,_ on:Bool,_ period:String?=nil,automatic:Bool?=nil)->PrefRow {
        let grant=period==nil ? "always":life
        return {r in
            let note=period.flatMap{$0=="always" ? nil:lifetime[$0]} ?? ""
            onOff(r,title,on,key:"permissions."+field,automatic:automatic,detail:note,
                  enabled:available,renew:period != nil && period != grant){
                change(row,field,$0.rawValue,grant)
            }
        }
    }
    func picker(_ title:String,_ value:String,_ current:String,_ choices:[(String,String)],_ field:String,_ period:String)->PrefRow {
        {r in
            let w=177,box=Box(r.right-w-12,r.cy-13,w,26)
            gpu.text(title,r.x+13,r.cy,13,ink,face:.medium)
            if period != "always" {trailing(lifetime[period] ?? "",box.x-12,r.cy,90,12,tint)}
            smallButton(box,value+"…",enabled:available && (field != "clipboard" || shareClipboard),id:ControlID(ControlScope(drawing,pane),"permissions."+field)){
                titlePopup(box,choices.map{key,label in
                    MenuItem(label,checked:key==current){change(row,field,key,life)}
                })
            }
        }
    }
    var controls=[PrefRow]()
    if !row.broad {
        controls.append(segmented("Grant access",["Once","Until Quit","Always"],duration){duration=$0;dirty()})
        controls.append(accessSwitch("Direct GPU","gpu",row.enabled,row.gpuLife,automatic:row.trusted ? row.choice=="auto":nil))
        let networks=["isolated","local","internet","network"].map{($0,netNames[$0]!)}
        controls.append(picker(row.paused ? "Network · Paused":"Network",netNames[row.network] ?? "Offline",row.network,networks,"network",row.networkLife))
        let folders=folderChoices.map{($0,$0=="selected" ? "Selected files":$0=="saves" ? "Own folder in Downloads":$0+" · Read only")}
        controls.append(picker("Files",row.folder=="selected" ? "Selected files":row.folder=="saves" ? "Own folder in Downloads":row.folder+" · Read only",row.folder,folders,"folder",row.folderLife))
        let clip=clipboardChoices.first{$0.0==row.clipboard}?.1 ?? "Off"
        controls.append(picker("Clipboard",shareClipboard ? clip:"Sharing off",row.clipboard,clipboardChoices,"clipboard",row.clipboardLife))
        if let pages=row.pages {controls.append(accessSwitch("Page sandbox","pages",pages))}
    }
    for (key,title) in [("camera","Camera"),("microphone","Microphone")] {
        if let on=row.devices?[key] {controls.append(accessSwitch(title,key,on))}
    }
    controls.append {r in
        gpu.text("Access level",r.x+13,r.cy,13,ink,face:.medium)
        trailing(row.broad ? "GPU and network included":"Private app data",r.right-201,r.cy,r.w-325,12,muted)
        manageAccess(app,Box(r.right-189,r.cy-13,177,26),network:row.broad ? nil:{
            change(row,"network","network",life)
        })
    }
    let note:String
    if row.pageReview != nil {note="This app changed. Review Page sandbox and turn it on again to resume browsing."}
    else if row.program=="local.app.TernWebKit" && row.pages==false {note="Tern needs Page sandbox and internet access to load web pages. Reopen after changes."}
    else if row.devices != nil {note="Quit and reopen the app after a change. Sound plays without the microphone."}
    else if row.broad {note="Choose Isolated to control GPU, network and files separately."}
    else if !shareClipboard {note="Turn on sharing in All Apps to use the clipboard. Reopen apps after changes."}
    else if row.running {note="Quit and reopen to apply changes. Temporary grants require a closed app."}
    else if row.folder=="saves" {note="What this app downloads goes to a folder with its name inside Downloads. It can’t see your other files."}
    else if row.folder != "selected" {note="Native folder mounted read-only at /shared/"+row.folder+". The app can keep copies."}
    else {note=duration==2 ? "Choose a duration before allowing access. Turning access off is saved.":duration==0 ? "The next launch uses the grant. Later launches use your saved settings.":"The grant ends when the last copy quits. Saved settings then resume."}
    let pitch=41,first=controls.count*pitch,second=first+70
    let area=b.child(0,61,b.w,b.h-61)
    let active=row.running && metrics.count==7
    let summary=active ? metrics:[String](repeating:"—",count:7)
    let usage=[("GPU",summary[0]),("Video memory",summary[1]),("Upload",summary[2]),("Download",summary[3]),
               ("Camera",summary[4]),("Microphone",summary[5])]
    let height=second+3*38+78
    settingsScroll(area,height){p in
        let group=SettingsGroup(p,controls.count,pitch:pitch,offset:0)
        group.draw()
        for (i,draw) in controls.enumerated(){draw(group.row(i))}
        gpu.text(note,p.x+3,p.y+first+17,12,muted,limit:p.w-6)
        gpu.text("Live Activity",p.x+4,p.y+second-18,14,ink,face:.semibold)
        let processes=active ? summary[6]:(row.running ? "Measuring…":"No tracked processes")
        trailing(processes,p.right-4,p.y+second-18,p.w-130,12,muted)
        let stats=SettingsGroup(p,3,pitch:38,offset:second)
        stats.draw()
        for (index,data) in usage.enumerated(){
            let r=stats.row(index/2),cell=r.child(index%2*r.w/2,0,r.w/2,r.h)
            gpu.text(data.0,cell.x+13,cell.cy,12,muted)
            trailing(data.1,cell.right-14,cell.cy,cell.w-112,12)
        }
        let footer=stats.box.bottom
        gpu.text("Tracked app processes · TCP transfer rates · — means unavailable",p.x+3,footer+16,11,muted,limit:p.w-6)
        let revoke=Box(p.right-160,footer+39,160,30)
        let hover=controlButton(revoke,ControlID(ControlScope(drawing,pane),"permissions.revoke"),.button,"Revoke All Access",enabled:available){
            ask("Revoke all access for "+app.name+"?","Future launches will be offline with private storage, selected files only, no GPU and no shared clipboard. Quit running copies to end current access. Your private app data will be kept.",icon:app.icon,["Revoke Access","Cancel"],destroys:true){i,_ in
                if i==0 {applicationRequest("revoke",row.target)}
            }
        }
        gpu.rect(revoke,hover ? 0xc4251e:0xd53530,6)
        gpu.text("Revoke All Access",revoke.cx,revoke.cy,13,0xffffff,center:true,face:.medium)
    }
}
