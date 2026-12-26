import PacificNativeKit
import Glibc

var galleryItems:[Int] {
    artwork.indices.filter { i in
        (group.isEmpty || group==artwork[i].group) &&
            (focusField != "wallpapers" || query.isEmpty || (artwork[i].title+" "+artwork[i].group).lowercased().contains(query.lowercased()))
    }
}
func choosePaper(_ index:Int) {
    gpu.changeWallpaper(index)
    dirty()
}
var paneForward=[String](), revealedPane="", sidebarHeight=0, sidebarLimit=0
func settingsPage(_ name:String) {
    if pane != name {paneHistory.append(pane);if paneHistory.count>64 {paneHistory.removeFirst()};paneForward=[]}
    pane=name; openPage("settings")
}
func action(_ r:Box,_ title:String,_ invoke:@escaping ()->Void) {
    let over=button(r,invoke)
    card(r,Metric.buttonRadius,colors.key.rgb,colors.keyline.rgb)
    if over {gpu.rect(r,ink,Metric.buttonRadius,0.04)}
    gpu.text(title,r.cx,r.cy,13,ink,center:true,limit:r.w-10,face:.medium)
}
func gallery(_ b:Box) {
    let current=gpu.wallpaperID
    if !artwork.indices.contains(current) {return}
    let layout=GalleryLayout(b)
    let r=layout.card
    card(r,Metric.wallpaperRadius,colors.s_group.rgb,colors.s_line.rgb)
    if let original=Int(nativePrefs.inherited["active"] ?? ""),artwork.indices.contains(original) {
        _=resetSpace(r.child(0,0,r.w,42),current != original){choosePaper(original)}
    }
    gpu.thumbnail(current,layout.preview,9)
    gpu.outline(layout.preview,9,dark ? 0xffffff:0,dark ? 0.14:0.10)
    let xx=layout.title.x
    let name=artwork[current].title
    let size=Metric.wallpaperTitle
    var first="",second=""
    for word in name.split(separator:" ") {
        let candidate=first+(first.isEmpty ? "":" ")+word
        if second.isEmpty && (first.isEmpty || gpu.measure(candidate,size,face:.display)<=layout.title.w) { first=candidate }
        else {second+=(second.isEmpty ? "":" ")+word}
    }
    let dy=second.isEmpty ? 0:12
    gpu.text("Current wallpaper",xx,r.y+36-dy,12,muted)
    gpu.text(gpu.fitted(first,layout.title.w,size,face:.display),xx,layout.title.cy-dy,size,ink,face:.display)
    if !second.isEmpty {
        gpu.text(gpu.fitted(second,layout.title.w,size,face:.display),xx,layout.title.cy+dy,size,ink,face:.display)
    }
    gpu.text(artwork[current].group+"  ·  "+gpu.resolution,xx,r.y+86+dy,12,muted)
    action(layout.choose.offset(0,dy),"Choose a Picture…"){
        openPage("pictures")
    }
    let items=galleryItems
    let filter=layout.collection
    action(filter,gpu.fitted(group.isEmpty ? "All Collections":group,95,13)+"   ") { popup("collections",filter.x,filter.bottom+2) }
    symbol("down",filter.x+109,filter.cy,13,ink)
    gpu.text(items.count==1 ? "1 picture":"\(items.count) pictures",b.x+139,filter.cy,12,muted)
    searchBox(layout.search,"wallpapers","Search wallpapers")
    let grid=layout.grid
    let overflow=grid.overflow(items.count,padding:18)
    maxScroll=(overflow+grid.pitch-1)/grid.pitch
    let offset=min(overflow,scroll*grid.pitch)
    gpu.clipped(grid.bounds) {
        for (i,item) in items.enumerated() {
            let row=grid.cell(i,scroll:offset)
            if row.bottom<grid.bounds.y || row.y>=grid.bounds.bottom {continue}
            let preview=row.child(0,0,row.w,106)
            let thumb=preview.inset(4)
            let picked=current==item
            if button(row,{choosePaper(item)}) {gpu.paint(row,colors.fill,11)}
            if picked {gpu.rect(preview,tint,12);gpu.paint(preview.inset(3),colors.s_page,9)}
            gpu.thumbnail(item,thumb,9,inset:4)
            gpu.outline(thumb,9,dark ? 0xffffff:0,dark ? 0.14:0.10)
            if picked {
                let mark=preview.child(preview.w-32,preview.h-32,22,22)
                card(mark,11,tint,0xffffff)
                symbol("check",mark.cx,mark.cy,14,0xffffff)
            }
            gpu.text(gpu.fitted(artwork[item].title,row.w-12,12),row.cx,row.y+118,12,ink,center:true)
        }
    }
    if items.isEmpty {gpu.text("No matching wallpapers",b.cx,b.y+239,12,muted,center:true)}
}
func paneMatches(_ row:[String])->Bool {
    let needle=query.lowercased()
    let aliases=["dock":"native only apps swift hide spotlight icons downloads stack fan grid list stage manager hot corners show all windows",
                 "accessibility":"reduce transparency contrast motion", "apps":"app exceptions compatibility swift linux steam mpv blender citrix browser photos raw editor camera capture disk utility keychain passwords console logs applications",
                 "defaults":"default applications default browser web browser email mail file manager finder folders text editor documents images pictures music audio video pdf archives open with file associations handlers file extensions add association reset all",
                 "bluetooth":"devices bluetooth paired wireless","energy":"power lock battery","privacy":"recent files firewall security microphone system audio recording recorder permissions",
                 "ai":"assistant ollama claude codex model question memory knowledge facts","windows":"wine exe msi programs games compatibility setup install","games":"gaming steam vulkan gamemode drivers","keyboard":"repeat layout shortcuts delay input",
                 "mouse":"natural scrolling swap pointer buttons click","screenshots":"capture timer pictures save",
                 "sound":"audio speaker headset microphone input output volume mute alert effects feedback","extensions":"modules widgets control center pax add-ons helpers permissions temperature",
                 "login":"autostart startup open login","sharing":"pacific-hybrid files folders finder network share read write variants","appearance":"dock theme letter icons accent color dark light theme title bar theme window controls gray acrylic frame color ocean lagoon sage honey rose iris graphite crystal solid minimal classic monochrome icons icon studio icon manager preview looks","menubar":"top bar status icons clock control center widgets spotlight",
                 "logo":"menu bar logo custom picture png silver cube sunset cube outline cube star heart leaf bolt pulse",
                 "datetime":"clock zone time","users":"local accounts","language":"week temperature region locale","update":"ai claude codex assistant access allow control desktop packages version updates",
                 "notifications":"focus do not disturb notification center message buttons banners position", "about":"system report hardware processor model lumenos memory", "displays":"display monitor refresh rate resolution rotation scale night shift","storage":"disk space capacity available trash documents", "firewall":"ufw network ports rules incoming connections block allow ssh",
                 "network":"ethernet ip address ipv4 ipv6 tcp/ip dns router dhcp mtu proxy proxies bridge vlan hardware 802.1x wins",
                 "wifi":"wifi wireless ssid password auto join", "vpn":"wireguard openvpn filters proxy"]
    return row[1].lowercased().contains(needle) || aliases[row[0]]?.contains(needle)==true
}
func preferences(_ b:Box) {
    let x=b.x,y=b.y
    let layout=SettingsLayout(b)
    let right=layout.content
    defer {drawResetBadge(right)}
    if !compactFrames {searchBox(layout.categorySearch,"panes")}
    let searching=focusField=="panes" && !query.isEmpty
    if drawing==page {firewallNavigation(pane);networkNavigation(pane)}
    let selected=pane=="docktheme" || pane=="logo" ? "appearance":pane=="firewall" ? "network":generalPages.contains(pane) ? "general":pane
    let visible=panes.filter{row in
        searching ? (row.count>=3 && paneMatches(row)):row[0] != "firewall" && row[0] != "logo" && !generalPages.contains(row[0])
    }
    sidebarLimit=max(0,visible.count*Metric.settingsRow+(searching ? 88:162)-b.h)
    sidebarScroll=min(sidebarScroll,sidebarLimit)
    if !searching && (pane != revealedPane || b.h != sidebarHeight) {
        if let index=visible.firstIndex(where:{$0.first==selected}) {
            sidebarScroll=layout.reveal(index,offset:sidebarScroll)
            if sidebarScroll<52 && layout.reveal(index,offset:0)==0 {sidebarScroll=0}
        }
        revealedPane=pane
        sidebarHeight=b.h
    }
    gpu.clipped(layout.list) {
        if !searching {
            let account=layout.account.offset(0,-sidebarScroll)
            gpu.rect(Box(account.x,account.cy-18,36,36),0x8b92a5,18)
            gpu.text(String(user.prefix(1)).uppercased(),account.x+18,account.cy,14,0xffffff,center:true,face:.bold)
            gpu.text(user,account.x+45,account.cy-8,13,ink,face:.bold)
            gpu.text("Local Account",account.x+45,account.cy+8,10,muted)
            button(account){settingsPage("users")}
        }
        var index=0
        for p in visible {
            if p.count<3 {if !searching {index+=1};continue}
            let key=p[0], title=p[1]
            let row=layout.row(index,scroll:(searching ? 74:0)+sidebarScroll)
            index+=1
            if row.bottom<layout.list.y || row.y>=layout.list.bottom {continue}
            let on=key==(searching ? pane:selected)
            button(row){settingsPage(key)}
            if on {gpu.rect(row,tint,Metric.settingsRadius)}
            gpu.rect(Box(x+18,row.cy-10,20,20),Int(p[2],radix:16) ?? tint,5)
            gpu.icon("pref-"+key,x+28,row.cy,14)
            gpu.text(title,x+46,row.cy,13,on ? 0xffffff:ink)
        }
    }
    if visible.isEmpty {gpu.text("No matching settings",layout.list.cx,layout.list.y+31,13,muted,center:true)}
    scrollIndicator(layout.list,sidebarScroll,sidebarLimit,inside:true){sidebarScroll=$0}
    let label=pane=="docktheme" ? "Dock Theme":panes.first(where:{$0.first==pane})?[1] ?? "About"
    if !compactFrames {
        if dark {
            let nav=layout.navigation(0)
            card(Box(nav.x-2,y+9,73,34),17,0x2b2d30,0x444649)
            gpu.rect(Box(nav.x+34,y+16,1,20),0x454649)
        }
        for i in 0...1 {
            let nav=layout.navigation(i)
            let enabled=i==0 ? !paneHistory.isEmpty:!paneForward.isEmpty
            symbol(i==0 ? "back":"forward",nav.cx,nav.cy,17,enabled ? ink:dark ? 0x686868:0xaaaaaa)
            button(nav){stepSettings(i)}
        }
        gpu.text(label,x+312,y+26,15,ink,face:.bold)
        if let ask=paneAskTool {
            let hit=Box(right.right-40,y+11,42,30)
            let hover=button(hit){ask.run(hit)}
            drawPaneAI(hit,hover,1)
        }
    }
    if pane=="logo" {logoGallery(right);return}
    if pane=="docktheme" {dockThemePane(right);return}
    if pane=="notifications" {notificationPane(right);return}
    if pane=="general" {generalPane(right);return}
    if pane=="about" {aboutPane(right);return}
    if pane=="storage" {storagePane(right);return}
    if pane=="displays" {displayPane(right);return}
    if pane=="wallpaper" {gallery(right);return}
    if pane=="firewall" {firewallPane(right);return}
    if ["network","wifi","vpn"].contains(pane) {networkPane(right);return}
    if pane=="extensions" && extensionDetails(right) {return}
    extraPane(right,label)
}
func option(_ r:Box,_ title:String,_ state:Bool,_ change:@escaping ()->Void) {
    gpu.text(title,r.x+13,r.cy,13,ink)
    let track=r.child(r.w-13-Metric.switchWidth,(r.h-Metric.switchHeight)/2,Metric.switchWidth,Metric.switchHeight)
    gpu.rect(track,state ? tint:colors.track.rgb,8)
    gpu.rect(Box(state ? track.right-14:track.x+1,track.y+1,13,13),0xffffff,7)
    button(r,change)
}

func stepSettings(_ i:Int) {
    if i==0,let past=paneHistory.popLast() {paneForward.append(pane);pane=past;clearInput()}
    if i==1,let next=paneForward.popLast() {paneHistory.append(pane);pane=next;clearInput()}
}
