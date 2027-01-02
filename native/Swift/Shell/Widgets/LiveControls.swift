import PacificNativeKit
import Glibc

private var capacity:(total:Int,available:Int)?,nextCapacity=0.0

extension WidgetSurface {
    var widgetDisk:(total:Int,available:Int)? {
        if mode == .desktop && frame_time()>=nextCapacity {
            capacity=volume.capacity;nextCapacity=frame_time()+30
        }
        if mode == .desktop {pulse_at(nextCapacity)}
        return sample ? (total:512000000000,available:183040000000):capacity
    }
    func diskSpace() {
        let disk=widgetDisk
        type("Storage",28,42,28,.bold)
        type("Data volume",570,42,23,.medium,dim,2)
        if let disk {
            let used=Double(disk.total-disk.available)/Double(disk.total)
            let color=usesInk ? fg:used>0.9 ? 0xef6a37:night ? 0x47cfbb:0x00897e
            if usesInk {
                let amount=ActivityFormat.data(Double(disk.available))
                lineText(amount,28,100,383,55,.regular)
                type("available",570,109,27,.regular,fg,2)
            } else {type(ActivityFormat.data(Double(disk.available))+" available",28,104,36,.semibold)}
            meter(28,144,544,20,used,color)
            type(ActivityFormat.percent(used*100,0)+" used or reserved",28,201,23,.medium,dim)
            type(ActivityFormat.data(Double(disk.total))+" total",572,201,23,.medium,dim,2)
        } else {type("Capacity unavailable",28,149,26,.medium,dim)}
        rule(239);footer("Storage Settings…",272){settingsPage("storage")}
    }

    func meter(_ x:Int,_ y:Int,_ width:Int,_ h:Int,_ value:Double,_ color:Int) {
        let r=layout.rect(x,y,width,h),w=Int((Double(r.w)*max(0,min(value,1))).rounded())
        gpu.rect(r,fg,r.h/2,0.12)
        if w>0 {gpu.rect(Box(r.x,r.y,w,r.h),color,min(w,r.h)/2)}
    }

    func connection() {
        let tint=usesInk ? fg:night ? 0x7abbff:0x176ac7
        let icon=layout.rect(28,20,48,48)
        gpu.icon(widget.symbol,icon.cx,icon.cy,icon.w,tint)
        type(widget.rawValue,96,44,27,.bold)
        let info=sample ? nil:network
        switch widget {
        case .wifi:
            let active=info?.wifi,signal=active.flatMap{info?.signal($0)?.strength}
            let strength=sample ? 86:signal
            lineText(sample ? "Studio Wi-Fi":wifiWords,28,115,392,33,.semibold)
            if let strength {
                type("\(strength)%",572,112,27,.semibold,tint,2)
                meter(28,155,544,11,Double(strength)/100,tint)
            }
            var detail=""
            if sample {detail="5 GHz   ·   WPA3   ·   866 Mb/s"}
            else if let active {detail=[active["band"],active["security"],active.linkSpeed].filter{!$0.isEmpty}.joined(separator:"   ·   ")}
            if detail.isEmpty {detail=active != nil ? "Connected":wifiOn ? "Choose a network":networkFault.isEmpty ? "No active Wi-Fi connection":networkFault}
            lineText(detail,28,202,544,24,.medium,dim)
            control(layout.rect(12,80,576,150)){openWidget(.wifi,b.x)}
        case .bluetooth:
            type(sample ? "2 connected":bluetoothSummary,570,44,23,.medium,dim,2)
            let devices=sample ? [(name:"Headphones",icon:"headphones",level:74),(name:"Keyboard",icon:"keyboard",level:46)]:connectedAccessories
            if devices.isEmpty {type(bluetoothOn ? "No devices connected":"No active connection",28,146,27,.medium,dim)}
            for (i,d) in devices.prefix(2).enumerated() {
                let y=113+i*74
                lineText(d.name,28,y,344,26,.semibold)
                if (0...100).contains(d.level) {
                    meter(389,y-7,90,14,Double(d.level)/100,d.level<20 ? 0xf37c29:0x27ae72)
                    type("\(d.level)%",572,y,24,.medium,dim,2)
                } else {type("Connected",572,y,23,.medium,dim,2)}
            }
        default:
            let profiles=info?.services.filter{$0.tunnel} ?? []
            let active=profiles.filter{$0.connected}
            let connected=sample || !active.isEmpty
            let status=sample ? "Connected":info==nil ? (networkFault.isEmpty ? "Checking…":"Unavailable"):connected ? "Connected":profiles.isEmpty ? "No saved profiles":profiles.first?["state"] ?? "Disconnected"
            gpu.rect(layout.rect(30,106,20,20),connected ? 0x20ac71:dim,size(10))
            lineText(status,68,116,503,32,.semibold)
            let names=(connected ? active:profiles).map{$0.name}.joined(separator:", ")
            lineText(sample ? "Studio   ·   WireGuard":names.isEmpty ? "Manage VPN connections":names,28,189,544,25,.medium,dim)
        }
        rule(239);footer(widget.rawValue+" Settings…",272){widgetAction(widget)}
    }

    func audioControls() {
        let d=sample ? nil:soundDevice()
        type("Sound",28,43,28,.bold)
        let level=sample ? 62:d.map(shownLevel) ?? 0
        let available=sample || (d?.level ?? -1)>=0
        type(available ? d?.muted==true ? "Muted":"\(level)%":"—",570,43,26,.semibold,dim,2)
        let rail=layout.rect(108,94,462,40)
        let off=d?.muted==true
        let speaker=layout.rect(22,82,68,64)
        let over=available && !sample && control(speaker,muteOutput)
        gpu.rect(speaker,accent,size(18),over ? 0.26:0.11)
        symbol(off || level==0 ? "speaker-off":"speaker-3",speaker.cx,speaker.cy,size(40),available ? accent:dim)
        meter(108,108,462,12,off ? 0:Double(level)/100,accent)
        if available {
            let x=rail.x+rail.w*(off ? 0:level)/100
            let knob=Box(x-size(16),rail.cy-size(16),size(32),size(32))
            gpu.rect(knob.offset(0,1),0,size(16),0.17)
            gpu.rect(knob,0xffffff,size(16));gpu.outline(knob,size(16),0,0.13)
            if mode == .desktop,let d {
                slider(rail){x in chooseLevel(d,min(100,max(0,(100*x+rail.w/2)/rail.w)))}
            }
        }
        let output=layout.rect(16,158,568,69)
        if !sample && control(output,{openWidget(.sound,b.x)}) {gpu.rect(output,fg,size(13),0.08)}
        lineText(sample ? "Studio Speakers":d?.title ?? soundTrouble,28,192,480,26,.medium)
        gpu.icon("pk-forward",layout.x(552),layout.y(192),size(29),dim)
        rule(239);footer("Sound Settings…",272){settingsPage("sound")}
    }
}

extension WidgetSurface {
    func searchShortcuts() {
        type("Spotlight",28,42,28,.bold)
        type("Ctrl + Space",570,42,23,.medium,dim,2)
        let box=layout.rect(26,88,548,65)
        let hot=control(box){openWidget(.search,b.x)}
        gpu.rect(box,fg,size(20),hot ? 0.14:0.07)
        symbol("search",layout.x(61),box.cy,size(33),dim)
        type("Search or calculate",95,121,25,.medium,dim)
        for (i,label) in ["Apps","Files","Actions","Clipboard"].enumerated() {
            let x=91+139*i,r=layout.rect(x-65,164,130,131)
            if control(r,{popup("spotlight");spotlightScope(i+1)}) {gpu.rect(r,fg,size(18),0.08)}
            symbol(["apps","folder","bolt","documents"][i],r.cx,layout.y(202),size(40),usesInk ? fg:night ? 0x82c2ff:0x0069c5)
            type(label,x,260,22,.medium,fg,1)
        }
    }
    func accessibilityControls() {
        type("Accessibility",28,42,28,.bold)
        for (i,pair) in [("Reduce Motion","reduceMotion"),("Increase Contrast","contrast"),("Reduce Transparency","reduceTransparency")].enumerated() {
            let y=114+i*72,r=layout.rect(14,y-34,572,68)
            if control(r,{toggle(pair.1)}) {gpu.rect(r,fg,size(15),0.07)}
            type(pair.0,28,y,26,.medium)
            let active=on(pair.1)
            gpu.rect(layout.rect(498,y-21,72,42),active ? accent:dim,size(21),active ? 1:0.42)
            gpu.rect(layout.rect(active ? 532:502,y-17,34,34),0xffffff,size(17))
        }
    }
    func focusControls() {
        let active=on("do_not_disturb")
        let violet=usesInk ? fg:night ? 0xc0abff:0x6243c0
        type("Focus",28,42,28,.bold)
        type(active ? "On":"Off",570,42,25,.semibold,violet,2)
        let until=number("focusUntil",0)
        type("Do Not Disturb",28,110,31,.semibold)
        let left=max(0,(until-time(nil)+59)/60)
        type(!active ? "Notifications are allowed":left>0 ? "Silenced for \(left) more min":"Notifications are silenced",28,162,24,.medium,dim)
        for (i,n) in [0,30,60].enumerated() {
            let box=layout.rect(24+i*188,204,176,70)
            let hover=control(box) {
                prefs["focusUntil"]=n>0 ? String(time(nil)+n*60):nil
                prefs["do_not_disturb"]=(n>0 || !active) ? "1":"0"
            }
            gpu.rect(box,violet,size(18),hover ? 0.25:0.11)
            type(i==0 ? (active ? "Turn Off":"Turn On"):i==1 ? "30 min":"1 hr",112+i*188,239,24,.semibold,violet,1)
        }
    }
}

func checkFocusTimer() {
    guard prefs["focusUntil"] != nil else {return}
    let remaining=number("focusUntil",0)-time(nil)
    if on("do_not_disturb") && remaining>0 {
        pulse_at(frame_time()+Double(min(3600,remaining)))
        return
    }
    prefs["do_not_disturb"]="0"
    prefs["focusUntil"]=nil
    nativePrefs.changed()
}
