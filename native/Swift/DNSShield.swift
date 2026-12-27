import PacificNativeKit

private var previous="",provider="",profile="",token="",notice="",loading=false,started=0.0
private let providers=["off":"Off","auto":"Control D · Free","next":"NextDNS","control":"Control D"]
func dnsNavigation(_ visible:Bool) {
    if loading && frame_time()-started>240 {loading=false;notice="Refresh to check DNS settings."}
    if !visible {token="";provider="";profile="";return}
    if token.isEmpty && !loading {dnsRequest("refresh")}
}
private func dnsRequest(_ command:String) {
    let value=command=="refresh" ? "refresh":[token,command,provider,profile].joined(separator:"\t")
    guard !loading,sendSetting("shield",value) else {notice="DNS service unavailable.";token="unavailable";return}
    loading=true;started=frame_time();notice=command=="probe" ? "Testing encrypted DNS…":command=="apply" ? "Waiting for approval…":"Checking…"
}
func receiveShield() {
    loading=false
    guard let row=readRows("/run/shield/status").first,row.count==4,row[0]=="shield" else {notice="Refresh to check DNS.";return}
    token=row[1];previous=row[2];notice=row[3]
    if provider.isEmpty || notice=="DNS settings updated." {provider=previous;profile=""}
}
private func select(_ value:String) {if provider != value {provider=value;profile="";notice=""}}
func dnsGroup()->ListGroup {
    var group=ListGroup("DNS Shield")
    let manual=provider=="next" || provider=="control",name=providers[provider] ?? "Unavailable"
    let ready = !loading && (manual ? !profile.isEmpty:previous != provider) && providers[provider] != nil && providers[previous] != nil
    group.beside={x,y in
        let status=providers[previous] ?? "Unavailable"
        let size=gpu.measure(status,12)
        gpu.rect(Box(x-size-17,y-4,8,8),previous=="off" || providers[previous]==nil ? muted:0x28b466,4)
        gpu.text(status,x-size,y,12,muted)
    }
    group.add(51){r in
        gpu.text("Encrypted DNS",r.x+13,r.cy,14,ink)
        let modes=[("Off","off"),("Auto","auto"),("Manual",manual ? provider:"next")]
        for (i,pair) in modes.enumerated() {
            let hit=Box(r.right-246+i*79,r.cy-14,76,28)
            let active=provider==pair.1
            gpu.rect(hit,active ? tint:ink,7,active ? 0.13:0.05)
            gpu.text(pair.0,hit.cx,hit.cy,13,active ? tint:ink,active,center:true)
            if !loading {button(hit){select(pair.1)}}
        }
    }
    if manual {
        group.add {r in
            gpu.text("Provider",r.x+13,r.cy,14,ink)
            let hit=r.child(r.w-196,9,183,27)
            smallButton(hit,name+"  ↓",enabled:!loading) {
                titlePopup(hit,["next","control"].map{id in MenuItem(providers[id]!,checked:provider==id){select(id)}})
            }
        }
        group.add {r in
            let next=provider=="next",title=next ? "Configuration ID":"Resolver ID"
            gpu.text(title,r.x+13,r.cy,14,ink)
            smallButton(r.child(r.w-196,9,183,27),profile.isEmpty ? "Enter ID…":gpu.fitted(profile,154,13),enabled:!loading){
                showPrompt(name,next ? "Enter the six hexadecimal characters from NextDNS Setup.":"Enter the resolver ID from your Control D device. Keep the API key private.","Done",profile,label:title){text in
                    let id=next ? text.lowercased():text
                    guard (next ? 6...6:6...32).contains(id.utf8.count),id.utf8.allSatisfy({(48...57).contains($0) || (97...(next ? 102:122)).contains($0) || (!next && (65...90).contains($0))}) else {return "Check your "+title+"."}
                    profile=id;notice="";return nil
                }
            }
        }
    }
    let detail=provider=="auto" ? "Control D blocks ads, trackers and malware.":manual ? "DNS over TLS  ·  Port 853":"Use your network’s DNS settings."
    group.add(54){r in
        let off=provider=="off",space=off ? 130:198
        gpu.text(gpu.fitted(notice.isEmpty ? detail:notice,r.w-space-22,12),r.x+13,r.cy,12,muted)
        if !off {smallButton(r.child(r.w-187,13,65,28),"Test",enabled:ready){dnsRequest("probe")}}
        smallButton(r.child(r.w-115,13,102,28),off ? "Restore…":"Apply…",enabled:ready,primary:ready){
            let note=off ? "Restore the settings saved before DNS Shield was turned on.":"Use "+name+" for all accounts. The system will test DNS over TLS and save the previous resolver settings. VPNs and apps can use separate DNS."
            ask(off ? "Turn off DNS Shield?":"Change system DNS?",note,["Continue","Cancel"]){answer,_ in
                if answer==0 {dnsRequest("apply")}
            }
        }
    }
    return group
}
