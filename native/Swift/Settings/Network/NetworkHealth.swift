import PacificNativeKit

private var checkID=0,waiting=false,tested="",checkValues=[String]()
private var checkStarted=0.0
func clearCheck() {waiting=false;tested="";checkValues=[]}
func receiveCheck(_ rows:[[String]]) {
    guard waiting,let result=rows.first(where:{$0.first=="check"}),result.count==6,result[1]==String(checkID) else {return}
    waiting=false
    tested=stream.latest?.stamp ?? ""
    checkValues=result.dropFirst(2).map{$0.isEmpty ? "No result":$0}
    let detail=zip(["Gateway","Jitter","Loss","Resolver"],checkValues).map{$0+" "+$1}.joined(separator:"  ·  ")
    stream.add(.init(stamp:tested,kind:.test,title:"Link check",detail:detail))
}
private func testLink(_ device:String) {
    clearCheck()
    checkID+=1
    checkStarted=frame_time()
    waiting=sendRecord("traffic","check\t\(device)\t\(checkID)")
    if !waiting {tested="Unavailable"}
}

func networkAction(_ b:Box,_ title:String,_ action:@escaping ()->Void) {
    let over=controlButton(b,ControlID(windowScope(drawing),"network."+title),.button,title,action)
    gpu.rect(b,over ? 0x005ac1:0x006cde,6)
    gpu.text(title,b.cx,b.cy,13,0xffffff,center:true,face:.medium)
}
var networkBlue:Int {dark ? 0x73baff:0x005aba}
var networkGreen:Int {dark ? 0x5edb9e:0x047444}
var networkOrange:Int {dark ? 0xffbf68:0x964600}
var networkRed:Int {dark ? 0xff8884:0xbe302b}
private func healthRows(_ b:Box,_ title:String,_ rows:[(String,String)],_ action:@escaping ()->Void) {
    let over=button(b,action)
    card(b,12,tile,stroke)
    if over {gpu.rect(b,networkBlue,12,0.06)}
    gpu.text(title,b.x+14,b.y+20,14,ink,face:.semibold)
    symbol("forward",b.right-17,b.y+20,13,networkBlue)
    for (index,row) in rows.enumerated() {
        let y=b.y+48+index*23
        gpu.text(row.0,b.x+14,y,12,muted)
        trailing(row.1.isEmpty ? "–":row.1,b.right-14,y,b.w-36-gpu.measure(row.0,12),12,ink)
    }
}
func healthPane(_ b:Box,_ link:NetworkService?,_ metrics:[Int],_ logs:Bool) {
    let left=(b.w-12)/2,device=link?["device"] ?? ""
    let wifi=link?.wireless==true
    let detail=wifi ? [("Band",link?["band"] ?? ""),("Channel",link?["channel"] ?? "")]:
        [("Interface",device),("MTU",link?["mtu"] ?? "")]
    healthRows(b.child(0,0,left,130),"Link quality",detail+[("Link speed",link?.linkSpeed ?? ""),("Security",link?["security"] ?? "")]){
        if let link,!networkBusy {details(link)}
    }
    let vpn=network?.services.first{$0.tunnel && $0.connected}?.name ?? (network==nil ? "–":"Off")
    healthRows(b.child(left+12,0,b.w-left-12,130),"Protection",
               [("Firewall",networkFirewall),("DNS",networkDNS),("VPN",vpn),("Blocked · 5 min",logs ? String(metrics[3]):"–")]){
        settingsPage("vpn")
    }
    let r=b.child(0,140,b.w,121)
    card(r,12,tile,stroke)
    if waiting && frame_time()-checkStarted>18 {waiting=false;tested="Timed out"}
    gpu.text("Responsiveness",r.x+14,r.y+21,14,ink,face:.semibold)
    gpu.text(waiting ? "Testing…":tested.isEmpty ? "":tested,r.x+154,r.y+21,12,muted,limit:r.w-286)
    smallButton(r.child(r.w-113,8,100,26),waiting ? "Testing…":"Test Link",enabled:!waiting && !device.isEmpty){testLink(device)}
    let internet=stream.latest?.internet ?? -1
    let delay=internet<0 ? "–":"\(internet) ms"
    let values=[delay]+(checkValues.isEmpty ? Array(repeating:"–",count:4):checkValues)
    for (i,name) in ["Internet TCP","Gateway","Jitter","Ping loss","DNS lookup"].enumerated() {
        let w=(r.w-20)/5,x=r.x+13+w*i
        gpu.text(name,x,r.y+53,11,muted)
        let alert=i==0 && internet>=150 || i==3 && !["–","0%"].contains(values[i])
        gpu.text(gpu.fitted(values[i],w-4,14),x,r.y+76,14,alert ? networkOrange:values[i]=="–" ? muted:ink,face:.semibold)
    }
    let slow=stream.latest?.slow ?? 0
    let explanation=slow>0 ? "\(slow) slow TCP (≥150 ms) ↗  ·  Test pings gateway + looks up example.org":"Test Link sends 4 gateway pings and looks up example.org."
    gpu.text(explanation,r.x+14,r.y+103,11,slow>0 ? networkOrange:muted,limit:b.w-28)
    if slow>0 {button(r.child(0,88,r.w,33)){showSlowConnections()}}
    let appRows=min(4,max(1,(b.h-417)/25))
    let apps=b.child(0,271,b.w,46+appRows*25)
    card(apps,12,tile,stroke)
    gpu.text("TCP by app",apps.x+14,apps.y+21,14,ink,face:.semibold)
    let scan=heldScan ?? stream.latest
    let sample=heldScan==nil ? "Live":"At "+(scan?.stamp ?? "")
    gpu.text(sample,apps.x+112,apps.y+21,12,heldScan==nil ? networkGreen:networkOrange)
    trailing("↓ Download",apps.right-120,apps.y+21,88,12,networkBlue)
    trailing("↑ Upload",apps.right-14,apps.y+21,91,12,networkGreen)
    let list=scan?.apps ?? []
    if list.isEmpty {gpu.text(scan?.totals==nil ? socketStatus:"No TCP connections",apps.cx,apps.cy+12,12,muted,center:true,limit:apps.w-28)}
    for (i,entry) in list.prefix(appRows).enumerated() {
        let line=apps.child(5,38+25*i,apps.w-10,25)
        if button(line,{showAppConnections(entry.name)}) {gpu.rect(line,networkBlue,5,0.13)}
        gpu.text(gpu.fitted(entry.name,apps.w/3-19,12),apps.x+14,line.cy,12,ink,face:.medium)
        let bar=Box(apps.x+apps.w/3,line.cy-3,apps.w*2/3-222,6)
        if bar.w>0 {
            let maxBytes=Double(max(1,list[0].volume))
            gpu.rect(bar,ink,3,0.09)
            let down=Int(Double(bar.w)*Double(entry.received)/maxBytes)
            let up=Int(Double(bar.w)*Double(entry.sent)/maxBytes)
            if down>0 {gpu.rect(bar.child(0,0,down,6),networkBlue,3)}
            if up>0 {gpu.rect(bar.child(down,0,up,6),networkGreen,3)}
        }
        trailing(scan?.rate(entry.received).map(networkSpeed) ?? "–",apps.right-120,line.cy,94,12,ink)
        trailing(scan?.rate(entry.sent).map(networkSpeed) ?? "–",apps.right-14,line.cy,94,12,ink)
    }
    let offset=281+apps.h
    let events=b.child(0,offset,b.w,b.h-offset)
    card(events,12,tile,stroke)
    if consoleVisible {
        gpu.text("Device activity",events.x+14,events.y+21,14,ink,face:.semibold)
        trailing("Open connections ↗",events.right-14,events.y+21,152,12,networkBlue)
        button(events){openAnalysis(1)}
        let labels=["Open sockets","Remote IPs","Failed logins · 5 min"]
        for (i,title) in labels.enumerated() {
            let x=events.x+14+i*(events.w-16)/3
            let value=i==2 ? (logs ? String(metrics[4]):"–"):socketTotals.map{String($0[i==0 ? 0:3])} ?? "–"
            gpu.text(title,x,events.y+48,12,muted)
            gpu.text(value,x,events.y+72,18,ink,face:.semibold)
        }
        if events.h>118 {
            for (i,item) in (scan?.apps ?? []).prefix(max(0,(events.h-98)/25)).enumerated() {
                let line=events.child(5,91+25*i,events.w-10,25)
                if button(line,{showAppConnections(item.name)}) {gpu.rect(line,networkBlue,5,0.09)}
                gpu.text(item.name,line.x+9,line.cy,12,ink,limit:line.w-221)
                let sockets=item.count==1 ? "1 socket":"\(item.count) sockets"
                let peers=item.peers.count==1 ? "1 remote IP":"\(item.peers.count) remote IPs"
                trailing(sockets+"  ·  "+peers,line.right-10,line.cy,206,12,muted)
            }
        }
        return
    }
    gpu.text("Recent activity",events.x+14,events.y+21,14,ink,face:.semibold)
    trailing("Open console ↗",events.right-14,events.y+21,124,12,networkBlue)
    button(events){openAnalysis(2)}
    if stream.events.isEmpty {gpu.text("Waiting for activity…",events.cx,events.cy+14,12,muted,center:true)}
    for (i,event) in stream.events.prefix(max(0,(events.h-38)/26)).enumerated() {
        let y=events.y+51+26*i
        gpu.text(event.stamp,events.x+14,y,11,muted)
        gpu.text(event.kind.rawValue,events.x+84,y,12,event.kind.color,face:.semibold)
        let text=event.title+"  ·  "+event.detail
        gpu.text(gpu.fitted(text,events.w-177,12),events.x+163,y,12,ink)
    }
}

func healthStrip(_ b:Box,_ link:NetworkService?,_ warning:String) {
    let device=link?["device"] ?? ""
    if waiting && frame_time()-checkStarted>18 {waiting=false;tested="Timed out"}
    card(b,12,tile,stroke)
    gpu.text("Network health",b.x+16,b.cy-11,14,ink,face:.semibold)
    let state=waiting ? "Checking…":tested
    let info=[state,warning].filter{!$0.isEmpty}.joined(separator:"  ·  ")
    gpu.text(gpu.fitted(info,b.w-276,11),b.x+145,b.cy-11,11,muted)
    let note=checkValues.isEmpty ? "Pings the gateway 4 times and looks up example.org.":zip(["Gateway","Jitter","Loss","DNS"],checkValues).map{$0+" "+$1}.joined(separator:"  ·  ")
    gpu.text(gpu.fitted(note,b.w-152,12),b.x+16,b.cy+12,12,muted)
    smallButton(b.child(b.w-120,22,104,28),waiting ? "Checking…":"Run Check",enabled:!waiting && !device.isEmpty,id:ControlID(windowScope(drawing),"network.check")){testLink(device)}
}
