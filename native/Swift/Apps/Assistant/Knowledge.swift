import Glibc
import PacificNativeKit

/// What Nautica AI remembers. The host keeps it, see knowledge.py. This program only sees a summary and the last entries.
private struct Memory {var on=false,size=0,events=0,notes=0,talks=0,first=0}
private struct Remembered {let kind,id,source,title:String;let time:Int}
private var memory:Memory?,remembered=[Remembered](),lastAlert="",armed="",armedAt=0.0

var aiFacts:Bool {!on("aiNoFacts")}
var aiRemembers:Bool {!on("aiForgets")}
@discardableResult func scheduleAudit()->Bool {
    let enabled=on("aiNoWeekly") ? "false":"true"
    if sendSetting("insights","{\"action\":\"weekly\",\"enabled\":"+enabled+"}") {return true}
    complain("Couldn’t change the weekly schedule.")
    return false
}
func setupKnowledge() {
    let value=on("aiMuteSecurity") ? (aiFacts ? "collect;":"pause;"):(aiFacts ? "watch;":"monitor;")
    _=sendSetting("knowledge",value)
}
func receiveKnowledge() {
    let rows=readRows("/run/knowledge/status")
    guard let row=rows.first,row.count==7,row[0]=="state" else {return}
    let n=row.dropFirst(2).map{Int($0) ?? 0}
    memory=Memory(on:row[1]=="on",size:n[0],events:n[1],notes:n[2],talks:n[3],first:n[4])
    remembered=rows.dropFirst().filter{$0.count==5 && ($0[0]=="note" || $0[0]=="talk")}.map{Remembered(kind:$0[0],id:$0[1],source:$0[3],title:$0[4],time:Int($0[2]) ?? 0)}
    if let alert=rows.first(where:{$0[0]=="alert" && $0.count==5}),alert[1] != lastAlert {
        lastAlert=alert[1]
        if !on("aiMuteSecurity") || alert[4]=="/briefing" {postNotice(alert[2],alert[3],alert[4]=="/briefing" ? "aiLibrary":"aiCritical")}
    }
}
/// Something that can't be undone needs a second click within a few seconds.
private func twice(_ title:String,_ label:String,_ name:String,enabled:Bool=true,_ perform:@escaping ()->Void)->PrefRow {
    let ready=armed==name && frame_time()-armedAt<5
    return prefAction(title,ready ? "Click Again to Forget":label,enabled:enabled) {
        if ready {armed="";perform()} else {armed=name;armedAt=frame_time()}
    }
}
private func fact(_ title:String,_ value:String)->PrefRow {
    {r in gpu.text(gpu.fitted(title,r.w*2/3,13),r.x+13,r.cy,13,ink);trailing(value,r.right-13,r.cy,r.w/3,13)}
}
private func forget(_ what:String) {
    if !sendSetting("knowledge","forget "+what+";") {complain("The memory of Nautica AI couldn’t be changed.")}
    if what=="all" || what=="talks" {newConversation();clearReports()}
    if what=="all" {prefs["aiBriefing"]="0"}
}
private func day(_ time:Int)->String {
    guard time>0 else {return "today"}
    var t=time_t(time),parts=tm(),text=[CChar](repeating:0,count:32)
    localtime_r(&t,&parts)
    return strftime(&text,text.count,"%d %b %Y",&parts)>0 ? String(cString:text):"today"
}
func knowledgeSections()->[PrefSection] {
    let m=memory ?? Memory()
    let size=m.size>=1_000_000 ? "\(m.size/1_000_000) MB":"\(max(1,m.size/1000)) KB"
    var rows:[PrefSection]=[
        ("AI Provider",[prefAction("Claude, Codex or a local model","Set Up AI…",primary:true){connectAI()},
             resettable(choiceRow("Model","aiModel",171,answererID,answererList.map{($0.id,$0.name)}),
                        answererID != "none"){prefs["aiModel"]=nil},
             fact("Connection",answererID=="none" ? "Not configured":providerDetail)]),
        ("Privacy",[
             prefSwitch("Use facts about this computer",aiFacts){toggle("aiNoFacts");setupKnowledge()},
             prefSwitch("Remember conversations",aiRemembers){toggle("aiForgets")},
             prefAction("Information available to Nautica AI","Show Facts",enabled:aiFacts){showFacts()}]),

        ("Color theme",[chatThemes]),
        ("Responses",[
            choiceRow("Reasoning","aiMode",160,prefs["aiMode"] ?? "auto",[("auto","Automatic"),("quick","Quick"),("normal","Intelligent"),("deep","Deep analysis")]),
            choiceRow("Charts","aiCharts",160,prefs["aiCharts"] ?? "auto",[("auto","Automatic"),("always","Always request"),("off","Text only")]),
            prefSwitch("Private mode · local models, no history",on("aiPrivate"),default:false){toggle("aiPrivate");newConversation();approvedEvidence=nil},
            prefSwitch("Check firewall questions online with Codex",on("aiNetworkResearch"),key:"aiNetworkResearch",default:false){
                if on("aiNetworkResearch") {toggle("aiNetworkResearch");return}
                ask("Check public sources automatically?",networkResearchNotice,icon:"assistant",["Enable","Cancel"]){n,_ in
                    if n==0 {prefs["aiNetworkResearch"]="1"}
                }
            },
            prefSwitch("Investigate competing explanations",on("aiInvestigate"),default:false){toggle("aiInvestigate")},
            prefSwitch("Daily report after 8 AM · requires facts",on("aiBriefing")) {
                var q=InsightRequest("schedule");q.enabled = !on("aiBriefing")
                insight(q){_ in toggle("aiBriefing")}
            }]),
        ("Security Reports",[
            prefAction("Check this system locally","Run Audit"){openInsight("audit")},
            prefSwitch("Save a weekly report in Library",!on("aiNoWeekly"),default:true){toggle("aiNoWeekly");if !scheduleAudit(){toggle("aiNoWeekly")}},
            prefAction("Reports and comparisons","Library"){openInsight("library")}]),
        ("Security Alerts",[
            prefSwitch("Remote sign-ins and possible floods",!on("aiMuteSecurity"),default:true){toggle("aiMuteSecurity");setupKnowledge()},
            prefAction("Grouped alerts · 10-minute cooldown","Critical"){openInsight("critical")},
            prefAction("LAN honeypot · timed lockout","Review…",enabled:!on("aiMuteSecurity")){openInsight("trap")}]),
        ("Extensions",[
            prefAction("UniFi Network · UDR7","API key…"){setupRouter()},
            prefAction("UniFi Site Manager · optional cloud","API key…",enabled:!on("aiPrivate")){setupRouter("isp")},
            prefAction("System health and protection","Inspect",enabled:aiFacts){openInsight("health")},
            prefAction("Security and software updates","Updates"){openInsight("updates")},
            prefAction("Network diagnostics","Firewall activity"){openInsight("traffic")},
            prefAction("Documents, images and packet captures","Attach…"){openPage("assistant");chooseAttachment()}]),
        ("Memory",[
             prefAction("Interactions, critical events and updates","Activity"){openInsight("activity")},
             prefAction("Saved reports and bookmarks","Library"){openInsight("library")},fact("On this computer only, since "+day(m.first),memory==nil ? "Not available":size),
             fact("Sign-ins, updates, crashes and new open ports","\(m.events)"),
             twice("Conversations  ·  \(m.talks)","Forget…","talks",enabled:memory != nil){forget("talks")},
             twice("Everything, also notes and measurements","Forget Everything…","all",enabled:memory != nil){forget("all")}])]
    if !remembered.isEmpty {
        rows.append(("Remembered last",remembered.prefix(8).map{item in
            twice((item.kind=="note" ? "Note: ":"")+item.title+"  ·  "+(item.kind=="note" ? day(item.time):modelName(item.source)+", "+day(item.time)),"Forget",item.id){forget(item.id)}
        }))
    }
    return rows
}

/// A question that fits the page of System Settings.
let paneQuestions=[
    "general":"Help me find the right settings on this computer.",
    "firewall":"Has anyone tried to connect to this computer lately, and is that a danger?",
    "privacy":"How well is this computer protected, and what should I improve first?",
    "users":"Who signed in to this computer lately, and were there wrong passwords?",
    "network":"How is this computer connected, and which programs can be reached from the network?",
    "wifi":"How is this computer connected, and is that connection protected by the firewall?",
    "update":"What was updated last, and is anything important waiting?",
    "storage":"How full is the disk, and do I have to do something about it?",
    "energy":"How warm is this computer, and how hard does it work right now?",
    "displays":"What is the graphics card doing right now?",
    "about":"Describe this computer in a few sentences. What is it good at?",
    "login":"Which background services have a problem right now, and what do they do?"]
var paneAskTool:TitleTool? {
    guard let question=paneQuestions[pane] else {return nil}
    // The label also identifies saved title bar order and visibility.
    var tool=TitleTool("pk-ring-info","Ask AI"){_ in askAI(question)}
    tool.paint=drawPaneAI
    tool.caption="NauticaOS"
    return tool
}
func captionWidth(_ caption:String)->Int {gpu.measure(caption,11,face:.semibold)+18}
let captionHeight=19
func captionButton(_ b:Box,_ tool:TitleTool,_ alpha:Float) {
    let over=button(b.inset(-5)){tool.run(b)}
    gpu.rect(b,over ? 0x242424:0,b.h/2,alpha)
    if dark {gpu.outline(b,b.h/2,0xffffff,0.24*alpha)}
    gpu.controlLabel(tool.caption,b,11,0xffffff,alpha:alpha,face:.semibold)
}
func drawPaneAI(_ hit:Box,_ over:Bool,_ alpha:Float) {
    let radius=compactFrames ? 11:14
    let circle=Box(hit.cx-radius,hit.cy-radius,2*radius,2*radius)
    let hover=over && page=="settings" && outsideFront==nil && !asking && overlay.isEmpty
    gpu.rect(circle,hover ? 0x005bbf:0x0867d9,radius,alpha)
    gpu.controlLabel("AI",circle,compactFrames ? 11:12,0xffffff,alpha:alpha,face:.bold)
    if hover && !pointerDown {
        let text="Ask Nautica AI",w=gpu.measure(text,12,face:.medium)+18
        settingsBadge(text,compactFrames ? Box(circle.right-w,hit.bottom+6,w,25):Box(circle.x-w-8,circle.cy-12,w,25))
    }
}
/// Search: a question goes to Nautica AI. It comes first when nothing else fits or when it reads like a question.
func asksSomething(_ text:String)->Bool {
    let words=text.lowercased().split(separator:" ")
    guard words.count>1 else {return text.hasSuffix("?")}
    return text.hasSuffix("?") || ["what","why","who","how","when","where","which","is","are","did","does","do","can","has","have","was","were","should","explain","remember","was","wer","wie","warum","wann","wo","welche","ist","hat"].contains(String(words[0]))
}
