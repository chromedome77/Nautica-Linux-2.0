import PacificNativeKit
import Dispatch
import Glibc

private(set) var network:NetworkReport?
private var lastNetworkPane=""
private(set) var networkBusy=false,networkFault=""
private var started=0.0
private var draft:NetworkDraft?,section="TCP/IP",field="",replaceField=false,chooser=""
private var review:[String]=[],reviewTitle="",reviewText=""

func networkNavigation(_ name:String) {
    if name==lastNetworkPane {return}
    lastNetworkPane=name
    if name=="network" {networkOverview=true}
    if ["network","vpn"].contains(name) {request()}
}
/// A look at the networks in the background. It never blocks the controls: what is clicked meanwhile follows its answer.
private var looking=false,queued:[String]?
private var looked = -1.0,scanned = -60.0,wakeAt=0.0
private let alarm=DispatchQueue(label:"Pacific.network")
var scanning:Bool {frame_time()-scanned<4}
func networkWake(_ seconds:Double) {
    let at=frame_time()+seconds
    guard wakeAt<=frame_time() || at<wakeAt-0.02 else {return}
    wakeAt=at
    alarm.asyncAfter(deadline:.now()+seconds){pixels_ready()}
}
/// Keeps the menu bar's symbol right, and what is on the screen fresh. Sheets are left alone, because they show one state.
func networkTick() {
    let now=frame_time(),pace=Double(preferenceNumber(wifiShown ? "wifiVisibleSeconds":"networkIdleSeconds"))
    if looking || networkBusy {
        let remaining=(looking ? looked:started)+65-now
        if remaining>0 {networkWake(remaining);return}
        looking=false;networkBusy=false;queued=nil;network=nil
        networkFault="No response from NetworkManager."
        _=wifiAnswered(networkFault)
    }
    guard overlay != "networkSheet" else {return}
    if looked<0 || now-looked>=pace {
        let interval=preferenceNumber("wifiScanSeconds")
        let scan=wifiShown && interval>0 && now-scanned>=Double(interval)
        looked=now
        looking=sendSetting("network",scan ? "scan":"refresh")
        networkFault=looking ? networkFault:"Network service unavailable."
        if looking && scan {scanned=now}
    }
    networkWake(max(0.1,looked+pace-now))
}
func request(_ fields:[String]=[]) {
    guard !networkBusy else {return}
    started=frame_time()
    if looking {queued=fields;networkBusy=true;return}
    let packet=fields.isEmpty ? "refresh":([network?.token ?? ""]+fields).joined(separator:"\t")
    networkBusy=sendSetting("network",packet)
    networkFault=networkBusy ? "":"Network service unavailable."
    if !networkBusy {
        _=wifiAnswered(networkFault)
        postNotice("Network",networkFault,"settings:network")
    }
}
func receiveNetwork() {
    let quiet=looking
    looking=false;networkBusy=false;looked=frame_time()
    network=NetworkReport(readRows("/run/network/status"))
    networkFault=network==nil ? "Couldn’t read network settings.":""
    if let next=queued {queued=nil;request(next);return}
    if quiet {return}
    if overlay=="networkSheet" {dismissNetwork()}
    if wifiAnswered(network?.message ?? networkFault) {return}
    if let note=network?.message,!note.isEmpty && network?.managed==true {postNotice("Network",note,"settings:network")}
}
func dismissNetwork() {
    overlay="";field="";chooser="";draft=nil;review=[];creation=nil;replaceField=false;wifiSheet=nil
}
private func tabs(_ item:NetworkService)->[String] {(item.wireless ? ["Wi-Fi"]:[])+["TCP/IP","DNS","WINS","802.1X","Proxies","Hardware"]}
func details(_ item:NetworkService) {
    guard !networkBusy else {return}
    dismissNetwork();draft=NetworkDraft(item);section=tabs(item)[0];overlay="networkSheet"
}
private func confirm(_ title:String,_ note:String,_ fields:[String]) {
    guard !networkBusy else {return}
    field="";chooser="";review=fields;reviewTitle=title;reviewText=note;overlay="networkSheet"
}
private func changeConnection(_ s:NetworkService,renew:Bool=false) {
    let verb=renew ? "Reconnect":s.connected ? "Disconnect":"Connect to"
    let note=renew ? "Reconnecting requests a new DHCP lease and interrupts this connection.":
        "This changes the host network and may interrupt active connections."
    confirm(verb+" “"+s.name+"”?",note,[renew ? "renew":s.connected ? "down":"up",s.id])
}
func networkBadge(_ icon:String,_ x:Int,_ y:Int,size:Int=28) {
    gpu.rect(Box(x-size/2,y-size/2,size,size),icon=="wired" ? 0x929397:0x1678f8,size*6/28)
    symbol(icon=="wired" ? "ethernet":icon,x,y,size*22/28,0xffffff)
}
func networkStatus(_ text:String,_ x:Int,_ y:Int,online:Bool=false) {
    let color=online || ["Connected","Link up","Enabled"].contains(text) ? 0x54c44e:text=="Connecting" ? 0xff9f0a:0x96969a
    gpu.rect(Box(x,y-4,9,9),color,5)
    gpu.text(text,x+14,y,12,muted)
}
func switchControl(_ x:Int,_ y:Int,_ on:Bool,_ enabled:Bool,_ action:@escaping ()->Void) {
    let b=Box(x-38,y-11,38,22)
    gpu.rect(b,on ? tint:colors.track.rgb,11)
    gpu.rect(b.child(on ? 17:1,1,20,20),0xffffff,10)
    if enabled {button(b.inset(-6),action)}
}
func rightText(_ text:String,_ edge:Int,_ y:Int,_ maxWidth:Int,_ color:Int?=nil) {
    let value=gpu.fitted(text,maxWidth,13)
    gpu.text(value,edge-gpu.measure(value,13),y,13,color ?? muted)
}
struct ListGroup {
    let name:String
    /// Drawn at the right end of the title.
    var beside:((Int,Int)->Void)?
    var entries=[(Int,(Box)->Void)]()
    init(_ title:String=""){name=title}
    mutating func add(_ height:Int=44,_ draw:@escaping (Box)->Void) {entries.append((height,draw))}
    mutating func empty(_ text:String) {
        add {r in gpu.text(gpu.fitted(text,r.w-22,13),r.x+11,r.cy,13,muted)}
    }
    mutating func service(_ item:NetworkService) {
        add(56) {r in
            networkBadge(item.icon,r.x+24,r.cy)
            let type=item.kind==item.name ? "":"  ·  "+item.kind
            gpu.text(gpu.fitted(item.name+type,r.w-48-(item.tunnel ? 142:112),14),r.x+49,r.cy-10,14,ink)
            networkStatus(item["state"],r.x+50,r.cy+10)
            if !networkBusy {button(r){details(item)}}
            smallButton(r.child(r.w-82,(r.h-24)/2,71,24),"Details…",enabled:!networkBusy){details(item)}
            if item.tunnel && item.profile {
                switchControl(r.right-96,r.cy,item.connected,!networkBusy){changeConnection(item)}
            }
        }
    }
}
private func networkGroups(_ data:NetworkReport?)->[ListGroup] {
    if pane=="bluetooth" {return bluetoothGroups()}
    if pane=="wifi" {return wifiGroups(data)}
    let items=data?.services ?? []
    if pane=="vpn" {
        var vpns=ListGroup("VPN"),filters=ListGroup("Filters & Proxies")
        for item in items where item.tunnel {vpns.service(item)}
        if vpns.entries.isEmpty {vpns.empty("No saved VPN profiles")}
        if data?.managed==true {
            vpns.add {r in
                smallButton(r.child(r.w-195,10,184,25),"Add WireGuard VPN…",enabled:!networkBusy,primary:true){createService(true)}
            }
        }
        filters.add(33){r in
            gpu.rect(r,ink,6,0.05)
            gpu.text("Name",r.x+12,r.cy,13,ink);gpu.text("Type",r.cx-7,r.cy,13,ink)
            gpu.text("Status",r.right-132,r.cy,13,ink)
        }
        for item in items where ["proxy","proxyLocked","http","https","socks"].contains(where:{!item[$0].isEmpty}) {
            filters.add(39){r in
                gpu.text(gpu.fitted(item.name,r.w/2-30,13),r.x+12,r.cy,13,ink)
                gpu.text(["http","https","socks"].contains(where:{!item[$0].isEmpty}) ? "Manual Proxy":"Auto Proxy",r.cx-7,r.cy,13,muted)
                networkStatus(item.connected ? "Enabled":"Inactive",r.right-130,r.cy)
                symbol("forward",r.right-18,r.cy);button(r){details(item);section="Proxies"}
            }
        }
        if filters.entries.count==1 {filters.entries=[];filters.empty("No proxies configured")}
        return [vpns,dnsGroup(),filters]
    }
    var services=ListGroup(),security=ListGroup(),virtual=ListGroup("Virtual Interfaces"),saved=ListGroup("Saved Connections")
    let active=items.first{$0.wireless && $0.connected}
    services.add(55){r in
        networkBadge("wifi",r.x+24,r.cy);gpu.text("Wi-Fi",r.x+49,r.cy-10,14,ink)
        let label=active?.name ?? (data?.radio=="off" ? "Off":data?.radio=="on" ? "Disconnected":"Unavailable")
        networkStatus(gpu.fitted(label,r.w-110,12),r.x+50,r.cy+10,online:active != nil)
        symbol("forward",r.right-19,r.cy);button(r){settingsPage("wifi")}
    }
    for item in items where !item.wireless && !item.tunnel {
        if ["Bridge","VLAN","Bond","Team","MACVLAN","IP Tunnel"].contains(item.kind) {virtual.service(item)}
        else if !item.connected && item.profile {saved.service(item)}
        else {services.service(item)}
    }
    security.add(50){r in
        networkBadge("lock",r.x+26,r.cy);gpu.text("VPN & Filters",r.x+51,r.cy,14,ink)
        rightText(items.contains{$0.tunnel && $0.connected} ? "Connected":"VPN & proxy profiles",r.right-39,r.cy,210)
        symbol("forward",r.right-19,r.cy);button(r){settingsPage("vpn")}
    }
    security.add(50){r in firewallLink(r,0,grouped:true)}
    if data?.managed==true {
        virtual.add {r in
            gpu.text("Bridge, bond or VLAN",r.x+13,r.cy,13,ink)
            smallButton(r.child(r.w-140,10,128,25),"Add Service…",enabled:!networkBusy,primary:true){createService(false)}
        }
    }
    return [services,security,virtual,saved]
}
func networkPane(_ bounds:Box) {
    var b=bounds
    if pane=="network" {
        networkToolbar(bounds)
        b=bounds.child(0,40,bounds.w,bounds.h-40)
        if networkOverview {dashboardPane(b);return}
    }
    let groups=networkGroups(network).filter{!$0.entries.isEmpty}
    let hasTools=pane != "wifi" && pane != "bluetooth"
    var required=hasTools ? 44:0
    for group in groups {
        required+=group.entries.reduce(0){$0+$1.0}+(group.name.isEmpty ? 11:56)
    }
    let extra=max(0,required-b.h)
    maxScroll=(extra+23)/24
    let offset=min(extra,max(0,scroll*24))
    gpu.clipped(b) {
        var y=b.y-offset
        let status=networkBusy ? "Checking NetworkManager…":!networkFault.isEmpty ? networkFault:network?.message ?? ""
        let first=hasTools && extra>0 && !status.isEmpty
        func tools(_ top:Int) {
            if !hasTools {return}
            gpu.text(gpu.fitted(status,b.w-106,12),b.x+7,top+16,12,muted)
            smallButton(Box(b.right-85,top+3,85,26),"Refresh",enabled:!networkBusy){request();if pane=="vpn" {refreshDNS()}}
        }
        if first {tools(y);y+=39}
        for group in groups {
            if !group.name.isEmpty {gpu.text(group.name,b.x+4,y+28,14,ink,face:.semibold);group.beside?(b.right-20,y+28);y+=45}
            let height=group.entries.reduce(0){$0+$1.0}
            if y<b.bottom && y+height>b.y {card(Box(b.x,y,b.w,height),10,tile,colors.s_line.rgb)}
            for (index,entry) in group.entries.enumerated() {
                let r=Box(b.x,y,b.w,entry.0)
                if r.y<b.bottom && r.bottom>b.y {
                    if index>0 {gpu.rect(r.child(13,0,r.w-26,1),colors.s_line.rgb)}
                    entry.1(r)
                }
                y+=r.h
            }
            y+=11
        }
        if !first {tools(y)}
    }
    scrollIndicator(b,offset,extra){scroll=($0+23)/24}
}

private let names=["auto":"Connect automatically","method4":"Configure IPv4","ip4":"IP address","mask":"Subnet mask","router4":"Router","client":"DHCP client ID (if required)","method6":"Configure IPv6","ip6":"IPv6 address","prefix":"Prefix length","router6":"Router","dns4":"IPv4 DNS servers","domains":"Search domains","override4":"Ignore automatic IPv4 DNS","dns6":"IPv6 DNS servers","override6":"Ignore automatic IPv6 DNS","metric":"IPv4 route metric","mtu":"MTU","proxy":"Automatic proxy URL","http":"Web proxy (HTTP)","https":"Secure web proxy (HTTPS)","socks":"SOCKS proxy","exclude":"Bypass proxies for"]
private var shownFields=[String]()
func networkKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    defer {dirty()}
    if wifiSheet != nil {wifiKey(key,code,command);return}
    if key==0xff1b {
        if !chooser.isEmpty {chooser="";return}
        if !review.isEmpty && draft != nil {review=[];return}
        dismissNetwork();return
    }
    if creation != nil {creationKey(key,code,command);return}
    if !review.isEmpty {return}
    if key==0xff09 && !shownFields.isEmpty {
        field=shownFields[((shownFields.firstIndex(of:field) ?? -1)+1)%shownFields.count]
        replaceField=true;return
    }
    guard !field.isEmpty else {return}
    if command && key==97 {replaceField=true;return}
    var text=draft?[field] ?? ""
    if key==0xff08 || key==0xffff {
        if replaceField {text=""} else if !text.isEmpty {text.removeLast()}
    } else {
        let more=command && key==118 ? pasteboard:
            !command && code>=32 && code<127 ? Unicode.Scalar(Int(code)).map(String.init) ?? "":""
        guard !more.isEmpty && more.utf8.allSatisfy({$0>=32 && $0<127}) else {return}
        if replaceField {text=""}
        guard text.count+more.count <= 192 else {return}
        text+=more
    }
    draft?[field]=text
    replaceField=false
}
private func networkConfirm() {
    let h=180
    let r=movableSheet(Box(width/2-245,(height-h)/2,490,h),62,key:"networkReview")
    networkBadge(draft?.source.icon ?? "wired",r.x+33,r.y+34)
    gpu.text(gpu.fitted(reviewTitle,408,15,face:.bold),r.x+58,r.y+34,15,ink,true)
    gpu.text(gpu.fitted(reviewText,446,12),r.x+22,r.y+77,12,muted)
    if review.first=="save",let d=draft {
        gpu.text(gpu.fitted(d.changed.compactMap{names[$0]}.joined(separator:", "),446,12),r.x+22,r.y+103,12,ink)
    }
    smallButton(r.child(271,h-47,90,26),draft==nil ? "Cancel":"Back"){if draft==nil {dismissNetwork()} else {review=[]}}
    smallButton(r.child(371,h-47,97,26),"Apply",primary:true){
        request(review);dismissNetwork();scroll=0
    }
}

private struct EditorRows {
    let area:Box,model:NetworkDraft
    var y:Int,choice:Box?
    let pitch:Int
    var source:NetworkService {model.source}
    var editable:Bool {source["edit"]=="yes"}
    init(_ body:Box,_ data:NetworkDraft) {
        area=body;model=data;y=body.y
        let rows=section=="TCP/IP" && data["method4"]=="auto" && data["method6"]=="manual" ? 9:8
        pitch=min(38,(body.h-22)/rows)
    }
    mutating func group(_ count:Int){
        if y>area.y {y+=10}
        card(Box(area.x,y,area.w,pitch*count),7,dark ? tile:0xf9f9fa,dark ? stroke:0xeaeaec)
    }
    mutating func row(_ title:String,_ line:Bool=false)->Box {
        let r=Box(area.x+10,y,area.w-20,pitch)
        if line {gpu.rect(Box(r.x,y,r.w,1),stroke)}
        gpu.text(title,r.x,r.cy,13,ink)
        y+=pitch;return r
    }
    mutating func value(_ title:String,_ text:String,_ line:Bool=true){
        let r=row(title,line)
        rightText(text.isEmpty ? "—":text,r.right,r.cy,r.w-20-gpu.measure(title,13))
    }
    mutating func toggleRow(_ key:String,_ line:Bool=true,_ title:String?=nil) {
        let r=row(title ?? names[key]!,line),on=model[key]=="yes"
        switchControl(r.right,r.cy,on,editable){draft?[key]=on ? "no":"yes";field=""}
    }
    mutating func edit(_ key:String,_ placeholder:String="",_ line:Bool=true) {
        let label=names[key]!
        let r=row(label,line)
        let w=min(270,r.w-gpu.measure(label,13)-14)
        let b=r.child(r.w-w,(r.h-24)/2,w,24)
        let active=field==key
        let text=model[key]
        guard editable else {rightText(text.isEmpty ? "—":text,r.right,r.cy,w);return}
        shownFields.append(key)
        button(b){field=key;replaceField=true}
        if active {gpu.rect(b.inset(-2),tint,7,0.45)}
        if active || !text.isEmpty {card(b,5,colors.field.rgb,active ? tint:stroke)}
        gpu.clipped(b.inset(3)) {
            let n=gpu.measure(text,13)
            let start=b.right-n-7
            if active && replaceField {gpu.rect(Box(start,b.cy-9,n,18),tint,2,0.36)}
            if text.isEmpty {rightText(placeholder,b.right-2,b.cy,w-12)}
            else {gpu.text(text,start,b.cy,13,ink)}
            if active && !replaceField {gpu.rect(Box(b.right-6,b.cy-8,1,16),tint)}
        }
    }
    mutating func mode(_ v:String){
        let key="method"+v
        let r=row(names[key]!),method=model[key]
        let enabled=editable && ["auto","manual","disabled"].contains(method)
        rightText(methodName(method,v),r.right-(enabled ? 20:0),r.cy,200,enabled ? ink:muted)
        if enabled {
            gpu.rect(Box(r.right-16,r.cy-8,16,16),ink,4,0.07)
            symbol("up",r.right-8,r.cy-3,10,ink);symbol("down",r.right-8,r.cy+3,10,ink)
            button(r){chooser=v;field=""}
            if chooser==v {choice=r}
        }
    }
    mutating func tcp(){
        let manual=model["method6"]=="manual"
        group(4);mode("4")
        if model["method4"]=="manual" {edit("ip4");edit("mask");edit("router4")}
        else {
            let parts=source["active4"].split(separator:"/")
            value("IP address",parts.first.map(String.init) ?? "")
            value("Subnet mask",parts.count==2 ? NetworkDraft.mask(String(parts[1])):"")
            value("Router",source["gateway4"])
        }
        if model["method4"]=="auto" {
            group(manual ? 1:2)
            if !manual {
                let r=row("DHCP lease"),s=source
                smallButton(r.child(r.w-141,(r.h-23)/2,141,23),"Renew DHCP Lease",enabled:s.connected && s.profile && s["method4"]=="auto"){changeConnection(s,renew:true)}
            }
            edit("client","DHCP client ID",!manual)
        }
        group(manual ? 4:2);mode("6")
        if manual {edit("ip6");edit("prefix");edit("router6")}
        else {value("Router",source["gateway6"])}
    }
    mutating func content() {
        switch section {
        case "Wi-Fi":
            group(1);toggleRow("auto",false,"Automatically join this network")
            let link=source.wifiDetails
            if !link.isEmpty {
                group(link.count)
                for (i,pair) in link.enumerated() {value(pair.0,pair.1,i>0)}
            }
            group(2);value("Router",source[source["active4"].isEmpty ? "gateway6":"gateway4"],false)
            value("Wi-Fi address",source["mac"])
        case "TCP/IP":tcp()
        case "DNS":
            group(3);edit("dns4","From the network",false);toggleRow("override4");edit("domains","example.org")
            group(2);edit("dns6","From the network",false);toggleRow("override6")
            group(2);value("Active IPv4 DNS",source["given4"],false);value("Active IPv6 DNS",source["given6"])
            gpu.text("Separate servers and domains with commas.",area.x+8,y+19,12,muted)
        case "WINS":
            group(1);value("WINS servers",source["wins"],false)
            gpu.text("NetBIOS and workgroup settings are managed by Samba.",area.x+8,y+20,12,muted)
        case "802.1X":
            group(1);value("Authentication",source["eap"].isEmpty ? "Not configured":source["eap"],false)
            gpu.text("Enterprise credentials are managed on the host.",area.x+8,y+20,12,muted)
        case "Proxies":
            group(1)
            if source["proxyLocked"].isEmpty {
                edit("proxy","https://example.org/proxy.pac",false)
                group(4);edit("http","host:port",false);edit("https","host:port")
                edit("socks","host:port");edit("exclude","localhost, *.example.org")
                gpu.text("Use a URL or manual settings. Clear all fields for direct access.",area.x+8,y+20,12,muted)
                gpu.text("Manual entries create a NetworkManager proxy script for apps",area.x+8,y+44,12,muted)
                gpu.text("that support automatic proxy configuration.",area.x+8,y+61,12,muted)
            } else {value("Configuration",source["proxyLocked"],false)}
        default:
            group(5);value("Interface",source["device"].isEmpty ? source["binding"]:source["device"],false);value("Connection",source["bus"].isEmpty ? source.kind:source["bus"])
            value("MAC address",source["mac"])
            value("Speed",source.linkSpeed)
            value("Duplex",source["duplex"])
            group(source.wireless ? 2:3)
            if ["Ethernet","Wi-Fi"].contains(source.kind) && editable {edit("mtu","0 for automatic",false)}
            else {value("MTU",source["actualMTU"],false)}
            edit("metric","−1 for automatic");if !source.wireless {toggleRow("auto")}
            gpu.text("MTU 0 and metric −1 select automatic values.",area.x+6,y+18,12,muted)
        }
    }
}
private func methodName(_ method:String,_ v:String)->String {
    ["auto":v=="4" ? "Using DHCP":"Automatically","manual":"Manually","disabled":"Off","ignore":"Unmanaged","link-local":"Link-local only","dhcp":"DHCPv6"][method] ?? (method.isEmpty ? "Unavailable":method)
}
func networkSheet() {
    if wifiSheet != nil {drawWifiSheet();return}
    button(full){dismissNetwork()}
    gpu.rect(full,0,0,0.22)
    if creation != nil {creationSheet();return}
    if !review.isEmpty {networkConfirm();return}
    guard let model=draft else {return}
    let parent=(windowBox("settings") ?? full)
    let position=SheetPosition.named("networkDetails")
    let layout=NetworkLayout(parent.h>=451 && parent.w>=708 ? parent:full,position:{position.frame($0)}),s=model.source
    let b=layout.bounds,left=layout.sidebar,foot=layout.footer
    shadow(b,12);card(b,12,dark ? panel:0xffffff,stroke);button(b){field="";replaceField=false}
    position.handle(b,58,width:left.w)
    gpu.clipped(left) {gpu.rect(b,dark ? 0x303034:0xdddddf,12)}
    gpu.rect(Box(left.right,left.y,1,left.h),stroke)
    networkBadge(s.icon,left.x+31,left.y+35)
    gpu.text(gpu.fitted(s.name,left.w-58,13),left.x+52,left.y+27,13,ink)
    networkStatus(s["state"],left.x+52,left.y+44)
    for (i,title) in tabs(s).enumerated() {
        let row=layout.row(i)
        if section==title {gpu.rect(row,tint,5)}
        gpu.text(title,row.x+7,row.cy,13,title==section ? 0xffffff:ink)
        button(row){section=title;field=""}
    }
    if s.profile && !s.wireless && network?.managed==true {
        smallButton(left.child(16,left.h-42,left.w-32,24),s.connected ? "Disconnect…":"Connect…",enabled:model.changed.isEmpty){changeConnection(s)}
    }
    shownFields=[]
    var editor=EditorRows(layout.body,model)
    editor.content()
    gpu.rect(foot.child(0,0,foot.w,1),stroke)
    let changed = !model.changed.isEmpty
    let issue=changed ? model.problem:nil
    let text=issue ?? (s["edit"] != "yes" ? "Read only":changed ? "Applies on reconnect":"")
    if s.wireless && s.profile && issue==nil {
        smallButton(foot.child(20,21,158,22),"Forget This Network…"){dismissNetwork();forgetNetwork(s)}
    } else {gpu.text(gpu.fitted(text,foot.w-194,12),foot.x+16,foot.cy,12,muted)}
    if !changed,s.connected,s.id==primaryLink?.id {
        smallButton(foot.child(foot.w-298,21,129,22),"UniFi Network…"){dismissNetwork();setupRouter()}
    }
    smallButton(foot.child(foot.w-161,21,68,22),"Cancel"){dismissNetwork()}
    smallButton(foot.child(foot.w-87,21,67,22),"OK",enabled:issue==nil,primary:true){
        if model.changed==["auto"] {let save=model.request;dismissNetwork();request(save)}
        else if changed {
            confirm("Save changes to “"+s.name+"”?","The host profile will be updated for the next connection.",model.request)
        } else {dismissNetwork()}
    }
    if !chooser.isEmpty,let r=editor.choice {
        let v=chooser
        let box=Box(r.right-168,min(b.bottom-101,r.cy-16),174,94)
        button(full){chooser=""}
        shadow(box);card(box,9,panel,stroke)
        for (i,option) in ["auto","manual","disabled"].enumerated() {
            let row=box.child(4,5+i*28,166,28)
            let over=button(row){draft?.method(v,option);chooser=""}
            if over {gpu.rect(row,tint,5)}
            if model["method"+v]==option {symbol("check",row.x+12,row.cy,14,over ? 0xffffff:ink)}
            gpu.text(methodName(option,v),row.x+26,row.cy,13,over ? 0xffffff:ink)
        }
    }
}

private struct NewService {
    static let types=["bridge","bond","vlan","802-3-ethernet","wireguard"]
    static let labels=["Bridge","Bond","VLAN","Ethernet","WireGuard VPN"]
    var index:Int
    var fields:[String]
    var selected=0
    let parent:String
    init(_ i:Int,parent:String) {
        self.parent=parent;index=i
        fields=["",["bridge0","bond0","vlan0",parent,"wg0"][i]]
        if i==2 {fields += [parent,""]}
        if i==4 {fields += ["","","","",""]}
    }
    var labels:[String] {
        let base=["Service name","Interface"]
        if index==2 {return base+["Parent interface","VLAN ID"]}
        if index==4 {return base+["IPv4 address","Private key","Peer public key","Endpoint","Allowed IPv4 routes"]}
        return base
    }
    var hints:[String] {
        let base=["Name",index==3 ? "Existing Ethernet interface":"New interface"]
        if index==2 {return base+["Ethernet interface","1–4094"]}
        if index==4 {return base+["192.0.2.10/32","Local private key","Server public key","example.org:51820","192.0.2.0/24"]}
        return base
    }
    var note:String {
        switch index {
        case 0,1:return "Creates an empty interface. Assign member ports on the host."
        case 2:return "Use a physical Ethernet interface and a VLAN ID from 1 to 4094."
        case 3:return "Save a separate location profile for an existing Ethernet interface."
        default:return "One IPv4 peer. The host stores the private key. Auto-connect is off."
        }
    }
    var valid:Bool {
        if fields.contains(where:{$0.isEmpty}) || fields[0].count>48 || fields[1].count>15 {return false}
        if index==4 {return fields[3].count==44 && fields[4].count==44 && fields[5].contains(":")}
        if index==2 {return (1...4094).contains(Int(fields[3]) ?? -1)}
        return true
    }
}
private var creation:NewService?
private func createService(_ vpn:Bool){
    dismissNetwork()
    let parent=network?.services.first{$0.kind=="Ethernet" && !$0["device"].isEmpty}?["device"] ?? ""
    creation=NewService(vpn ? 4:0,parent:parent)
    overlay="networkSheet"
}
private func creationKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    guard var form=creation else {return}
    let index=form.selected
    if key==0xff09 {form.selected=(index+1)%form.fields.count;replaceField=true}
    else if command && key==97 {replaceField=true}
    else if key==0xff08 || key==0xffff {
        if replaceField {form.fields[index]=""} else if !form.fields[index].isEmpty {form.fields[index].removeLast()}
        replaceField=false
    } else {
        let addition=command && key==118 ? pasteboard:!command && code>=32 && code<127 ? Unicode.Scalar(Int(code)).map(String.init) ?? "":""
        guard !addition.isEmpty && addition.utf8.allSatisfy({$0>=32 && $0<127}) else {return}
        let value=(replaceField ? "":form.fields[index])+addition
        guard value.utf8.count<=192 else {return}
        form.fields[index]=value;replaceField=false
    }
    creation=form
}
private func creationSheet() {
    guard let form=creation else {return}
    let vpn=form.index==4
    let h=min(height-14,vpn ? 426:360)
    let b=movableSheet(Box(width/2-276,(height-h)/2,552,h),62,key:"networkCreation")
    networkBadge(vpn ? "lock":"wired",b.x+34,b.y+33)
    gpu.text(vpn ? "Add WireGuard VPN":"Add Network Service",b.x+60,b.y+33,16,ink,true)
    if !vpn {
        for i in 0..<4 {
            smallButton(b.child(21+129*i,64,123,26),NewService.labels[i],primary:i==form.index){
                creation=NewService(i,parent:form.parent);replaceField=false
            }
        }
    }
    let step=min(39,(h-(vpn ? 150:195))/form.fields.count)
    let rows=b.child(20,vpn ? 62:102,512,step*form.fields.count)
    card(rows,8,tile,stroke)
    for (i,label) in form.labels.enumerated() {
        let row=rows.child(12,i*step,rows.w-24,step)
        if i>0 {gpu.rect(row.child(0,0,row.w,1),stroke)}
        gpu.text(label,row.x,row.cy,13,ink)
        let f=row.child(154,(row.h-24)/2,row.w-154,24),selected=form.selected==i
        if selected {gpu.rect(f.inset(-2),tint,7,0.35)}
        card(f,5,colors.field.rgb,selected ? tint:stroke)
        let secret=vpn && i==3
        let text=secret ? String(repeating:"•",count:form.fields[i].count):form.fields[i]
        gpu.clipped(f.inset(3)) {
            let n=gpu.measure(text,13),x=f.x+7-max(0,n+15-f.w)
            if selected && replaceField {gpu.rect(Box(x,f.cy-9,n,18),tint,2,0.34)}
            gpu.text(text.isEmpty ? form.hints[i]:text,x,f.cy,13,text.isEmpty ? muted:ink)
            if selected && !replaceField {gpu.rect(Box(x+n,f.cy-8,1,16),tint)}
        }
        button(f){creation?.selected=i;replaceField=true}
    }
    gpu.text(form.note,b.x+22,rows.bottom+18,12,muted)
    smallButton(b.child(334,h-44,88,26),"Cancel"){dismissNetwork()}
    smallButton(b.child(431,h-44,100,26),"Save Profile",enabled:form.valid,primary:true){
        request(["create",NewService.types[form.index]]+form.fields)
        dismissNetwork();scroll=0
    }
}
