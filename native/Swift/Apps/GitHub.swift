import FoundationEssentials
import PacificNativeKit

private struct GitRow:Decodable {
    let label,detail,mark,key:String
    let admin,editable:Bool?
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
private struct GitView {
    var name="",branch="",page="start",write=false
    var rows=[GitRow](),filter="",top=0,limit=0
    var collecting=[GitRow](),syncNote="",visibility=""
    var selected:GitRow?,patch="",lines=[String](),width=0
    var notice="",problem=false,busy=false,closing=false,started=0.0
    mutating func warn(_ reason:String){busy=false;notice=reason;problem=true;dirty()}
    mutating func back(){patch="";lines=[];width=0;selected=nil;top=0;dirty()}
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
    hub.busy=true;hub.started=frame_time();hub.problem=false;hub.notice=action=="cloud" || action=="more" ? "Syncing repositories…":"Working…";dirty()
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
        ask("GitHub Manager",error,over:"github",icon:"github",["OK"]){_,_ in}
        return
    }
    hub.notice=r.note ?? ""
    if let ticket=r.ticket,let title=r.question,let action=r.action {
        let detail=assistantWrap(r.detail ?? "",208).joined(separator:" ")
        guard detail.count<=600 else {hub.warn("This confirmation is too long. Review the operation in Terminal.");return}
        func confirm(_ value:String,_ risky:Bool){
            ask(title,detail,over:"github",icon:"github",[action,"Cancel"],destroys:risky || action=="Allow Writes" || action=="Push"){n,_ in
                if n==0 {gitSend("approve",value)}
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
    if let body=r.text {hub.patch=body;hub.width=0;hub.top=0;return}
    if let page=r.page {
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
    case 0xff1b:if hub.page=="cloud" {hub.selected=nil;dirty()} else if !hub.patch.isEmpty {hub.back()}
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
    let info = !admin ? "Only repository administrators can change these settings." : !edit ? "GitHub restricts visibility for forks and archives." : "Changes apply to GitHub. You’ll confirm the full name."
    gpu.text(gpu.fitted(info,w,12),x,y+112,12,muted)
    control("Make Private…","private",0,y+132,130,false,edit && row.mark != "PRIVATE")
    control("Make Public…","public",138,y+132,124,false,edit && row.mark != "PUBLIC")
    if admin {
        control("GitHub settings","settings",0,y+178,143)
        let box=Box(x+w-98,y+178,98,29),red=dark ? 0xff847e:0xb52229
        let over=ready && button(box){gitSend("delete",row.key)}
        gpu.rect(box,red,7,over ? 0.19:0.1)
        gpu.text("Delete…",box.cx,box.cy,13,ready ? red:muted,center:true,face:.medium)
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
    smallButton(area.child(12,62,side-24,29),"Open path…",enabled:ready){gitOpen()}
    smallButton(area.child(12,98,side-24,28),"Browse…",enabled:ready){gitSend("browse")}
    let step=max(22,min(36,(area.h-209)/7))
    for (i,p) in gitPages.enumerated(){
        let cell=area.child(9,142+i*step,side-18,step-2),active=p.0==hub.page
        let allowed=ready && (repo || p.0=="cloud")
        let hover=button(cell){if allowed {gitSend(p.0)}}
        if active || hover && allowed {gpu.rect(cell,tint,7,active ? 0.16:0.07)}
        gpu.text(p.1,cell.x+11,cell.cy,13,active ? tint:allowed ? ink:muted,active)
    }
    smallButton(Box(area.x+12,area.bottom-44,side-24,28),"Nautica AI…",enabled:ready){
        openPage("assistant");prepareChat()
    }
    let foot=main.bottom-26
    gpu.rect(Box(x,foot-24,main.w,1),stroke)
    gpu.text(gpu.fitted(hub.notice.isEmpty ? (repo ? hub.write ? "Write access · until closed":"Read only · until closed":"No repository access"):hub.notice,main.w-(repo ? 124:34),12),x+17,foot,12,hub.problem ? 0xf05949:muted)
    if repo {smallButton(Box(main.right-101,foot-13,86,26),"Disconnect",enabled:ready){closeGitHub()}}
    if hub.page=="start" {
        let cx=main.cx,y=main.cy-105
        gpu.icon("github",cx,y,78)
        gpu.text("Open a repository",cx,y+66,21,ink,true,center:true)
        gpu.text("Review changes, history and branches.",cx,y+99,13,muted,center:true)
        gpu.text("Access starts read-only and ends when you close.",cx,y+120,13,muted,center:true)
        smallButton(Box(cx-88,y+151,176,32),"Browse Projects",enabled:ready,primary:true){gitSend("browse")}
        smallButton(Box(cx-88,y+193,176,30),"My repositories",enabled:ready){gitSend("cloud")}
        return
    }
    let browser=hub.page=="browse",cloud=hub.page=="cloud"
    if cloud,let row=hub.selected {repositoryPanel(main,row);return}
    let name=browser ? "Choose a folder":cloud ? "My repositories":hub.name
    gpu.text(gpu.fitted(name,main.w-155,17),x+16,main.y+22,17,ink,true)
    let sub=browser ? "Select a repository to review access.":cloud ? "\(hub.rows.count) repositories  ·  Select one to manage or download.":hub.branch
    gpu.text(gpu.fitted(sub,main.w-155,12),x+16,main.y+44,12,muted)
    if !browser && !cloud && repo {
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
        if hub.page=="changes",hub.write,let row=hub.selected {
            if row.mark != "Staged" {tool("Stage",70,true){gitSend("stage",row.key)}}
            if row.mark.hasPrefix("Staged") {tool("Unstage",80,row.mark=="Staged"){gitSend("unstage",row.key)}}
        }
        tool("Copy",61){pasteboard=hub.patch}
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
            hub.width=content.w;hub.lines=assistantWrap(hub.patch,max(80,content.w-28))
        }
        let count=max(1,content.h/19)
        hub.limit=max(0,hub.lines.count-count);hub.top=min(hub.top,hub.limit)
        gpu.clipped(content){
            for (i,s) in hub.lines.dropFirst(hub.top).prefix(count).enumerated(){
                let color=s.hasPrefix("+") ? (dark ? 0x69d79f:0x087344):s.hasPrefix("-") ? (dark ? 0xff918b:0xb32326):ink
                gpu.text(s,content.x+7,content.y+10+i*19,12,color)
            }
        }
    } else {
        let visible=hub.rows.filter{(hub.visibility.isEmpty || $0.mark==hub.visibility) && (hub.filter.isEmpty || ($0.label+" "+$0.detail+" "+$0.mark).lowercased().contains(hub.filter))}
        let count=max(1,content.h/50)
        hub.limit=max(0,visible.count-count);hub.top=min(hub.top,hub.limit)
        if visible.isEmpty {gpu.text(hub.busy ? "Loading…":"No matching items",content.cx,content.cy,14,muted,center:true)}
        for (i,row) in visible.dropFirst(hub.top).prefix(count).enumerated(){
            let line=content.child(0,i*50,content.w-4,48)
            let over=button(line){gitChoose(row)}
            if over && ready {gpu.rect(line,tint,8,0.09)}
            gpu.text(gpu.fitted(row.label,line.w-136,14),line.x+8,line.cy-9,14,ink,true)
            gpu.text(gpu.fitted(row.detail,line.w-136,12),line.x+8,line.cy+11,12,muted)
            trailing(gpu.fitted(row.mark+(cloud ? "    ›":""),111,12),line.right-10,line.cy,112,12,cloud && row.mark=="PUBLIC" ? tint:muted)
        }
    }
    if hub.limit>0 {
        let h=max(22,content.h*8/(hub.limit+8))
        gpu.rect(Box(main.right-9,content.y+(content.h-h)*hub.top/hub.limit,5,h),muted,3,0.45)
    }
}
