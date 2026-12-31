import PacificNativeKit
import Glibc

struct Device {
    /// The page that it was listed for. A number means something else in another list.
    let section:String
    let id,kind,title,identity:String
    let active:Bool,level:Int,muted:Bool
}
private let hostPages=["privacy","games","users","update","energy","language","datetime","sound"]
/// What the host last said about one section. Each keeps its own, because the Sound menu opens above other pages.
private struct HostAnswer {
    var status="Checking…",devices=[Device](),values=[(String,String)]()
}
private var answers=[String:HostAnswer]()
private var hostSection="",hostToken="",lastHost="",inFlight=false,hostTime=0.0
private var hardwareStatus:String {
    get {answers[hostSection,default:HostAnswer()].status}
    set {answers[hostSection,default:HostAnswer()].status=newValue}
}
private var devices:[Device] {
    get {answers[hostSection]?.devices ?? []}
    set {answers[hostSection,default:HostAnswer()].devices=newValue}
}
private var values:[(String,String)] {
    get {answers[hostSection]?.values ?? []}
    set {answers[hostSection,default:HostAnswer()].values=newValue}
}
private var soundPending=false,testingOutput=false
func soundChanged() {
    if hostWanted=="sound" {soundPending=true;dirty()}
}
/// A drag stays with the endpoint where it began, even when the default changes.
private var wanted=[String:Int](),asked:(identity:String,level:Int)?,sliding=false
private var hostWanted:String {
    if ownsSeat && overlay=="widget" && activeWidget == .users {return "users"}
    if (overlay=="widget" && activeWidget == .sound) || (overlay=="controls" && !showModules) {return "sound"}
    if page=="iconpreview" {return "icons"}
    if page=="settings" && hostPages.contains(pane) {return pane}
    return desktopShows(.sound) ? "sound":""
}
func hardwareNavigation(){
    let next=hostWanted
    if inFlight && frame_time()-hostTime>(hostSection=="users" ? 245:["privacy","icons"].contains(hostSection) ? 110:18) {inFlight=false;hardwareStatus="Service timeout."}
    if inFlight {return}
    if next==lastHost {
        if next=="sound" && soundPending && !sliding {requestDevices()}
        return
    }
    if lastHost=="sound" {
        wanted=[:];soundPending=false;sliding=false
        if next.isEmpty {_=sendRecord("hardware","leave")}
    }
    lastHost=next
    if !next.isEmpty {requestDevices()}
}
private func requestDevices(_ item:Device?=nil,_ action:String="") {
    let section=hostWanted
    guard !inFlight,section==lastHost,item==nil || (item?.section==section && hostSection==section) else {return}
    if section=="sound" {
        if let item=item,!devices.contains(where:{$0.identity==item.identity && $0.id==item.id}) {return}
        if item==nil {soundPending=false}
    }
    let packet=item.map{[hostToken,section,$0.id,action]} ?? ["refresh",section]
    inFlight=sendRecord("hardware",packet.joined(separator:"\t"))
    hostSection=section;hostTime=frame_time()
    testingOutput=action=="test"
    asked=item.flatMap{d in Int(action).map{(d.identity,$0)}}
    // The sliders stay where they are while the host answers.
    if section=="sound" && inFlight && !devices.isEmpty {return}
    // A page that was only covered by the Sound menu keeps what it shows until the new answer.
    if item==nil && inFlight && answers[section]?.status=="" {return}
    hardwareStatus=inFlight ? "Checking…":"Service unavailable."
    values=[];devices=[]
    if section=="sound" {wanted=[:]}
}
var iconAuthorization:(enabled:Bool,reason:String) {
    guard hostSection=="icons",hostWanted=="icons",!inFlight else {return (false,"Checking account…")}
    if !hardwareStatus.isEmpty {return (false,"Refresh to check access")}
    if devices.first?.active==true {return (true,"For all Pacific accounts")}
    return (false,values.first?.1=="Admin" ? "System package required":"Administrator required")
}
func setSystemIcons(_ pack:IconPack) {
    guard iconAuthorization.enabled,let device=devices.first,device.kind=="icons" else {return}
    let title="Make "+pack.title+" the computer default?"
    showPrompt(title,"Type ICONS to confirm. Personal choices stay in place.","Continue",""){text in
        guard text=="ICONS" else {return "Type ICONS exactly."}
        guard page=="iconpreview",!inFlight,devices.first?.title==device.title else {return "Reopen Icon Studio and try again."}
        requestDevices(device,pack.rawValue)
        return nil
    }
}
var userListReady:Bool {ownsSeat && hostSection=="users" && !inFlight && hardwareStatus.isEmpty}
func usersPane()->[PrefSection] {
    userSections(answers["users"]?.status ?? "Checking…",inFlight,hostToken){requestDevices()}
}
func editUser(_ token:String,_ action:String,_ uid:String,_ value:String) {
    guard !inFlight,hostSection=="users",hostWanted=="users",token==hostToken,
          sendRecord("hardware",[token,"users",action,uid,value].joined(separator:"\t")) else {
        complain("Refresh Users and try again.");return
    }
    hostTime=frame_time();inFlight=true;hardwareStatus="Waiting for confirmation…"
}
func receiveHardware(){
    let rows=readRows("/run/hardware/status"),sent=asked
    inFlight=false;asked=nil
    values=[];devices=[]
    guard let h=rows.first,h.count==4,h[0]=="status",h[1].count==24,h[2]==hostSection else {
        hardwareStatus="Couldn’t read the device list.";return
    }
    hardwareStatus=h[3];hostToken=h[1]
    if hostSection=="users" {receiveUsers(rows);return}
    for row in rows.dropFirst(){
        if row.count==3 && row[0]=="value" {values.append((row[1],row[2]))}
        if row.count==(hostSection=="sound" ? 8:7) && row[0]=="device" {
            devices.append(Device(section:hostSection,id:row[1],kind:row[2],title:row[3],identity:row.count==8 ? row[7]:"",active:row[4]=="1",level:Int(row[5]) ?? -1,muted:row[6]=="1"))
        }
    }
    if hostSection=="sound" {
        if h[3].isEmpty {
            wanted=wanted.filter{pair in devices.contains{$0.active && $0.identity==pair.key}}
            if let sent=sent,wanted[sent.identity]==sent.level,!sliding {
                wanted[sent.identity]=nil
                if sent.identity==soundDevice()?.identity {hear(.volume)}
            }
        } else {
            wanted=[:]
            if devices.isEmpty && h[3].hasPrefix("Couldn’t apply") {soundPending=true}
        }
        let mic=soundDevice("source")
        checkInputMeter(mic?.muted==true || mic?.level==0 ? nil:mic?.identity)
        pushLevel()
    }
    if hostSection=="icons" {
        if let device=devices.first,device.kind=="icons",let pack=IconPack(rawValue:device.title) {
            systemIcons=pack;refreshIconStyle()
        } else {complain("Computer default unchanged. Reopen Icon Studio to check access.")}
    }
}

// MARK: Volume

private var soundBlue:Int {dark ? 0x70b6ff:0x075cbd}

private func soundRow(_ d:Device)->PrefRow {
    {r in
        let output=d.kind=="sink",blue=0x0969da
        let disc=Box(r.x+13,r.cy-11,22,22),b=Box(r.right-95,r.cy-13,82,26)
        let icon=output ? "speaker-3":"microphone"
        gpu.rect(disc,d.active ? blue:colors.track.rgb,11)
        symbol(icon,disc.cx,disc.cy,14,d.active ? 0xffffff:muted)
        let start=disc.right+10
        let badge=d.active ? (b.x-start>244 ? 82:28):0
        let name=gpu.fittedMiddle(d.title,b.x-start-badge-12,13)
        gpu.text(name,start,r.cy,13,d.active ? ink:muted)
        let scope=windowScope(drawing)
        if !d.active {
            let over=controlButton(r,ControlID(scope,"use."+d.identity),.button,"Use "+d.title,enabled:!inFlight){selectAudio(d)}
            keyFace(b,!inFlight,false)
            if over {gpu.rect(b,ink,6,0.08)}
            gpu.text("Use",b.cx,b.cy,13,inFlight ? muted:ink,center:true,face:.medium)
            return
        }
        symbol("check-heavy",b.x-badge+6,r.cy,13,soundBlue)
        if badge>28 {gpu.text("Selected",b.x-badge+18,r.cy,13,soundBlue,face:.medium)}
        let playing=output && inFlight && testingOutput
        let unavailable=d.muted ? "Muted":d.level==0 ? "0%":nil
        let (label,enabled)=output ? (playing ? "Playing…":unavailable ?? "Test",!inFlight && unavailable==nil):inputTest(unavailable)
        let over=controlButton(b,ControlID(scope,"test."+d.kind),.button,label+" · "+d.title,enabled:enabled){
            if output {requestDevices(d,"test")} else {testInput(d.identity)}
        }
        if enabled || playing {
            gpu.rect(b,blue,6,output ? 1:0.15)
            if !output {gpu.outline(b,6,soundBlue,0.65)}
            if over {gpu.rect(b,ink,6,0.08)}
        } else {keyFace(b,false,false)}
        let fg=enabled || playing ? (output ? 0xffffff:soundBlue):muted
        gpu.text(label,b.cx,b.cy,13,fg,center:true,face:.medium)
    }
}


/// The device in use, once the host has listed it.
func soundDevice(_ kind:String="sink")->Device? {hostSection=="sound" ? devices.first{$0.kind==kind && $0.active}:nil}
var soundOutputs:[Device] {hostSection=="sound" ? devices.filter{$0.kind=="sink"}:[]}
var soundTrouble:String {
    if hostSection != "sound" || inFlight {return "Looking for devices…"}
    if !hardwareStatus.isEmpty {return "Audio service unavailable"}
    return soundOutputs.isEmpty ? "No output connected":"Choose an output"
}
func shownLevel(_ d:Device)->Int {min(100,max(0,wanted[d.identity] ?? d.level))}
func chooseLevel(_ device:Device,_ level:Int) {
    guard let d=devices.first(where:{$0.active && $0.identity==device.identity}),hostWanted=="sound" else {return}
    sliding=true
    guard (wanted[d.identity] ?? d.level) != level || (d.muted && level>0) else {return}
    wanted[d.identity]=level;pushLevel()
}
private func pushLevel() {
    guard !inFlight,hostWanted=="sound" else {return}
    for (identity,level) in wanted {
        guard let d=devices.first(where:{$0.identity==identity && $0.active}) else {wanted[identity]=nil;continue}
        if d.level==level && (level==0 || !d.muted) {
            if !sliding {wanted[identity]=nil}
            continue
        }
        requestDevices(d,String(level));return
    }
}
func volumeLift() {
    guard sliding else {return}
    sliding=false
    if inFlight {return}
    let settled=soundDevice().map {wanted[$0.identity]==$0.level} ?? false
    pushLevel()
    if settled {hear(.volume)}
}
func muteOutput() {if let d=soundDevice() {requestDevices(d,"mute")}}
func selectAudio(_ d:Device) {
    if !d.active {
        if d.kind=="source" {checkInputMeter(nil)}
        wanted=[:];requestDevices(d,"select")
    }
}
func levelBar(_ rail:Box,_ fg:Int,_ icon:String,_ value:Int?,_ change:@escaping (Int)->Void) {
    let r=rail.h/2,run=max(1,rail.w-rail.h)
    gpu.rect(rail,fg,r,0.14)
    if let value {
        let thumb=Box(rail.x+run*min(100,max(0,value))/100,rail.y,rail.h,rail.h)
        gpu.rect(Box(rail.x,rail.y,thumb.right-rail.x,rail.h),0xffffff,r)
        gpu.rect(thumb.inset(-1).offset(0,1),0,r+1,0.11)
        gpu.rect(thumb,0xffffff,r);gpu.outline(thumb,r,0,0.17)
        slider(rail){x in change(min(100,max(0,((x-r)*100+run/2)/run)))}
    }
    gpu.outline(rail,r,0,0.16)
    gpu.icon(icon,rail.x+r+1,rail.cy,rail.h*7/11,value==nil ? muted:0x77777d)
}
func volumeBar(_ rail:Box,_ fg:Int) {
    let device=soundDevice()
    let level:Int?=device.flatMap{d in d.level<0 ? nil:(d.muted && wanted[d.identity]==nil ? 0:shownLevel(d))}
    levelBar(rail,fg,level==nil || level==0 ? "pk-speaker-off":"pk-speaker-3",level) {value in
        if let device {chooseLevel(device,value)}
    }
}
func soundPanel(_ left:Int,_ top:Int) {
    let outputs=soundOutputs,known=soundDevice(),fg=dark ? 0xf6f6f8:0x19191c
    let limit=max(1,(height-top-190)/30)
    let rows=max(1,min(limit,outputs.count)),w=299,h=74+27+rows*30+8+36+37
    let b=Box(max(6,min(left,width-w-8)),top,w,h)
    if let theme=titleTheme {titleShadow(b,13);gpu.titleMaterial(b,13,theme,panel:true)} else {
        shadow(b,13);gpu.frost(b,13)
        gpu.rect(b,dark ? 0x18191d:0xf3f3f6,13,dark ? 0.68:0.65)
        gpu.outline(b,13,dark ? 0xffffff:0,0.23)
    }
    button(b){}
    func line(_ y:Int) {gpu.rect(Box(b.x+14,b.y+y,w-28,1),dark ? 0xffffff:0,0,dark ? 0.13:0.12)}
    gpu.text("Sound",b.x+14,b.y+21,13,fg,face:.bold)
    if let d=known {
        let words=d.muted ? "Muted":"\(shownLevel(d))%"
        gpu.text(words,b.right-14-gpu.measure(words,12),b.y+21,12,muted)
    }
    volumeBar(Box(b.x+14,b.y+39,w-28,22),fg)
    line(74)
    gpu.text("Output",b.x+14,b.y+89,11,muted,face:.bold)
    var y=b.y+101
    var listed=Array(outputs.prefix(limit))
    if let selected=known,!listed.contains(where:{$0.active}) {listed[listed.count-1]=selected}
    for d in listed {
        let r=Box(b.x+6,y,w-12,30)
        if button(r,{selectAudio(d)}) {gpu.rect(r,fg,7,0.08)}
        let disc=Box(r.x+8,r.cy-11,22,22)
        gpu.rect(disc,d.active ? tint:fg,11,d.active ? 1:0.13)
        symbol("speaker-3",disc.cx,disc.cy,13,d.active ? 0xffffff:fg)
        gpu.text(gpu.fitted(d.title,r.w-50,13),r.x+38,r.cy,13,fg)
        y+=30
    }
    if outputs.isEmpty {
        gpu.text(gpu.fitted(soundTrouble,w-28,13),b.x+14,y+15,13,fg);y+=30
    }
    line(y+4-b.y)
    let mute=Box(b.x+6,y+8,w-12,34)
    if known != nil,button(mute,muteOutput) {gpu.rect(mute,fg,7,0.08)}
    gpu.text("Mute",b.x+14,mute.cy,13,fg,alpha:known==nil ? 0.45:1)
    let track=Box(b.right-14-Metric.switchWidth,mute.cy-Metric.switchHeight/2,Metric.switchWidth,Metric.switchHeight),on=known?.muted==true
    gpu.rect(track,on ? tint:colors.track.rgb,8)
    gpu.rect(Box(on ? track.right-14:track.x+1,track.y+1,13,13),0xffffff,7)
    line(mute.bottom+3-b.y)
    let foot=Box(b.x+6,mute.bottom+6,w-12,28)
    let over=button(foot){settingsPage("sound")}
    if over {gpu.rect(foot,tint,7)}
    gpu.text(outputs.count>limit ? "All Outputs in Sound Settings…":"Sound Settings…",b.x+14,foot.cy,13,over ? 0xffffff:fg)
}
func hostSections()->[PrefSection] {
    guard hostPages.contains(pane) else {return []}
    // Shadows the current section, which is Sound while its menu is open above this page.
    guard let shown=answers[pane] else {return [("",[readout("Checking…","")])]}
    let hardwareStatus=shown.status,devices=shown.devices,values=shown.values
    var groups=[PrefSection]()
    let label=hardwareStatus.isEmpty ? ["privacy":"Account protection","update":"Local package information","games":"Gaming software","users":"Local accounts","energy":"Power profiles","sound":"Audio devices","language":"Host format","datetime":"System clock"][pane] ?? "Devices":hardwareStatus
    let refresh=prefAction(label,"Refresh",enabled:!inFlight){requestDevices()}
    groups.append(("",[refresh]+values.map{readout($0.0,$0.1)}))
    if pane=="sound" {
        if devices.isEmpty && !hardwareStatus.isEmpty {return groups}
    } else if inFlight || !hardwareStatus.isEmpty {return groups}
    if pane=="privacy",let device=devices.first(where:{$0.kind=="protection"}) {
        let modes=["High","Medium","Off"]
        let row=segmented("Admin prompts",modes,modes.firstIndex(of:device.title) ?? 0){i in
            let mode=modes[i]
            if mode==device.title {return}
            showPrompt("Change protection to "+mode+"?","Type "+mode+" to continue. Administrator authentication follows.","Continue",""){text in
                guard text==mode else {return "Type "+mode+" exactly."}
                guard !inFlight && pane=="privacy" else {return "Refresh and try again."}
                requestDevices(device,mode)
                return nil
            }
        }
        groups.append(("User Account Control",[row,
          readout("High","Type UPDATE and authenticate"),
          readout("Medium","Confirm and authenticate"),
          readout("Off","Administrator authentication still required")]))
    } else if pane=="sound" {
        for (kind,title) in [("sink","Output"),("source","Input")] {
            let available=devices.filter{$0.kind==kind}
            var rows=available.map(soundRow)
            if let d=available.first(where:{$0.active}) {
                if d.level>=0 {
                    rows.append(prefScale(title+" volume",shownLevel(d),0,100,"%"){chooseLevel(d,$0)})
                }
                rows.append(prefSwitch("Mute",d.muted){requestDevices(d,"mute")})
                if kind=="source" {rows.append(inputMeter)}
            }
            groups.append((title,rows.isEmpty ? [readout("No device available","")]:rows))
        }
        let streams=devices.filter{$0.kind=="sink-input" && $0.level>=0}
        var names=[String:Int]()
        var apps=[PrefRow]()
        for d in streams {
            let number=names[d.title,default:0]+1
            names[d.title]=number
            let name=number==1 ? d.title:d.title+" (\(number))"
            apps.append(prefScale(name,shownLevel(d),0,100,"%"){chooseLevel(d,$0)})
            apps.append(prefSwitch("Mute "+name,d.muted){requestDevices(d,"mute")})
        }
        groups.append(("App Volume",apps.isEmpty ? [readout("No apps playing audio","")]:apps))
    } else if pane=="energy" && !devices.isEmpty {
        groups.append(("",devices.map{d in prefAction(d.title,d.active ? "Selected":"Use",enabled:!d.active){requestDevices(d,"select")}}))
    }
    return groups
}
