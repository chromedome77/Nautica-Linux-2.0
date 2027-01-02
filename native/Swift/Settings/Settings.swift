import PacificNativeKit
import Glibc

let solidGroup="Solid Colors"
private let swatches:[(name:String,rgb:Int)]=[
    ("White",0xffffff),("Mist",0xe1e6ec),("Silver",0xb5bcc6),("Slate",0x677383),("Graphite",0x30343b),("Black",0),
    ("Ice",0xcde9f7),("Sky",0x81b4dc),("Blue",0x397bc3),("Ocean",0x24537a),("Navy",0x172f50),("Midnight",0x101a2b),
    ("Mint",0xbadfce),("Sage",0x89ab94),("Forest",0x255248),("Lagoon",0x188a94),("Indigo",0x514e94),("Lavender",0xb7a6db),
    ("Ivory",0xf6ecd7),("Sand",0xd9bb91),("Ochre",0xd39743),("Clay",0xb96349),("Rose",0xda8a91),("Plum",0x683d5e)
]
func wallpaperName(_ id:Int)->String {
    guard let color=SolidWallpaper(id:id) else {return artwork[id].title}
    return swatches.first{$0.rgb==color.rgb}?.name ?? "Custom Color"
}
var galleryItems:[Int] {
    let term=focusField=="wallpapers" ? query.lowercased():""
    var items=shownArt.filter { i in
        (group.isEmpty || group==artwork[i].group) &&
            (term.isEmpty || (artwork[i].title+" "+artwork[i].group).lowercased().contains(term))
    }
    if group.isEmpty || group==solidGroup {
        var colors=swatches.map{SolidWallpaper(rgb:$0.rgb)}
        if let current=SolidWallpaper(id:desktopPapers[parkedDesktop("settings") ?? activeDesktop]),!colors.contains(current) {
            colors.insert(current,at:0)
        }
        for color in colors where term.isEmpty || (wallpaperName(color.id)+" "+solidGroup+" "+color.key).lowercased().contains(term) {
            items.append(color.id)
        }
    }
    return items
}
func choosePaper(_ index:Int) {
    desktopPapers.choose(index,on:activeDesktop)
    dirty()
}
var paneForward=[String]()
func settingsPage(_ name:String) {
    if page=="settings" && pane != name && pointerDown {prioritize_redraw()}
    if pane != name && name=="docktheme" {beginDockTheme()}
    if pane != name {leaveAppPermissions();resetReview();paneHistory.append(pane);if paneHistory.count>64 {paneHistory.removeFirst()};paneForward=[]}
    if name=="wallpaper" {forgetDesktop("settings")}
    pane=name; openPage("settings")
    if ["panes","traffic","accessFilter"].contains(focusField) {clearInput()}
}
func gallery(_ b:Box) {
    let desktop=parkedDesktop("settings") ?? activeDesktop,current=desktopPapers[desktop]
    let solid=SolidWallpaper(id:current),palette=group==solidGroup
    guard solid != nil || artwork.indices.contains(current) else {return}
    let layout=GalleryLayout(b)
    let r=layout.card
    card(r,Metric.wallpaperRadius,tile,colors.s_line.rgb)
    if let original=Int(nativePrefs.inherited["active"] ?? ""),artwork.indices.contains(original) {
        _=resetSpace(r.child(0,0,r.w,42),current != original){choosePaper(original)}
    }
    gpu.thumbnail(current,layout.preview,9)
    gpu.outline(layout.preview,9,dark ? 0xffffff:0,dark ? 0.14:0.10)
    let xx=layout.title.x
    let name=wallpaperName(current)
    let size=Metric.wallpaperTitle
    var first="",second=""
    for word in name.split(separator:" ") {
        let candidate=first+(first.isEmpty ? "":" ")+word
        if second.isEmpty && (first.isEmpty || gpu.measure(candidate,size,face:.display)<=layout.title.w) { first=candidate }
        else {second+=(second.isEmpty ? "":" ")+word}
    }
    let dy=second.isEmpty ? 0:12
    gpu.text("Desktop \(desktop) wallpaper",xx,r.y+36-dy,12,muted)
    gpu.text(gpu.fitted(first,layout.title.w,size,face:.display),xx,layout.title.cy-dy,size,ink,face:.display)
    if !second.isEmpty {
        gpu.text(gpu.fitted(second,layout.title.w,size,face:.display),xx,layout.title.cy+dy,size,ink,face:.display)
    }
    let detail=solid.map{"Solid Color  ·  "+$0.key} ?? (artwork[current].group+"  ·  "+gpu.resolution(current))
    gpu.text(detail,xx,r.y+86+dy,12,muted,limit:layout.title.w)
    let choose=layout.choose.offset(0,dy)
    action(choose,"Choose a Picture…"){
        forgetDesktop("pictures");openPage("pictures")
    }
    let items=galleryItems
    let filter=layout.collection
    action(filter,gpu.fitted(group.isEmpty ? "All Collections":group,95,13)+"   ") { popup("collections",filter.x,filter.bottom+2) }
    symbol("down",filter.x+109,filter.cy,13,ink)
    let narrow=layout.title.w<274
    let buttonBox=narrow ? filter.offset(136,0):choose.child(152,0,122,choose.h)
    smallButton(buttonBox,palette ? "Custom Color…":solidGroup,primary:true) {
        if palette {chooseWallpaperColor(solid?.rgb ?? 0x24537a)}
        else {clearInput();group=solidGroup}
    }
    if !narrow {
        let unit=palette ? "color":group.isEmpty ? "wallpaper":"picture"
        gpu.text("\(items.count) "+unit+(items.count==1 ? "":"s"),b.x+139,filter.cy,12,muted)
    }
    searchBox(layout.search,"wallpapers","Search wallpapers")
    let grid=palette ? Flow(layout.grid.bounds,minimum:82,rowHeight:84,gap:8,spacing:9,limit:6):layout.grid
    let overflow=grid.overflow(items.count,padding:18)
    maxScroll=(overflow+grid.pitch-1)/grid.pitch
    let offset=min(overflow,scroll*grid.pitch)
    gpu.clipped(grid.bounds) {
        for (i,item) in items.enumerated() {
            let row=grid.cell(i,scroll:offset)
            if row.bottom<grid.bounds.y || row.y>=grid.bounds.bottom {continue}
            let preview=row.child(0,0,row.w,row.h-22)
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
            gpu.text(gpu.fitted(wallpaperName(item),row.w-12,12),row.cx,preview.bottom+12,12,ink,center:true)
        }
    }
    if items.isEmpty {gpu.text("No matching wallpapers",b.cx,b.y+239,12,muted,center:true)}
}
func preferences(_ b:Box) {
    let layout=SettingsLayout(b,compact:compactFrames)
    let right=layout.content
    defer {drawResetBadge(right)}
    if drawing==page {firewallNavigation(pane);networkNavigation(pane)}
    settingsSidebar(b)
    let label=settingsTitle
    if !compactFrames {
        let capsule=layout.navigationCapsule
        gpu.rect(capsule,dark ? 0x2b2d30:0xfafafa,14)
        gpu.hairline(capsule,14,ink,dark ? 0.15:0.12)
        gpu.rect(Box(capsule.cx,capsule.cy-7,1,14),ink,0,0.15)
        for i in 0...1 {
            let nav=layout.navigation(i)
            let enabled=i==0 ? viewingDisk || viewingAppPermissions || reviewingPackage || !paneHistory.isEmpty:!paneForward.isEmpty
            if enabled && windowTool(nav,"settings.history."+String(i),i==0 ? "Back":"Forward",{stepSettings(i)}) {
                gpu.rect(Box(nav.cx-12,capsule.cy-12,24,24),ink,12,0.07)
            }
            symbol(i==0 ? "back":"forward",nav.cx,capsule.cy,17,enabled ? ink:dark ? 0x87878a:0xaaaaaa)
        }
        gpu.text(label,layout.headingX,capsule.cy,15,ink,face:.bold)
        if let ask=paneAskTool {
            let from=layout.headingX+gpu.measure(label,15,face:.bold)+14
            if let box=DiminutiveTitleBar.centered(right,captionWidth(ask.caption),captionHeight,cy:capsule.cy,from:from,to:right.right) {
                captionButton(pane=="network" ? box.offset(right.right-box.right,0):box,ask,1)
            }
            else {
                let hit=Box(right.right-40,capsule.cy-15,40,30)
                let hover=button(hit){ask.run(hit)}
                drawPaneAI(hit,hover,1)
            }
        }
    }
    if pane=="controlcenter" {controlCenterSettings(right);return}
    if pane=="logo" {logoGallery(right);return}
    if pane=="systemfont" {systemFontPane(right);return}
    if pane=="docktheme" {dockThemePane(right);return}
    if pane=="notifications" {notificationPane(right);return}
    if pane=="customize" {customizeSettings(right);return}
    if pane=="general" {generalPane(right);return}
    if pane=="about" {aboutPane(right);return}
    if pane=="storage" {storagePane(right);return}
    if pane=="displays" {displayPane(right);return}
    if pane=="wallpaper" {gallery(right);return}
    if pane=="appaccess" {appAccessPane(right);return}
    if pane=="traffic" {trafficPanel(right);return}
    if pane=="firewall" {firewallPane(right);return}
    if ["network","wifi","vpn","bluetooth"].contains(pane) {networkPane(right);return}
    if pane=="extensions" && extensionDetails(right) {return}
    extraPane(right)
}

func stepSettings(_ i:Int) {
    if viewingDisk && i==0 {leaveDisk();return}
    if viewingAppPermissions {leaveAppPermissions();return}
    if reviewingPackage && i==0 {if !applicationBusy {leaveReview()};return}
    if i==1 && !paneForward.isEmpty {resetReview()}
    if i==0,let past=paneHistory.popLast() {paneForward.append(pane);pane=past;clearInput()}
    if i==1,let next=paneForward.popLast() {paneHistory.append(pane);pane=next;clearInput()}
}
