import FoundationEssentials
import PacificNativeKit
import Glibc

struct InsightRequest:Encodable {
    let action:String
    var id=0,number=0,thread=0
    var provider="",host="",key="",pin="",ref="",query="",path=""
    var paths=[String](),remember=aiRemembers && !on("aiPrivate"),enabled=false
    init(_ action:String){self.action=action}
}
struct InsightPoint:Decodable {
    let label:String,value:Double
    init(from decoder:Decoder)throws {
        var a=try decoder.unkeyedContainer()
        label=try a.decode(String.self);value=try a.decode(Double.self)
    }
}
struct InsightItem:Decodable {
    let date,title,kind,source:String,number:Int
}
struct Insight:Decodable {
    let id:Int
    let text,title,error,host,pin,ref:String?
    let configured,more,choose:Bool?
    let images:Int?
    let armed:Bool?,peer:String?
    let points:[InsightPoint]?,items:[InsightItem]?
}
private var callback:((Insight)->Void)?,sequence=0,started=0.0
var insightBusy:Bool {callback != nil}
func insight(_ request:InsightRequest,_ done:@escaping (Insight)->Void) {
    guard callback==nil else {complain("A local review is still running.");return}
    sequence+=1
    var q=request;q.id=sequence
    guard let data=try? JSONEncoder().encode(q),data.count<4096,sendSetting("insights",String(decoding:data,as:UTF8.self)) else {
        complain("Can’t submit this request. Check the length or reopen the desktop.");return
    }
    callback=done;started=frame_time();dirty()
}
func insightTick() {
    if !overlayLayers.contains("routerSetup") {router.password=""}
    if callback != nil {
        if frame_time()-started>110 {callback=nil;complain("Extension timed out. Check its status before retrying.")}
        else {pulse_at(frame_time()+1)}
    }
}
func receiveInsight(){
    guard let data=try? Data(contentsOf:URL(fileURLWithPath:"/run/insights/status")),data.count<=1048576,
          let r=try? JSONDecoder().decode(Insight.self,from:data) else {
        guard callback != nil else {return}
        callback=nil;complain("The extension could not complete this request.");return
    }
    if r.id == -1 {postNotice("Security audit","Your weekly report is ready in the library.","aiLibrary");return}
    if r.id == -2 {postNotice("Security audit","Weekly check incomplete. Run it again from Nautica AI.","aiLibrary");return}
    guard let done=callback,r.id==sequence else {return}
    callback=nil
    if let error=r.error {
        if overlay=="routerSetup" {router.note=error}
        else {complain(error)}
        return
    }
    done(r)
}
private struct RouterForm {
    var provider="unifi",host="",password="",pin="",note=""
    var configured=false,secret=false,verified=false
    var cloud:Bool {provider=="isp"}
    var picking:Bool {!cloud && !configured}
    var valid:Bool {cloud || configured || (!host.isEmpty && host != UniFiGateways.manual)}
    mutating func address(_ value:String) {
        if value != host {password="";pin="";verified=false;note="";host=value}
        secret=false
    }
}
private var router=RouterForm()
func setupRouter(_ provider:String="unifi"){
    guard !insightBusy else {complain("Wait for the current review.");return}
    router=RouterForm(provider:provider)
    popup("routerSetup")
    requestRouter("status")
}
private func requestRouter(_ action:String){
    var q=InsightRequest(action)
    q.host=router.host;q.provider=router.provider
    if action=="save" || action=="test" {q.key=router.password;q.pin=router.verified ? router.pin:""}
    router.note=""
    insight(q){r in
        guard overlay=="routerSetup" else {return}
        switch action {
        case "status":
            router.host=r.host ?? "";router.configured=r.configured==true;router.secret = !router.host.isEmpty
            router.pin=r.pin ?? "";router.verified = !router.pin.isEmpty
        case "fingerprint":
            router.pin=r.pin ?? "";router.verified=false
        case "disconnect":router=RouterForm(provider:router.provider,host:router.cloud ? "api.ui.com":"",note:"Key removed.")
        case "save":
            router.password="";router.configured=true;router.note="Connected. The key is stored in your desktop keyring."
        default:router.note="Connected · "+(r.text ?? "").split(separator:"\n").dropFirst().prefix(2).joined(separator:" · ")
        }
    }
}
private var gatewayButton:Box {
    let w=min(508,width-28)
    return Box((width+w)/2-178,(height-398)/2+94,154,32)
}
private func chooseGateway() {
    guard router.picking,!insightBusy else {return}
    let options=UniFiGateways.choices(network?.services ?? [],preferred:primaryLink?.id)
    titlePopup(gatewayButton,options.map{host,hint in
        MenuItem(host,hint,checked:router.host==host){router.address(host);dirty()}
    },trailing:true)
}
func routerKey(_ k:Int32,_ code:Int32,_ cmd:Bool){
    defer{dirty()}
    if k==0xff1b {router=RouterForm();overlay="";return}
    guard !insightBusy else {return}
    if k==0xff09 {if !router.cloud && !router.configured {router.secret.toggle()};return}
    if !router.secret && (router.cloud || router.configured) {return}
    if !router.secret && k==0xff54 {chooseGateway();return}
    var s=router.secret ? router.password:router.host==UniFiGateways.manual ? "":router.host
    if k==0xff08 || k==0xffff {if cmd {s=""} else if !s.isEmpty {s.removeLast()}}
    else {
        let added=cmd && k==118 ? pasteboard:(!cmd && code>32 && code<127 ? Unicode.Scalar(Int(code)).map(String.init) ?? "":"")
        guard !added.isEmpty,added.utf8.allSatisfy({$0>32 && $0<127}),s.utf8.count+added.utf8.count<=(router.secret ? 512:80) else {return}
        s+=added
    }
    router.note=""
    if router.secret {router.password=s} else {router.address(s)}
}
func drawRouter(){
    let w=min(508,width-28),b=Box((width-w)/2,(height-398)/2,w,398)
    button(full){router=RouterForm();overlay=""}
    gpu.rect(full,0,0,0.17);sheet(b);button(b){}
    let x=b.x+24,room=w-48,enabled = !insightBusy
    gpu.rect(Box(x,b.y+17,38,38),0x147cee,10);gpu.icon("pref-network",x+19,b.y+36,32)
    gpu.text(router.cloud ? "UniFi Site Manager":"UniFi Network  ·  UDR7",x+52,b.y+26,17,ink,true)
    gpu.text(router.cloud ? "Optional cloud access · Internet performance":"Local console · Read-only access",x+52,b.y+48,12,muted)
    func entry(_ top:Int,_ name:String,_ hidden:Bool,_ hint:String) {
        let active=router.secret==hidden,canEdit=enabled && (hidden || (!router.cloud && !router.configured))
        let box=b.child(24,top,room-(!hidden && router.picking ? 162:0),32)
        gpu.text(name,x,box.y-14,12,ink,true)
        card(box,7,colors.field.rgb,active && canEdit ? tint:stroke)
        let shown=hidden ? String(repeating:"•",count:router.password.count):router.host
        gpu.text(gpu.fittedEnd(shown.isEmpty ? hint:shown,box.w-24,13),x+11,box.cy,13,shown.isEmpty ? muted:ink)
        if canEdit {button(box){router.secret=hidden}}
    }
    entry(94,"Console address",false,"Private LAN address")
    if router.picking {
        smallButton(gatewayButton,"Select gateway…",enabled:enabled,id:ControlID(windowScope(drawing),"unifi.gateway")){chooseGateway()}
        if router.host==UniFiGateways.manual {gpu.text("Type a private address",gatewayButton.x,b.y+80,11,muted)}
    }
    entry(157,"API key",true,router.configured ? "Saved in keyring · Type to replace":router.cloud ? "Site Manager key":"Network › Integrations › API key")
    if !router.cloud {
        smallButton(b.child(24,203,148,26),"Read certificate",enabled:enabled && router.valid && !router.configured){requestRouter("fingerprint")}
        gpu.text("SHA-256 · Compare with your console",x+160,b.y+216,12,muted)
        if !router.pin.isEmpty {
            for n in 0..<2 {gpu.text(String(router.pin.dropFirst(n*32).prefix(32)),x,b.y+245+n*16,12,ink)}
            smallButton(b.child(w-159,239,135,27),router.verified ? "Verified":"Matches console",enabled:enabled && !router.verified){router.verified=true}
        } else {gpu.text("Optional for self-signed certificates. No key sent for this check.",x,b.y+250,12,muted)}
    } else {
        gpu.text("Only this extension connects to api.ui.com.",x,b.y+219,13,ink)
        gpu.text("Use a Site Manager key scoped to a single site.",x,b.y+242,12,muted)
    }
    let detail=insightBusy ? "Checking extension…":router.note.isEmpty ? "The key stays out of chat, reports and the activity database.":router.note
    for (i,s) in wrapped(detail,room,13).prefix(3).enumerated(){gpu.text(s,x,b.y+290+i*16,13,ink)}
    let ready=enabled && router.valid && (router.configured || !router.password.isEmpty) && (router.pin.isEmpty || router.verified)
    if router.configured {
        smallButton(b.child(24,345,94,29),"Remove…",enabled:enabled){
            let service=router.provider
            router.password=""
            ask("Remove the saved key?","This disconnects the extension on this desktop.",icon:"assistant",["Remove","Cancel"],destroys:true){i,_ in
                if i==0 {router.provider=service;overlay="routerSetup";requestRouter("disconnect")}
            }
        }
    }
    smallButton(b.child(w-315,345,74,29),"Close"){router=RouterForm();overlay=""}
    smallButton(b.child(w-232,345,121,29),"Test Connection",enabled:ready){requestRouter("test")}
    smallButton(b.child(w-102,345,78,29),"Save",enabled:ready,primary:true){requestRouter("save")}
}
