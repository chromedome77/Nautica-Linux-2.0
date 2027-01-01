import PacificNativeKit

private var mode=0,filter=0,grouping=0,selected=""
func openAnalysis(_ tab:Int) {
    mode=tab;filter=0;grouping=0;selected="";resultFocus=false
    openPage("networkanalysis")
}

func findConnection() {
    mode=1;focusField="networkanalysis";resultFocus=false;scroll=0;dirty()
}

private func countStrip(_ b:Box,_ totals:[Int]?) {
    card(b,11,tile,stroke)
    let names=["Open sockets","TCP","UDP","Remote IPs","Known apps","Unattributed"]
    for (i,name) in names.enumerated() {
        let x=b.x+i*b.w/6
        if i>0 {gpu.rect(Box(x,b.y+12,1,b.h-24),stroke)}
        gpu.text(name,x+14,b.y+17,12,muted,limit:b.w/6-18)
        gpu.text(totals.map{String($0[i])} ?? "–",x+14,b.y+41,20,i==0 ? tint:ink,face:.semibold)
    }
}

func analysisWindow(_ b:Box) {
    if !compactFrames {gpu.text("Network Analysis",b.cx,b.y+22,14,ink,center:true,face:.semibold)}
    let body=b.child(16,48,b.w-32,b.h-60),w=body.w
    segmentedControl(body.child(0,0,244,28),["Throughput","Connections"],mode){
        mode=$0;scroll=0;selected="";dirty()
    }
    smallButton(body.child(w-148,0,148,28),"Traffic Monitor…",primary:true,id:ControlID(windowScope(drawing),"monitor")){settingsPage("traffic")}
    let totals=socketTotals
    gpu.text("Device-wide  ·  Connected TCP and UDP",body.x+260,body.y+14,12,muted,limit:w-420)
    countStrip(body.child(0,39,w,60),totals)
    var y=110
    if mode==0 {
        let h=body.h<485 ? max(185,body.h-110):body.h/2-26
        bandwidth(body.child(0,y,w,h),primaryLink)
        y+=h+11
    }
    if body.h-y<145 {return}
    let filters=body.child(0,y,w,28)
    searchBox(filters.child(0,0,w-433,28),"networkanalysis","App, PID, address or port")
    segmentedControl(filters.child(w-423,0,158,28),["All","TCP","UDP"],filter){
        filter=$0;scroll=0;selected="";dirty()
    }
    segmentedControl(filters.child(w-255,0,255,28),["Sockets","By app","By IP"],grouping){
        grouping=$0;scroll=0;selected="";dirty()
    }
    let text=page=="networkanalysis" && focusField==page ? query:""
    networkSockets.show(addressSearch(text),filter,grouping)
    let table=body.child(0,y+38,w,body.h-y-89)
    card(table,10,tile,stroke)
    let size=max(1,(table.h-32)/26),grouped=grouping != 0
    let count=grouped ? networkSockets.groups.count:networkSockets.matches.count
    let limit=max(0,count-size)
    if page=="networkanalysis" {maxScroll=limit;scroll=min(limit,max(0,scroll))}
    let start=page=="networkanalysis" ? scroll:0,end=min(count,start+size)
    let columns=grouped ? [0,39,55,68,81,100]:[0,17,24,31,39,63,71,80,90,100]
    let titles=grouped ? [grouping==1 ? "Application":"Remote IP","Sockets","TCP","UDP",grouping==1 ? "Remote IPs":"App labels"]:
        ["Application","PID","Type","Local","Remote IP","Port","RTT","↓ TCP","↑ TCP"]
    func row(_ values:[String],_ y:Int,header:Bool=false) {
        for (i,value) in values.enumerated() {
            let x=columns[i]*w/100,space=columns[i+1]*w/100-x-12
            gpu.text(gpu.fitted(value,space,12),table.x+x+10,y,12,header ? muted:ink,face:header ? .medium:.regular)
        }
    }
    row(titles,table.y+15,header:true)
    gpu.rect(table.child(0,28,w,1),stroke)
    for i in start..<end {
        let line=table.child(4,30+(i-start)*26,w-8,26)
        if grouped {
            let item=networkSockets.groups[i]
            let over=button(line){
                grouping=0;focusField="networkanalysis";resultFocus=false;query=item.name;selected="";scroll=0
            }
            if over {gpu.rect(line,tint,5,0.15)}
            row([grouping==2 ? namedAddress(item.name):item.name,String(item.count),String(item.tcp),String(item.count-item.tcp),String(item.peers.count)],line.cy)
        } else {
            let item=networkSockets.matches[i]
            let over=button(line){selected=selected==item.key ? "":item.key}
            if selected==item.key || over {gpu.rect(line,tint,5,selected==item.key ? 0.23:0.1)}
            row([item.process,item.pid.isEmpty ? "–":item.pid,item.transport,item.local,namedAddress(item.host),item.remote,
                 item.delay.isEmpty ? "–":item.delay+" ms",item.tcp ? capacity(item.received):"–",item.tcp ? capacity(item.sent):"–"],line.cy)
        }
    }
    if count==0 {
        let empty=totals==nil ? socketStatus:networkSockets.all.isEmpty ? "No open connections":"No matching connections"
        gpu.text(gpu.fitted(empty,w-28,13),table.cx,table.cy+14,13,muted,center:true)
    }
    let total=totals?.first ?? 0
    var hint=grouped ? "Select a group to see its sockets.":"TCP bytes since the last scan. Select a socket for its full address."
    if !grouped,!selected.isEmpty {
        if let item=networkSockets.matches.first(where:{$0.key==selected}) {hint=item.key}
        else {selected=""}
    }
    let scope=total>networkSockets.all.count ? "First \(networkSockets.all.count) of \(total) sockets":"Non-loopback connections  ·  Refreshes about every 2 s"
    gpu.text(gpu.fitted(hint,w-196,12),body.x+2,body.bottom-31,12,ink)
    gpu.text(scope,body.x+2,body.bottom-11,11,muted,limit:w-196)
    rightText(count==0 ? "0 rows":"\(start+1)–\(end) of \(count)",body.right-88,body.bottom-20,104)
    pageButtons(body.child(w-60,body.h-33,58,26),back:start>0,forward:end<count){scroll=$0<0 ? max(0,start-size):min(limit,end)}
}
