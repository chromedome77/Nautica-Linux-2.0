import PacificNativeKit

private var previous="",provider="",profile="",token="",pendingDNS="",started=0.0
private var result="",notice="",detail="",draftID="",networkNext=false
private var hasDraft:Bool {!draftID.isEmpty}
private var loading:Bool {!pendingDNS.isEmpty}
private let providers=["off":"Network DNS","auto":"Control D · Free","next":"NextDNS","control":"Control D"]

var networkDNS:String {networkNext ? "NextDNS · Network":providers[previous] ?? (loading ? "Checking…":"Unavailable")}
func dnsNavigation(_ visible:Bool) {
    if loading && frame_time()-started>300 {pendingDNS="";result="error";notice="Refresh to check DNS settings."}
    if !visible {token="";provider="";profile="";draftID="";return}
    if token.isEmpty && !loading {refreshDNS()}
}
func refreshDNS() {if !loading {dnsRequest("refresh")}}
private func dnsRequest(_ command:String) {
    let value=command=="refresh" ? "refresh":[token,command,provider,profile].joined(separator:"\t")
    guard !loading else {return}
    detail="";result=""
    guard sendSetting("shield",value) else {notice="DNS service unavailable.";token="unavailable";result="error";return}
    pendingDNS=command;started=frame_time()
    notice=command=="probe" ? (provider=="off" ? "Checking network DNS…":"Testing encrypted DNS…"):command=="apply" ? "Waiting for approval and verification…":"Checking…"
}
func receiveShield() {
    let command=pendingDNS
    pendingDNS=""
    guard let row=readRows("/run/shield/status").first,row.count==8,row[0]=="shield" else {
        result="error";notice="Refresh to check DNS.";token="unavailable";return
    }
    token=row[1];previous=row[2];result=row[3];notice=row[4];detail=row[5];draftID=row[6];networkNext=row[7]=="next"
    if provider.isEmpty || command=="apply" && ["verified","restored"].contains(result) {
        provider=previous;profile=""
        if hasDraft {
            provider="next";profile=row[6]
            if notice.isEmpty {notice="NextDNS is ready to retry";detail="Test the saved ID or choose Apply to request approval."}
        }
    }
}
private func select(_ value:String) {
    guard provider != value else {return}
    provider=value;profile=value=="next" ? draftID:"";notice="";result="";detail=""
}
private func configurationID(_ text:String,next:Bool)->String? {
    guard let first=text.firstIndex(where:{!$0.isWhitespace}),let last=text.lastIndex(where:{!$0.isWhitespace}) else {return nil}
    var id=String(text[first...last])
    if next {
        id=id.lowercased()
        let url="https://dns.nextdns.io/",host=".dns.nextdns.io"
        if id.hasPrefix(url) {id.removeFirst(url.count);if id.last=="/" {id.removeLast()}}
        else if id.hasSuffix(host) {id.removeLast(host.count)}
    }
    guard (next ? 6...6:6...32).contains(id.utf8.count),
          id.utf8.allSatisfy({(48...57).contains($0) || (97...(next ? 102:122)).contains($0) || (!next && (65...90).contains($0))}) else {return nil}
    return id
}
func dnsGroup()->ListGroup {
    var group=ListGroup("DNS Shield")
    let manual=provider=="next" || provider=="control",name=providers[provider] ?? "Unavailable"
    let available = !loading && token != "unavailable" && providers[previous] != nil && providers[provider] != nil
    let ready=available && (manual ? !profile.isEmpty:previous != provider)
    let saved=provider==previous && profile.isEmpty
    group.beside={x,y in
        let status=providers[previous] ?? "Unavailable",ok=result=="verified"
        let label=networkNext ? "NextDNS · Network":previous=="off" || providers[previous]==nil ? status:status+(ok ? " · Verified":" · Configured")
        let size=gpu.measure(label,12)
        gpu.rect(Box(x-size-17,y-4,8,8),ok ? 0x28b466:muted,4)
        gpu.text(label,x-size,y,12,muted)
    }
    group.add(51){r in
        gpu.text("Encrypted DNS",r.x+13,r.cy,14,ink)
        let modes=[("Network","off"),("Auto","auto"),("Manual",manual ? provider:"next")]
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
            smallButton(hit,name,menu:.down,enabled:!loading) {
                titlePopup(hit,["next","control"].map{id in MenuItem(providers[id]!,checked:provider==id){select(id)}})
            }
        }
        group.add {r in
            let next=provider=="next",title=next ? "Configuration ID":"Resolver ID"
            gpu.text(title,r.x+13,r.cy,14,ink)
            let label=profile.isEmpty ? (saved ? "Saved · Change…":"Enter ID…"):"••••"+String(profile.suffix(2))+"  ·  Edit…"
            smallButton(r.child(r.w-196,9,183,27),label,enabled:!loading){
                showPrompt(name,next ? "Enter the six-character ID, DNS over TLS hostname or HTTPS address from NextDNS Setup.":"Enter the resolver ID from your Control D device. Keep the API key private.","Done",profile,label:title){text in
                    guard let id=configurationID(text,next:next) else {return "Check your "+title+"."}
                    profile=id;notice="";result="";detail="";return nil
                }
            }
        }
    }
    if !notice.isEmpty {
        group.add(detail.isEmpty ? 40:58){r in
            let color=result=="verified" || (result=="network" && networkNext) ? 0x28b466:["error","login","warning"].contains(result) ? 0xf39628:muted
            gpu.rect(r.child(14,r.h/2-4,8,8),color,4)
            gpu.text(gpu.fitted(notice,r.w-46,13),r.x+32,r.cy-(detail.isEmpty ? 0:10),13,ink,face:.semibold)
            if !detail.isEmpty {gpu.text(gpu.fitted(detail,r.w-46,12),r.x+32,r.cy+10,12,muted)}
        }
    }
    let hint=provider=="auto" ? "Control D blocks ads, trackers and malware.":manual ? "DNS over TLS  ·  Port 853":networkNext ? "NextDNS provided by your network.":previous=="off" ? "Check this network for NextDNS.":"Restore your network’s DNS settings."
    group.add(54){r in
        let off=provider=="off",space=off && !hasDraft ? 130:198
        gpu.text(gpu.fitted(hint,r.w-space-22,12),r.x+13,r.cy,12,muted)
        if !off || saved {
            let x=off && !hasDraft ? r.w-115:r.w-187
            smallButton(r.child(x,13,off && !hasDraft ? 102:65,28),off ? "Check":"Test",enabled:ready || (available && saved),primary:available && saved){dnsRequest("probe")}
        }
        if off && saved && !hasDraft {return}
        let discard=off && hasDraft && previous=="off"
        smallButton(r.child(r.w-115,13,102,28),discard ? "Forget ID":off ? "Restore…":"Apply…",enabled:ready || (discard && available),primary:ready){
            if discard {dnsRequest("discard");return}
            let note=off ? "Restore the settings saved before DNS Shield was turned on. Your network will supply DNS again.":"Use "+name+" for all accounts. The system will test DNS over TLS and save the previous resolver settings. VPNs and apps can use separate DNS."
            ask(off ? "Return to network DNS?":"Change system DNS?",note,["Continue","Cancel"]){answer,_ in
                if answer==0 {dnsRequest("apply")}
            }
        }
    }
    return group
}
