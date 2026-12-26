import PacificNativeKit
import Glibc

/// Wi-Fi as on macOS 15: the menu of the menu bar, the page in System Settings and the sheets over it.
/// Measured from 512pixels' pictures of Sequoia's Wi-Fi page. Network.swift owns the state and the requests.
enum WifiSheet {
    /// `network` is nil for “Other…”, where the name and the kind of security are typed too.
    case join(AccessPoint?),advanced
}
var wifiSheet:WifiSheet?
private var name="",secret="",security="WPA3",typing="",revealed=false,choosing=false,refused=false
private var unfolded=false,rowMenu="",menuFor="",menuAt=Box(0,0,0,0)
/// The row that shows a spinner until the answer comes, and what was asked for.
private var busy="",attempt:(point:AccessPoint?,name:String,security:String)?

var wifiShown:Bool {(page=="settings" && pane=="wifi") || overlay=="controls" || (overlay=="widget" && activeWidget == .wifi)}
var wifiOn:Bool {network?.radio=="on"}
private var canSwitch:Bool {["on","off"].contains(network?.radio ?? "")}
var wifiWords:String {
    guard let n=network else {return networkFault.isEmpty ? "Checking…":"Unavailable"}
    if !n.managed || n.radio=="absent" {return "Unavailable"}
    return wifiOn ? n.wifi?.name ?? "Not Connected":"Off"
}
var wifiBarSymbol:String {
    guard let n=network,n.managed else {return "bar-wifi"}
    guard wifiOn else {return "wifi-off"}
    guard let now=n.wifi else {return "wifi-0"}
    let arcs=n.signal(now)?.arcs ?? 3
    return arcs==3 ? "bar-wifi":"wifi-\(arcs)"
}
private func fan(_ point:AccessPoint?)->String {
    guard let arcs=point?.arcs else {return "wifi"}
    return arcs==3 ? "wifi":"wifi-\(arcs)"
}
private func spinner(_ x:Int,_ y:Int,_ size:Int=16) {
    symbol("spinner-\(Int(frame_time()*10)%8)",x,y,size,ink)
    networkWake(0.1)
}

// MARK: What can be done

private func dotsButton(_ b:Box,_ go:@escaping ()->Void) {
    gpu.outline(Box(b.cx-8,b.cy-8,17,17),8,muted)
    symbol("more-circle",b.cx,b.cy,11,muted)
    button(b,go)
}
func switchWifi() {if canSwitch && !networkBusy {request(["radio",wifiOn ? "off":"on"])}}
private func join(_ service:NetworkService) {
    guard !networkBusy,!service.connected else {return}
    busy=service.id;attempt=nil;request(["up",service.id])
}
private func join(_ point:AccessPoint) {
    guard !networkBusy else {return}
    switch point.security {
    case "Open":
        busy=point.id;attempt=(point,point.name,"Open");request(["join",point.id,""])
    case "Secured":
        postNotice("Wi-Fi","“"+point.name+"” uses a company sign-in or an old kind of protection that Nautica OS can’t join yet.","settings:wifi")
    default:openJoin(point)
    }
}
private func openJoin(_ point:AccessPoint?,refused bad:Bool=false) {
    dismissNetwork()
    name=point?.name ?? "";security=point?.security ?? "WPA3";secret="";revealed=false;choosing=false;refused=bad
    typing=point==nil ? "name":"secret"
    wifiSheet = .join(point);overlay="networkSheet"
}
private var joinReady:Bool {!name.isEmpty && (security=="Open" || secret.utf8.count>=8)}
private func sendJoin() {
    guard joinReady,!networkBusy,case .join(let point)?=wifiSheet else {return}
    attempt=(point,name,security);busy=point?.id ?? ""
    let password=security=="Open" ? "":secret
    request(point.map{["join",$0.id,password]} ?? ["hidden",name,security,password])
    dismissNetwork();secret=""
}
/// Takes the answer to something that was asked here. A refused password opens the same sheet again.
func wifiAnswered(_ text:String)->Bool {
    busy=""
    let asked=attempt;attempt=nil
    guard text=="password" else {return false}
    if let a=asked,overlay.isEmpty || overlay=="widget" {
        openJoin(a.point,refused:true);name=a.name;security=a.security
        if a.point==nil {typing="secret"}
    } else {postNotice("Wi-Fi","The password for “"+(asked?.name ?? "the network")+"” was not accepted.","settings:wifi")}
    return true
}
func forgetNetwork(_ s:NetworkService) {
    ask("Forget the Wi-Fi network “"+s.name+"”?","This computer will no longer join it by itself, and its password is removed.",["Forget","Cancel"],destroys:true){choice,_ in
        if choice==0 {request(["forget",s.id])}
    }
}
private func autoJoin(_ s:NetworkService) {
    var d=NetworkDraft(s);d["auto"]=s["auto"]=="yes" ? "no":"yes"
    request(d.request)
}
/// The menu behind the three dots of a row.
func wifiRowMenu()->[MenuItem]? {
    guard overlay=="wifiMore",let n=network else {return nil}
    if let s=n.services.first(where:{$0.id==menuFor}) {
        return [s.connected ? MenuItem("Disconnect",enabled:!networkBusy){request(["down",s.id])}:MenuItem("Connect",enabled:!networkBusy && n.signal(s) != nil){join(s)},.divider,
                MenuItem("Auto-Join",enabled:s["edit"]=="yes" && !networkBusy,checked:s["auto"]=="yes"){autoJoin(s)},.divider,
                MenuItem("Network Settings…"){details(s)},MenuItem("Forget This Network…"){forgetNetwork(s)}]
    }
    guard let point=n.nearby.first(where:{$0.id==menuFor}) else {return []}
    return [MenuItem("Connect",enabled:!networkBusy){join(point)},MenuItem("Copy Name"){pasteboard=point.name}]
}

// MARK: System Settings

private func tail(_ r:Box,locked:Bool,_ point:AccessPoint?,_ id:String) {
    if locked {symbol("lock-solid",r.right-80,r.cy,15,ink)}
    symbol(fan(point),r.right-57,r.cy,16,ink)
    let dots=Box(r.right-41,r.cy-11,22,22)
    dotsButton(dots){menuFor=id;popup("wifiMore",dots.x,dots.bottom+2)}
}
/// A Mac shows the button only under the pointer.
private func networkRow(_ r:Box,_ title:String,_ id:String,locked:Bool,_ point:AccessPoint?,checked:Bool,joins:(()->Void)?) {
    button(r){}
    let over=joins != nil && !networkBusy && overlay.isEmpty && r.has(pointerX,pointerY)
    if checked {symbol("check-heavy",r.x+26,r.cy,13,ink)}
    gpu.text(gpu.fitted(title,r.w-(over ? 224:140),13),r.x+40,r.cy,13,ink)
    if busy==id && networkBusy {spinner(r.right-103,r.cy)}
    else if over,let go=joins {smallButton(Box(r.right-172,r.cy-11,74,22),"Connect",go)}
    tail(r,locked:locked,point,id)
}
func wifiGroups(_ data:NetworkReport?)->[ListGroup] {
    var main=ListGroup()
    main.add(65) {r in
        gpu.rect(r.child(10,12,26,26),0x1678f8,6);symbol("wifi",r.x+23,r.y+25,20,0xffffff)
        gpu.text("Wi-Fi",r.x+47,r.y+18,13,ink)
        for (i,line) in wrapped("Set up Wi-Fi to wirelessly connect this computer to the internet. Turn on Wi-Fi, then choose a network to join.",r.w-122,11).prefix(2).enumerated() {
            gpu.text(line,r.x+47,r.y+34+14*i,11,muted)
        }
        switchControl(r.right-10,r.y+21,wifiOn,canSwitch && !networkBusy,switchWifi)
    }
    guard let n=data,n.managed,n.radio != "absent" else {
        main.empty(networkFault.isEmpty ? data==nil ? "Looking for the Wi-Fi adapter…":data!.managed ? "This computer has no Wi-Fi adapter.":"NetworkManager is not running.":networkFault)
        return [main]
    }
    if n.radio=="blocked" {main.empty("Wi-Fi is turned off by a switch on this computer.")}
    if let now=n.services.first(where:{$0.wireless && ["Connected","Connecting"].contains($0["state"])}),wifiOn {
        main.add(54) {r in
            gpu.text(gpu.fitted(now.name,r.w-190,13),r.x+10,r.y+19,13,ink)
            networkStatus(now["state"],r.x+12,r.y+37)
            if now["locked"]=="yes" {symbol("lock-solid",r.right-128,r.y+21,15,ink)}
            symbol(fan(n.signal(now)),r.right-100,r.y+21,16,ink)
            smallButton(Box(r.right-78,r.y+10,68,21),"Details…",enabled:!networkBusy && now.profile){details(now)}
        }
    }
    var groups=[main]
    if wifiOn {
        if !n.known.isEmpty {
            var known=ListGroup(n.known.count==1 ? "Known Network":"Known Networks")
            for s in n.known {
                known.add(40) {r in networkRow(r,s.name,s.id,locked:s["locked"]=="yes",n.signal(s),checked:s.connected,joins:s.connected ? nil:{join(s)})}
            }
            groups.append(known)
        }
        var others=ListGroup("Other Networks")
        others.beside={x,y in if scanning {spinner(x,y)}}
        for point in n.nearby {
            others.add(41) {r in networkRow(r,point.name,point.id,locked:point.security != "Open",point,checked:false,joins:{join(point)})}
        }
        others.add(41) {r in smallButton(Box(r.right-78,r.cy-11,68,22),"Other…",enabled:!networkBusy){openJoin(nil)}}
        groups.append(others)
    }
    var foot=ListGroup()
    foot.add(41) {r in
        gpu.text("Known networks and Wi-Fi address",r.x+10,r.cy,13,ink)
        smallButton(Box(r.right-94,r.cy-11,84,22),"Advanced…",enabled:!networkBusy){dismissNetwork();wifiSheet = .advanced;sheetScroll=0;overlay="networkSheet"}
    }
    return groups+[foot]
}

// MARK: The menu bar

func wifiPanel(_ left:Int,_ top:Int) {
    let n=network,fg=dark ? 0xf6f6f8:0x19191c,w=300,row=34
    let known=wifiOn ? n?.known ?? []:[],others=wifiOn && unfolded ? n?.nearby ?? []:[]
    let room=max(3,(height-top-250-known.count*row)/row),shown=min(others.count,room),extra=others.count-shown
    sheetScroll=min(max(0,extra),max(0,sheetScroll))
    var h=42+7+28
    if wifiOn {h+=(known.isEmpty ? 0:26+known.count*row+7)+30+(unfolded ? shown*row+row:0)+7} else if !canSwitch {h+=30}
    let b=Box(max(6,min(left,width-w-8)),top,w,h+2)
    shadow(b,13);gpu.frost(b,13)
    gpu.rect(b,dark ? 0x18191d:0xf3f3f6,13,dark ? 0.68:0.65)
    gpu.outline(b,13,dark ? 0xffffff:0,0.23)
    button(b){}
    var y=b.y
    func line() {gpu.rect(Box(b.x+14,y+3,w-28,1),dark ? 0xffffff:0,0,dark ? 0.13:0.12);y+=7}
    func hover(_ r:Box,_ go:@escaping ()->Void) {if button(r,go) {gpu.rect(r,fg,7,0.08)}}
    func entry(_ title:String,_ id:String,_ locked:Bool,_ point:AccessPoint?,_ on:Bool,_ go:@escaping ()->Void) {
        let r=Box(b.x+6,y,w-12,row)
        if !networkBusy {hover(r,go)}
        let disc=Box(r.x+8,r.cy-13,26,26)
        gpu.rect(disc,on ? tint:fg,13,on ? 1:0.13)
        symbol(fan(point),disc.cx,disc.cy,16,on ? 0xffffff:fg)
        gpu.text(gpu.fitted(title,r.w-76,13),r.x+43,r.cy,13,fg)
        if busy==id && networkBusy {spinner(r.right-17,r.cy)}
        else if locked {symbol("lock-solid",r.right-17,r.cy,14,fg)}
        y+=row
    }
    gpu.text("Wi-Fi",b.x+14,b.y+21,13,fg,face:.bold)
    switchControl(b.right-14,b.y+21,wifiOn,canSwitch && !networkBusy,switchWifi)
    y+=42
    if wifiOn,let n=n {
        line()
        if !known.isEmpty {
            gpu.text(known.count==1 ? "Known Network":"Known Networks",b.x+14,y+13,11,muted,face:.bold);y+=26
            for s in known {
                entry(s.name,s.id,s["locked"]=="yes",n.signal(s),s.connected) {
                    // As on a Mac, a click on the network in use leaves it.
                    if s.connected {busy=s.id;request(["down",s.id])} else {join(s)}
                }
            }
            line()
        }
        let fold=Box(b.x+6,y,w-12,30)
        hover(fold){unfolded.toggle();sheetScroll=0}
        gpu.text("Other Networks",b.x+14,fold.cy,11,muted,face:.bold)
        symbol(unfolded ? "down":"forward",fold.right-17,fold.cy,13,fg)
        y+=30
        if unfolded {
            for point in others.dropFirst(sheetScroll).prefix(shown) {
                entry(point.name,point.id,point.security != "Open",point,false){overlay="";join(point)}
            }
            let r=Box(b.x+6,y,w-12,row)
            hover(r){openJoin(nil)}
            gpu.text("Other…",r.x+43,r.cy,13,fg)
            y+=row
        }
        line()
    } else {
        if !canSwitch {gpu.text(n==nil && networkFault.isEmpty ? "Checking…":n?.radio=="blocked" ? "Turned off by a switch on this computer.":"No Wi-Fi adapter is available.",b.x+14,y+12,12,muted);y+=30}
        line()
    }
    let foot=Box(b.x+6,y,w-12,28)
    let over=button(foot){settingsPage("wifi")}
    if over {gpu.rect(foot,tint,7)}
    gpu.text("Wi-Fi Settings…",b.x+14,foot.cy,13,over ? 0xffffff:fg)
}
private var sheetScroll=0
/// The wheel moves the open list. True when it did.
func scrollWifi(_ step:Int)->Bool {
    guard (overlay=="widget" && activeWidget == .wifi) || (overlay=="networkSheet" && wifiSheet != nil) else {return false}
    sheetScroll=max(0,sheetScroll+step);dirty();return true
}

// MARK: Sheets

func wifiKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    if key==0xff1b {
        if !rowMenu.isEmpty {rowMenu=""} else if choosing {choosing=false} else {dismissNetwork();secret=""}
        return
    }
    guard case .join(let point)?=wifiSheet else {
        if key==0xff0d {dismissNetwork()}
        return
    }
    if key==0xff0d {sendJoin();return}
    if key==0xff09 {typing=point==nil && security != "Open" ? typing=="name" ? "secret":"name":typing;return}
    var text=typing=="name" ? name:secret
    if key==0xff08 || key==0xffff {if command {text=""} else if !text.isEmpty {text.removeLast()}}
    else {
        let more=command && key==118 ? pasteboard:!command && code>=32 && code<127 ? Unicode.Scalar(Int(code)).map(String.init) ?? "":""
        guard !more.isEmpty,more.utf8.allSatisfy({$0>=32 && $0<127}),text.utf8.count+more.utf8.count<=(typing=="name" ? 32:63) else {return}
        text+=more
    }
    refused=false
    if typing=="name" {name=text} else {secret=text}
}
func drawWifiSheet() {
    let area=expanded.contains("settings") || page != "settings" ? full:frames["settings"] ?? full
    if case .join(let point)?=wifiSheet {joinSheet(area,point)} else {advancedSheet(area)}
}
private func joinSheet(_ area:Box,_ point:AccessPoint?) {
    let other=point==nil,open=security=="Open"
    let h=other ? 246:190,b=DesktopLayout.constrained(Box(area.cx-215,area.cy-h/2,430,h),to:full)
    shadow(b,12);card(b,12,panel,stroke);button(b){choosing=false}
    gpu.rect(b.child(20,20,48,48),0x1678f8,11);symbol("wifi",b.x+44,b.y+44,34,0xffffff)
    let title=other ? "Find and join a Wi-Fi network.":"The Wi-Fi network “"+gpu.fitted(name,150,13)+"” requires a "+security+" password."
    let lines=wrapped(title,b.w-108,13)
    for (i,line) in lines.prefix(2).enumerated() {gpu.text(line,b.x+84,b.y+29+17*i,13,ink,face:.bold)}
    if other {gpu.text("Enter the name and security type of the network.",b.x+84,b.y+48,11,muted)}
    var y=b.y+80
    func field(_ label:String,_ id:String,_ text:String,hidden:Bool=false) {
        let f=Box(b.x+142,y,b.w-162,24),active=typing==id
        gpu.text(label,f.x-10-gpu.measure(label,13),f.cy,13,ink)
        if active {gpu.rect(f.inset(-3),tint,8,0.4)}
        card(f,5,colors.field.rgb,active ? tint:stroke)
        let shown=hidden ? String(repeating:"•",count:text.count):text
        gpu.clipped(f.inset(3)) {
            let n=gpu.measure(shown,13),x=f.x+7-max(0,n+15-f.w)
            gpu.text(shown,x,f.cy,13,ink)
            if active {gpu.rect(Box(x+n+1,f.cy-8,1,16),tint)}
        }
        button(f){typing=id;choosing=false}
        y+=32
    }
    var pop:Box?
    if other {
        field("Network name:","name",name)
        let f=Box(b.x+142,y,b.w-162,24),label="Security:"
        gpu.text(label,f.x-10-gpu.measure(label,13),f.cy,13,ink)
        card(f,5,colors.key.rgb,colors.keyline.rgb)
        gpu.text(kinds.first{$0.0==security}?.1 ?? "",f.x+9,f.cy,13,ink)
        symbol("up",f.right-12,f.cy-3,10,ink);symbol("down",f.right-12,f.cy+4,10,ink)
        button(f){choosing.toggle()}
        pop=f;y+=32
    }
    if !open {
        field("Password:","secret",secret,hidden:!revealed)
        let tick=Box(b.x+142,y,14,14)
        card(tick,4,revealed ? tint:colors.field.rgb,revealed ? tint:stroke)
        if revealed {symbol("check",tick.cx,tick.cy,11,0xffffff)}
        gpu.text("Show password",tick.right+7,tick.cy,13,ink)
        button(Box(tick.x,tick.y-4,130,22)){revealed.toggle()}
    }
    if refused {gpu.text("Incorrect password. Try again.",b.x+20,b.bottom-31,12,0xff453a)}
    smallButton(b.child(b.w-184,h-42,78,22),"Cancel"){dismissNetwork();secret=""}
    smallButton(b.child(b.w-98,h-42,78,22),"Join",enabled:joinReady,primary:true,sendJoin)
    if choosing,let f=pop {
        let m=Box(f.x,f.y-2,f.w,kinds.count*24+10)
        shadow(m,6);card(m,6,panel,stroke);button(full){choosing=false}
        for (i,kind) in kinds.enumerated() {
            let r=m.child(5,5+i*24,m.w-10,24)
            let over=button(r){security=kind.0;choosing=false;typing=kind.0=="Open" ? "name":typing}
            if over {gpu.rect(r,tint,4)}
            if security==kind.0 {symbol("check",r.x+11,r.cy,12,over ? 0xffffff:ink)}
            gpu.text(kind.1,r.x+24,r.cy,13,over ? 0xffffff:ink)
        }
    }
}
private let kinds=[("Open","None"),("WPA2/WPA3","WPA2/WPA3 Personal"),("WPA3","WPA3 Personal")]
private func advancedSheet(_ area:Box) {
    let saved=network?.saved ?? [],rows=min(7,max(1,saved.count)),h=176+rows*36
    let b=DesktopLayout.constrained(Box(area.cx-245,area.cy-h/2,490,h),to:full)
    shadow(b,12);card(b,12,panel,stroke);button(b){rowMenu=""}
    let top=b.child(20,20,b.w-40,38)
    card(top,7,tile,stroke)
    gpu.text("Wi-Fi MAC address",top.x+10,top.cy,13,ink)
    rightText(network?.services.first{$0.wireless && !$0["mac"].isEmpty}?["mac"] ?? "—",top.right-10,top.cy,200)
    gpu.text("Known Networks",b.x+30,b.y+82,13,ink,face:.bold)
    let list=b.child(20,98,b.w-40,rows*36)
    card(list,7,tile,stroke)
    if saved.isEmpty {gpu.text("No saved Wi-Fi networks",list.x+10,list.cy,13,muted)}
    sheetScroll=min(max(0,saved.count-rows),sheetScroll)
    for (i,s) in saved.dropFirst(sheetScroll).prefix(rows).enumerated() {
        let r=list.child(0,i*36,list.w,36)
        if i>0 {gpu.rect(r.child(10,0,r.w-20,1),stroke)}
        gpu.text(gpu.fitted(s.name,r.w-170,13),r.x+10,r.cy,13,ink)
        if s["auto"]=="yes" {rightText("Auto-Join",r.right-66,r.cy,90)}
        if s["locked"]=="yes" {symbol("lock-solid",r.right-49,r.cy,15,ink)}
        let dots=Box(r.right-34,r.cy-11,22,22)
        dotsButton(dots){rowMenu=s.id;menuAt=dots}
    }
    scrollIndicator(list,sheetScroll*36,(saved.count-rows)*36,inside:true){sheetScroll=($0+18)/36}
    smallButton(b.child(b.w-98,h-42,78,22),"Done",primary:true){dismissNetwork()}
    guard let s=saved.first(where:{$0.id==rowMenu}) else {return}
    let m=Box(menuAt.right-170,menuAt.bottom+2,170,58)
    button(full){rowMenu=""};shadow(m,6);card(m,6,panel,stroke)
    for (i,title) in ["Auto-Join","Remove From List…"].enumerated() {
        let r=m.child(5,5+i*24,m.w-10,24),enabled=i==1 || s["edit"]=="yes"
        let over=enabled && button(r){rowMenu="";dismissNetwork();if i==0 {autoJoin(s)} else {forgetNetwork(s)}}
        if over {gpu.rect(r,tint,4)}
        if i==0 && s["auto"]=="yes" {symbol("check",r.x+11,r.cy,12,over ? 0xffffff:ink)}
        gpu.text(title,r.x+24,r.cy,13,over ? 0xffffff:enabled ? ink:muted)
    }
}
