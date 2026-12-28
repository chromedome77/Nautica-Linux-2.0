import PacificNativeKit

// A profile can only become visible from the private host reply. It cannot
// select a built-in page, join Login Items, or supply a command line.
private struct Profile {
    let app:App,state:String,toolkit:String,running:Bool,tool:Bool,own:String
}
private var profiles=[Profile]()
private var permissions=[String:(mode:String,stamp:String)]()
private var bundleOffers=Set<String>()
private var bundleTicket:UInt64=0
private var bundleReply:((String)->Void)?
func bundleStamp(_ id:String)->String? {bundleOffers.contains(id) ? permissions[id]?.stamp:nil}
func requestBundle(_ id:String,_ stamp:String,_ take:@escaping (String)->Void) {
    guard !applicationBusy,bundleStamp(id)==stamp else {complain("Try dragging the app again.");return}
    bundleTicket &+= 1
    applicationRequest("bundle",id+"\t"+stamp+"\t"+String(bundleTicket))
    if applicationBusy {bundleReply=take}
}
private var webBrowsers=Set<String>()
private var programNames=[String:String]()
private var directGPU=Set<String>(),graphicsApps=Set<String>()
private var spaced=Set<String>()        // apps that can have a space of their own, see spaces.napp
private func accessTitle(_ mode:String)->String {
    ["network":"Network","closed":"Downloads","files":"My Files","account":"Account"][mode] ?? "Isolated"
}
private func changeAccess(_ item:App,_ mode:String){
    guard let state=permissions[item.id],!applicationBusy,mode != state.mode else {return}
    func apply(){applicationRequest("access",item.id+"\t"+state.stamp+"\t"+mode)}
    if mode=="isolated" {apply();return}
    let space=mode=="closed" || mode=="files"
    let text=space ? "Use the app’s real profile, the network, sound, the graphics card and "+(mode=="closed" ? "your Downloads folder":"your personal folders")+". Your other files and the passwords of other apps stay out of reach.":mode=="network" ? "Keep private files separate and allow network access including the local network. Previously opened files may have been copied by the app.":"Trust this app with your Linux account, files, network, services and programs. Only allow apps and updates you trust."
    let saved=space || (mode=="network" && webBrowsers.contains(item.id))
    ask("Change access for "+item.name+"?",text+(saved ? " Applies to new launches, also after logout.":" Applies to new launches until logout.")+" Quit running copies first.",icon:"settings",[mode=="account" ? "Trust App":"Allow "+accessTitle(mode),"Cancel"],destroys:true){i,_ in if i==0 {apply()}}
}
private func manageAccess(_ item:App,_ r:Box){
    guard let state=permissions[item.id] else {return}
    let choices=["isolated","network"]+(spaced.contains(item.id) ? ["closed","files"]:[])+["account"]
    smallButton(r,accessTitle(state.mode)+"  ↓",enabled:!applicationBusy){
        titlePopup(r,choices.map{key in MenuItem(accessTitle(key),checked:state.mode==key){changeAccess(item,key)}})
    }
}
private var requestTime=0.0
private(set) var applicationBusy=false
private var requestVerb=""
let exceptionIDs:Set<String>=["steam","blender","mpv","browser","citrix",
    "hybrid-photos","hybrid-imagecapture","hybrid-player","hybrid-calculator","hybrid-disks","hybrid-keychain","hybrid-console"]
/// Hybrid's own apps come with a number that the host made up. They change while Native runs.
func isShared(_ id:String)->Bool {id.hasPrefix("shared-") && id.count==23}
func isException(_ id:String)->Bool {exceptionIDs.contains(id) || isShared(id)}
// Native has a view for these. They wait in Settings and not beside it.
private let quiet:Set<String>=["hybrid-photos","hybrid-imagecapture","hybrid-calculator"]
var exceptionSummary:String {
    let count=profiles.filter{$0.state=="yes"}.count
    return count==0 ? "Native only":"Native + \(count) from Linux"
}
/// Apps from outside that are open now. The Dock shows them.
var runningOutside:[String] {
    var ids=profiles.filter{$0.running}.map{$0.app.id}
    for w in outsideWindows.sorted(by:{$0.number<$1.number}) where !ids.contains(w.owner) {ids.append(w.owner)}
    return ids
}
private(set) var outsideOwners=WindowOwners()
/// The Utilities folder in Applications: Native's own tools, and those that Hybrid's Finder keeps there too.
let utilityFolder="Applications/Utilities"
/// Everything that isn't built into Native: Linux, Hybrid and Windows apps. The kind of app decides, so a new one always lands here.
let outsideFolder="Applications/Non-Native Apps"
private let nativeTools:Set<String>=["terminal","shell","activity","care","screenshot"]
func isTool(_ id:String)->Bool {nativeTools.contains(id) || profiles.contains{$0.app.id==id && $0.tool}}
func outsideKind(_ id:String)->String {
    let toolkit=profiles.first{$0.app.id==id}?.toolkit ?? ""
    return toolkit.hasSuffix("Swift") ? "Swift App":toolkit=="Pacific" ? "Pacific App":"Linux App"
}
/// The apps for the file whose menu is open. The host looks for them, so they come a moment after the menu.
private var openers=(key:"",rows:[(id:String,name:String,usual:Bool)]()),wanted=(key:"",time:0.0),onlyLooking=false
private var later:(verb:String,id:String)?
func fileOpeners(_ key:String)->[(id:String,name:String,usual:Bool)]? {
    if wanted.key != key || frame_time()-wanted.time>10,!applicationBusy {
        wanted=(key,frame_time());applicationRequest("apps",String(key.dropFirst(6)))
    }
    return openers.key==key ? openers.rows:nil
}
func applicationRequest(_ verb:String,_ id:String="") {
    // A click never gets lost because a menu is still asking.
    guard !applicationBusy else {
        if onlyLooking && verb != "apps" {later=(verb,id)}
        else if ["link","openOnline","default","folder","with","always","file"].contains(verb) {complain("Another file is opening. Try again in a moment.")}
        return
    }
    onlyLooking=verb=="apps" || verb=="defaults"
    requestVerb=verb
    if verb=="always" || verb=="default" {wanted.key="";openers=("",[])}
    let packet=verb+(id.isEmpty ? "":" "+id)
    requestTime=frame_time()
    applicationBusy=sendSetting("applications",packet)
    if !applicationBusy {
        if verb=="defaults" || verb=="default" {defaultAppFailure()}
        complain("Application service unavailable.")
    }
}
/// The person's own standalone apps in Pacific-Hybrid, for its Applications folder in Finder.
var hybridApps:[(String,String)] {profiles.filter{["original","both"].contains($0.own)}.map{("app:"+$0.app.id,$0.app.icon)}}
/// What can be done with one of them. Empty for every other app.
func ownAppItems(_ id:String)->[MenuItem] {
    guard let profile=profiles.first(where:{$0.app.id==id}),!profile.own.isEmpty else {return []}
    let free = !profile.running && !applicationBusy
    var rows=[MenuItem]()
    if profile.own != "copy" {rows.append(MenuItem(profile.own=="both" ? "Copy Again to Nautica OS Native":"Copy to Nautica OS Native",enabled:free){applicationRequest("copy",id)})}
    if profile.own != "original" {rows.append(MenuItem("Move Nautica OS Native’s Copy to Trash",enabled:free){applicationRequest("drop",id)})}
    return rows
}
private var mailTool=false,mailing=false
/// Files of either side go to the person's own address, zipped by their command mailme.
func mailItems(_ paths:[String])->[MenuItem] {
    let paths=outermost(paths).filter{!$0.hasPrefix("Trash/")}
    let share:[MenuItem]=paths.count==1 ? [.divider,MenuItem("Email…"){
        let path=paths[0]
        shareFile((OtherPlace.has(path) ? "other:":"local:")+path,NativeVolume.name(path))
    }]:[]
    guard mailTool,!paths.isEmpty else {return share}
    return share+[.divider,MenuItem(mailing ? "Sending Email…":"Email to Me…",enabled:!mailing){
        let packet=paths.joined(separator:"\t")
        guard packet.utf8.count<3900 else {complain("Choose fewer items for one email.");return}
        let what=paths.count==1 ? "“"+gpu.fitted(NativeVolume.name(paths[0]),220,13,face:.bold)+"”":"\(paths.count) items"
        ask("Email "+what+" to yourself?","The files leave this computer: they are zipped and sent to your own address through Gmail.",["Send","Cancel"]){answer,_ in
            if answer==0 {applicationRequest("mail",packet)}
        }
    }]
}
func applicationTick() {
    defaultAppTick()
    if applicationBusy && frame_time()-requestTime>(requestVerb=="applyPackage" ? 250:12) {
        applicationBusy=false;bundleReply=nil
        if requestVerb=="defaults" || requestVerb=="default" {defaultAppFailure()}
        if !onlyLooking {complain("Application request timed out.")}
        if let next=later {later=nil;applicationRequest(next.verb,next.id)}
    }
}
/// The host applies the session grant again on every launch.
func exceptionAllowed(_ id:String)->Bool {profiles.contains{$0.app.id==id && $0.state=="yes"}}
func openException(_ item:App) {
    guard let profile=profiles.first(where:{$0.app.id==item.id}),profile.state=="yes" else {return}
    if showOutside(item.id) {return}
    if !profile.running {startBounce(item.id)}
    applicationRequest(profile.running ? "show":"open",item.id)
}
func receiveApplications() {
    let data=readRows("/run/applications/status")
    let status=data.first?.first ?? "error"
    let rows=data.dropFirst().compactMap { row -> Profile? in
        guard (8...9).contains(row.count),isException(row[0]) else {return nil}
        return Profile(app:App(row[0],row[1],row[0],words:row[7],fallback:row.count==9 ? row[8]:nil),state:row[2],toolkit:row[3],running:row[4]=="1",tool:row[5]=="1",own:row[6])
    }
    profiles=rows
    outsideOwners=WindowOwners()
    for profile in rows where profile.state=="yes" {
        outsideOwners.register(profile.app.id,name:profile.app.name,running:profile.running)
    }
    for row in data where row.count==3 && row[0]=="window" {
        outsideOwners.bind(row[1],to:row[2])
    }
    permissions.removeAll()
    for row in data where row.count==4 && row[0]=="access" {permissions[row[1]]=(row[2],row[3])}
    bundleOffers=Set(data.filter{$0.count==2 && $0[0]=="bundleOffer"}.map{$0[1]})
    if applicationBusy && requestVerb=="bundle" {
        guard ["bundle","bundleMissing","error","denied"].contains(status) else {return}
        let take=bundleReply
        bundleReply=nil;applicationBusy=false
        guard let row=data.first,row.count==3,status=="bundle",row[1]==String(bundleTicket),
              let text=terminalBundlePath(row[2]),frame_time()-requestTime<3 else {
            complain("This app is no longer available for Terminal.");return
        }
        take?(text);return
    }
    programNames.removeAll()
    for row in data where row.count==3 && row[0]=="program" {programNames[row[1]]=row[2]}
    directGPU=Set(data.filter{$0.count==2 && $0[0]=="directGPU"}.map{$0[1]})
    graphicsApps=Set(data.filter{$0.count==2 && $0[0]=="graphics"}.map{$0[1]})
    webBrowsers=Set(data.filter{$0.count==2 && $0[0]=="webBrowser"}.map{$0[1]})
    spaced=Set(data.filter{$0.count==2 && $0[0]=="space"}.map{$0[1]})
    apps.removeAll{isException($0.id)}
    apps+=rows.filter{$0.state=="yes" && !quiet.contains($0.app.id)}.map{$0.app}
    if status != "error" {mailTool=data.contains{$0.count==2 && $0[0]=="mailer"}}
    if status=="mailing" {mailing=true;message="Sending the email…"} else if status=="mailed" || status=="unmailed" {mailing=false}
    // A background refresh or mail completion is not an acknowledgement of a preference write.
    if applicationBusy && ["defaults","default"].contains(requestVerb) {
        guard ["defaults","candidates","defaultError","error"].contains(status) else {return}
        if status=="error" {defaultAppFailure()}
    }
    if status=="refresh" && data.contains(where:{$0.first=="association"}) {receiveAssociations(data)}
    if applicationBusy && requestVerb=="always" && !["unopened","error","isolation"].contains(status) {
        guard let row=data.first(where:{$0.count==2 && $0[0]=="associated"}) else {return}
        let key=(OtherPlace.has(row[1]) ? "other:":"local:")+row[1]
        if canPreview(key) && !hasAssociation(ending(key)) {outsideEndings.insert(ending(key));nativePrefs.changed()}
    }
    applicationBusy=false
    if status=="openers" {openers=(wanted.key,data.compactMap{$0.count==4 && $0[0]=="opener" ? ($0[1],$0[2],$0[3]=="1"):nil})}
    if let next=later {later=nil;applicationRequest(next.verb,next.id)}
    switch status {
    case "review":receivePackage(data)
    case "trashed":leaveReview();message="Moved to Trash. Personal files were kept."
    case "managed":leaveReview();complain("Package removed. Personal files were kept.")
    case "reviewFailed":complain("The package or configuration changed, or the review expired. Refresh to check.")
    case "candidates":receiveCandidates(data)
    case "defaults":receiveDefaultApps(data)
    case "defaultError":defaultAppFailure();complain("Couldn’t read or save the default app. Try again.")
    case "folderError":complain("Can’t open this folder. Check Default Apps and sharing.")
    case "changed":message="Access updated for future launches. Quit and reopen the app."
    case "networkSettings":
        ask("Open Network settings?","Advanced Network Configuration needs the host NetworkManager service. Use Network settings here, or choose Account access for this app if you trust it.",["Network Settings","Cancel"]){answer,_ in
            if answer==0 {settingsPage("network")}
        }
    case "installedBlender":
        ask("Open the installed Blender?","This shortcut points to Steam. You can open the separate Linux installation using its own access setting.",["Open Blender","Cancel"]){answer,_ in
            if answer==0 {openException(app("blender"))}
        }
    case "localLauncher":complain("This shortcut links to a program in your home folder. Review its source before choosing Account access in Applications.")
    case "isolation":complain("The app couldn’t open. Review access in Settings → General → Applications. No automatic increase in access.")
    case "denied":complain("This app couldn’t be opened. It may have been removed.")
    case "linked":
        if let row=data.first,row.count==2 {
            refreshNativeFiles()
            if isOtherFile(row[1]),otherShown {fetchOther(row[1],open:!on("quickText"))}
            else if row[1].hasPrefix("local:"),NativeVolume.previewOnly(row[1]) {quickLook(row[1])}
            else if itemInfo[row[1]] != nil {enterFolder(row[1])}
            else {complain("The link points to a file that is no longer available.")}
        }
    case "webPermission":
        guard let row=data.first,row.count==3,row[1].count==32,row[1].allSatisfy({$0.isHexDigit}) else {return}
        ask("Allow "+row[2]+" online?","Allow internet and local network access for this launch only? Your files stay private and your saved access setting stays the same.",["Allow Once","Cancel"],cautious:true){answer,_ in
            if answer==0 {applicationRequest("openOnline",row[1])}
        }
    case "badlink":complain("Can’t open this link. Check its location and default app in Settings.")
    case "unopened":complain("This file couldn’t be opened.")
    case "program":complain("This is a program or a script. It isn’t started from Finder.")
    case "unknown","fallback":
        if let row=data.first,row.count>1 {suggestSwift(row[1],opened:status=="fallback")}
        else {complain("No app is set up for this kind of file.")}
    case "error":complain("The list of apps is unavailable.")
    case "mailed":message="The email is on its way to you."
    case "unmailed":complain(data.first!.count>1 ? data.first![1]:"The email wasn’t sent.")
    case "copied":message="Copied. You find it in Non-Native Apps."
    case "removed":message="The copy is in the Trash of your Linux account."
    case "uncopied":complain("That didn’t work. Quit the app first, and check the free space.")
    default:break
    }
}
private func changeGPU(_ item:App,_ on:Bool){
    guard let state=permissions[item.id],!applicationBusy else {return}
    func apply(){applicationRequest("gpu",item.id+"\t"+state.stamp+"\t"+(on ? "1":"0"))}
    if !on {apply();return}
    ask("Allow direct GPU access for "+item.name+"?","The app can use the graphics driver for rendering and computing. File and network access stay the same. Reopen the app to apply this choice. Review it after app updates.",icon:item.icon,["Allow GPU","Cancel"],cautious:true){i,_ in if i==0 {apply()}}
}

func appAccessPane(_ b:Box) {
    let text=focusField=="accessFilter" ? query.lowercased():""
    let items=profiles.filter { profile in
        let item=profile.app
        return profile.state=="yes" && (text.isEmpty || item.name.lowercased().contains(text) ||
            programNames[item.id]?.lowercased().contains(text)==true)
    }
    let groups=[("Graphics & Video",true),("Other Apps",false)].map {name,graphics in
        (name,items.filter{graphicsApps.contains($0.app.id)==graphics}.sorted{$0.app.name.lowercased()<$1.app.name.lowercased()})
    }.filter{!$0.1.isEmpty}
    let gx=b.right-146,nx=b.right-51
    searchBox(b.child(0,0,b.w,30),"accessFilter","Search apps")
    gpu.text("Apps",b.x+12,b.y+54,13,ink,face:.semibold)
    gpu.text("Direct GPU",gx,b.y+54,13,ink,center:true,face:.semibold)
    gpu.text("Network",nx,b.y+54,13,ink,center:true,face:.semibold)
    let body=b.child(0,72,b.w,b.h-122)
    let pitch=51,height=groups.reduce(0){$0+37+$1.1.count*pitch}
    settingsScroll(body,height){area in
        var y=0
        for (title,list) in groups {
            gpu.text(title,area.x+4,area.y+y+13,12,muted,face:.medium)
            let group=SettingsGroup(area,list.count,pitch:pitch,offset:y+28)
            group.draw()
            for (i,profile) in list.enumerated(){
                let r=group.row(i),item=profile.app
                guard r.bottom>body.y,r.y<body.bottom,let state=permissions[item.id] else {continue}
                let broad=["account","closed","files"].contains(state.mode)
                let size=gx-r.x-104
                gpu.icon(item.icon,r.x+28,r.cy,30)
                gpu.text(gpu.fitted(item.name,size,14,face:.medium),r.x+54,r.cy-8,14,ink,face:.medium)
                let program=programNames[item.id] ?? (profile.toolkit=="Linux" ? "Linux app":profile.toolkit+" app")
                let detail=webBrowsers.contains(item.id) ? "Browser":state.mode=="network" ? "Network until logout":"Private storage"
                let summary=broad ? accessTitle(state.mode)+" · Both included":program+" · "+detail
                gpu.text(gpu.fitted(summary,size,12),r.x+54,r.cy+10,12,muted)
                if broad {
                    manageAccess(item,r.child(r.w-190,13,174,25))
                    continue
                }
                func toggle(_ x:Int,_ label:String,_ active:Bool,_ change:@escaping ()->Void){
                    let box=Box(x-29,r.cy-18,58,36)
                    let control=(ControlID(ControlScope(drawing,pane),label+"."+item.id),label+" for "+item.name)
                    option(box,"",active,control:control){if !applicationBusy {change()}}
                }
                let enabled=directGPU.contains(item.id)
                toggle(gx,"Direct GPU",enabled){changeGPU(item,!enabled)}
                toggle(nx,"Network",state.mode=="network"){changeAccess(item,state.mode=="network" ? "isolated":"network")}
            }
            y+=group.box.h+37
        }
        if groups.isEmpty {gpu.text(profiles.isEmpty ? "Looking for apps…":"No matching apps",body.cx,body.cy,13,muted,center:true)}
    }
    gpu.text("Quit and reopen an app to apply changes.",b.x+4,b.bottom-29,12,ink,limit:b.w-8)
    gpu.text("GPU and browser choices are saved. Other network grants end at logout.",b.x+4,b.bottom-11,11,muted,limit:b.w-8)
}

func exceptionSections()->[PrefSection] {
    if profiles.isEmpty {
        return [("Linux Apps",[prefAction("Looking for apps…","Retry"){applicationRequest("list")}])]
    }
    func row(_ profile:Profile)->PrefRow {
        { r in
            let item=profile.app
            gpu.icon(item.icon,r.x+28,r.cy,30)
            let name=r.child(0,0,r.w-200,r.h)
            if button(name,{inspectPackage(item.id)}) {gpu.rect(name.inset(3),tint,5,0.08)}
            gpu.text(gpu.fitted(item.name,r.w-280,14),r.x+54,r.cy,14,ink,face:.medium)
            symbol("forward",name.right-12,r.cy,13,muted)
            if profile.state=="yes" {manageAccess(item,r.child(r.w-190,10,105,25))}
            if profile.state=="missing" {
                gpu.text("Not installed",r.right-93,r.cy,12,muted)
            }
            else {smallButton(r.child(r.w-77,10,64,25),profile.running ? "Show":"Open",enabled:!applicationBusy){openException(item)}}
        }
    }
    func rows(_ toolkit:String)->[PrefRow] {profiles.filter{$0.toolkit==toolkit}.map(row)}
    let shared=profiles.filter{$0.toolkit.hasPrefix("Hybrid")}
    return [("App Access",[
            readout("Isolated","Private storage · offline"),
            readout("Network","Private storage · network on"),
            readout("Downloads","Real profile · network on · Downloads folder"),
            readout("My Files","Real profile · network on · personal folders"),
            readout("Account","Full access as you"),
            readout("Web browsers","Network by default · local files open offline"),
            readout("At logout","Temporary Network and Account grants end"),
            readout("Clipboard","Focused apps can read and copy text and images"),
            readout("After a change","Quit and reopen the app")]),
            ("Hybrid Apps",shared.isEmpty ? [readout("Pacific-Hybrid","No apps found")]:shared.map(row)),
            ("Pacific Apps",rows("Pacific")),
            ("Linux Apps",rows("Linux")),
            ("Swift Compatibility",rows("Swift")),
            ("Background Services",[readout("System services and CLI tools","Unchanged")])]
}

func reportApplications(_ body:Box) {
    let running=Set(runningApps)
    let items=(apps.filter{!isException($0.id)}+profiles.filter{$0.state=="yes"}.map{$0.app})
        .sorted{($0.name.lowercased(),$0.id)<($1.name.lowercased(),$1.id)}
    let area=body.inset(12),list=area.child(0,63,area.w,area.h-63)
    let columns=[10,area.w*43/100,area.w*64/100,area.w*83/100,area.w]
    let count=items.filter{running.contains($0.id)}.count
    gpu.text("Applications",area.x+5,area.y+16,15,ink,true)
    trailing("\(items.count) listed  ·  \(count) running",area.right-6,area.y+16,area.w-130)
    gpu.paint(area.child(0,35,area.w,28),colors.fill,5)
    for (i,title) in ["Name","Kind","Access","Status"].enumerated() {
        gpu.text(title,area.x+columns[i],area.y+49,13,ink,true)
    }
    settingsScroll(list,max(46,items.count*32)){p in
        for (i,item) in items.enumerated() {
            let r=p.child(0,i*32,p.w,32)
            if r.bottom<list.y || r.y>list.bottom {continue}
            if i%2==1 {gpu.rect(r,ink,4,0.035)}
            if !isWindowsApp(item.id),button(r,{settingsPage("apps");inspectPackage(item.id)}) {gpu.rect(r,tint,5,0.09)}
            gpu.icon(item.icon,r.x+21,r.cy,22)
            let kind=isWindowsApp(item.id) ? "Windows":isException(item.id) ? outsideKind(item.id):"Native"
            let access=permissions[item.id].map{accessTitle($0.mode)} ?? "—"
            let open=running.contains(item.id)
            for (j,field) in [item.name,kind,access,open ? "Running":"—"].enumerated(){
                let start=columns[j]+(j==0 ? 29:0)
                gpu.text(gpu.fitted(field,columns[j+1]-start-7,13),r.x+start,r.cy,13,j==0 ? ink:(j==3 && open ? tint:muted))
            }
        }
    }
}

private var reviewedID="",packageRows=[[String]]()
private var reviewTrail=[(id:String,offset:Int)]()
var reviewingPackage:Bool {!reviewedID.isEmpty}
func resetReview() {reviewedID="";packageRows=[];reviewTrail=[]}
func leaveReview() {
    guard let last=reviewTrail.popLast() else {resetReview();return}
    reviewedID=last.id;packageRows=[];scroll=last.offset
    if !reviewedID.isEmpty {applicationRequest("inspectPackage",reviewedID)}
}
func inspectPackage(_ key:String) {
    guard !applicationBusy else {return}
    if key != reviewedID {reviewTrail.append((reviewedID,scroll));scroll=0}
    reviewedID=key;packageRows=[]
    applicationRequest("inspectPackage",key)
}
private func receivePackage(_ data:[[String]]) {
    guard data.first?.count==2,data[0][1]==reviewedID else {return}
    packageRows=Array(data.dropFirst())
}
func updatePackage(_ name:String,_ title:String,_ detail:String)->PrefRow {
    readout(title,detail){inspectPackage("package:"+name)}
}
private func packageLookup(){
    showPrompt("Find Installed Package","Enter the exact pacman package name.","Review","",label:"Package"){name in
        guard let first=name.first,first != "-" && first != "." && first != "+" && first != "@",
              name.utf8.count<=150,name.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber || "_-.@+".contains($0))}) else {return "Enter a valid package name."}
        inspectPackage("package:"+name);return nil
    }
}
func packageSections()->[PrefSection] {
    let key=reviewedID,repo=key=="repositories"
    let name=repo ? "Pacman Repositories":key.hasPrefix("package:") ? String(key.dropFirst(8)):profiles.first{$0.app.id==key}?.app.name ?? app(key).name
    let back=reviewTrail.last?.id=="repositories" ? "Repositories":pane=="update" ? "Software Update":"Applications"
    var rows:[PrefRow]=[prefAction(name,"Back to "+back,enabled:!applicationBusy){leaveReview()}]
    if applicationBusy {rows.append(readout("Status",requestVerb=="applyPackage" ? "Waiting for approval…":"Reading…"))}
    else if repo {rows.append(prefAction("Installed package","Find…",primary:true,packageLookup))}
    var details=[PrefRow](),actions=[PrefRow](),links=[PrefSection]()
    for data in packageRows {
        if data.count==3 && data[0]=="detail" {
            let row=readout(data[1],data[2])
            if ["Result","Updates","Package","Source","Installed version","Status","Uninstall"].contains(data[1]) {rows.append(row)}
            else {details.append(row)}
        }
        if data.count==3 && data[0]=="package" {
            if links.last?.0 != data[1] {links.append((data[1],[]))}
            links[links.count-1].1.append(updatePackage(data[2],data[2],"Review"))
        }
        if data.count==4 && (data[0]=="operation" || data[0]=="trash" || data[0].hasPrefix("drop:")) {
            let local=data[0]=="trash",drop=data[0].hasPrefix("drop:"),uninstall=data[2]=="Uninstall…"
            let hold=data[2]=="Pause Updates…",resume=data[2]=="Resume Updates…"
            let destructive=local || drop || uninstall || data[2]=="Disable multilib"
            let caption=local ? (uninstall ? "Move app to Trash":"Only the Native copy"):drop ? String(data[0].dropFirst(5)):uninstall ? "Remove for all users":hold ? "Keep installed":resume ? "Next system upgrade":"Back up before applying"
            actions.append({r in
                let w=gpu.measure(data[2],13,face:.medium)+26
                let b=r.child(r.w-w-13,(r.h-26)/2,w,26)
                gpu.text(gpu.fitted(caption,r.w-w-42,13),r.x+13,r.cy,13,ink)
                func confirm() {
                    let title=data[2]
                    let label=local ? "Move to Trash":drop ? "Remove":uninstall ? "Uninstall":hold ? "Pause":resume ? "Resume":"Continue"
                    ask(title.hasSuffix("…") ? String(title.dropLast()):title,data[3],[label,"Cancel"],destroys:destructive,cautious:hold){answer,_ in
                        if answer==0 && key==reviewedID {applicationRequest("applyPackage",data[1])}
                    }
                }
                if destructive && !applicationBusy {
                    gpu.rect(b,0xcc332f,6);gpu.text(data[2],b.cx,b.cy,13,0xffffff,center:true,face:.medium);button(b,confirm)
                } else {smallButton(b,data[2],enabled:!applicationBusy,primary:hold || resume,confirm)}
            })
        }
    }
    var sections:[PrefSection]=[("",rows)]
    if !actions.isEmpty {sections.append((packageRows.contains{$0.first=="trash"} ? "This Account":"Administrator Approval",actions))}
    sections+=links
    details.append(prefAction(repo ? "Repository settings":"Details","Refresh",enabled:!applicationBusy){inspectPackage(key)})
    sections.append((repo ? "Configuration":"Details",details))
    return sections
}
