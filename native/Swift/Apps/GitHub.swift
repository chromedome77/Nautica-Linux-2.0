import FoundationEssentials
import PacificNativeKit

private struct GitRow:Decodable {
    let label,detail,mark,key:String
    let admin,editable,renamable:Bool?
    var profile:Bool {
        let parts=label.lowercased().split(separator:"/")
        return mark=="PUBLIC" && parts.count==2 && parts[0]==parts[1]
    }
}
private struct GitAnswer:Decodable {
    let id:Int
    let page,name,branch,text,note,error,question,detail,ticket,action,link:String?
    let write,more:Bool?
    let typed:String?
    let rows:[GitRow]?
}
private struct GitRequest:Encodable {
    let id:Int
    let action,value:String
}
private struct GitAdvice:Encodable {
    let keys:[String]
    let question:String
}
private struct GitView {
    var name="",branch="",page="start",write=false
    var rows=[GitRow](),filter="",top=0,limit=0
    var collecting=[GitRow](),syncNote="",visibility=""
    var selected:GitRow?,patch="",lines=[GitReviewLine](),width=0
    var notice="",problem=false,busy=false,closing=false,started=0.0
    var checked=Set<String>(),activity=[String](),report="",sending="",pendingAction=""
    mutating func record(_ line:String){
        if line.isEmpty {return}
        activity.insert(String(line.prefix(480)),at:0)
        if activity.count>50 {activity.removeLast()}
    }
    mutating func warn(_ reason:String){busy=false;notice=reason;problem=true;record(reason);dirty()}
    mutating func back(){patch="";report="";lines=[];width=0;selected=nil;top=0;dirty()}
}
private let gitPages=[("changes","Changes"),("history","History"),("branches","Branches"),("pulls","Pull requests"),("issues","Issues"),("runs","Actions"),("cloud","My repositories")]
private var hub=GitView(),gitSerial=0
private func gitSend(_ action:String,_ value:String=""){
    guard !hub.busy else {return}
    gitSerial+=1
    let q=GitRequest(id:gitSerial,action:action,value:value)
    guard let data=try? JSONEncoder().encode(q),data.count<4096,sendSetting("github",String(decoding:data,as:UTF8.self)) else {
        hub.warn("Couldn’t send the request. Check its length and try again.");return
    }
    hub.busy=true;hub.started=frame_time();hub.problem=false
    hub.pendingAction=action
    hub.notice=action=="cloud" || action=="more" ? "Syncing repositories…":action=="approve" && hub.sending=="Send" ? "Codex is reviewing your question…":"Working…"
    if action=="approve" {hub.record(hub.sending=="Send" ? "Sent selected names and question to Codex":"Approved · "+hub.sending)}
    dirty()
}
func closeGitHub(){
    questions["github"]=nil
    let waiting=hub.busy
    hub=GitView()
    hub.closing=true;hub.busy=waiting
    hub.started=frame_time()
    if !waiting {gitSend("close")}
}
func gitTick(){
    if !hub.busy {return}
    if frame_time()-hub.started>180 {hub.warn("Timed out. Check the repository before trying again.");return}
    pulse_at(frame_time()+0.75)
}
func receiveGitHub(){
    guard hub.busy else {return}
    guard let raw=try? Data(contentsOf:URL(fileURLWithPath:"/run/github/status")),
          let r=try? JSONDecoder().decode(GitAnswer.self,from:raw) else {
        hub.warn("Repository service unavailable.");return
    }
    guard r.id==gitSerial else {return}
    hub.busy=false
    if r.page=="closed" {hub=GitView();return}
    if hub.closing {gitSend("close");return}
    if let error=r.error {
        hub.collecting=[];hub.warn(error)
        hub.back();hub.report="GitHub Manager";hub.patch=error
        return
    }
    hub.notice=r.note ?? ""
    if r.more != true {hub.record(hub.notice)}
    if hub.pendingAction=="account" {
        hub.back();hub.report="GitHub sign-in";hub.patch=hub.notice+"\n\nGitHub Manager uses the GitHub CLI credential store. Never paste a token into a repository name or Codex question.\n\nDeleting a repository needs administrator access and permission to delete repositories."
        return
    }
    if let ticket=r.ticket,let title=r.question,let action=r.action {
        let detail=assistantWrap(r.detail ?? "",208).joined(separator:" ")
        guard detail.count<=600 else {hub.warn("This confirmation is too long. Review the operation in Terminal.");return}
        func confirm(_ value:String,_ risky:Bool){
            ask(title,detail,over:"github",icon:"github",[action,"Cancel"],destroys:risky || action=="Allow Writes" || action=="Push"){n,_ in
                if n==0 {hub.sending=action;gitSend("approve",value)}
                else {hub.record("Cancelled · "+action)}
            }
        }
        if let name=r.typed,!name.isEmpty {
            let target=assistantWrap(name,376).joined(separator:"\n")
            showPrompt(title,"Type the complete repository name to review this change.\n"+target,"Review","",over:"github",label:"Name"){typed in
                guard typed==name else {return "Enter the exact owner/name, including capitalization."}
                confirm(ticket+":"+typed,true);return nil
            }
        } else {confirm(ticket,false)}
        return
    }
    if let link=r.link {
        if link.hasPrefix("https://github.com/") {applicationRequest("link",link)}
        return
    }
    if let name=r.name {hub.name=name;hub.write=r.write==true;hub.branch=r.branch ?? ""}
    if let body=r.text {
        if hub.page=="cloud" {hub.report="Codex";hub.record("Codex · "+body)}
        hub.patch=body;hub.width=0;hub.top=0;return
    }
    if let page=r.page {
        hub.checked=[]
        if page=="cloud" {
            if hub.collecting.isEmpty {hub.syncNote=hub.notice}
            hub.collecting+=r.rows ?? []
            if r.more==true {gitSend("more");return}
            let old=hub.page=="cloud" ? hub.top:0
            hub.back();hub.rows=hub.collecting;hub.collecting=[];hub.notice=hub.syncNote;hub.top=old
        } else {hub.back();hub.rows=r.rows ?? []}
        if page != "cloud" || hub.page != "cloud" {hub.filter="";hub.visibility=""}
        hub.page=page
    }
}
private func gitOpen(){
    showPrompt("Open repository","Enter a trusted repository in your home folder. You’ll review the resolved path before access.","Review","~/Projects/",over:"github",label:"Folder"){path in
        guard !path.isEmpty else {return "Enter a folder."}
        gitSend("open",path);return nil
    }
}
private func gitCommit(){
    showPrompt("Commit staged changes","Review the staged files before confirming. This commit stays local.","Review","",over:"github",label:"Message"){message in
        guard !message.isEmpty else {return "Enter a message."}
        gitSend("commit",message);return nil
    }
}
private func gitRename(_ row:GitRow){
    let name=String(row.label.split(separator:"/").last ?? "")
    let info=row.profile ? "This can hide your profile README. Local folders stay unchanged.":"The local folder and Git remote stay unchanged."
    showPrompt("Rename repository",row.label+"\n"+info,"Review",name,over:"github",label:"New name"){value in
        guard value != name, !value.isEmpty, value.count<=100, value != ".", value != "..",
              value.utf8.allSatisfy({(65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || [45,46,95].contains($0)})
        else {return "Use a different name with letters, digits, dots, dashes or underscores."}
        gitSend("rename",row.key+"/"+value);return nil
    }
}
private func gitAdvice(){
    if on("aiPrivate") {hub.warn("Codex needs an online connection. Private mode is on.");return}
    let keys=hub.rows.filter{hub.checked.contains($0.key)}.map(\.key)
    showPrompt("Ask Codex","Review \(keys.count) selected repositories by name. No files are sent. Keep tokens out of the question.","Review","",over:"github",label:"Question"){value in
        guard !value.isEmpty,let body=try? JSONEncoder().encode(GitAdvice(keys:keys,question:value)) else {return "Enter a question."}
        gitSend("advice",String(decoding:body,as:UTF8.self));return nil
    }
}
private func gitChoose(_ row:GitRow){
    guard !hub.busy else {return}
    hub.selected=row
    switch hub.page {
    case "browse":gitSend("pick",row.key)
    case "changes","history":gitSend("inspect",row.key)
    case "branches":if hub.write && row.mark != "Current" {gitSend("switch",row.key)}
    case "cloud":dirty()
    default:gitSend("link",row.key)
    }
}
func gitScroll(_ n:Int){if hub.page=="cloud" && hub.selected != nil {return};hub.top=max(0,min(hub.limit,hub.top+n));dirty()}
func gitKey(_ k:Int32){
    if hub.busy {return}
    switch k {
    case 0xff1b:if !hub.patch.isEmpty {hub.back()} else if hub.page=="cloud" {hub.selected=nil;dirty()}
    case 0xff52,0xff54:gitScroll(k==0xff52 ? -1:1)
    case 0xff55,0xff56:gitScroll(k==0xff55 ? -10:10)
    default:break
    }
}
private func repositoryPanel(_ main:Box,_ row:GitRow){
    let x=main.x+16,w=main.w-32,ready = !hub.busy
    func control(_ title:String,_ action:String,_ dx:Int,_ y:Int,_ width:Int,_ primary:Bool=false,_ enabled:Bool=true){
        smallButton(Box(x+dx,y,width,29),title,enabled:ready && enabled,primary:primary){gitSend(action,row.key)}
    }
    smallButton(Box(x,main.y+14,142,28),"‹  My repositories",enabled:ready){hub.selected=nil;dirty()}
    trailing(row.mark,main.right-16,main.y+28,98,12,tint)
    let title=assistantWrap(row.label,max(100,w*3/4))
    for (i,line) in title.enumerated(){gpu.text(line,x,main.y+68+i*21,16,ink,true)}
    let y=main.y+68+title.count*21
    gpu.text(gpu.fitted(row.detail,w,12),x,y,12,muted)
    control("Download ZIP…","download",0,y+20,137,true)
    control("Clone…","clone",145,y+20,80)
    control("Open online","link",233,y+20,107)
    gpu.rect(Box(x,y+67,w,1),stroke)
    gpu.text("Repository settings",x,y+90,14,ink,true)
    let admin=row.admin==true,edit=row.editable==true
    let info = row.profile ? "Profile README · Renaming, hiding or deleting can remove your introduction." : !admin ? "Only administrators can change these settings." : !edit ? "GitHub restricts visibility for forks and archives." : "Changes apply to GitHub. Your local folder stays in place."
    gpu.text(gpu.fitted(info,w,12),x,y+112,12,row.profile ? (dark ? 0xffbe71:0x964400):muted)
    control("Make Private…","private",0,y+132,130,false,edit && row.mark != "PRIVATE")
    control("Make Public…","public",138,y+132,124,false,edit && row.mark != "PUBLIC")
    if admin {
        smallButton(Box(x+(w>=370 ? 270:0),y+(w>=370 ? 132:166),93,29),"Rename…",enabled:ready && row.renamable==true){gitRename(row)}
        let dy=w>=370 ? 178:204
        control("GitHub settings","settings",0,y+dy,143)
        let box=Box(x+152,y+dy,146,29),red=dark ? 0xff847e:0xb52229
        let over=ready && button(box){gitSend("delete",row.key)}
        gpu.rect(box,red,7,over ? 0.19:0.1)
        gpu.text("Delete repository…",box.cx,box.cy,13,ready ? red:muted,center:true,face:.medium)
    }
}
func gitWindow(_ b:Box){
    let ready = !hub.busy,repo = !hub.name.isEmpty,wide=b.w>=750
    if !compactFrames {gpu.text("GitHub Manager",b.cx,b.y+23,14,ink,true,center:true)}
    let area=b.child(0,44,b.w,b.h-44),side=wide ? 178:148,x=area.x+side
    let main=Box(x,area.y,area.w-side,area.h)
    gpu.paint(area,colors.pane);gpu.paint(area.child(0,0,side,area.h),colors.side)
    gpu.rect(Box(x-1,area.y,1,area.h),stroke)
    gpu.icon("github",area.x+30,area.y+31,36)
    gpu.text("GitHub",area.x+54,area.y+32,16,ink,true)
    var sections=[("cloud","My repositories"),("browse","Projects"),("activity","Activity")]
    if repo {sections+=gitPages.dropLast()}
    let step=max(22,min(35,(area.h-127)/sections.count))
    for (i,p) in sections.enumerated(){
        let cell=area.child(9,60+i*step,side-18,step-2)
        let active=p.0==(hub.report=="Activity" ? "activity":hub.page)
        let hover=button(cell){
            guard ready else {return}
            if p.0=="activity" {
                hub.back();hub.report="Activity"
                hub.patch=hub.activity.isEmpty ? "No activity in this window yet.":hub.activity.joined(separator:"\n\n")
            } else if p.0=="cloud" && hub.page=="cloud" {hub.back()}
            else {gitSend(p.0)}
        }
        if active || hover && ready {gpu.rect(cell,tint,7,active ? 0.16:0.07)}
        gpu.text(p.1,cell.x+10,cell.cy,13,active ? tint:ready ? ink:muted,active)
    }
    smallButton(Box(area.x+12,area.bottom-45,side-24,28),"Check sign-in",enabled:ready){gitSend("account")}
    let foot=main.bottom-26
    gpu.rect(Box(x,foot-24,main.w,1),stroke)
    let access=hub.page=="cloud" ? "GitHub CLI · Changes require confirmation":repo ? hub.write ? "Write access · until closed":"Read only · until closed":"No local repository open"
    gpu.text(gpu.fitted(hub.notice.isEmpty ? access:hub.notice,main.w-(repo ? 124:34),12),x+17,foot,12,hub.problem ? 0xf05949:muted)
    if repo {smallButton(Box(main.right-101,foot-13,86,26),"Disconnect",enabled:ready){closeGitHub()}}
    if hub.page=="start" && hub.patch.isEmpty {
        let cx=main.cx,y=main.cy-105
        gpu.icon("github",cx,y,78)
        gpu.text("My repositories",cx,y+66,21,ink,true,center:true)
        gpu.text("Select repositories to ask Codex or manage one on GitHub.",cx,y+99,13,muted,center:true)
        smallButton(Box(cx-88,y+132,176,32),"Sync GitHub",enabled:ready,primary:true){gitSend("cloud")}
        smallButton(Box(cx-88,y+174,176,30),"Open local project…",enabled:ready){gitSend("browse")}
        return
    }
    let browser=hub.page=="browse",cloud=hub.page=="cloud"
    if cloud,hub.patch.isEmpty,let row=hub.selected {repositoryPanel(main,row);return}
    let name = !hub.report.isEmpty ? hub.report:browser ? "Projects":cloud ? "My repositories":hub.name
    gpu.text(gpu.fitted(name,main.w-155,17),x+16,main.y+22,17,ink,true)
    let sub = !hub.report.isEmpty ? "This window only":browser ? "Choose a repository to open read-only.":cloud ? "\(hub.rows.count) repositories  ·  \(hub.checked.count) selected":hub.branch
    gpu.text(gpu.fitted(sub,main.w-155,12),x+16,main.y+44,12,muted)
    if browser && hub.patch.isEmpty {smallButton(Box(main.right-128,main.y+15,112,29),"Enter path…",enabled:ready){gitOpen()}}
    if !browser && !cloud && repo && hub.report.isEmpty {
        smallButton(Box(main.right-128,main.y+15,112,29),hub.write ? "Read only":"Allow writes…",enabled:ready){gitSend(hub.write ? "readonly":"write")}
    }
    let toolbar=main.y+65
    var left=x+15
    func tool(_ label:String,_ width:Int,_ primary:Bool=false,_ action:@escaping ()->Void){
        guard left+width<=main.right-8 else {return}
        smallButton(Box(left,toolbar,width,27),label,enabled:ready,primary:primary,action);left+=width+7
    }
    if !hub.patch.isEmpty {
        tool("Back",62){hub.back()}
        if hub.report.isEmpty,hub.page=="changes",hub.write,let row=hub.selected {
            if row.mark != "Staged" {tool("Stage",70,true){gitSend("stage",row.key)}}
            if row.mark.hasPrefix("Staged") {tool("Unstage",80,row.mark=="Staged"){gitSend("unstage",row.key)}}
        }
        tool("Copy",61){pasteboard=hub.patch}
    } else {
        if cloud && !hub.checked.isEmpty {
            tool("Ask Codex…",107,true){gitAdvice()}
            if hub.checked.count==1,let row=hub.rows.first(where:{hub.checked.contains($0.key)}) {
                if row.renamable==true {tool("Rename…",91){gitRename(row)}}
                tool("Manage",77){gitChoose(row)}
            }
            tool("Clear selection",122){hub.checked=[]}
        } else {
        tool(cloud ? "Sync all":"Refresh",78,cloud){gitSend(browser ? "refresh":hub.page)}
        tool(hub.filter.isEmpty ? "Filter…":"Clear",68){
            if !hub.filter.isEmpty {hub.filter="";hub.top=0;return}
            showPrompt("Filter this list","Match a name, description or status.","Filter","",over:"github"){s in
                hub.filter=s.lowercased();hub.top=0;return nil
            }
        }
        if cloud {
            for (name,value) in [("All",""),("Private","PRIVATE"),("Public","PUBLIC")] {
                tool((hub.visibility==value ? "✓ ":"")+name,value.isEmpty ? 58:84){hub.visibility=value;hub.top=0}
            }
        }
        }
        if repo && !browser && !cloud && hub.write {
            if hub.page=="changes" {tool("Commit…",88,true){gitCommit()}}
            if hub.page=="branches" {tool("New branch…",111,true){
                showPrompt("New branch","Create and switch with a clean working tree.","Review","",over:"github"){s in gitSend("create",s);return nil}
            }}
            if main.w>=520 || hub.page=="history" {
                tool("Pull…",62){gitSend("pull")}
                tool("Push…",67){gitSend("push")}
            }
        }
    }
    let content=Box(x+12,toolbar+39,main.w-24,max(1,foot-32-toolbar-39))
    gpu.rect(Box(x,content.y-6,main.w,1),stroke)
    if !hub.patch.isEmpty {
        if hub.width != content.w {
            hub.width=content.w
            hub.lines=GitReviewLine.layout(hub.patch,history:hub.page=="history" && hub.report.isEmpty,width:max(40,content.w-32)) {
                gpu.measure($0,$1,face:$2)
            }
        }
        let pitch=21,count=max(1,content.h/pitch)
        hub.limit=max(0,hub.lines.count-count);hub.top=min(hub.top,hub.limit)
        gpu.clipped(content){
            for (i,line) in hub.lines.dropFirst(hub.top).prefix(count).enumerated(){
                let row=content.child(3,i*pitch,content.w-6,pitch)
                var color=ink
                switch line.kind {
                case .added:color=dark ? 0x82e3ad:0x086635;gpu.rect(row,color,0,0.09)
                case .removed:color=dark ? 0xffaba4:0xaa2228;gpu.rect(row,color,0,0.09)
                case .hunk:color=tint;gpu.rect(row,tint,0,0.09)
                case .file,.section:gpu.rect(row,ink,0,0.07)
                case .meta:color=muted
                default:break
                }
                gpu.text(line.text,row.x+13,row.cy,line.size,color,limit:row.w-26,face:line.face)
            }
        }
    } else {
        let visible=hub.rows.filter{(hub.visibility.isEmpty || $0.mark==hub.visibility) && (hub.filter.isEmpty || ($0.label+" "+$0.detail+" "+$0.mark).lowercased().contains(hub.filter))}
        let count=max(1,content.h/50)
        hub.limit=max(0,visible.count-count);hub.top=min(hub.top,hub.limit)
        if visible.isEmpty {gpu.text(hub.busy ? "Loading…":"No matching items",content.cx,content.cy,14,muted,center:true)}
        for (i,row) in visible.dropFirst(hub.top).prefix(count).enumerated(){
            let line=content.child(0,i*50,content.w-4,48)
            let checked=cloud && hub.checked.contains(row.key)
            let over=button(line){gitChoose(row)}
            if checked || over && ready {gpu.rect(line,tint,8,checked ? 0.12:0.06)}
            if cloud {
                let circle=Box(line.x+9,line.cy-9,18,18)
                let hover=button(line.child(0,0,39,48)){
                    guard ready else {return}
                    if hub.checked.remove(row.key)==nil {
                        if hub.checked.count>=12 {hub.warn("Choose up to 12 repositories for Codex.");return}
                        hub.checked.insert(row.key)
                    }
                    hub.notice="";dirty()
                }
                if checked {
                    gpu.rect(circle,tint,9)
                    gpu.text("✓",circle.cx,circle.cy,13,0xffffff,true,center:true)
                } else {gpu.outline(circle,9,hover ? tint:muted,0.84)}
            }
            let inset=cloud ? 40:8
            let detail=row.profile ? "Profile README  ·  "+row.detail:row.detail
            gpu.text(gpu.fitted(row.label,line.w-inset-126,14),line.x+inset,line.cy-9,14,ink,true)
            gpu.text(gpu.fitted(detail,line.w-inset-126,12),line.x+inset,line.cy+11,12,muted)
            trailing(gpu.fitted(row.mark+(cloud ? "    ›":""),111,12),line.right-10,line.cy,112,12,cloud && row.mark=="PUBLIC" ? tint:muted)
        }
    }
    if hub.limit>0 {
        let h=max(22,content.h*8/(hub.limit+8))
        gpu.rect(Box(main.right-9,content.y+(content.h-h)*hub.top/hub.limit,5,h),muted,3,0.45)
    }
}
