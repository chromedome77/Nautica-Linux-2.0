import Glibc
import PacificNativeKit
import FoundationEssentials

let insightFilters=[("activity","Activity"),("critical","Critical"),("updates","Updates"),("security","Security"),("network","Network"),("chats","Chats"),("library","Reports")]
private var preview:Insight?,filter="activity",term="",listStart=0,position=0,maximum=0,zoom=13,format="pdf"
private var reportBody=Editor(),bodyWidth=0,selectedImage=0
private var drawer=[(String,String)](),revealed=0.0
var approvedEvidence:Insight?
var aiReportTitle:String {preview?.title ?? "Nautica AI"}
func queueReport(_ ref:String,_ title:String) {
    drawer.removeAll{$0.0==ref}
    drawer.insert((ref,title),at:0)
    if drawer.count>24 {drawer.removeLast()}
    revealed=frame_time()
}
func clearReports(){
    drawer=[];preview=nil;approvedEvidence=nil;reportBody=Editor()
    if stack.contains("aibrief") || stashed.contains("aibrief"){closePage("aibrief")}
    if !insightBusy {insight(InsightRequest("clear")){_ in}}
}
var drawerHeight:Int {drawer.isEmpty || browsingChats || workPanel.open ? 0:46}
func reportDrawer(_ b:Box) {
    guard let item=drawer.first,drawerHeight>0 else {return}
    let t=on("reduceMotion") ? 1:min(1,(frame_time()-revealed)*5)
    if t<1 {pulse_at(frame_time()+0.016)}
    let row=b.child(13,b.h-46+Int(46*pow(1-t,3)),b.w-26,41)
    gpu.rect(row,tint,10,dark ? 0.18:0.10)
    symbol("forward",row.right-56,row.cy,15,tint)
    gpu.text(drawer.count>1 ? "Preview  ·  \(drawer.count) ready":"Ready to preview",row.x+15,row.cy,13,tint,true)
    gpu.text(gpu.fitted(item.1,row.w-230,13),row.x+152,row.cy,13,ink)
    button(row){inspectRef(item.0)}
    smallButton(row.child(row.w-36,7,28,26),"×"){drawer.removeFirst()}
}
func inspectRef(_ ref:String,_ action:String="view",thread:Int=0) {
    var q=InsightRequest(action);q.ref=ref;q.thread=thread
    insight(q){r in
        if action=="bookmark" {postNotice("Nautica AI","Bookmark added to Reports.","assistant");return}
        if action=="report" {queueReport(ref,r.title ?? "Report");return}
        displayInsight(r)
    }
}
func displayInsight(_ value:Insight) {
    preview=value;position=0;bodyWidth=0;zoom=13;selectedImage=0
    openPage("aibrief")
}
func openInsight(_ kind:String,query:String="",start:Int=0){
    var q=InsightRequest(kind);q.query=query;q.number=start
    if kind=="snapshot" || kind=="isp" {
        if kind=="isp" && on("aiPrivate"){complain("Site Manager is disabled in private mode.");return}
        q=InsightRequest("snapshot");q.provider=kind=="isp" ? "isp":"unifi"
    }
    insight(q){r in
        if r.items != nil {filter=kind;term=query;listStart=start}
        displayInsight(r)
    }
}
func selectReviewImage(_ index:Int){selectedImage=index;dirty()}
func insightScroll(_ delta:Int) {position=max(0,min(maximum,position+delta));dirty()}
private let reportFormats=["pdf","html","md","txt"]
struct ReportDestination:Decodable {
    let folder,name,format:String
}
func saveChatReport(_ message:ChatMessage,choose:Bool=false) {
    guard let target=message.destination,!insightBusy else {return}
    saveReport(message.ref,target,choose:choose,message:message)
}
private func saveReport(_ r:Insight,_ ext:String,choose:Bool=false) {
    guard let ref=r.ref else {return}
    let words=(r.title ?? "").split(whereSeparator:{!$0.isLetter && !$0.isNumber}).prefix(7).joined(separator:" ")
    let name=(words.isEmpty ? "Nautica Report":String(words.prefix(45)))+"."+ext
    saveReport(ref,ReportDestination(folder:"Documents",name:name,format:ext),choose:choose)
}
private func saveReport(_ ref:String,_ target:ReportDestination,choose:Bool,message:ChatMessage?=nil) {
    let ext=target.format,folder=target.folder
    guard reportFormats.contains(ext) else {return}
    let name=target.name.isEmpty ? "Nautica Report."+ext:target.name
    func write(_ file:String) {
        var q=InsightRequest("export");q.ref=ref;q.path=file
        insight(q){reply in
            guard reply.text==file else {
                if page=="aibrief" && message==nil || page=="assistant" && message != nil {
                    saveReport(ref,target,choose:true,message:message)
                } else {complain("Choose Save As in Nautica AI to try a different destination.")}
                return
            }
            refreshNativeFiles()
            drawer.removeAll{$0.0==ref}
            if let message {
                message.reportFile=file
                message.view.saved="Saved to "+file
                message.view.lettering={_ in (.regular,14,nil)}
                message.view.buffer=TextBuffer(message.view.saved)
                message.view.revision = -1
            }
            postNotice("Report saved",file,"files")
        }
    }
    let available = !folder.isEmpty && volume.isFolder(folder)
    if !choose && available {
        write(folder+"/"+volume.unused(name,in:folder))
        return
    }
    if message != nil && (page != "assistant" || !overlay.isEmpty || asking || pending != nil || activeFileSheet != nil) {return}
    FinderSheet.present(in:available ? folder:"Pacific",name:name,title:"Save report in a new file",format:ext.uppercased(),ending:"."+ext,accepts:{$0.lowercased().hasSuffix("."+ext)}){path,old in
        guard old==nil,!path.hasPrefix("Trash/"),volume.permissions(path)==nil else {return "Choose a new file name."}
        guard !insightBusy else {return "Wait for the current review."}
        write(path);return nil
    }
}
private func useImageReview(_ r:Insight) {
    guard !chatWorking else {return}
    closePage("aibrief")
    approvedEvidence=r;openPage("assistant");prepareChat()
}
func reportKey(_ key:Int32) {
    switch key {
    case 0xff1b:closePage("aibrief")
    case 0xff0d:if let r=preview,(r.images ?? 0)>0 {useImageReview(r)}
    case 0xff51,0xff53:
        if let count=preview?.images,count>1 {selectedImage=max(0,min(count-1,selectedImage+(key==0xff51 ? -1:1)));dirty()}
    case 0xff52,0xff54:insightScroll(key==0xff52 ? -1:1)
    case 0xff55,0xff56:insightScroll(key==0xff55 ? -8:8)
    default:break
    }
}
private func listBody(_ b:Box,_ r:Insight,_ rows:[InsightItem]){
    let top=b.y+23,foot=b.bottom-24
    let filters=b.child(14,8,133,29)
    smallButton(filters,(insightFilters.first{$0.0==filter}?.1 ?? "Activity"),menu:.down){
        titlePopup(filters,insightFilters.map{key,name in MenuItem(name,checked:key==filter){openInsight(key)}})
    }
    smallButton(b.child(157,8,82,29),"Search…"){
        showPrompt("Search activity","Search this view by title or contents.","Search",term){s in
            openInsight(filter,query:s);return nil
        }
    }
    if !term.isEmpty {
        smallButton(b.child(246,8,58,29),"Clear"){openInsight(filter)}
        gpu.text(gpu.fitted(term,b.w-333,13),b.x+318,top,13,ink)
    }
    let count=max(1,(b.h-95)/49)
    maximum=max(0,rows.count-count);position=min(maximum,position)
    if rows.isEmpty {gpu.text("No matching records",b.cx,b.cy,15,muted,center:true)}
    for (i,item) in rows.dropFirst(position).prefix(count).enumerated() {
        let row=b.child(15,49+i*49,b.w-30,47)
        let over=button(row){var q=InsightRequest("entry");q.number=item.number;insight(q,displayInsight)}
        if over {gpu.rect(row,ink,7,0.055)}
        gpu.text(gpu.fitted(item.title,row.w-45,14),row.x+10,row.cy-9,14,ink,true)
        gpu.text(gpu.fitted(item.date+"   ·   "+item.kind+"   ·   "+item.source,row.w-45,12),row.x+10,row.cy+10,12,muted)
        symbol("forward",row.right-15,row.cy,13)
    }
    gpu.text("Stored on this computer",b.x+22,foot,12,muted)
    smallButton(Box(b.right-276,foot-13,88,26),"Previous",enabled:listStart>0){openInsight(filter,query:term,start:listStart-40)}
    smallButton(Box(b.right-180,foot-13,74,26),"Next",enabled:r.more==true){openInsight(filter,query:term,start:listStart+40)}
    smallButton(Box(b.right-98,foot-13,82,26),"Close",primary:true){closePage("aibrief")}
}
func reportWindow(_ b:Box) {
    guard let r=preview else {return}
    if !compactFrames {gpu.text(gpu.fitted(aiReportTitle,b.w-198,14),b.cx,b.y+23,14,ink,true,center:true)}
    let box=b.child(0,44,b.w,b.h-44)
    gpu.paint(box,colors.pane)
    if let items=r.items {listBody(box,r,items);return}
    let text=r.text ?? "",chart=r.points ?? [],size=zoom+7
    let pictures=r.images ?? 0
    var contents=box.child(22,12,box.w-44,box.h-69)
    if pictures>0,let ref=r.ref {
        let pane=contents.child(0,0,contents.w*55/100,contents.h)
        reviewPictures(pane,ref,pictures,selectedImage)
        contents=contents.child(pane.w+20,0,contents.w-pane.w-20,contents.h)
        gpu.text(imageSummary(pictures),contents.x+4,contents.y+13,16,ink,true)
        let note=on("aiPrivate") ? "Private mode shares text only.":answererID=="codex" ? "Codex receives images only after you confirm.":"Choose Codex in chat to share images."
        let lines=assistantWrap(note,contents.w-12)
        for (i,line) in lines.enumerated() {gpu.text(line,contents.x+4,contents.y+39+i*18,13,muted)}
        let gap=54+lines.count*18
        gpu.rect(contents.child(4,gap-12,contents.w-8,1),stroke)
        contents=contents.child(0,gap,contents.w,max(1,contents.h-gap))
    }
    let bar=box.bottom-25
    if contents.w != bodyWidth {
        bodyWidth=contents.w
        let value=text.split(separator:"\n",omittingEmptySubsequences:false).filter{chart.isEmpty || !$0.hasPrefix("CHART | ")}.joined(separator:"\n")
        reportBody=Editor(value)
        reportBody.size=zoom+3
        if r.title != "Attachment review" {typesetReply(reportBody,value,zoom)}
        else {reportBody.lettering={_ in (.regular,zoom,nil)}}
        reportBody.area=contents.inset(4)
        reportBody.layout()
    }
    let chartHeight=chart.isEmpty ? 0:chart.count*27+20
    maximum=max(0,(chartHeight+reportBody.rows.count*size-contents.h+size-1)/size)
    position=min(position,maximum)
    let origin=contents.y-position*size
    gpu.clipped(contents){
        let largest=max(1,chart.map(\.value).max() ?? 1)
        for (i,p) in chart.enumerated(){
            let y=origin+14+i*27
            gpu.text(gpu.fitted(p.label,125,12),contents.x+4,y,12,ink)
            let track=Box(contents.x+137,y-6,max(1,contents.w-252),12)
            gpu.rect(track,tint,5,0.09)
            if p.value>0 {gpu.rect(Box(track.x,track.y,max(1,Int(Double(track.w)*p.value/largest)),12),tint,5,0.88)}
            let amount=Int(exactly:p.value).map{String($0)} ?? String(p.value)
            gpu.text(gpu.fitted(amount,93,12),track.right+10,y,12,ink,true)
        }
        let first=max(0,(contents.y-origin-chartHeight)/size)
        let y=origin+chartHeight+first*size
        if first<reportBody.rows.count && y<contents.bottom {
            reportBody.area=Box(contents.x+4,y,contents.w-8,min(contents.bottom-y,(reportBody.rows.count-first)*size))
            reportBody.offset=first;reportBody.reveal=false
            reportBody.drawText(focused:false,ink:ink,selected:ink,mark:Color(tint))
        }
    }
    if maximum>0 {
        let h=max(18,contents.h*contents.h/(contents.h+maximum*size))
        gpu.rect(Box(box.right-10,contents.y+(contents.h-h)*position/maximum,5,h),muted,3,0.5)
    }
    gpu.rect(Box(box.x,bar-24,box.w,1),stroke)
    if let armed=r.armed {
        smallButton(Box(box.x+14,bar-14,83,28),"Refresh"){openInsight("trap")}
        smallButton(Box(box.x+106,bar-14,87,28),"Critical"){openInsight("critical")}
        if let peer=r.peer,!peer.isEmpty {
            smallButton(Box(box.x+204,bar-14,115,28),"Block 15 min…"){
                ask("Review temporary block","Block new TCP connections from "+peer+" to this desktop for 15 minutes? Existing sessions and ports 22, 3389 and 5900 stay available. Pacific Admin will confirm.",icon:"assistant",["Block","Cancel"],destroys:true){n,_ in
                    if n==0 {var q=InsightRequest("block");q.host=peer;insight(q){result in postNotice("Nautica AI",result.text ?? "","aiCritical")}}
                }
            }
        }
        smallButton(Box(box.right-208,bar-14,78,28),"Close"){closePage("aibrief")}
        smallButton(Box(box.right-122,bar-14,108,28),armed ? "Stop decoy":"Arm for 1 h",enabled:!insightBusy && !on("aiMuteSecurity"),primary:true){
            if armed {openInsight("disarm")}
            else {
                ask("Arm the LAN honeypot?","Use only on your trusted home network. This listens on TCP 49273 for one hour and records peer addresses. No firewall port is opened.",icon:"assistant",["Arm","Cancel"]){n,_ in
                    if n==0 {openInsight("arm")}
                }
            }
        }
        return
    }
    if pictures>0 {
        let more=Box(box.x+15,bar-14,85,28)
        smallButton(more,"More",menu:.up){
            let save=reportFormats.map{kind in MenuItem("Save as "+kind.uppercased()+"…"){saveReport(r,kind,choose:true)}}
            titlePopup(more,[MenuItem("Copy Text"){pasteboard=text},
                             MenuItem("Larger Text",enabled:zoom<19){zoom+=1;bodyWidth=0},
                             MenuItem("Smaller Text",enabled:zoom>11){zoom-=1;bodyWidth=0},
                             .divider,MenuItem("Export Text",children:save),MenuItem("Library"){openInsight("library")}])
        }
        smallButton(Box(box.right-212,bar-14,77,28),"Cancel"){closePage("aibrief")}
        smallButton(Box(box.right-126,bar-15,110,30),"Use in chat",enabled:!chatWorking,primary:true){useImageReview(r)}
        return
    }
    smallButton(Box(box.x+14,bar-14,60,28),"Library"){openInsight("library")}
    smallButton(Box(box.x+81,bar-14,32,28),"−",enabled:zoom>11){zoom-=1;bodyWidth=0}
    smallButton(Box(box.x+116,bar-14,32,28),"+",enabled:zoom<19){zoom+=1;bodyWidth=0}
    smallButton(Box(box.x+156,bar-14,58,28),"Copy"){pasteboard=text}
    let audit=r.title?.hasPrefix("Security audit · ")==true
    smallButton(Box(box.x+221,bar-14,87,28),audit ? "Explain…":"Use in chat",enabled:!chatWorking){
        if audit {explainAudit(r);return}
        approvedEvidence=r;openPage("assistant");prepareChat()
    }
    let pick=Box(box.right-266,bar-14,79,28)
    smallButton(pick,format.uppercased(),menu:.down){
        titlePopup(pick,reportFormats.map{kind in MenuItem(kind.uppercased(),checked:kind==format){format=kind}}+[.divider,MenuItem("Save As…"){saveReport(r,format,choose:true)}])
    }
    smallButton(Box(box.right-178,bar-14,77,28),"Close"){closePage("aibrief")}
    smallButton(Box(box.right-92,bar-14,76,28),"Save",enabled:!insightBusy,primary:true){saveReport(r,format)}
}
