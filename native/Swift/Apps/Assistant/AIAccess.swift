import Glibc
import PacificNativeKit

// Which AI assistants may use this desktop. pilot_service.py takes their requests in and passes the answers on.

private struct AccessRequest {
    let id,state:String,time:Int,who,task,explanation:String
    var open:Bool {state=="waiting" || state=="allowed"}
}
private var accessOn=false,accessKnown=false
var desktopAccess:Bool {accessKnown && accessOn}
private var requests=[AccessRequest](),explained=Set<String>(),announced=Set<String>()

private func tell(_ packet:String) {if !sendRecord("pilot",packet) {complain("This setting is unavailable.")}}
/// The service may have spoken before this program listened, so it is asked once.
private var greeted=false
private var navigation=""
func accessTick() {
    if !greeted {greeted=sendRecord("pilot","list")}
    guard accessKnown else {return}
    let id=outsideFront != nil ? "external":page.isEmpty ? "desktop":appID(page)
    let who=apps.contains{$0.id==id} || ["desktop","external","files"].contains(id) ? id:"other"
    let route=who=="settings" && panes.contains{$0.first==pane} ? pane:"none"
    let layer=overlay.isEmpty ? "none":String(overlay.prefix{ $0.isLetter || $0.isNumber }.prefix(40))
    let state="navigation "+who+" "+route+" "+(layer.isEmpty ? "other":layer)
    if navigation != state,sendRecord("pilot",state) {navigation=state}
}
/// The button for a review: Claude clicks through a hidden copy of the desktop and lists what is wrong. It runs in a Terminal
/// window of its own, where it can be watched and stopped. What it is told stands in desktop-check.md.
func checkDesktop() {
    ask("Check the desktop with Claude?","Claude clicks through a hidden copy of this desktop and lists what does not work or look right. It opens in a Terminal window and changes nothing without your answer. This uses your Claude plan.",
        over:"",icon:"assistant",["Check","Cancel"]) {answer,_ in
        if answer==0 {newTerminal("claude \"$(cat /usr/lib/pacific-native/desktop-check.md)\"")}
    }
}
func receivePilot() {
    let rows=readRows("/run/pilot/status")
    guard let first=rows.first,first.count==2,first[0]=="state" else {return}
    accessKnown=true
    accessOn=first[1]=="on"
    requests=rows.dropFirst().compactMap{r in
        guard r.count==7,r[0]=="request",let time=Int(r[3]) else {return nil}
        return AccessRequest(id:r[1],state:r[2],time:time,who:r[4],task:r[5],explanation:r[6])
    }
    for r in requests {
        let title=r.who+" asks for access"
        if r.state != "waiting" {withdrawNotice(title,r.task)}
        else if announced.insert(r.id).inserted {postNotice(title,r.task,"settings:update",waits:true)}
    }
}
/// For Software Update. A request that waits stands on top, and its explanation opens on a click.
func accessSections()->[PrefSection] {
    guard accessKnown else {return []}
    var rows:[PrefRow]=[prefSwitch("Let AI use this desktop",accessOn){tell("mode "+(accessOn ? "off":"on"))}]
    let ordered=requests.filter{$0.open}+requests.filter{!$0.open}.prefix(5)
    for r in ordered {
        rows.append{b in
            let words=["allowed":"Allowed","denied":"Not allowed","missed":"Not answered","ended":"Ended"]
            var right=b.right-13
            if r.state=="waiting" {
                smallButton(Box(right-64,b.cy-13,64,26),"Allow",enabled:accessOn,primary:true){tell("allow "+r.id)}
                smallButton(Box(right-172,b.cy-13,100,26),"Don’t Allow"){tell("deny "+r.id)}
                right -= 184
            } else if r.state=="allowed" {
                smallButton(Box(right-64,b.cy-13,64,26),"Stop"){tell("deny "+r.id)}
                right -= 76
                trailing("Allowed",right,b.cy,70,12);right -= 62
            } else {trailing(words[r.state] ?? "",right,b.cy,100,12);right -= 100}
            let space=max(60,right-b.x-13)
            gpu.text(gpu.fitted(r.who+(r.state=="waiting" ? " asks to use this desktop":""),space,13),b.x+13,b.cy-8,13,ink,r.state=="waiting")
            gpu.text(gpu.fitted(r.task,space,11),b.x+13,b.cy+9,11,muted)
        }
        let shown=explained.contains(r.id)
        rows.append{b in
            if button(b,{if shown {explained.remove(r.id)} else {explained.insert(r.id)};dirty()}) {gpu.rect(b.inset(2),ink,6,0.045)}
            symbol(shown ? "down":"forward",b.x+20,b.cy,12)
            gpu.text("Explanation",b.x+32,b.cy,12,ink)
            trailing(dayAndTime(r.time),b.right-14,b.cy,160,11)
        }
        if shown {
            let lines=textLines(r.explanation,420,12)
            for pair in stride(from:0,to:lines.count,by:2) {
                rows.append{b in
                    let two=pair+1<lines.count
                    gpu.text(gpu.fitted(lines[pair],b.w-46,12),b.x+32,b.cy-(two ? 8:0),12,muted)
                    if two {gpu.text(gpu.fitted(lines[pair+1],b.w-46,12),b.x+32,b.cy+9,12,muted)}
                }
            }
        }
    }
    return [("AI on This Desktop",rows)]
}
