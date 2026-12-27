import PacificNativeKit
import Glibc

private var report:FirewallReport?
private var lastPane="",pendingRequest="",fault=""
private var requestedAt=0.0
private var busy:Bool {!pendingRequest.isEmpty}
private var editable:Bool {!busy && fault.isEmpty && report?.editable==true}
private var status:String {
    if busy {return pendingRequest=="refresh" || pendingRequest.hasPrefix("zone") ? "Checking…":"Waiting for authorization…"}
    return fault.isEmpty ? report?.status ?? "Unavailable":"Unavailable"
}

func firewallNavigation(_ name:String) {
    guard name != lastPane else {return}
    lastPane=name
    if ["firewall","network","privacy"].contains(name) && !busy {requestFirewall()}
}
func sendRecord(_ service:String,_ value:String)->Bool {
    sendSetting(service,value+"\u{1e}")
}
func sendSetting(_ service:String,_ value:String)->Bool {
    let fd=open("/run/"+service+"/request",O_WRONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)
    guard fd>=0 else {return false}
    defer {_=close(fd)}
    let count=value.utf8.count
    guard count<=4096,value.withCString({write(fd,$0,count)})==count else {return false}
    return true
}
private func requestFirewall(_ value:String="refresh") {
    guard !busy else {return}
    fault="The host firewall service is unavailable."
    guard sendSetting("firewall",value) else {return}
    pendingRequest=value;requestedAt=frame_time();fault=""
}
func receiveFirewall() {
    pendingRequest=""
    report=FirewallReport(readRows("/run/firewall/status"))
    if let note=report?.note,!note.isEmpty {postNotice("Firewall",note,"settings:firewall")}
    fault=report==nil ? "Couldn’t read the host firewall configuration.":""
    if overlay=="firewallSheet" || overlay=="firewallPresets" {overlay=""}
}

private func badge(_ x:Int,_ y:Int,_ size:Int) {
    gpu.rect(Box(x-size/2,y-size/2,size,size),0xff9500,size/4)
    gpu.icon("pref-firewall",x,y,size*3/4)
}
func firewallLink(_ b:Box,_ offset:Int,grouped:Bool=false) {
    let row=b.child(0,offset,b.w,50)
    let over=button(row){settingsPage("firewall")}
    if !grouped {card(row,8,tile,stroke)}
    if over {gpu.rect(row,ink,8,0.04)}
    badge(row.x+26,row.cy,26)
    gpu.text("Firewall",row.x+51,row.cy,14,ink)
    gpu.text(status,row.right-40-gpu.measure(status,13),row.cy,13,muted)
    symbol("forward",row.right-19,row.cy)
}
func smallButton(_ b:Box,_ label:String,enabled:Bool=true,primary:Bool=false,_ action:@escaping ()->Void) {
    let over=enabled && button(b,action)
    if primary && enabled {gpu.rect(b,tint,6)}
    else {card(b,6,colors.key.rgb,colors.keyline.rgb)}
    if over {gpu.rect(b,ink,6,0.08)}
    gpu.text(label,b.cx,b.cy,13,enabled ? (primary ? 0xffffff:ink):muted,center:true,face:.medium)
}
private func serviceDescription(_ info:FirewallReport)->String {
    switch info.state {
    case "on":return "UFW service active  ·  Enabled in configuration"
    case "off":return "UFW service inactive  ·  Disabled in configuration"
    case "firewalld","nftables":return "Manage this firewall with "+info.state+"."
    case "missing":return "This panel requires UFW on the host."
    default:
        let configured=info.enabled=="yes" ? "Enabled":info.enabled=="no" ? "Disabled":"Unknown"
        return "UFW service "+info.service+"  ·  Configuration "+configured.lowercased()
    }
}

func firewallPane(_ b:Box) {
    if busy && frame_time()-requestedAt>(pendingRequest=="refresh" ? 18:150) {
        pendingRequest="";fault="No response from the host. Check again."
    }
    let info=report
    let current=info?.state=="on"
    let rows=info?.rules ?? [],programs=info?.listeners ?? []
    let other=["firewalld","nftables","missing"].contains(info?.state ?? "")
    let zoned=info?.zone.isEmpty==false
    let detailHeight=zoned ? 35+max(1,rows.count)*44:other || info==nil ? 0:158+max(1,rows.count)*52+max(1,programs.count)*50
    let extra=max(0,226+detailHeight-b.h)
    maxScroll=(extra+23)/24
    let offset=min(extra,scroll*24)
    let pane=b.offset(0,44-offset)
    gpu.clipped(b) {
        let monitor=pane.child(0,-44,b.w,36)
        card(monitor,9,tile,stroke)
        gpu.text("Traffic Monitor",monitor.x+14,monitor.cy,13,ink,face:.medium)
        smallButton(monitor.child(monitor.w-139,5,129,26),"Live & History…",primary:true){settingsPage("traffic")}
        if let info=info,zoned {
            zonePane(info,pane,busy,status,editable,request:requestFirewall,port:{startException(nil)},confirm:confirmFirewall)
            return
        }
        let summary=pane.child(0,0,b.w,76)
        card(summary,10,tile,stroke)
        badge(summary.x+35,summary.cy,42)
        gpu.text("Firewall",summary.x+70,summary.y+24,15,ink,true)
        let detail=info.map(serviceDescription) ?? "Checking host settings…"
        gpu.text(gpu.fitted(detail,summary.w-188,12),summary.x+70,summary.y+50,12,muted)
        let track=summary.child(summary.w-46,17,32,18)
        if editable {
            gpu.rect(track,current ? tint:colors.track.rgb,9)
            gpu.rect(track.child(current ? 15:1,1,16,16),0xffffff,8)
            button(track.inset(-8)){reviewToggle(current)}
        }
        let right=summary.right-(editable ? 60:16)
        let dot=current && !busy && fault.isEmpty ? 0x30b75a:muted
        let sx=right-gpu.measure(status,13,face:.medium)
        if !busy && (info?.state=="on" || info?.state=="off") {gpu.rect(Box(sx-15,summary.y+22,8,8),dot,4)}
        gpu.text(status,sx,summary.y+26,13,muted,face:.medium)
        smallButton(summary.child(summary.w-108,41,94,25),"Check Again",enabled:!busy){requestFirewall()}
        let notice = !fault.isEmpty ? fault:busy ? "Reading the host configuration. Changes require administrator approval.":
            info?.note.isEmpty==false ? info!.note:other ? "Read only. Check for an unavailable or conflicting firewall service.":
            info?.complete==false ? "Rule data is incomplete. Changes are disabled.":
            !editable ? "Read only. Check the UFW service and the installed Pacific firewall helper.":
            "Changes affect the host computer and require administrator approval."
        gpu.text(gpu.fitted(notice,b.w-16,12),pane.x+7,pane.y+95,12,muted)
        guard let info=info,!other else {return}
        let defaults=pane.child(0,116,pane.w,46)
        card(defaults,8,tile,stroke)
        gpu.text("Default incoming policy",defaults.x+15,defaults.cy,13,ink)
        let open=info.policy=="ACCEPT"
        let policy=["DROP":"Block","REJECT":"Reject","ACCEPT":"Allow"][info.policy] ?? "Unknown"
        let families=info.ipv6=="yes" ? "IPv4 & IPv6":info.ipv6=="no" ? "IPv4 only":"IP versions unknown"
        let value=policy+"  ·  "+families
        gpu.text(value,defaults.right-gpu.measure(value,13)-(open && editable ? 109:15),defaults.cy,13,muted)
        if open && editable {smallButton(defaults.child(b.w-92,10,78,26),"Block…"){reviewPolicy()}}
        var y=defaults.bottom+32
        gpu.text("Firewall Rules",b.x+3,y,14,ink,true)
        let add=Box(b.right-77,y-13,77,26)
        smallButton(add,"Add…",enabled:editable){popup("firewallPresets",add.right,add.bottom+3)}
        y+=22
        let rules=Box(b.x,y,b.w,max(1,rows.count)*52)
        card(rules,9,tile,stroke)
        if rows.isEmpty {gpu.text(info.complete ? "No saved user rules":"Rules unavailable",b.x+15,y+26,13,muted)}
        for (i,r) in rows.enumerated() {
            let row=rules.child(0,52*i,b.w,52)
            if row.bottom<=b.y || row.y>=b.bottom {continue}
            if i>0 {gpu.rect(row.child(14,0,b.w-28,1),stroke)}
            let word=["deny":"Deny","reject":"Reject","limit":"Limit","allow":"Allow"][r.action] ?? "Custom"
            gpu.text(gpu.fitted(r.title,b.w-195,13,face:.medium),b.x+15,row.cy-10,13,ink,face:.medium)
            gpu.text(gpu.fitted(r.detail,b.w-124,12),b.x+15,row.cy+10,12,muted)
            gpu.text(word,row.right-106-gpu.measure(word,12),row.cy-10,12,muted)
            if !r.id.isEmpty {smallButton(row.child(b.w-95,13,81,26),"Remove…",enabled:editable){reviewRemoval(r)}}
        }
        y=rules.bottom+31
        gpu.text("Programs Listening for Connections",b.x+3,y,14,ink,true)
        y+=21
        let listeners=Box(b.x,y,b.w,max(1,programs.count)*50)
        card(listeners,9,tile,stroke)
        if programs.isEmpty {
            gpu.text(info.listenersAvailable ? "No matching programs":"Program information unavailable",b.x+15,y+25,13,muted)
        }
        for (i,service) in programs.enumerated() {
            let row=listeners.child(0,i*50,b.w,50)
            if row.bottom<=b.y || row.y>=b.bottom {continue}
            if i>0 {gpu.rect(row.child(14,0,b.w-28,1),stroke)}
            gpu.text(gpu.fitted(service.name,row.w-132,13),row.x+15,row.cy-9,13,ink)
            gpu.text(service.detail,row.x+15,row.cy+10,12,muted)
            smallButton(row.child(b.w-90,12,76,26),"Allow…",enabled:editable){startException(service)}
        }
        gpu.text("Listening ports alone don’t establish whether another device can connect.",b.x+6,listeners.bottom+19,12,muted)
    }
    if extra>0 {
        let length=max(20,b.h*b.h/(b.h+extra))
        let top=b.y+(b.h-length)*offset/extra
        gpu.rect(Box(b.right+6,top,6,max(20,length)),muted,3,0.6)
        button(Box(b.right+2,b.y,14,b.h)){
            slide={_ in scroll=min(maxScroll,max(0,(pointerY-b.y-length/2)*maxScroll/max(1,b.h-length)))}
            slide?(pointerX)
        }
    }
}

private struct Draft {
    var preset:FirewallService?
    var name="",ports="",kind=0,field=0,scope=""
    var service:FirewallService? {
        if let preset=preset {return preset}
        guard let list=FirewallForm.ports(ports) else {return nil}
        let title=name.isEmpty ? "Custom ports":name
        let protocols=kind==2 ? ["tcp","udp"]:[kind==0 ? "tcp":"udp"]
        return FirewallService(title,protocols.map{$0+":"+list})
    }
}

private struct Review {
    let title:String
    let lines,fields:[String]
    let token:String
}
private var draft=Draft(),review:Review?

func firewallPresets() {
    guard let report=report,editable else {return}
    let w=290,h=(report.presets.count+1)*28+21
    let b=Box(menuX-w,max(34,min(height-h-12,menuY)),w,h)
    shadow(b);gpu.frost(b,10);gpu.paint(b,colors.menu,10);rim(b,10);button(b){}
    for i in 0...report.presets.count {
        let preset=i==report.presets.count ? nil:report.presets[i]
        let r=b.child(5,5+i*28+(preset==nil ? 10:0),w-10,28)
        if preset==nil {gpu.rect(r.child(10,-5,r.w-20,1),stroke)}
        let over=button(r){startException(preset)}
        if over {gpu.rect(r,tint,5)}
        gpu.text(preset?.name ?? "Other Ports…",r.x+10,r.cy,13,over ? 0xffffff:ink)
    }
}

private func startException(_ service:FirewallService?) {
    guard editable else {return}
    var value=service
    if let s=service,!FirewallForm.validName(s.name) {value=FirewallService("Local service",s.ports)}
    draft=Draft(preset:value,scope:report?.networks.isEmpty==false ? "local":"")
    if report?.zone.isEmpty==false {draft.field=1;draft.scope="zone"}
    review=nil;overlay="firewallSheet";dirty()
}
private func confirmFirewall(_ title:String,_ lines:[String],_ fields:[String]) {
    guard editable,let info=report else {return}
    review=Review(title:title,lines:lines,fields:fields,token:info.token)
    overlay="firewallSheet";dirty()
}
private func reviewToggle(_ current:Bool) {
    confirmFirewall(current ? "Turn off the firewall?":"Turn on the firewall?",
        current ? ["This disables UFW now and at startup.","Other devices may reach programs on this computer."]:
        ["UFW will apply its saved rules now and at startup.","Existing remote connections may be interrupted."],[current ? "off":"on"])
}
private func reviewPolicy() {
    confirmFirewall("Block unmatched incoming connections?",["The default incoming policy will change to deny.","Existing user rules will stay in place."],["close"])
}
private func reviewRemoval(_ r:FirewallRule) {
    confirmFirewall("Remove this firewall rule?",[r.title,r.detail,"Removing a "+r.action+" rule can change who may connect."],["remove",r.id])
}
private func reviewException() {
    guard let s=draft.service,FirewallForm.validName(s.name),!draft.scope.isEmpty,let info=report else {return}
    if !info.zone.isEmpty {
        guard let spec=zonePort else {return}
        let effect=info.permanent ? "Saved for the next reload or restart.":"Active now until the next reload or restart."
        confirmFirewall("Allow this port?",["Zone "+info.zone,spec,effect,"Devices in this zone may be able to connect."],["port",spec])
        return
    }
    let scope=draft.scope=="local" ? info.networks:"Anyone on any network"
    confirmFirewall("Allow incoming connections?",[s.name,s.detail,scope],["allow",draft.scope,s.name]+s.ports)
}
private func submitReview(_ choice:Review) {
    guard editable,report?.token==choice.token else {return}
    review=nil;overlay=""
    requestFirewall(([choice.token]+choice.fields).joined(separator:"\t"))
}

private var zonePort:String? {
    guard draft.kind<2,let s=FirewallForm.ports(draft.ports),!s.contains(",") else {return nil}
    return s.split(separator:":").joined(separator:"-")+(draft.kind==0 ? "/tcp":"/udp")
}
func firewallKey(_ key:Int32,_ code:Int32,_ commandKey:Bool) {
    defer {dirty()}
    if key==0xff1b {review=nil;overlay="";return}
    // A second Return from key repeat must never submit a host change.
    if review != nil {return}
    if key==0xff0d {reviewException();return}
    guard draft.preset==nil else {return}
    if key==0xff09 {if report?.zone.isEmpty != false {draft.field=1-draft.field};return}
    var value=draft.field==0 ? draft.name:draft.ports
    if key==0xff08 {if !value.isEmpty {value.removeLast()}}
    else {
        let addition=commandKey && key==118 ? pasteboard:!commandKey && code>=32 && code<127 ? Unicode.Scalar(Int(code)).map(String.init) ?? "":""
        guard !addition.isEmpty,addition.count+value.count<=60 else {return}
        if draft.field==0 {
            guard FirewallForm.validName(value+addition) else {return}
        } else if !addition.allSatisfy({$0.isASCII && ($0.isNumber || ", :-".contains($0))}) {return}
        value+=addition
    }
    if draft.field==0 {draft.name=value} else {draft.ports=value}
}

func firewallSheet() {
    guard let info=report else {return}
    if let choice=review {
        var lines=[String]()
        for line in choice.lines {
            var part=""
            for char in line {
                if gpu.measure(part+String(char),13)>490 {lines.append(part);part=""}
                part.append(char)
            }
            lines.append(part)
        }
        let h=156+lines.count*26
        let b=Box(width/2-270,(height-h)/2,540,h)
        sheet(b);button(b){}
        badge(b.x+36,b.y+36,34)
        gpu.text(choice.title,b.x+65,b.y+35,16,ink,true)
        for (i,text) in lines.enumerated() {gpu.text(text,b.x+24,b.y+77+i*26,13,ink)}
        gpu.text("Your host will ask for administrator approval.",b.x+24,b.bottom-76,12,muted)
        let cancel=choice.fields.first=="allow" || choice.fields.first=="port"
        smallButton(b.child(300,b.h-50,92,28),cancel ? "Back":"Cancel"){review=nil;if !cancel {overlay=""}}
        smallButton(b.child(400,b.h-50,118,28),"Apply",primary:true){submitReview(choice)}
        return
    }
    let zoned = !info.zone.isEmpty
    let custom=draft.preset==nil
    let b=FirewallForm.bounds(in:full,custom:custom)
    sheet(b);button(b){}
    badge(b.x+37,b.y+35,32)
    gpu.text("Let Other Devices Connect",b.x+65,b.y+25,15,ink,true)
    gpu.text("Allow a service through this computer’s firewall.",b.x+65,b.y+46,13,muted)
    let form=b.child(20,74,500,custom ? 147:97)
    card(form,9,tile,stroke)
    for i in 0...1 {
        let r=form.child(14,i*49,form.w-28,48)
        if i==1 {gpu.rect(r.child(0,0,r.w,1),stroke)}
        gpu.text(i==0 ? (zoned ? "Zone":"Name"):"Ports",r.x,r.cy,13,ink)
        if i==0 && zoned {
            let text=info.zone+"  ·  "+(info.permanent ? "Saved":"Runtime")
            gpu.text(text,r.right-gpu.measure(text,13),r.cy,13,muted)
            continue
        }
        if let service=draft.preset {
            let value=i==0 ? service.name:service.detail
            gpu.text(value,r.right-gpu.measure(value,13),r.cy,13,muted)
        } else {
            let field=r.child(123,10,r.w-123,28)
            let active=draft.field==i
            let text=i==0 ? draft.name:draft.ports
            if active {gpu.rect(field.inset(-2),tint,8,0.38)}
            card(field,6,colors.field.rgb,active ? tint:stroke)
            gpu.clipped(field.inset(5)) {
                let length=gpu.measure(text,13)
                let x=field.x+8-max(0,length+18-field.w)
                gpu.text(text.isEmpty ? (i==0 ? "Service name (optional)":"22 or 8000-8010"):text,x,field.cy,13,text.isEmpty ? muted:ink)
                if active {gpu.rect(Box(x+length,field.y+6,1,16),tint)}
            }
            button(field){draft.field=i}
        }
    }
    if custom {
        gpu.rect(form.child(14,98,472,1),stroke)
        gpu.text("Protocol",form.x+14,form.y+123,13,ink)
        for (i,name) in (zoned ? ["TCP","UDP"]:["TCP","UDP","TCP and UDP"]).enumerated() {
            let r=form.child(137+i*118,109,113,27)
            smallButton(r,name,primary:i==draft.kind){draft.kind=i}
        }
    }
    let who=Box(form.x,form.bottom+15,form.w,51)
    card(who,9,tile,stroke)
    gpu.text("Who may connect",who.x+14,who.cy,13,ink)
    if zoned {
        gpu.text("Devices in "+info.zone,who.x+178,who.cy,13,muted,limit:300)
        gpu.text("Enter one port or an ascending range from 1 to 65535.",who.x+9,who.bottom+18,12,muted)
        smallButton(b.child(310,b.h-47,91,28),"Cancel"){overlay=""}
        smallButton(b.child(409,b.h-47,111,28),"Review…",enabled:zonePort != nil,primary:true){reviewException()}
        return
    }
    let local=who.child(171,12,196,27)
    smallButton(local,"Devices on this network",enabled:!info.networks.isEmpty,primary:draft.scope=="local"){draft.scope="local"}
    smallButton(who.child(374,12,112,27),"Anyone",primary:draft.scope=="any"){draft.scope="any"}
    let note=draft.scope=="local" ? info.networks:draft.scope.isEmpty ? "No local network detected. Select Anyone only for public access.":"All networks, including public networks."
    gpu.text(gpu.fitted(note,482,12),who.x+9,who.bottom+18,12,muted)
    let valid=draft.service.map{FirewallForm.validName($0.name)} ?? false
    if !draft.ports.isEmpty && !valid {gpu.text("Use ports 1–65535 or ascending ranges.",b.x+21,b.bottom-33,12,muted)}
    smallButton(b.child(310,b.h-47,91,28),"Cancel"){overlay=""}
    smallButton(b.child(409,b.h-47,111,28),"Review…",enabled:valid && !draft.scope.isEmpty,primary:true){reviewException()}
}
