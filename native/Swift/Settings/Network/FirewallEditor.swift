import PacificNativeKit

var firewallField=2 // 0 name, 1 ports, 2 address

func firewallEntry(_ r:Box,_ id:Int,_ text:String,_ hint:String,wrong:Bool=false) {
    let active=firewallField==id,edge=wrong ? 0xff453a:tint
    if active {gpu.rect(r.inset(-2),edge,8,0.38)}
    card(r,6,colors.field.rgb,active || wrong ? edge:stroke)
    gpu.clipped(r.inset(5)) {
        let length=gpu.measure(text,13),x=r.x+8-max(0,length+18-r.w)
        gpu.text(text.isEmpty ? hint:text,x+(text.isEmpty && active ? 3:0),r.cy,13,text.isEmpty ? muted:ink)
        if active {gpu.rect(Box(x+length,r.y+6,1,r.h-12),tint)}
    }
    button(r){firewallField=id}
}
func ruleMark(_ action:String,_ x:Int,_ y:Int) {
    let (glyph,color)=["allow":("check",0x30b75a),"deny":("close",0xe5484d),"reject":("minus",0xf08c00),"limit":("recent",0x3e7bfa)][action] ?? ("more",0x8e8e93)
    gpu.rect(Box(x-12,y-12,24,24),color,12)
    symbol(glyph,x,y,14,0xffffff)
}
func firewallEditor(_ info:FirewallReport,_ d:FirewallDraft,change:@escaping ((inout FirewallDraft)->Void)->Void,cancel:@escaping ()->Void,review:@escaping ()->Void) {
    let b=FirewallForm.bounds(in:full,rule:true)
    sheet(b);button(b){}
    ruleMark(FirewallDraft.verbs[d.action],b.x+34,b.y+33)
    gpu.text("New Firewall Rule",b.x+58,b.y+23,15,ink,true)
    gpu.text(gpu.fitted(d.sentence,b.w-78,12),b.x+58,b.y+43,12,muted)
    let form=b.child(20,64,500,296),step=37
    card(form,9,tile,stroke)
    func row(_ i:Int,_ title:String)->Box {
        let r=form.child(14,i*step,form.w-28,step)
        if i>0 {gpu.rect(r.child(0,0,r.w,1),stroke)}
        gpu.text(title,r.x,r.cy,13,ink)
        return r.child(104,5,r.w-104,27)
    }
    segmentedControl(row(0,"Action"),FirewallDraft.actions,d.action){v in change{$0.action=v}}
    segmentedControl(row(1,"Direction"),["Incoming","Outgoing"],d.way){v in change{$0.way=v}}
    segmentedControl(row(2,d.way==0 ? "From":"To"),[d.way==0 ? "Anyone":"Any Address","This Network","Address or Range"],d.who){v in change{$0.who=v;if v==2 {firewallField=2}}}
    let place=row(3,"Address")
    if d.who==2 {firewallEntry(place,2,d.address,"203.0.113.5 or 203.0.113.0/24",wrong:!d.address.isEmpty && FirewallAddress.list(d.address)==nil)}
    else {gpu.text(gpu.fitted(d.who==0 ? "Any IPv4 or IPv6 address":info.networks.isEmpty ? "No local network":info.networks,place.w-8,13),place.x+8,place.cy,13,muted)}
    let ports=row(4,"Ports"),kind=row(5,"Protocol"),name=row(6,"Name")
    if let preset=d.preset {
        gpu.text(gpu.fitted(preset.detail,ports.w-8,13),ports.x+8,ports.cy,13,muted)
        gpu.text("Set by the service",kind.x+8,kind.cy,13,muted)
        gpu.text(preset.name,name.x+8,name.cy,13,muted)
    } else {
        firewallEntry(ports,1,d.ports,"Every port, or 22, 8000-8010",wrong:d.lists==nil)
        if d.lists==["any"] {gpu.text("Every protocol",kind.x+8,kind.cy,13,muted)}
        else {segmentedControl(kind,["TCP","UDP","TCP and UDP"],d.kind){v in change{$0.kind=v}}}
        firewallEntry(name,0,d.name,d.who==2 && FirewallAddress.list(d.address)==nil ? "Optional":d.title)
    }
    segmentedControl(row(7,"Order"),["Before Other Rules","After Other Rules"],d.before ? 0:1){v in change{$0.first=v==0}}
    let problem=d.problem(networks:info.networks,ipv6:info.ipv6=="yes")
    gpu.text(gpu.fitted(problem ?? d.note,b.w-52,12),b.x+26,form.bottom+16,12,problem != nil && (d.lists==nil || !d.address.isEmpty) ? 0xff6961:muted)
    smallButton(b.child(310,b.h-42,91,28),"Cancel",cancel)
    smallButton(b.child(409,b.h-42,111,28),"Review…",enabled:problem==nil,primary:true,review)
}
