import PacificNativeKit

var networkOverview=true
/// What an address is on the networks this computer is on now. Every list of addresses uses it.
func networkRole(_ ip:String)->String? {
    let links=network?.services ?? []
    if links.contains(where:{$0["gateway4"]==ip || $0["gateway6"]==ip}) {return "Gateway"}
    return links.contains{link in ["given4","given6"].contains{link[$0].split(separator:",").contains{$0.drop{$0==" "}==ip}}} ? "DNS server":nil
}
func namedAddress(_ ip:String)->String {networkRole(ip).map{$0+"  "+ip} ?? ip}
/// Typing “gateway” finds its address.
func addressSearch(_ text:String)->String {
    guard ["gateway","router"].contains(text.lowercased()),let link=primaryLink else {return text}
    return link[link["gateway4"].isEmpty ? "gateway6":"gateway4"]
}
var primaryLink:NetworkService? {
    let links=network?.services.filter{$0.connected && !$0.tunnel} ?? []
    return links.first{$0["defaultRoute"]=="1"} ?? links.first{!$0["gateway4"].isEmpty || !$0["gateway6"].isEmpty} ?? links.first
}
var throughput=Throughput()
var stream=NetworkStream()
var analysisVisible:Bool {stack.contains("networkanalysis")}
func watchThroughput(_ device:String) {
    if let request=throughput.watch(device),!sendRecord("throughput",request) {
        throughput.reset(failed:true)
    }
}
func receiveThroughput() {
    if throughput.receive(readRows("/run/throughput/status")) {dirty()}
}
var networkSockets=LiveConnections()
private var holders=[(String,Int)](),metrics=[Int](),source="Reading local activity…"
var socketTotals:[Int]? {
    let c=networkSockets.counts
    guard metrics.count==5,c.count==4,!source.contains("Sockets unavailable") else {return nil}
    return [metrics[1],c[0],c[1],metrics[2],c[2],c[3]]
}
var socketStatus:String {source}
func resetDashboard(_ text:String="Reading local activity…") {
    holders=[];metrics=[];source=text;networkSockets=LiveConnections()
    resetAnalysis(keepingEvents:analysisVisible)
}
func receiveDashboard(_ rows:[[String]]) {
    guard rows.first?.count==8,rows[0][1]==(primaryLink?["device"] ?? "") else {return}
    source=rows[0][2]
    networkSockets.receive(rows)
    metrics=rows[0].dropFirst(3).compactMap{Int($0)}
    if rows.contains(where:{$0.first=="scan"}) {
        let last=stream.latest?.time ?? 0
        let peak=throughput.samples.reversed().prefix{$0.time>last}.reduce(0){max($0,$1.down,$1.up)}
        let link=primaryLink.map{$0.name+"  ·  "+$0.kind} ?? "No active interface"
        stream.ingest(rows,networkSockets.all,totals:socketTotals,delay:metrics.first ?? -1,status:source,link:link,peak:peak)
        receiveCheck(rows)
    }
    holders=rows.dropFirst().filter{$0.count==3 && $0[0]=="app"}.map{($0[1],Int($0[2]) ?? 0)}
}
func networkToolbar(_ b:Box) {
    segmentedControl(b.child(0,0,min(244,b.w-242),28),["Overview","Network Services"],networkOverview ? 0:1){
        networkOverview=$0==0;scroll=0;dirty()
    }
    smallButton(b.child(b.w-226,0,86,28),"Firewall"){settingsPage("firewall")}
    smallButton(b.child(b.w-132,0,132,28),"Traffic Monitor",primary:true,id:ControlID(windowScope(drawing),"network.monitor")){settingsPage("traffic")}
}
private func expand(_ r:Box,_ key:String,_ title:String,_ tab:Int) {
    let hit=r.child(r.w-43,6,32,30)
    if windowTool(hit,"network."+key,title,{openAnalysis(tab)}) {gpu.rect(hit,tint,7,0.1)}
    symbol("player-expand",hit.cx,hit.cy,17,networkBlue)
}
private var down:Int {dark ? 0x57acff:0x0873df}
private var up:Int {dark ? 0x54d9ba:0x00846c}
private func trace(_ rates:ArraySlice<Throughput.Sample>,_ series:Int,_ peak:Int,_ plot:Box) {
    guard plot.w>0,plot.h>3,let first=rates.first,let last=rates.last,first.time<last.time else {return}
    let color=series==0 ? down:up
    let sx=Double(plot.w)/Double(last.time-first.time),sy=Double(plot.h-3)/Double(peak)
    func x(_ i:Int)->Double {Double(plot.x)+Double(rates[i].time-first.time)*sx}
    func y(_ i:Int)->Double {Double(plot.bottom)-Double(rates[i][series])*sy}
    func slope(_ i:Int)->Double {
        guard i>=rates.startIndex,i+1<rates.endIndex else {return 0}
        return (y(i+1)-y(i))/(x(i+1)-x(i))
    }
    var start=plot.x,top=plot.bottom
    for i in rates.startIndex..<(rates.endIndex-1) {
        let a=x(i),width=x(i+1)-a
        let curve=RateCurve(y(i),y(i+1),previous:slope(i-1)*width,next:slope(i+1)*width)
        // Adjacent columns of the same height share a single fill rectangle.
        let from=Int(a.rounded()),to=Int(x(i+1).rounded())
        for px in from..<to {
            let edge=Int(curve.value((Double(px)+0.5-a)/width).rounded())
            if edge != top {
                if px>start && top<plot.bottom {gpu.rect(Box(start,top,px-start,plot.bottom-top),color,0,0.10)}
                start=px;top=edge
            }
        }
        let steps=curve.segments(width)
        var px=a,py=curve.left
        for step in 1...steps {
            let t=Double(step)/Double(steps),xx=a+t*width,yy=curve.value(t)
            gpu.stroke(px,py,xx,yy,2,color)
            px=xx;py=yy
        }
    }
    if start<plot.right && top<plot.bottom {gpu.rect(Box(start,top,plot.right-start,plot.bottom-top),color,0,0.10)}
    gpu.dot(Double(plot.right),y(rates.endIndex-1),3,color)
}
func bandwidth(_ r:Box,_ link:NetworkService?,expandable:Bool=false) {
    card(r,12,tile,stroke)
    let device=link?["device"] ?? ""
    gpu.text("Throughput",r.x+15,r.y+21,14,ink,face:.semibold)
    if expandable {
        button(r.child(0,36,r.w,r.h-36)){openAnalysis(0)}
        expand(r,"graph","Expand throughput",0)
    }
    let graph=expandable ? throughput:heldGraph ?? throughput
    let rates=graph.visible
    let plot=expandable ? r.child(95,92,r.w-113,r.h-119):r.child(15,94,r.w-30,r.h-119)
    if !expandable {rightText(device.isEmpty ? "No active interface":device,r.right-145,r.y+21,r.w-270)}
    segmentedControl(r.child(r.w-(expandable ? 167:133),8,118,26),["15 s","2 min"],graph.longRange ? 1:0){throughput.longRange=$0==1;heldGraph?.longRange=$0==1;dirty()}
    let hover=expandable && drawing==page && overlay.isEmpty && plot.intersection(gpu.clip).has(pointerX,pointerY)
    let sample=hover ? graph.nearest(pointerX-plot.x,width:plot.w):nil
    let reading=sample ?? (expandable ? nil:heldTime).flatMap{time in rates.min{abs($0.time-time)<abs($1.time-time)}} ?? rates.last
    for (i,label) in ["↓  Download","↑  Upload"].enumerated() {
        let x=r.x+15+i*(r.w-32)/3
        gpu.text(label,x,r.y+49,12,i==0 ? down:up,face:.medium)
        gpu.text(reading.map{networkSpeed($0[i])} ?? "–",x,r.y+71,19,expandable ? (i==0 ? networkBlue:networkGreen):ink,face:.semibold)
    }
    let x=r.x+15+2*(r.w-32)/3
    let purple=dark ? 0xc2a1ff:0x7541ba
    gpu.text("Median TCP delay",x,r.y+49,12,expandable ? purple:muted)
    let delay=expandable ? metrics.first:heldScan?.delay ?? metrics.first
    gpu.text(delay.flatMap{$0<0 ? nil:"\($0) ms"} ?? "–",x,r.y+71,19,expandable ? purple:ink,face:.semibold)
    let steps=expandable ? 2:3
    for i in 0...steps {gpu.rect(plot.child(0,i*plot.h/steps,plot.w,1),ink,0,0.10)}
    let peak=rates.reduce(0){max($0,$1.down,$1.up)}
    var age="Live"
    if let first=rates.first,let last=rates.last,first.time<last.time {
        for series in 0...1 {trace(rates,series,max(1,peak),plot)}
        let span=last.time-first.time
        if expandable {
            for i in 0...2 {
                let label=i==2 ? "0":networkSpeed(peak/(i+1))
                trailing(label,plot.x-10,plot.y+i*plot.h/2,70,11,muted)
            }
            if let sample {
                let cursor=plot.x+(sample.time-first.time)*plot.w/span
                gpu.rect(Box(cursor,plot.y,1,plot.h),ink,0,0.55)
                for i in 0...1 {
                    let y=plot.bottom-Int(Double(sample[i])*Double(plot.h-3)/Double(max(1,peak)))
                    gpu.dot(Double(cursor),Double(y),4,i==0 ? down:up)
                }
                gpu.text(ActivityFormat.one(Double(last.time-sample.time)/1000)+" s ago",plot.cx,r.bottom-12,11,ink,center:true)
            }
        } else {
            let from=first.time
            let over=button(plot){inspectSample(from+max(0,min(plot.w,pointerX-plot.x))*span/max(1,plot.w))}
            if let at=heldTime,at>=first.time,at<=last.time {
                gpu.rect(plot.child((at-first.time)*plot.w/span,0,2,plot.h),ink,1,0.7)
            } else if over {gpu.rect(Box(pointerX,plot.y,1,plot.h),ink,0,0.5)}
            gpu.text(sampleHint,plot.cx,r.bottom-12,11,muted,center:true,limit:plot.w-280)
        }
        age=span<10000 ? ActivityFormat.one(Double(span)/1000)+" s ago":"\(Int((Double(span)/1000).rounded())) seconds ago"
    } else {
        let waiting=throughput.unavailable ? "Interface counters unavailable":"Collecting interface samples…"
        gpu.text(device.isEmpty ? "Waiting for a network connection":waiting,plot.cx,plot.cy,12,muted,center:true)
    }
    gpu.text(age,plot.x,r.bottom-12,11,muted)
    if expandable {trailing("Now",plot.right,r.bottom-12,70,11,muted)}
    else {rightText(rates.isEmpty ? "":"Peak  "+networkSpeed(peak),plot.right,r.bottom-12,170)}
}
private var copied=(index: -1,value:"",until:0.0),byRate=false
private func connectionCard(_ head:Box,_ link:NetworkService?) {
    let signal=link.flatMap{network?.signal($0)?.strength}
    card(head,12,tile,stroke)
    if let item=link {windowTool(head,"network.details","Connection details",enabled:!networkBusy){details(item)}}
    networkBadge(link?.icon ?? "wired",head.x+36,head.cy,size:40)
    let name=link?.name ?? (network==nil ? "Reading network…":"Disconnected")
    gpu.text(gpu.fitted(name,head.w/2-78,15,face:.semibold),head.x+68,head.cy-11,15,ink,face:.semibold)
    let quality=signal.map{"  ·  \($0)% signal"} ?? ""
    let status=link.map{$0.kind+quality} ?? (networkFault.isEmpty ? "No active link":networkFault)
    gpu.rect(head.child(68,head.h/2+8,8,8),link==nil ? 0xf39929:0x27be76,4)
    gpu.text(gpu.fitted(status,head.w/2-92,12),head.x+82,head.cy+12,12,muted)
    for (i,label) in ["Local address","Gateway"].enumerated() {
        let col=head.x+head.w/2+i*head.w/4
        let prefix=i==0 ? "active":"gateway"
        let raw=link.map{$0[prefix+"4"].isEmpty ? $0[prefix+"6"]:$0[prefix+"4"]} ?? ""
        let value=raw.split(separator:"/").first.map(String.init) ?? ""
        let box=Box(col-7,head.cy-26,head.w/4-9,52)
        let hover=windowTool(box,"network.copy."+prefix,"Copy "+label.lowercased(),enabled:!value.isEmpty){
            pasteboard=value;copied=(i,value,frame_time()+1.6);networkWake(1.61);dirty()
        }
        if hover {gpu.rect(box,networkBlue,7,0.065)}
        let done=copied.index==i && copied.value==value && copied.until>frame_time()
        gpu.text(done ? "Copied":label,col,head.cy-11,12,done ? networkGreen:muted)
        gpu.text(gpu.fittedMiddle(value.isEmpty ? "–":value,box.w-12,13),col,head.cy+12,13,hover ? networkBlue:ink,face:.medium)
    }
}
private func connectionsCard(_ r:Box,_ sockets:Bool) {
    card(r,12,tile,stroke)
    gpu.text("Open connections",r.x+16,r.y+21,14,ink,face:.semibold)
    if sockets {
        let x=r.x+24+gpu.measure("Open connections",14,face:.semibold)
        gpu.text(String(metrics[1]),x,r.y+21,14,networkBlue,face:.semibold)
    }
    expand(r,"sockets","Expand open connections",1)
    segmentedControl(r.child(14,40,r.w-28,25),["Connections","TCP bandwidth"],byRate ? 1:0){byRate=$0==1;dirty()}
    let scan=stream.latest
    let entries=byRate ? (scan?.apps ?? []).map{($0.name,$0.volume)}:holders
    if entries.isEmpty {
        gpu.text(!sockets ? "No socket data":byRate ? "No TCP connections":"No open connections",r.cx,r.y+119,12,muted,center:true)
    }
    for (i,entry) in entries.prefix(4).enumerated() {
        let row=r.child(8,71+i*25,r.w-16,25)
        if windowTool(row,"network.app."+String(i),"Show connections for "+entry.0,{showAppConnections(entry.0)}) {gpu.rect(row,networkBlue,6,0.07)}
        let icon=apps.first{$0.name.lowercased()==entry.0.lowercased() || $0.id==entry.0}
        if let icon {gpu.icon(icon.icon,row.x+16,row.cy,16)}
        else {
            let mark=LetterSet.deep.processMark(entry.0,name:entry.0)
            gpu.rect(Box(row.x+8,row.cy-8,16,16),mark.bg ?? networkBlue,4)
            gpu.text(mark.text,row.x+16,row.cy,10,mark.fg,center:true,face:.semibold)
        }
        let barX=row.x+row.w/2-6
        gpu.text(gpu.fitted(entry.0,barX-row.x-38,12),row.x+30,row.cy,12,ink)
        let length=max(12,row.right-barX-(byRate ? 95:45))
        let n=Int(Double(length)*Double(entry.1)/Double(max(1,entries.first?.1 ?? 1)))
        gpu.rect(Box(barX,row.cy-3,length,6),ink,3,0.09)
        if entry.1>0 {gpu.rect(Box(barX,row.cy-3,min(length,max(3,n)),6),down,3)}
        let amount=byRate ? scan?.rate(entry.1).map(networkSpeed) ?? "–":String(entry.1)
        trailing(amount,row.right-8,row.cy,byRate ? 80:33,12,ink)
    }
}
private func activityCard(_ r:Box,_ sockets:Bool,_ logs:Bool) {
    card(r,12,tile,stroke)
    gpu.text("Device activity",r.x+16,r.y+21,14,ink,face:.semibold)
    expand(r,"activity","Open live console",2)
    let c=networkSockets.counts
    let types=sockets && c.count==4 ? "\(c[0]) TCP   ·   \(c[1]) UDP   ·   \(c[2]) known "+(c[2]==1 ? "app":"apps"):"No socket data"
    gpu.text(gpu.fitted(types,r.w-32,12),r.x+16,r.y+52,12,muted)
    let values:[Int?]=[sockets ? metrics[2]:nil,sockets ? stream.latest?.slow:nil,logs ? metrics[3]:nil,logs ? metrics[4]:nil]
    for (i,name) in ["Remote IPs","Slow TCP  ·  ≥150 ms","Blocked  ·  5 min","Failed logins  ·  5 min"].enumerated() {
        let row=r.child(8,71+i*25,r.w-16,25)
        let active=(values[i] ?? 0)>0
        let color=values[i]==nil ? muted:i==0 ? networkBlue:active ? (i==3 ? networkRed:networkOrange):networkGreen
        if windowTool(row,"network.activity."+String(i),"Inspect "+name,{
            if i==1 {showSlowConnections()} else if i==0 {openAnalysis(1)} else {openAnalysis(2)}
        }) {gpu.rect(row,networkBlue,6,0.07)}
        gpu.rect(Box(row.x+8,row.cy-3,6,6),color,3)
        gpu.text(name,row.x+22,row.cy,12,ink)
        trailing(values[i].map(String.init) ?? "–",row.right-8,row.cy,54,12,active && i>0 ? color:ink)
    }
}
func dashboardPane(_ b:Box) {
    let width=b.w,left=(width-12)/2,link=primaryLink
    let h=max(analysisVisible ? 575:548,b.h),extra=h-b.h
    maxScroll=(extra+23)/24
    let root=b.offset(0,-min(extra,max(0,scroll*24)))
    let sockets=metrics.count==5 && !source.contains("Sockets unavailable")
    let logs=metrics.count==5 && !source.contains("Logs unavailable") && !source.contains("Kernel logs unavailable")
    if extra>0 {scrollIndicator(b,min(extra,max(0,scroll*24)),extra){scroll=($0+23)/24;dirty()}}
    gpu.clipped(b) {
        connectionCard(root.child(0,0,width,74),link)
        if analysisVisible {
            healthPane(root.child(0,86,width,h-118),link,metrics,logs)
            let footer=source+(logs ? "  ·  Login failures (5 min)  "+String(metrics[4]):"")
            gpu.text(gpu.fitted(footer,width-8,11),root.x+4,root.y+h-17,11,muted)
            return
        }
        bandwidth(root.child(0,86,width,h-378),link,expandable:true)
        connectionsCard(root.child(0,h-280,left,180),sockets)
        activityCard(root.child(left+12,h-280,width-left-12,180),sockets,logs)
        let warning=source.contains("unavailable") || source.contains("offline") ? source:""
        healthStrip(root.child(0,h-88,width,72),link,warning)
    }
}
