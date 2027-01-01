import Glibc
import PacificNativeKit

private var mode=0,filter=0,grouping=0,order=0,selected="",slow=false
private var frozenScans=[NetworkStream.Scan](),heldList=LiveConnections(),missing=false
private(set) var heldScan:NetworkStream.Scan?,heldTime:Int?
var consoleVisible:Bool {mode==2}
var heldGraph:Throughput?
var sampleHint:String {
    if missing {return "No socket scan near this point"}
    if let scan=heldScan {return "Socket scan at "+scan.stamp}
    return "Select a point to inspect nearby sockets"
}
private func resumeAnalysis() {
    heldScan=nil;heldTime=nil;heldGraph=nil;frozenScans=[];heldList=LiveConnections();missing=false
}
func forgetAnalysisSelection() {
    if heldScan != nil || missing {resumeAnalysis()}
    if stream.frozen != nil {stream.pause(false)}
}
func resetAnalysis(keepingEvents:Bool) {
    if keepingEvents {stream.breakContinuity()}
    else {stream=NetworkStream()}
    resumeAnalysis()
    clearCheck()
}
func inspectSample(_ time:Int) {
    let scans=heldGraph==nil ? stream.scans:frozenScans
    guard let scan=NetworkStream.nearest(time,in:scans) else {missing=true;dirty();return}
    if heldGraph==nil {heldGraph=throughput;frozenScans=scans}
    heldScan=scan;heldTime=time;missing=false
    heldList.receive(scan.sockets,[])
    selected="";scroll=0;dirty()
}
private func changeMode(_ tab:Int) {
    if mode==2 || tab==2 {clearInput();resumeAnalysis();stream.pause(false);resetConsoleFilter()}
    mode=tab;scroll=0;selected="";dirty()
}
func openAnalysis(_ tab:Int) {
    openPage("networkanalysis")
    clearInput()
    filter=0;grouping=0;order=0;slow=false
    changeMode(tab)
}
func showAppConnections(_ name:String) {
    openAnalysis(1)
    focusField="networkanalysis";query=name
}
func showSlowConnections() {
    openAnalysis(1);resumeAnalysis();slow=true;order = -7
}
func findConnection() {
    focusField="networkanalysis";resultFocus=false;scroll=0;dirty()
}
private func countStrip(_ b:Box,_ totals:[Int]?) {
    card(b,11,tile,stroke)
    let names=["Open sockets","TCP","UDP","Remote IPs","Known apps","Unattributed"]
    for (i,name) in names.enumerated() {
        let x=b.x+i*b.w/6
        if i>0 {gpu.rect(Box(x,b.y+12,1,b.h-24),stroke)}
        gpu.text(name,x+14,b.y+17,12,muted,limit:b.w/6-18)
        gpu.text(totals.map{String($0[i])} ?? "–",x+14,b.y+41,20,i==0 ? networkBlue:ink,face:.semibold)
    }
}
func networkPages(_ b:Box,_ hint:String,_ scope:String,_ count:Int,_ start:Int,_ end:Int,_ limit:Int,_ size:Int) {
    gpu.text(gpu.fitted(hint,b.w-196,12),b.x+2,b.bottom-31,12,ink)
    gpu.text(gpu.fitted(scope,b.w-196,11),b.x+2,b.bottom-11,11,muted)
    rightText(count==0 ? "0 rows":"\(start+1)–\(end) of \(count)",b.right-88,b.bottom-20,104)
    pageButtons(b.child(b.w-60,b.h-33,58,26),back:start>0,forward:end<count){scroll=$0<0 ? max(0,start-size):min(limit,end)}
}
func analysisWindow(_ b:Box) {
    if !compactFrames {gpu.text("Network Analysis",b.cx,b.y+22,14,ink,center:true,face:.semibold)}
    let body=b.child(16,48,b.w-32,b.h-60),w=body.w
    segmentedControl(body.child(0,0,338,28),["Throughput","Connections","Live Console"],mode){changeMode($0)}
    let text=focusField=="networkanalysis" ? query:""
    smallButton(body.child(w-142,0,142,28),"Traffic Monitor…",id:ControlID(windowScope(drawing),"monitor")){settingsPage("traffic")}
    if mode==2 {consolePane(body,text);return}
    let scan=heldScan ?? stream.latest
    let paused=heldScan != nil
    let caption=paused ? "Paused  ·  "+(scan?.stamp ?? ""):"Device-wide  ·  Connected TCP and UDP"
    if w>784 {gpu.text(caption,body.x+352,body.y+14,12,paused ? networkOrange:muted,limit:w-690)}
    if paused {networkAction(body.child(w-330,0,90,28),"Resume"){resumeAnalysis();scroll=0;selected=""}}
    else {smallButton(body.child(w-330,0,90,28),"Pause",enabled:scan != nil){if let now=stream.latest {inspectSample(now.time)}}}
    let export=body.child(w-232,0,82,28)
    smallButton(export,"Export",menu:.down,enabled:scan != nil,primary:!paused,id:ControlID(windowScope(drawing),"network.export")){
        let list=heldScan==nil ? networkSockets:heldList
        exportNetwork(export,sockets:list.matches,stamp:scan?.stamp ?? "")
    }
    let totals=paused ? scan?.totals:socketTotals
    countStrip(body.child(0,39,w,60),totals)
    var y=110
    if mode==0 {
        let h=max(150,min(body.h-268,body.h/2-26))
        bandwidth(body.child(0,y,w,h),primaryLink)
        y+=h+11
    }
    if body.h-y<135 {return}
    let filters=body.child(0,y,w,28)
    searchBox(filters.child(0,0,w-433,28),"networkanalysis","App, PID, address or port")
    segmentedControl(filters.child(w-423,0,158,28),["All","TCP","UDP"],filter){
        filter=$0;scroll=0;selected="";slow=false;dirty()
    }
    segmentedControl(filters.child(w-255,0,255,28),["Sockets","By app","By IP"],grouping){
        grouping=$0;scroll=0;selected="";order=0;dirty()
    }
    if paused {heldList.show(addressSearch(text),filter,grouping,order,slow)}
    else {networkSockets.show(addressSearch(text),filter,grouping,order,slow)}
    let list=paused ? heldList:networkSockets
    let table=body.child(0,y+38,w,body.h-y-89)
    card(table,10,tile,stroke)
    let size=max(1,(table.h-32)/26),grouped=grouping != 0
    let count=grouped ? list.groups.count:list.matches.count
    let limit=max(0,count-size)
    if page=="networkanalysis" {maxScroll=limit;scroll=min(limit,max(0,scroll))}
    let start=min(limit,max(0,scroll)),end=min(count,start+size)
    let columns=grouped ? [0,27,38,46,54,69,84,100]:[0,16,24,30,40,61,68,78,89,100]
    let titles=grouped ? [grouping==1 ? "Application":"Remote IP","Sockets","TCP","UDP",grouping==1 ? "Remote IPs":"App labels","↓ TCP/s","↑ TCP/s"]:
        ["Application","PID","Type","Local port","Remote IP","Port","RTT","Incoming","Outgoing"]
    func row(_ values:[String],_ y:Int,header:Bool=false,new:Bool=false) {
        for (i,value) in values.enumerated() {
            let x=columns[i]*w/100,width=columns[i+1]*w/100-x,column=i+1
            let sorted=header && abs(order)==column
            let label=value+(sorted ? (order<0 ? " ↓":" ↑"):"")
            if header {
                let area=table.child(x,0,width,28)
                if button(area,{
                    let first=(column==1 || !grouped && [3,5].contains(column)) ? column:-column
                    order=order==first ? -first:order == -first ? 0:first;scroll=0;dirty()
                }) {gpu.rect(area,networkBlue,5,0.08)}
            }
            let color=header ? (sorted ? networkBlue:muted):new && i==0 ? networkGreen:ink
            gpu.text(gpu.fitted(label,width-10,12),table.x+x+7,y,12,color,face:header ? .medium:.regular)
        }
    }
    row(titles,table.y+15,header:true)
    gpu.rect(table.child(0,28,w,1),stroke)
    for i in start..<end {
        let line=table.child(4,30+(i-start)*26,w-8,26)
        if grouped {
            let item=list.groups[i]
            let over=button(line){
                grouping=0;order=0;focusField="networkanalysis";resultFocus=false;query=item.name;selected="";scroll=0
            }
            if over {gpu.rect(line,networkBlue,5,0.15)}
            let rx=item.tcp>0 ? scan?.rate(item.received).map(networkSpeed):nil
            let tx=item.tcp>0 ? scan?.rate(item.sent).map(networkSpeed):nil
            row([grouping==2 ? namedAddress(item.name):item.name,String(item.count),String(item.tcp),String(item.count-item.tcp),String(item.peers.count),rx ?? "–",tx ?? "–"],line.cy)
        } else {
            let item=list.matches[i]
            let over=button(line){selected=selected==item.key ? "":item.key}
            let new=scan?.opened.contains(item.key)==true
            if selected==item.key || over {gpu.rect(line,networkBlue,5,selected==item.key ? 0.23:0.1)}
            else if new {gpu.rect(line,networkGreen,5,0.09)}
            row([item.process,item.pid.isEmpty ? "–":item.pid,item.transport,item.local,namedAddress(item.host),item.remote,
                 item.delay.isEmpty ? "–":item.delay+" ms",item.tcp ? capacity(item.received):"–",item.tcp ? capacity(item.sent):"–"],line.cy,new:new)
        }
    }
    if count==0 {
        let empty=totals==nil ? socketStatus:list.all.isEmpty ? "No open connections":"No matching connections"
        gpu.text(gpu.fitted(empty,w-28,13),table.cx,table.cy+14,13,muted,center:true)
    }
    let total=totals?.first ?? 0
    var hint=grouped ? "Select a group to see its sockets.":"TCP bytes since the last scan. Select a socket for its full address."
    if !grouped,!selected.isEmpty {
        if let item=list.matches.first(where:{$0.key==selected}) {hint=item.key}
        else {selected=""}
    }
    let scope=total>list.all.count ? "First \(list.all.count) of \(total) sockets":paused ? caption:"Non-loopback connections  ·  Refreshes about every 2 s"
    networkPages(body,hint,slow ? "RTT ≥ 150 ms  ·  Click here to show all connections":scope,count,start,end,limit,size)
    if slow {button(body.child(0,body.h-21,w-200,21)){slow=false;dirty()}}
}

func exportNetwork(_ box:Box,events:[NetworkStream.Event]?=nil,sockets:[LiveConnections.Socket]=[],stamp:String="") {
    let report=NetworkExport(events:events,sockets:sockets,stamp:stamp),now=time(nil)
    titlePopup(box,[MenuItem("Save HTML Report…"){
        saveDocumentReport("Network Analysis",now,html:true){report.html($0)}
    },MenuItem("Open as Text"){
        guard editors.count<16 else {complain("Close an Editor window before exporting.");return}
        let document=Editor(report.text)
        document.title=report.title+".txt"
        document.restoreSaved("",count:0)
        document.configureDocumentText()
        _=showEditor(document)
    }],trailing:true)
}
