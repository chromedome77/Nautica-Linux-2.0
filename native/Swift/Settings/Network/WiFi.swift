import PacificNativeKit
import Glibc

/// Network.swift owns the shared state and requests for Settings, the menu bar and Control Center.
enum WifiSheet {
    /// `network` is nil for “Other…”, where the name and the kind of security are typed too.
    case join(AccessPoint?),advanced
}
var wifiSheet:WifiSheet? {
    didSet {if wifiSheet==nil {secret="";revealed=false;rowMenu=""}}
}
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
    let arcs=n.signal(now)?.arcs ?? 0
    return arcs==3 ? "bar-wifi":"wifi-\(arcs)"
}
private func fan(_ point:AccessPoint?)->String {
    guard let arcs=point?.arcs else {return "wifi-0"}
    return arcs==3 ? "wifi":"wifi-\(arcs)"
}
func spinner(_ x:Int,_ y:Int,_ size:Int=16) {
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
    dismissNetwork()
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

private func wifiTitle(_ label:WifiLabel,_ x:Int,_ y:Int,_ width:Int,_ fg:Int,active:Bool=false) {
    let face:Typeface=active ? .semibold:.regular
    let size=label.name.count==1 && TextCluster.isEmoji(label.name.first!) ? (active ? 20:17):active ? 14:13
    let badge=label.suffix.isEmpty ? 0:gpu.measure(label.suffix,11,face:.medium)+14
    guard badge>0,width>=badge+36 else {
        let raw=label.name+(badge>0 ? " ("+label.suffix+")":"")
        gpu.text(gpu.fitted(raw,width,size,face:face),x,y,size,fg,limit:max(0,width),face:face)
        return
    }
    let title=gpu.fitted(label.name,width-badge-9,size,face:face)
    gpu.text(title,x,y,size,fg,face:face)
    let chip=Box(x+gpu.measure(title,size,face:face)+9,y-9,badge,18)
    gpu.rect(chip,fg,6,0.10)
    gpu.text(label.suffix,chip.cx,chip.cy,11,fg,center:true,face:.medium)
}
private func tail(_ r:Box,locked:Bool,_ point:AccessPoint?,_ id:String) {
    if locked {symbol("lock-solid",r.right-80,r.cy,15,ink)}
    symbol(fan(point),r.right-57,r.cy,16,ink)
    let dots=Box(r.right-41,r.cy-11,22,22)
    dotsButton(dots){menuFor=id;popup("wifiMore",dots.x,dots.bottom+2)}
}
/// A Mac shows the button only under the pointer.
private func networkRow(_ r:Box,_ title:String,_ id:String,locked:Bool,_ point:AccessPoint?,saved:NetworkService?=nil,joins:(()->Void)?) {
    button(r){}
    let over=joins != nil && !networkBusy && overlay.isEmpty && r.has(pointerX,pointerY)
    let showAuto=saved?["edit"]=="yes" && r.w>=460
    let edge=r.right-(showAuto ? 217:100)
    if saved?.connected==true {symbol("check-heavy",r.x+24,r.cy,13,0x0a7aff)}
    let textX=r.x+(saved==nil ? 15:40)
    wifiTitle(WifiLabel(title),textX,r.cy,edge-textX-(over ? 86:10),ink)
    if busy==id && networkBusy {spinner(edge-8,r.cy)}
    else if over,let go=joins {smallButton(Box(edge-74,r.cy-11,74,22),"Connect",primary:network?.wifi==nil,go)}
    if let s=saved,showAuto {
        gpu.text("Auto-Join",r.right-202,r.cy,12,muted)
        switchControl(r.right-100,r.cy,s["auto"]=="yes",!networkBusy){autoJoin(s)}
    }
    tail(r,locked:locked,point,id)
}
func wifiGroups(_ data:NetworkReport?)->[ListGroup] {
    var main=ListGroup()
    main.add(49) {r in
        networkBadge("wifi",r.x+27,r.cy)
        gpu.text("Wi-Fi",r.x+52,r.cy,14,ink,face:.medium)
        if networkBusy {spinner(r.right-75,r.cy)}
        switchControl(r.right-14,r.cy,wifiOn,canSwitch && !networkBusy,switchWifi)
    }
    guard let n=data,n.managed,n.radio != "absent" else {
        main.empty(networkFault.isEmpty ? data==nil ? "Looking for the Wi-Fi adapter…":data!.managed ? "This computer has no Wi-Fi adapter.":"NetworkManager is not running.":networkFault)
        return [main]
    }
    if n.radio=="blocked" {main.empty("Wi-Fi is turned off by a switch on this computer.")}
    var groups=[main]
    if let now=n.services.first(where:{$0.wireless && ["Connected","Connecting"].contains($0["state"])}),wifiOn {
        var connected=ListGroup()
        connected.add(67) {r in
            let disc=Box(r.x+14,r.cy-18,36,36)
            gpu.rect(disc,0x0a7aff,18)
            symbol("wifi",disc.cx,disc.cy,23,0xffffff)
            let label=WifiLabel(now.name)
            wifiTitle(label,r.x+62,r.cy-11,r.w-215,ink,active:true)
            let status=label.status(now)
            networkStatus(gpu.fitted(status,r.w-230,12),r.x+63,r.cy+11,online:now.connected)
            if now["locked"]=="yes" {symbol("lock-solid",r.right-135,r.cy,15,ink)}
            if let ap=n.signal(now) {symbol(fan(ap),r.right-111,r.cy,17,ink)}
            smallButton(Box(r.right-88,r.cy-12,74,24),"Details…",enabled:!networkBusy && now.profile,primary:true){details(now)}
        }
        groups.append(connected)
    }
    if wifiOn {
        let saved=n.known
        if !saved.isEmpty {
            var known=ListGroup("Known Networks")
            for s in saved {
                known.add(42) {r in networkRow(r,s.name,s.id,locked:s["locked"]=="yes",n.signal(s),saved:s,joins:s.connected ? nil:{join(s)})}
            }
            groups.append(known)
        }
        var others=ListGroup("Other Networks")
        others.beside={x,y in if scanning {spinner(x,y)}}
        for point in n.nearby {
            others.add(39) {r in networkRow(r,point.name,point.id,locked:point.security != "Open",point,joins:{join(point)})}
        }
        others.add(41) {r in
            gpu.text("Join a hidden network",r.x+15,r.cy,13,ink)
            smallButton(Box(r.right-82,r.cy-11,68,22),"Other…",enabled:!networkBusy){openJoin(nil)}
        }
        groups.append(others)
    }
    var foot=ListGroup()
    foot.add(41) {r in
        gpu.text("Saved networks and Wi-Fi address",r.x+15,r.cy,13,ink)
        smallButton(Box(r.right-104,r.cy-11,90,22),"Advanced…",enabled:!networkBusy){dismissNetwork();wifiSheet = .advanced;sheetScroll=0;rowMenu="";overlay="networkSheet"}
    }
    return groups+[foot]
}

// MARK: The menu bar

private var showLink=false,menuScroll=0
func prepareWifiMenu() {
    showLink=terminal_modifiers()&2 != 0
    unfolded=false
    menuScroll=0
}

func wifiPanel(_ left:Int,_ top:Int) {
    let fg=dark ? 0xf6f6f8:0x19191c,secondary=on("contrast") ? fg:dark ? 0xd2d2da:0x505059
    let w=min(304,width-16),header=46,footer=40
    var body=ListGroup()
    func rule(_ x:Int,_ y:Int) {gpu.rect(Box(x+14,y,w-28,1),fg,0,0.14)}
    func hover(_ r:Box,_ go:@escaping ()->Void) {
        let hit=r.child(6,0,r.w-12,r.h)
        if button(hit,go) {gpu.rect(hit,fg,7,0.08)}
    }
    func entry(_ title:String,_ id:String,_ locked:Bool,_ point:AccessPoint?,_ active:Bool,_ go:@escaping ()->Void) {
        body.add(35) {r in
            let disc=Box(r.x+14,r.cy-13,26,26)
            if !networkBusy {
                hover(r) {
                    if active && (terminal_modifiers()&2 != 0 || !disc.has(pointerX,pointerY)) {
                        showLink.toggle()
                    } else {go()}
                }
            }
            gpu.rect(disc,active ? 0x0a7aff:fg,13,active ? 1:0.11)
            symbol("wifi",disc.cx,disc.cy,17,active ? 0xffffff:fg)
            wifiTitle(WifiLabel(title),r.x+49,r.cy,r.w-115,fg,active:active)
            if busy==id && networkBusy {spinner(r.right-48,r.cy)}
            else if locked {symbol("lock-solid",r.right-48,r.cy,14,fg)}
            if let point=point {
                for i in 0..<3 {
                    let h=5+i*4
                    gpu.rect(Box(r.right-33+i*6,r.cy+6-h,4,h),fg,2,i<point.arcs ? 0.88:0.18)
                }
            }
        }
    }
    if wifiOn,let n=network {
        let known=n.known
        if !known.isEmpty {
            body.add(26) {r in gpu.text("Known Networks",r.x+14,r.cy+1,12,secondary,face:.semibold)}
            for s in known {
                entry(s.name,s.id,s["locked"]=="yes",n.signal(s),s.connected) {
                    if s.connected {busy=s.id;request(["down",s.id])} else {join(s)}
                }
                if showLink && s.connected {
                    let pairs=s.wifiDetails
                    if pairs.isEmpty {
                        body.add(24) {r in gpu.text("Connection details unavailable",r.x+49,r.cy,12,secondary)}
                    } else {
                        for (label,value) in pairs {
                            let wide=gpu.measure(label,12)+gpu.measure(value,12)>w-80
                            body.add(wide ? 38:20) {r in
                                gpu.text(label,r.x+49,r.y+10,12,secondary)
                                let size=wide && gpu.measure(value,12)>r.w-32 ? 10:12
                                gpu.text(value,r.right-18-gpu.measure(value,size),r.bottom-10,size,fg)
                            }
                        }
                        body.add(6){_ in}
                    }
                }
            }
            body.add(9) {r in rule(r.x,r.cy)}
        }
        body.add(32) {r in
            hover(r){unfolded.toggle()}
            gpu.text("Other Networks",r.x+14,r.cy,13,fg,face:.medium)
            symbol(unfolded ? "down":"forward",r.right-25,r.cy,14,secondary)
        }
        if unfolded {
            for point in n.nearby {
                entry(point.name,point.id,point.security != "Open",point,false){overlay="";join(point)}
            }
            body.add(32) {r in
                if !networkBusy {hover(r){openJoin(nil)}}
                gpu.text("Other…",r.x+49,r.cy,13,networkBusy ? secondary:fg)
            }
        }
    } else if !canSwitch {
        let status=network==nil && networkFault.isEmpty ? "Checking…":network?.radio=="blocked" ? "Wi-Fi is blocked by a hardware switch.":network?.managed==false ? "NetworkManager is unavailable.":"No Wi-Fi adapter is available."
        body.add(32) {r in gpu.text(status,r.x+14,r.cy,12,secondary)}
    }
    let total=body.entries.reduce(0){$0+$1.0}
    let visible=min(total,max(0,height-top-header-footer-10)),extra=total-visible
    let b=Box(max(8,min(left,width-w-8)),top,w,header+visible+footer)
    if let theme=titleTheme {titleShadow(b,15);gpu.titleMaterial(b,15,theme,panel:true)} else {
        shadow(b,15);gpu.frost(b,15)
        gpu.rect(b,dark ? 0x18191d:0xf7f7fa,15,dark ? 0.77:0.74)
        gpu.outline(b,15,dark ? 0xffffff:0,dark ? 0.22:0.14)
    }
    button(b){}
    gpu.text("Wi-Fi",b.x+14,b.y+22,14,fg,face:.semibold)
    if networkBusy && busy.isEmpty {spinner(b.right-70,b.y+22)}
    switchControl(b.right-14,b.y+22,wifiOn,canSwitch && !networkBusy,switchWifi)
    let list=b.child(0,header,w,visible)
    menuScroll=min(extra,max(0,menuScroll))
    if visible>0 {
        rule(b.x,list.y-2)
        gpu.clipped(list) {
            var y=list.y-menuScroll
            for (h,draw) in body.entries {
                if y>=list.bottom {break}
                if y+h>list.y {draw(Box(list.x,y,w,h))}
                y+=h
            }
        }
        scrollIndicator(list,menuScroll,extra,inside:true){menuScroll=$0}
    }
    rule(b.x,list.bottom+2)
    let foot=b.child(6,b.h-34,w-12,29)
    let over=button(foot){settingsPage("wifi")}
    if over {gpu.rect(foot,tint,7)}
    gpu.text("Wi-Fi Settings…",b.x+14,foot.cy,13,over ? 0xffffff:fg)
}
private var sheetScroll=0
func scrollWifi(_ step:Int)->Bool {
    if overlay=="widget" && activeWidget == .wifi {menuScroll+=step*35}
    else if overlay=="networkSheet",case .advanced?=wifiSheet {sheetScroll=max(0,sheetScroll+step)}
    else {return false}
    dirty();return true
}

// MARK: Sheets

func wifiKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    if key==0xff1b {
        if !rowMenu.isEmpty {rowMenu=""} else if choosing {choosing=false} else {dismissNetwork()}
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
    button(full){dismissNetwork()}
    let area=isTiled("settings") || page != "settings" ? full:frames["settings"] ?? full
    if case .join(let point)?=wifiSheet {joinSheet(area,point)} else {advancedSheet(area)}
}
private func joinSheet(_ area:Box,_ point:AccessPoint?) {
    let other=point==nil,open=security=="Open"
    let h=other ? 246:190
    let position=SheetPosition.named("wifiJoin")
    let b=position.frame(DesktopLayout.constrained(Box(area.cx-215,area.cy-h/2,430,h),to:full))
    shadow(b,12);card(b,12,panel,stroke);button(b){choosing=false}
    position.handle(b,76)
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
    smallButton(b.child(b.w-184,h-42,78,22),"Cancel"){dismissNetwork()}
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
    let position=SheetPosition.named("wifiAdvanced")
    let b=position.frame(DesktopLayout.constrained(Box(area.cx-245,area.cy-h/2,490,h),to:full))
    shadow(b,12);card(b,12,panel,stroke);button(b){rowMenu=""}
    position.handle(b,60)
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
        wifiTitle(WifiLabel(s.name),r.x+10,r.cy,r.w-170,ink)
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
