import PacificNativeKit

func zonePane(_ info:FirewallReport,_ b:Box,_ busy:Bool,_ status:String,_ editable:Bool,request:@escaping (String)->Void,port:@escaping ()->Void,confirm:@escaping (String,[String],[String])->Void) {
    let w=b.w
    let top=b.child(0,0,w,84)
    card(top,9,tile,stroke)
    gpu.text("firewalld",top.x+14,top.y+21,15,ink,face:.semibold)
    let context=info.zone+"  ·  "+(info.permanent ? "Saved":"Runtime")
    func load(_ zone:String,_ saved:Bool) {
        scroll=0;request(["zone",info.token,zone,saved ? "permanent":"runtime"].joined(separator:"\t"))
    }
    let zone=top.child(12,43,160,27)
    smallButton(zone,gpu.fitted(info.zone,120,13),menu:.down,enabled:!busy) {
        titlePopup(zone,info.zones.map{name in MenuItem(name,checked:name==info.zone){load(name,info.permanent)}})
    }
    for (i,label) in ["Runtime","Saved"].enumerated() {
        smallButton(top.child(185+i*94,43,88,27),label,enabled:!busy,primary:info.permanent==(i==1)){load(info.zone,i==1)}
    }
    smallButton(top.child(w-111,9,98,26),"Refresh",enabled:!busy){request("refresh")}
    let detail=info.permanent ? "Saved changes take effect at the next reload or restart.":"Runtime changes apply immediately and expire at reload or restart."
    let note=busy ? status:!info.note.isEmpty ? info.note:!editable ? "Read only. Check Pacific Admin and firewalld.":detail
    gpu.text(gpu.fitted(note,w-12,12),b.x+6,b.y+102,12,muted)
    gpu.text("Services and Ports",b.x+3,b.y+141,14,ink,face:.semibold)
    let add=b.child(w-231,127,122,27)
    smallButton(add,"Add Service…",enabled:editable && !info.services.isEmpty) {
        titlePopup(add,info.services.map{name in MenuItem(name){
            confirm("Allow this service?",[context,name,detail,"Devices in this zone may be able to connect."],["service",name])
        }})
    }
    smallButton(b.child(w-101,127,101,27),"Add Port…",enabled:editable,port)
    let table=b.child(0,167,w,44*max(1,info.rules.count))
    card(table,9,tile,stroke)
    if info.rules.isEmpty {gpu.text("No explicit services or ports",table.cx,table.cy,13,muted,center:true)}
    for (i,rule) in info.rules.enumerated() {
        let row=table.child(0,i*44,w,44)
        if row.bottom<gpu.clip.y || row.y>gpu.clip.bottom {continue}
        if i>0 {gpu.rect(row.child(13,0,w-26,1),stroke)}
        gpu.text(gpu.fitted(rule.title,w-232,13),row.x+14,row.cy,13,ink,face:.medium)
        gpu.text(rule.action=="port" ? "Port":"Service",row.right-185,row.cy,12,muted)
        smallButton(row.child(w-102,9,88,26),"Remove…",enabled:editable) {
            confirm("Remove this "+rule.action+"?",[context,rule.title,detail,"This may interrupt access to this computer."],["remove",rule.id])
        }
    }
    gpu.text("Rich rules, policies and zone bindings are managed separately.",b.x+5,table.bottom+19,12,muted,limit:w-10)
}
