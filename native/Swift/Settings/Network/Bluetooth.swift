import PacificNativeKit

private struct Accessory {
    let kind:String,key:String,name:String,on:Bool,icon:String,level:Int,action:String
    init?(_ row:[String]) {
        guard row.count==7,["adapter","saved","nearby"].contains(row[0]),row[1].count==24 else {return nil}
        kind=row[0];key=row[1];name=row[2];on=row[3]=="1";icon=row[4];level=Int(row[5]) ?? -1;action=row[6]
    }
}
private var items=[Accessory](),source="",note="",bluetoothPending=""
private var searching=false
private var adapters:[Accessory] {items.filter{$0.kind=="adapter"}}
var bluetoothOn:Bool {adapters.contains{$0.on}}
var bluetoothSummary:String {
    if adapters.isEmpty {return bluetoothPending.isEmpty ? "Unavailable":"Checking…"}
    if !bluetoothOn {return "Off"}
    let count=items.filter{$0.kind=="saved" && $0.on}.count
    return count==0 ? "On":"\(count) connected"
}

private func send(_ command:String) {
    bluetoothPending=command;note=""
    if !sendRecord("bluetooth",command) {
        bluetoothPending="";searching=false;note="Bluetooth service unavailable."
    }
    dirty()
}
func bluetoothTick() {
    let panel=desktopShows(.bluetooth) || overlay=="controls" || (overlay=="widget" && activeWidget == .bluetooth)
    let next=page=="settings" && pane=="bluetooth" ? "scan":panel ? "status":""
    guard next != source else {return}
    source=next
    items=[];searching=false
    send(next.isEmpty ? "leave":next)
}
func receiveBluetooth() {
    let rows=readRows("/run/bluetooth/status")
    guard !source.isEmpty,let head=rows.first,head.first != "hidden" else {return}
    bluetoothPending=""
    guard head.count==3,head[0]=="state" else {
        searching=false;note="Couldn’t read Bluetooth status.";items=[];return
    }
    searching=head[1]=="1";note=head[2]
    items=rows.dropFirst().compactMap(Accessory.init)
}
private func change(_ d:Accessory) {
    func perform(){
        guard source=="scan",bluetoothPending.isEmpty,items.contains(where:{$0.key==d.key}) else {return}
        send(d.key)
    }
    if d.action=="disable" || d.action=="disconnect" && ["keyboard","mouse"].contains(d.icon) {
        let off=d.action=="disable"
        ask(off ? "Turn off Bluetooth?":"Disconnect “"+d.name+"”?",
            "Make sure you have another way to use this computer. A Bluetooth keyboard or mouse may stop working.",
            [off ? "Turn Off":"Disconnect","Cancel"],destroys:true){i,_ in if i==0 {perform()}}
    } else {perform()}
}

func bluetoothGroups()->[ListGroup] {
    let ready=bluetoothPending.isEmpty,radios=adapters
    var main=ListGroup()
    for radio in radios {
        main.add(54){r in
            networkBadge("bluetooth",r.x+28,r.cy)
            gpu.text(gpu.fitted(radios.count==1 ? "Bluetooth":radio.name,r.w-150,14),r.x+53,r.cy,14,ink,face:.semibold)
            switchControl(r.right-14,r.cy,radio.on,ready){change(radio)}
        }
    }
    if radios.isEmpty || !note.isEmpty {
        main.add(51){r in
            let status=note.isEmpty ? (ready ? "No Bluetooth adapter detected.":"Checking Bluetooth…"):note
            gpu.text(gpu.fitted(status,r.w-112,13),r.x+13,r.cy,13,muted)
            smallButton(Box(r.right-83,r.cy-12,70,24),"Retry",enabled:ready,primary:radios.isEmpty){send("scan")}
        }
    }
    if radios.isEmpty {return [main]}
    var saved=ListGroup("My Devices"),nearby=ListGroup("Nearby Devices")
    for d in items where d.kind != "adapter" {
        let pair=d.kind=="nearby"
        let draw:(Box)->Void={r in
            symbol(d.icon,r.x+28,r.cy,26,d.on ? tint:muted)
            let working=bluetoothPending==d.key
            let state=working ? (pair ? "Pairing…":d.on ? "Disconnecting…":"Connecting…"):
                pair ? "Ready to pair":d.on ? "Connected":"Not connected"
            let battery=(0...100).contains(d.level) ? "  ·  \(d.level)%":""
            gpu.text(gpu.fitted(d.name,r.w-176,14),r.x+53,r.cy-10,14,ink,face:.medium)
            networkStatus(state+battery,r.x+54,r.cy+10,online:d.on)
            let label=pair ? "Pair":d.on ? "Disconnect":"Connect"
            let w=gpu.measure(label,13,face:.medium)+26
            smallButton(Box(r.right-w-14,r.cy-12,w,25),label,enabled:ready && d.action != "unavailable"){change(d)}
        }
        if pair {nearby.add(59,draw)} else {saved.add(59,draw)}
    }
    if saved.entries.isEmpty {saved.empty("No paired devices.")}
    if !bluetoothOn {main.empty("Turn on Bluetooth to find devices.");return [main,saved]}
    nearby.beside={x,y in
        if searching && !on("reduceMotion") {spinner(x-95,y)}
        smallButton(Box(x-72,y-12,85,24),searching ? "Stop":"Scan Again",enabled:ready,primary:!searching){
            send(searching ? "stop":"scan")
        }
    }
    nearby.add(43){r in
        let status=searching ? "Scanning… Put your device in pairing mode.":"Scan stopped. Choose Scan Again to refresh this list."
        gpu.text(gpu.fitted(status,r.w-28,13),r.x+14,r.cy,13,muted)
    }
    return [main,saved,nearby]
}


var connectedAccessories:[(name:String,level:Int)] {
    items.filter{$0.kind=="saved" && $0.on}.map{($0.name,$0.level)}
}
