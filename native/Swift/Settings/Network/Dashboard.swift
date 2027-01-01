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
    segmentedControl(b.child(0,0,min(244,b.w-242),28),["Overview","Connections"],networkOverview ? 0:1){
        networkOverview=$0==0;scroll=0;dirty()
    }
    smallButton(b.child(b.w-226,0,86,28),"Firewall"){settingsPage("firewall")}
    if analysisVisible && networkOverview {
        networkAction(b.child(b.w-132,0,132,28),consoleVisible ? "Throughput ↗":"Live Console ↗"){openAnalysis(consoleVisible ? 0:2)}
    } else {smallButton(b.child(b.w-132,0,132,28),"Traffic Monitor",primary:true){settingsPage("traffic")}}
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
        let action={openAnalysis(0)}
        let over=button(r.child(0,36,r.w,r.h-36),action)
        let expand=r.child(107,7,88,27)
        if controlButton(expand,ControlID(windowScope(drawing),"network.graph"),.button,"Expand throughput",action) || over {
            gpu.rect(expand,tint,6,0.12)
        }
        gpu.text("Expand  ↗",expand.cx,expand.cy,12,down,center:true,face:.medium)
    }
    let graph=expandable ? throughput:heldGraph ?? throughput
    let rates=graph.visible
    rightText(device.isEmpty ? "No active interface":device,r.right-145,r.y+21,r.w-270)
    segmentedControl(r.child(r.w-133,8,118,26),["15 s","2 min"],graph.longRange ? 1:0){throughput.longRange=$0==1;heldGraph?.longRange=$0==1;dirty()}
    let reading=(expandable ? nil:heldTime).flatMap{time in rates.min{abs($0.time-time)<abs($1.time-time)}} ?? rates.last
    for (i,label) in ["↓  Download","↑  Upload"].enumerated() {
        let x=r.x+15+i*(r.w-32)/3
        gpu.text(label,x,r.y+49,12,i==0 ? down:up,face:.medium)
        gpu.text(reading.map{networkSpeed($0[i])} ?? "–",x,r.y+71,19,ink,face:.semibold)
    }
    let x=r.x+15+2*(r.w-32)/3
    gpu.text("Median TCP delay",x,r.y+49,12,muted)
    let delay=expandable ? metrics.first:heldScan?.delay ?? metrics.first
    gpu.text(delay.flatMap{$0<0 ? nil:"\($0) ms"} ?? "–",x,r.y+71,19,ink,face:.semibold)
    let plot=r.child(15,94,r.w-30,r.h-119)
    for i in 0...3 {gpu.rect(plot.child(0,i*plot.h/3,plot.w,1),ink,0,0.10)}
    let peak=rates.reduce(0){max($0,$1.down,$1.up)}
    var age="Live"
    if let first=rates.first,let last=rates.last,first.time<last.time {
        for series in 0...1 {trace(rates,series,max(1,peak),plot)}
        let span=last.time-first.time
        if !expandable {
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
    rightText(rates.isEmpty ? "":"Peak  "+networkSpeed(peak),plot.right,r.bottom-12,170)
}
func dashboardPane(_ b:Box) {
    let link=primaryLink,signal=link.flatMap{network?.signal($0)?.strength}
    let width=b.w,left=(width-12)/2
    let h=max(analysisVisible ? 574:508,b.h),extra=h-b.h
    maxScroll=(extra+23)/24
    let root=b.offset(0,-min(extra,max(0,scroll*24)))
    let sockets=metrics.count==5 && !source.contains("Sockets unavailable")
    let logs=metrics.count==5 && !source.contains("Logs unavailable") && !source.contains("Kernel logs unavailable")
    if analysisVisible && extra>0 {scrollIndicator(b,min(extra,max(0,scroll*24)),extra){scroll=($0+23)/24;dirty()}}
    gpu.clipped(b) {
        let head=root.child(0,0,width,80)
        card(head,12,tile,stroke)
        networkBadge(link?.icon ?? "wired",head.x+28,head.y+28)
        let name=link?.name ?? (network==nil ? "Reading network…":"Disconnected")
        gpu.text(gpu.fitted(name,width/2-53,15),head.x+50,head.y+26,15,ink,face:.semibold)
        let quality=signal.map{"  ·  \($0)% signal"} ?? ""
        let status=link.map{$0.kind+quality} ?? (networkFault.isEmpty ? "No active link":networkFault)
        gpu.rect(head.child(17,52,8,8),link==nil ? 0xf39929:0x27be76,4)
        gpu.text(gpu.fitted(status,width/2-39,12),head.x+32,head.y+56,12,muted)
        for (i,label) in ["Local address","Gateway"].enumerated() {
            let col=head.x+width/2+i*width/4
            let value=link.map{n in
                let prefix=i==0 ? "active":"gateway"
                return n[prefix+"4"].isEmpty ? n[prefix+"6"]:n[prefix+"4"]
            } ?? ""
            gpu.text(label,col,head.y+26,12,muted)
            gpu.text(gpu.fitted(value.split(separator:"/").first.map(String.init) ?? "–",width/4-12,13),col,head.y+55,13,ink,face:.medium)
        }
        if let item=link {button(head){if !networkBusy {details(item)}}}
        if analysisVisible {
            healthPane(root.child(0,91,width,h-128),link,metrics,logs)
            let footer=source+(logs ? "  ·  Login failures (5 min)  "+String(metrics[4]):"")
            gpu.text(gpu.fitted(footer,width-152,11),root.x+4,root.y+h-16,11,muted)
            smallButton(root.child(width-132,h-29,132,27),"UniFi Network…"){setupRouter()}
            return
        }
        bandwidth(root.child(0,91,width,h-303),link,expandable:true)
        let apps=root.child(0,h-201,left,164),health=root.child(left+12,h-201,width-left-12,164)
        for (r,title) in [(apps,"Open connections"),(health,"Device activity")] {
            card(r,12,tile,stroke)
            gpu.text(title,r.x+14,r.y+22,14,ink,face:.semibold)
        }
        let over=controlButton(apps,ControlID(windowScope(drawing),"network.sockets"),.button,"Expand open connections"){openAnalysis(1)}
        if over {gpu.rect(apps,tint,12,0.06)}
        rightText((sockets ? String(metrics[1])+"  ":"")+"↗",apps.right-13,apps.y+22,apps.w-155,down)
        if sockets,networkSockets.counts.count==4 {
            let counts=networkSockets.counts
            gpu.text("\(counts[0]) TCP   ·   \(counts[1]) UDP   ·   \(counts[2]) "+(counts[2]==1 ? "known app":"known apps"),apps.x+14,apps.y+45,11,muted,limit:apps.w-26)
        }
        if holders.isEmpty {gpu.text(sockets ? "No open connections":"No socket data",apps.cx,apps.cy,12,muted,center:true)}
        for (i,entry) in holders.prefix(4).enumerated() {
            let y=apps.y+70+i*24
            gpu.text(gpu.fitted(entry.0,apps.w/2-13,12),apps.x+14,y,12,ink)
            let length=apps.w/2-52
            let n=length*entry.1/max(1,holders.first?.1 ?? 1)
            gpu.rect(Box(apps.cx,y-3,length,6),ink,3,0.09)
            gpu.rect(Box(apps.cx,y-3,max(3,n),6),down,3)
            rightText(String(entry.1),apps.right-13,y,37)
        }
        let names=["Sockets now","Remote IPs now","Blocked · 5 min","Login failures · 5 min"]
        for (i,label) in names.enumerated() {
            let y=health.y+53+i*29
            gpu.text(label,health.x+14,y,12,muted)
            let value=(i<2 ? sockets:logs) ? String(metrics[i+1]):"–"
            rightText(value,health.right-14,y,68)
        }
        gpu.text(gpu.fitted(source,width-152,11),root.x+4,root.y+h-16,11,muted)
        smallButton(root.child(width-132,h-29,132,27),"UniFi Network…"){setupRouter()}
    }
}
