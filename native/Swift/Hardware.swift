import PacificNativeKit
import Glibc

struct Device {
    let id,kind,title:String
    let active:Bool,level:Int,muted:Bool
}
private let hostPages=["privacy","games","users","update","energy","language","datetime","bluetooth","sound"]
private var hostSection="",hostToken="",lastHost="",inFlight=false,hostTime=0.0
private var hardwareStatus="",devices=[Device](),values=[(String,String)]()
private var levels=[String:Int]()
func hardwareNavigation(){
    let next=page=="iconpreview" ? "icons":(page=="settings" && hostPages.contains(pane) ? pane:"")
    if inFlight && frame_time()-hostTime>(["privacy","icons"].contains(hostSection) ? 110:18) {inFlight=false;hardwareStatus="Service timeout."}
    if next==lastHost || inFlight {return}
    lastHost=next
    if !next.isEmpty {requestDevices()}
}
private func requestDevices(_ item:Device?=nil,_ action:String="") {
    let section = page=="iconpreview" ? "icons":pane
    guard !inFlight,section==lastHost else {return}
    let packet=item.map{[hostToken,section,$0.id,action]} ?? ["refresh",section]
    inFlight=sendSetting("hardware",packet.joined(separator:"\t"))
    hostSection=section;hostTime=frame_time()
    hardwareStatus=inFlight ? "Checking…":"Service unavailable."
    values=[];devices=[];levels=[:]
}
var iconAuthorization:(enabled:Bool,reason:String) {
    guard hostSection=="icons",!inFlight else {return (false,"Checking account…")}
    if !hardwareStatus.isEmpty {return (false,"Refresh to check access")}
    if devices.first?.active==true {return (true,"For all Pacific accounts")}
    return (false,values.first?.1=="Admin" ? "System package required":"Administrator required")
}
func setSystemIcons(_ pack:IconPack) {
    guard iconAuthorization.enabled,let device=devices.first,device.kind=="icons" else {return}
    let title="Make "+pack.title+" the computer default?"
    showPrompt(title,"Type ICONS to confirm. Personal choices stay in place.","Continue",""){text in
        guard text=="ICONS" else {return "Type ICONS exactly."}
        guard page=="iconpreview",!inFlight,devices.first?.title==device.title else {return "Reopen Icon Preview and try again."}
        requestDevices(device,pack.rawValue)
        return nil
    }
}
func receiveHardware(){
    let rows=readRows("/run/hardware/status")
    inFlight=false
    guard let h=rows.first,h.count==4,h[0]=="status",h[1].count==24,h[2]==hostSection else {
        hardwareStatus="Couldn’t read the device list.";return
    }
    hardwareStatus=h[3];hostToken=h[1]
    for row in rows.dropFirst(){
        if row.count==3 && row[0]=="value" {values.append((row[1],row[2]))}
        if row.count==7 && row[0]=="device" {
            devices.append(Device(id:row[1],kind:row[2],title:row[3],active:row[4]=="1",level:Int(row[5]) ?? -1,muted:row[6]=="1"))
        }
    }
    if hostSection=="icons" {
        if let device=devices.first,device.kind=="icons",let pack=IconPack(rawValue:device.title) {
            systemIcons=pack;refreshIconStyle()
        } else {message="Computer default unchanged. Reopen Icon Preview to check access."}
    }
}
func hostSections()->[PrefSection] {
    guard hostPages.contains(pane) else {return []}
    guard hostSection==pane else {return [("",[readout("Checking…","")])]}
    var groups=[PrefSection]()
    let label=hardwareStatus.isEmpty ? ["privacy":"Account protection","update":"Local package information","games":"Gaming software","users":"Local accounts","energy":"Power profiles","sound":"Audio devices","bluetooth":"Bluetooth devices","language":"Host format","datetime":"System clock"][pane] ?? "Devices":hardwareStatus
    groups.append(("",[prefAction(label,"Refresh",enabled:!inFlight){requestDevices()}]))
    if !values.isEmpty {groups.append(("",values.map{readout($0.0,$0.1)}))}
    if inFlight || !hardwareStatus.isEmpty {return groups}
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
            var rows=available.map{d in prefAction(d.title,d.active ? "Selected":"Use",enabled:!d.active){requestDevices(d,"select")}}
            if let d=available.first(where:{$0.active}) {
                if d.level>=0 {
                    let level=levels[d.id] ?? d.level
                    rows.append(prefScale(title+" volume",min(100,level),0,100,"%",reserve:true,apply:levels[d.id] != nil ? {requestDevices(d,String(level))}:nil){levels[d.id]=$0})
                }
                rows.append(prefSwitch("Mute",d.muted){requestDevices(d,"mute")})
            }
            groups.append((title,rows.isEmpty ? [readout("No device available","")]:rows))
        }
    } else if pane=="bluetooth" {
        let radios=devices.filter{$0.kind=="adapter"},paired=devices.filter{$0.kind=="paired"}
        if radios.isEmpty {groups.append(("",[readout("No Bluetooth adapter detected","")]))}
        else {groups.append(("",radios.map{d in prefSwitch(d.title,d.active){requestDevices(d,"toggle")}}))}
        let rows=paired.map{d in prefAction(d.title,d.active ? "Disconnect":"Connect"){requestDevices(d,"toggle")}}
        groups.append(("My Devices",rows.isEmpty ? [readout("No paired devices","")]:rows))
    } else if pane=="energy" && !devices.isEmpty {
        groups.append(("",devices.map{d in prefAction(d.title,d.active ? "Selected":"Use",enabled:!d.active){requestDevices(d,"select")}}))
    }
    return groups
}
