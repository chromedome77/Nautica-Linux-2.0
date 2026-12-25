import PacificNativeKit

// A profile can only become visible from the private host reply. It cannot
// select a built-in page, join Login Items, or supply a command line.
private struct Profile {
    let app:App,state:String,toolkit:String,running:Bool,tool:Bool
    var allowed:Bool {state=="yes" || state=="missing-allowed"}
}
private var profiles=[Profile]()
private var request="",nonce="",requestTime=0.0
private var checking=false
private var errorText=""
let exceptionIDs:Set<String>=["steam","blender","mpv","browser","citrix",
    "hybrid-photos","hybrid-imagecapture","hybrid-player","hybrid-calculator","hybrid-disks","hybrid-keychain","hybrid-console"]
/// Hybrid's own apps come with a number that the host made up. They change while Native runs.
func isShared(_ id:String)->Bool {id.hasPrefix("shared-") && id.count==23}
func isException(_ id:String)->Bool {exceptionIDs.contains(id) || isShared(id)}
// Native has a view for these. They wait in Settings and not beside it.
private let quiet:Set<String>=["hybrid-photos","hybrid-imagecapture","hybrid-calculator"]
/// An app that was opened before it was allowed: after Allow comes the question that every start has.
private var following:App?
var exceptionSummary:String {
    let count=profiles.filter{$0.state=="yes"}.count
    return count==0 ? "Native only":"Native + \(count) allowed"
}
/// Apps from outside that are open now. The Dock shows them.
var runningOutside:[String] {profiles.filter{$0.running}.map{$0.app.id}}
/// The Utilities folder in Applications: Native's own tools, and those that Hybrid's Finder keeps there too.
let utilityFolder="Applications/Utilities"
private let nativeTools:Set<String>=["terminal","shell","activity","care","screenshot"]
func isTool(_ id:String)->Bool {nativeTools.contains(id) || profiles.contains{$0.app.id==id && $0.tool}}
func outsideKind(_ id:String)->String {
    let toolkit=profiles.first{$0.app.id==id}?.toolkit ?? ""
    return toolkit.hasSuffix("Swift") ? "Swift App":toolkit=="Pacific" ? "Pacific App":"Linux App"
}
func applicationRequest(_ verb:String,_ id:String="") {
    guard !checking else {return}
    let packet=verb+(id.isEmpty ? "":" "+id)
    request=verb;requestTime=frame_time()
    checking=sendSetting("applications",packet)
    if !checking {complain("Application service unavailable.");pending=nil}
}
func applicationTick() {
    if checking && frame_time()-requestTime>6 {
        checking=false;complain("Application request timed out.");nonce=""
        if let item=pending,isException(item.id) {pending=nil}
    }
}
func requestException(_ item:App,allow:Bool=false) {
    guard !checking,let profile=profiles.first(where:{$0.app.id==item.id}),
          profile.state==(allow ? "no":"yes") else {return}
    if !allow {following=nil}
    clearInput();pending=profile.app;nonce=""
    applicationRequest(allow ? "allow":"open",item.id)
}
/// From Applications, Finder or Spotlight.
func openException(_ item:App) {
    guard let profile=profiles.first(where:{$0.app.id==item.id}) else {return}
    if profile.running {applicationRequest("show",item.id);return}
    requestException(item,allow:profile.state=="no")
    following=profile.state=="no" ? item:nil
}
func receiveApplications() {
    let data=readRows("/run/applications/status")
    let status=data.first?.first ?? "error"
    let rows=data.dropFirst().compactMap { row -> Profile? in
        guard row.count==6,isException(row[0]) else {return nil}
        return Profile(app:App(row[0],row[1],row[0]),state:row[2],toolkit:row[3],running:row[4]=="1",tool:row[5]=="1")
    }
    profiles=rows
    apps.removeAll{isException($0.id)}
    apps+=rows.filter{$0.state=="yes" || ($0.state=="no" && !quiet.contains($0.app.id))}.map{$0.app}
    errorText=status=="error" ? "Check AppExceptions.plist and SharedApps.plist in ~/.config/pacific-native.":""
    checking=false
    if (status=="open" || status=="allow") && status==request && data[0].count==2 {
        nonce=data[0][1];return
    }
    if status=="refresh" {return}
    nonce=""
    if let item=pending,isException(item.id) {pending=nil}
    let next=following;following=nil
    switch status {
    case "allowed":if let next {requestException(next)}
    case "reviewed":complain("This app changed. Open it again to review it.")
    case "denied":complain("Request denied or expired. Check the app and try again.")
    case "changed":complain("Citrix Desk changed. Review it before allowing it again.")
    case "running","shown":break
    case "revoked":message="New launches blocked. Running apps stay open."
    case "error":complain("Application permissions unavailable.")
    default:break
    }
}
func exceptionDialog(_ item:App) {
    let grant=request=="allow"
    let box=Box(width/2-237,height/2-125,474,250)
    sheet(box)
    gpu.icon(item.icon,box.x+48,box.y+48,52)
    gpu.text((grant ? "Allow ":"Open ")+item.name+"?",box.x+90,box.y+39,18,ink,true)
    gpu.text("Account access",box.x+90,box.y+62,13,muted)
    let lines=[
        "This app can use your files, network, GPU and services.",
        "It can start other programs with your account permissions.",
        grant ? "You’ll be asked again each time you open it.":isShared(item.id) ? "If it is already open in Hybrid, it may open there.":"It is not limited or offline, unlike Isolated Bash."
    ]
    for (i,line) in lines.enumerated() {gpu.text(line,box.x+23,box.y+102+i*23,14,ink)}
    smallButton(box.child(224,195,98,31),"Cancel"){pending=nil;nonce="";following=nil}
    smallButton(box.child(333,195,118,31),grant ? "Allow":"Open App",enabled:!nonce.isEmpty && !checking,primary:true){
        guard !nonce.isEmpty else {return}
        let proof=nonce;nonce="";pending=nil;applicationRequest("confirm",item.id+" "+proof)
    }
}
func exceptionSections()->[PrefSection] {
    if profiles.isEmpty {
        return [("App Exceptions",[prefAction(errorText.isEmpty ? "Checking this account…":errorText,"Retry"){applicationRequest("list")}])]
    }
    func row(_ profile:Profile)->PrefRow {
        { r in
            let item=profile.app
            gpu.icon(item.icon,r.x+28,r.cy,30)
            gpu.text(item.name,r.x+54,r.cy,14,ink,face:.medium)
            if profile.state.hasPrefix("missing") {
                gpu.text("Unavailable",r.right-149,r.cy,12,muted)
            }
            if profile.state=="yes" {
                smallButton(r.child(r.w-130,10,64,25),"Open",enabled:!checking){requestException(item)}
            }
            if profile.state != "missing" {
                option(r.child(r.w-62,0,62,r.h),"",profile.allowed){
                    guard !checking else {return}
                    if profile.allowed {applicationRequest("revoke",item.id)}
                    else {requestException(item,allow:true)}
                }
            }
        }
    }
    func rows(_ toolkit:String)->[PrefRow] {profiles.filter{$0.toolkit==toolkit}.map(row)}
    let shared=profiles.filter{$0.toolkit.hasPrefix("Hybrid") && $0.allowed}
    return [("From Hybrid",shared.isEmpty ? [readout("Open one in Applications to allow it","None allowed")]:shared.map(row)),
            ("Pacific Apps Not Yet Native",rows("Pacific")),
            ("App Exceptions",rows("Linux")),
            ("Swift Apps Requiring Compatibility",rows("Swift")),
            ("Background Services",[readout("System services and CLI tools","Unchanged")])]
}
