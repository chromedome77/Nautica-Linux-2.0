import PacificNativeKit

// A profile can only become visible from the private host reply. It cannot
// select a built-in page, join Login Items, or supply a command line.
private struct Profile {
    let app:App,state:String,swift:Bool
    var allowed:Bool {state=="yes" || state=="missing-allowed"}
}
private var profiles=[Profile]()
private var request="",nonce="",requestTime=0.0
private var checking=false
private var errorText=""
let exceptionIDs:Set<String>=["steam","blender","mpv","browser","citrix"]
var exceptionSummary:String {
    let count=profiles.filter{$0.state=="yes"}.count
    return count==0 ? "Native only":"Native + \(count) allowed"
}
func applicationRequest(_ verb:String,_ id:String="") {
    guard !checking else {return}
    let packet=verb+(id.isEmpty ? "":" "+id)
    request=verb;requestTime=frame_time()
    checking=sendSetting("applications",packet)
    if !checking {message="Application service unavailable.";pending=nil}
}
func applicationTick() {
    if checking && frame_time()-requestTime>6 {
        checking=false;message="Application request timed out.";nonce=""
        if let item=pending,exceptionIDs.contains(item.id) {pending=nil}
    }
}
func requestException(_ item:App,allow:Bool=false) {
    guard !checking,let profile=profiles.first(where:{$0.app.id==item.id}),
          profile.state==(allow ? "no":"yes") else {return}
    clearInput();pending=profile.app;nonce=""
    applicationRequest(allow ? "allow":"open",item.id)
}
func receiveApplications() {
    let data=readRows("/run/applications/status")
    let status=data.first?.first ?? "error"
    let rows=data.dropFirst().compactMap { row -> Profile? in
        guard row.count==4,exceptionIDs.contains(row[0]) else {return nil}
        return Profile(app:App(row[0],row[1],row[0]),state:row[2],swift:row[3]=="Swift")
    }
    profiles=rows
    apps.removeAll{exceptionIDs.contains($0.id)}
    apps+=rows.filter{$0.state=="yes"}.map{$0.app}
    errorText=status=="error" ? "Check your account’s AppExceptions.plist.":""
    checking=false
    if (status=="open" || status=="allow") && status==request && data[0].count==2 {
        nonce=data[0][1];return
    }
    if status=="refresh" {return}
    nonce=""
    if let item=pending,exceptionIDs.contains(item.id) {pending=nil}
    switch status {
    case "denied":message="Request denied or expired. Check the app and try again."
    case "changed":message="Citrix Desk changed. Review it before allowing it again."
    case "running":message="Already open in a separate window."
    case "revoked":message="New launches blocked. Running apps stay open."
    case "error":message="Application permissions unavailable."
    default:break
    }
}
func exceptionDialog(_ item:App) {
    let grant=request=="allow"
    let box=Box(width/2-237,height/2-125,474,250)
    sheet(box)
    gpu.icon(item.icon,box.x+48,box.y+48,52)
    gpu.text((grant ? "Allow ":"Open ")+item.name+"?",box.x+90,box.y+39,18,ink,true)
    gpu.text("Account access  ·  Separate window",box.x+90,box.y+62,13,muted)
    let lines=[
        "This app can use your files, network, GPU and services.",
        "It can start other programs with your account permissions.",
        grant ? "You’ll be asked again each time you open it.":"The offline Compatibility Portal limits do not apply."
    ]
    for (i,line) in lines.enumerated() {gpu.text(line,box.x+23,box.y+102+i*23,14,ink)}
    smallButton(box.child(224,195,98,31),"Cancel"){pending=nil;nonce=""}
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
    return [("App Exceptions",profiles.filter{!$0.swift}.map(row)),
            ("Swift Apps Requiring Compatibility",profiles.filter{$0.swift}.map(row)),
            ("Background Services",[readout("System services and CLI tools","Unchanged")])]
}
