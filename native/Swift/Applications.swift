import PacificNativeKit

// A profile can only become visible from the private host reply. It cannot
// select a built-in page, join Login Items, or supply a command line.
private struct Profile {
    let app:App,state:String,toolkit:String,running:Bool,tool:Bool
}
private var profiles=[Profile]()
private var requestTime=0.0
private var checking=false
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
/// The app of this name, if Native can open it itself.
func profileNamed(_ name:String)->String? {profiles.first{$0.app.name==name && $0.state=="yes"}?.app.id}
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
func applicationRequest(_ verb:String,_ id:String="") {
    guard !checking else {return}
    let packet=verb+(id.isEmpty ? "":" "+id)
    requestTime=frame_time()
    checking=sendSetting("applications",packet)
    if !checking {complain("Application service unavailable.")}
}
func applicationTick() {
    if checking && frame_time()-requestTime>6 {
        checking=false;complain("Application request timed out.")
    }
}
/// From Applications, Finder, Spotlight or the Dock. An app from outside opens without a question.
func openException(_ item:App) {
    guard let profile=profiles.first(where:{$0.app.id==item.id}),profile.state=="yes" else {return}
    if showOutside(item.id) {return}
    applicationRequest(profile.running ? "show":"open",item.id)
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
    apps+=rows.filter{$0.state=="yes" && !quiet.contains($0.app.id)}.map{$0.app}
    checking=false
    switch status {
    case "denied":complain("This app couldn’t be opened. It may have been removed.")
    case "error":complain("The list of apps is unavailable.")
    default:break
    }
}
func exceptionSections()->[PrefSection] {
    if profiles.isEmpty {
        return [("Linux Apps",[prefAction("Looking for apps…","Retry"){applicationRequest("list")}])]
    }
    func row(_ profile:Profile)->PrefRow {
        { r in
            let item=profile.app
            gpu.icon(item.icon,r.x+28,r.cy,30)
            gpu.text(item.name,r.x+54,r.cy,14,ink,face:.medium)
            if profile.state=="missing" {
                gpu.text("Not installed",r.right-93,r.cy,12,muted)
            }
            else {smallButton(r.child(r.w-77,10,64,25),"Open",enabled:!checking){openException(item)}}
        }
    }
    func rows(_ toolkit:String)->[PrefRow] {profiles.filter{$0.toolkit==toolkit}.map(row)}
    let shared=profiles.filter{$0.toolkit.hasPrefix("Hybrid")}
    return [("From Hybrid",shared.isEmpty ? [readout("Pacific-Hybrid","No apps found")]:shared.map(row)),
            ("Pacific Apps Not Yet Native",rows("Pacific")),
            ("Linux Apps",rows("Linux")),
            ("Swift Apps Requiring Compatibility",rows("Swift")),
            ("Background Services",[readout("System services and CLI tools","Unchanged")])]
}
