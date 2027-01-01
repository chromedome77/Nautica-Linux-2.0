import PacificNativeKit

/// Icon Studio. Changes stay in a draft until Apply; the desktop shows them only with Preview on Desktop.
var savedIcons=IconSelection.desktop(),systemIcons=IconPack.whiteSur
var iconLooks=[IconLook]()
var favoriteIcons=Set<String>()
var desktopIconsStyle=[String:IconFace]()

private struct Step:Equatable {var icons=IconSelection(),looks=[IconLook]()}
private var draft=IconSelection(),sample=false,showFiles=false,selectedRole=IconRole.finder
private var steps=[Step](),position=0
/// What a style is for: the chosen icon, those that are ticked, or all in this list.
private enum Scope:Int {case one,some,all}
private var scope=Scope.one,ticked=Set<IconRole>(),editingDark=false
private var allApps:Bool {scope == .all && !showFiles}
private var gridOffset=0,listOffset=0,pageOffset=0,shelfOffset=0,gridLimit=0,listLimit=0,pageLimit=0,shelfLimit=0
private var sliding=false
private var roleQuery="",finding=false
private var installedIcons=[IconRole]()
private var roles=IconRole.apps
func refreshInstalledIcons() {
    var seen=Set<String>()
    installedIcons=apps.compactMap { item in
        guard item.id==item.icon,seen.insert(item.icon).inserted else {return nil}
        return IconRole(launcher:item.icon,name:item.name)
    }.sorted{$0.title.lowercased()<$1.title.lowercased()}
    updateRoles()
}
private func updateRoles() {
    roles=IconRole.matching(roleQuery,files:showFiles,installed:installedIcons)
    if let current=roles.first(where:{$0==selectedRole}) {selectedRole=current}
    else if let first=roles.first {selectedRole=first;pageOffset=0}
}
private func filterRoles(_ text:String) {
    roleQuery=String(text.filter{!$0.isNewline && $0 != "\t"}.prefix(48))
    finding=true;gridOffset=0;pageOffset=0;if scope == .all {scope = .one}
    updateRoles()
    if !roleQuery.isEmpty,let first=roles.first {selectedRole=first}
    reveal();dirty()
}
private func findRole() {filterRoles("")}
/// The appearance that is being edited, which is also the one that is shown.
private var night:Bool {finish.dark == nil ? dark:editingDark}
private var finish:IconFinish {allApps ? draft.base:draft.finish(selectedRole)}
private var style:IconStyle {finish.style(dark:night)}

var activeIcons:IconSelection {sample ? draft:savedIcons}
func refreshIconStyle() {
    desktopIconsStyle=activeIcons.faces(system:systemIcons)
}
func beginIconPreview() {
    if !stack.contains("iconpreview") && !stashed.contains("iconpreview") {
        draft=savedIcons;sample=false;scope = .one;ticked=[];editingDark=dark;roleQuery="";finding=false
        refreshInstalledIcons()
        steps=[Step(icons:draft,looks:iconLooks)];position=0
        gridOffset=0;pageOffset=0
    }
    refreshIconStyle()
}
func endIconPreview() {
    sample=false;draft=savedIcons;refreshIconStyle()
}
private func commitIcons() {
    savedIcons=draft;sample=false;refreshIconStyle()
    nativePrefs.changed();dirty()
}
private func revert() {
    edit{draft=savedIcons}
    sample=false;refreshIconStyle()
}
private func show() {
    if draft==savedIcons {sample=false}
    refreshIconStyle();dirty()
}
private func edit(_ update:()->Void) {
    update();show()
    if !sliding {record()}
}
private func record() {
    let now=Step(icons:draft,looks:iconLooks)
    guard steps.indices.contains(position),steps[position] != now else {return}
    steps=Array(steps[...position].suffix(60))+[now]
    position=steps.count-1
}
private func go(_ by:Int) {
    guard steps.indices.contains(position+by) else {return}
    position+=by
    draft=steps[position].icons
    if iconLooks != steps[position].looks {iconLooks=steps[position].looks;message="";nativePrefs.changed()}
    show()
}
func iconLift() {
    finishIconDrag()
    guard sliding else {return}
    sliding=false;record()
}
private func restyle(_ change:(inout IconFinish)->Void) {
    edit{draft.restyle(scope == .one ? [selectedRole]:scope == .some ? Array(ticked):IconRole.files,everyApp:allApps,change)}
}
private func tick(_ role:IconRole) {
    if ticked.contains(role) {ticked.remove(role)} else {ticked.insert(role);selectedRole=role}
    if !ticked.contains(selectedRole),let next=roles.first(where:ticked.contains) {selectedRole=next}
    dirty()
}
private func setStyle(_ change:(inout IconStyle)->Void) {
    let night=night
    restyle{now in
        var s=now.style(dark:night)
        change(&s)
        if now.dark != nil && night {now.dark=s} else {now.light=s}
    }
}
private func resetIcon() {edit{draft.reset(selectedRole)}}
private func resetAll() {edit{draft=IconSelection.desktop()}}
private func pick(_ role:IconRole) {
    if !roles.contains(role) {roleQuery="";updateRoles()}
    if selectedRole != role {pageOffset=0}
    selectedRole=roles.first(where:{$0==role}) ?? role;finding=false;if scope == .all {scope = .one}
    reveal();dirty()
}
/// From a page that shows this kind of icon.
func openIcons(for role:IconRole) {
    openPage("iconpreview")
    if IconRole.files.contains(role) != showFiles {switchTab(!showFiles)}
    pick(role)
}
private func reveal() {
    guard let frame=windowBox("iconpreview"),let i=roles.firstIndex(of:selectedRole) else {return}
    let l=IconStudioLayout(clientWindow("iconpreview",frame)),cell=l.cell(i,scroll:gridOffset),area=l.grid
    if cell.y<area.y+8 {gridOffset-=area.y+8-cell.y} else if cell.bottom>area.bottom-8 {gridOffset+=cell.bottom-area.bottom+8}
    gridOffset=max(0,min(l.overflow(roles.count),gridOffset))
}
private func switchTab(_ files:Bool) {
    guard files != showFiles else {return}
    showFiles=files;gridOffset=0;pageOffset=0;scope = .one;ticked=[];roleQuery="";finding=false
    updateRoles();selectedRole=roles[0]
    dirty()
}
private func saveLook() {
    let first=(1...99).map{"Look \($0)"}.first{name in !iconLooks.contains{$0.name==name}} ?? "Look"
    showPrompt("Save this look","Keeps the set, every icon you chose and all styles.","Save",first){text in
        let name=IconLook.clean(text)
        guard !name.isEmpty else {return "Enter a name."}
        if let i=iconLooks.firstIndex(where:{$0.name==name}) {iconLooks[i]=IconLook(name,draft)}
        else if iconLooks.count<IconLook.limit {iconLooks.append(IconLook(name,draft))}
        else {return "Remove a look first. There is room for \(IconLook.limit)."}
        record();nativePrefs.changed()
        return nil
    }
}
private func removeLook(_ name:String) {
    iconLooks.removeAll{$0.name==name}
    record();nativePrefs.changed();dirty()
    hear(.trash)
    message="“\(name)” was removed. ⌘Z brings it back."
}

// MARK: Keys and menus

func iconPreviewKey(_ key:Int32,_ code:Int32)->Bool {
    if key==0xff0d && !finding && scope == .one {openIconLibrary();return true}
    if key==0xff1b && (finding || !roleQuery.isEmpty) {
        filterRoles("");finding=false;return true
    }
    if finding {
        if key==0xff08 || key==0xffff {filterRoles(String(roleQuery.dropLast()));return true}
        if key==0xff0d {if !roles.isEmpty {pick(selectedRole)};return true}
    }
    if code>32 || (code==32 && finding),code != 127,let c=Unicode.Scalar(Int(code)) {
        filterRoles((finding ? roleQuery:"")+String(c));return true
    }
    let i=roles.firstIndex(of:selectedRole) ?? 0
    let columns=windowBox("iconpreview").map{IconStudioLayout(clientWindow("iconpreview",$0)).columns} ?? 4
    switch key {
    case 0xff09:switchTab(!showFiles)
    case 0xff51,0xff52,0xff53,0xff54:
        let next=i+(key==0xff51 ? -1:key==0xff52 ? -columns:key==0xff53 ? 1:columns)
        if roles.indices.contains(next) {pick(roles[next])}
    case 0xff0d:if draft != savedIcons {commitIcons()}
    case 32 where scope == .some:tick(selectedRole)
    case 32:if draft != savedIcons {sample.toggle();refreshIconStyle()}
    case 0xff08,0xffff:if draft.isChanged(selectedRole) {resetIcon()}
    default:return false
    }
    dirty()
    return true
}
func iconShortcut(_ key:Int32,_ shift:Bool)->Bool {
    if overlay=="iconLibrary" {
        if key==102 {filterPictures("");return true}
        if key==118 {filterPictures(libraryQuery+pasteboard);return true}
    }
    guard page=="iconpreview",overlay.isEmpty,pending==nil else {return false}
    switch key {
    case 102:findRole()
    case 108:openIconLibrary()
    case 118 where finding:filterRoles(roleQuery+pasteboard)
    case 99,120:
        guard finding else {return false}
        pasteboard=roleQuery
        if key==120 {findRole()}
    case 122:go(shift ? 1:-1)
    case 90:go(1)
    case 115:saveLook()
    case 49:switchTab(false)
    case 50:switchTab(true)
    default:return false
    }
    return true
}
func iconScroll(_ direction:Int)->Bool {
    if overlay=="iconLibrary" {shelfOffset=min(shelfLimit,max(0,shelfOffset+direction*IconStudioLayout.picturePitch));dirty();return true}
    guard page=="iconpreview",overlay.isEmpty,pending==nil,let frame=windowBox("iconpreview") else {return false}
    let l=IconStudioLayout(clientWindow("iconpreview",frame))
    if l.sidebar.has(pointerX,pointerY) {listOffset=min(listLimit,max(0,listOffset+direction*30))}
    else if l.inspector.has(pointerX,pointerY) {pageOffset=min(pageLimit,max(0,pageOffset+direction*48))}
    else {gridOffset=min(gridLimit,max(0,gridOffset+direction*57))}
    dirty();return true
}
func iconOverlay(_ name:String)->Bool {
    if name=="iconLibrary" {library();return true}
    guard page=="iconpreview" else {return false}
    let changed=draft != savedIcons
    let rows:[MenuItem]
    switch name {
    case "File":
        rows=[MenuItem("Save Look…","⌘S",action:saveLook),.divider,MenuItem("Apply",enabled:changed,action:commitIcons),
              MenuItem("Revert",enabled:changed,action:revert),.divider,MenuItem("Close","⌘W"){closePage("iconpreview")}]
    case "Edit":
        rows=[MenuItem("Undo","⌘Z",enabled:position>0){go(-1)},MenuItem("Redo","⇧⌘Z",enabled:position+1<steps.count){go(1)},.divider,
              MenuItem("Reset “\(selectedRole.title)”",enabled:draft.isChanged(selectedRole),action:resetIcon),
              MenuItem("Reset All Icons",enabled:draft != IconSelection.desktop(),action:resetAll)]
    case "View":
        rows=[MenuItem("Apps","⌘1",checked:!showFiles){switchTab(false)},MenuItem("Folders & Files","⌘2",checked:showFiles){switchTab(true)},.divider,
              MenuItem("Find in Grid…","⌘F",action:findRole),
              MenuItem("Icon Library…","⌘L",enabled:scope == .one && !roles.isEmpty,action:openIconLibrary),
              MenuItem("Preview on Desktop",enabled:changed,checked:sample){sample.toggle();refreshIconStyle();dirty()}]
    default:return false
    }
    drawMenu(name,rows)
    return true
}

// MARK: Parts

private func heading(_ words:String,_ x:Int,_ y:Int) {gpu.text(words,x,y,11,muted,face:.bold)}
private func face(_ role:IconRole,_ x:Int,_ y:Int,_ size:Int,_ icons:IconSelection) {
    gpu.face(gpu.iconFace(role,icons),x,y,size,dark:night)
}
private func swatches(_ x:Int,_ y:Int,_ chosen:String,_ change:@escaping (String)->Void) {
    for (i,color) in IconStyle.colors.enumerated() {
        let b=IconStudioLayout.swatch(i,x,y),disc=b.inset(3)
        let over=button(b){change(color.name)}
        if let rgb=IconStyle.rgb(color.name,accent:tint) {
            gpu.rect(disc,rgb,disc.w/2)
            gpu.outline(disc,disc.w/2,dark ? 0xffffff:0,0.22)
            if color.name=="accent" {gpu.rect(Box(disc.cx-3,disc.cy-3,6,6),0xffffff,3,0.95)}
        } else {
            gpu.outline(disc,disc.w/2,muted,0.8)
            gpu.stroke(Double(disc.x)+4,Double(disc.bottom)-4,Double(disc.right)-4,Double(disc.y)+4,1.5,0xf0443f)
        }
        if color.name==chosen {gpu.outline(b,b.w/2,tint);gpu.outline(b.inset(1),b.w/2-1,tint)}
        else if over {gpu.outline(b,b.w/2,ink,0.25)}
    }
}

private func sidebar(_ l:IconStudioLayout) {
    let side=l.sidebar
    gpu.paint(side,colors.side,Metric.windowRadius)
    gpu.paint(side.child(side.w-14,0,14,side.h),colors.side)
    gpu.paint(side.child(side.w-1,0,1,side.h),colors.line)
    var y=l.list.y-listOffset
    func title(_ words:String) {heading(words,side.x+20,y+13);y+=26}
    func row(_ name:String,_ on:Bool,_ sample:IconSelection,remove:(()->Void)?=nil,_ choose:@escaping ()->Void) {
        let r=Box(side.x+10,y,side.w-21,30)
        y+=31
        guard r.bottom>l.list.y,r.y<l.list.bottom else {return}
        let over=button(r,choose)
        if on || over {gpu.rect(r,ink,6,on ? 0.11:0.05)}
        gpu.face(sample.face(.pictures,system:systemIcons),r.x+19,r.cy,22,dark:dark)
        gpu.text(gpu.fitted(name,r.w-(remove==nil ? 44:66),13),r.x+37,r.cy,13,ink,face:on ? .semibold:.regular)
        if over,let remove=remove {
            let x=r.child(r.w-26,4,22,22)
            if button(x,remove) {gpu.rect(x,ink,6,0.1)}
            symbol("fine-cross",x.cx,x.cy,12,ink)
        }
    }
    gpu.clipped(l.list) {
        title("Icon Sets")
        row("Computer Default",draft.pack==nil && draft.letters==nil,IconSelection()){edit{draft.pack=nil;draft.letters=nil}}
        for pack in IconPack.allCases {
            var icons=IconSelection();icons.pack=pack
            row(pack.title,draft.pack==pack && draft.letters==nil,icons){edit{draft.pack=pack;draft.letters=nil}}
        }
        y+=10;title("Letters")
        for set in LetterSet.allCases {
            var icons=IconSelection();icons.letters=set
            row(set.rawValue,draft.letters==set,icons){edit{draft.letters=set}}
        }
        y+=10;title("Styles for All Apps")
        for entry in IconSelection.styles {
            var icons=IconSelection();icons.pack=draft.pack;icons.base=entry.finish
            row(entry.title,draft.base==entry.finish && draft.letters==nil,icons){edit{draft.base=entry.finish;draft.letters=nil}}
        }
        y+=10;title("My Looks")
        for look in iconLooks {
            row(look.name,draft==look.selection,look.selection,remove:{removeLook(look.name)}){edit{draft=look.selection}}
        }
        if iconLooks.isEmpty {gpu.text("None saved yet",side.x+20,y+10,12,muted);y+=24}
    }
    listLimit=max(0,y+listOffset-l.list.bottom);listOffset=min(listLimit,max(0,listOffset))
    if side.has(pointerX,pointerY) {scrollIndicator(l.list.child(0,0,l.list.w-2,l.list.h),listOffset,listLimit,inside:true){listOffset=$0}}
    let foot=side.bottom-176
    gpu.paint(Box(side.x,foot,side.w-1,1),colors.line)
    smallButton(Box(side.x+14,foot+14,side.w-29,26),"Save Look…",enabled:draft != IconSelection.desktop()){saveLook()}
    gpu.paint(Box(side.x+14,foot+54,side.w-29,1),colors.line)
    gpu.text("Computer default",side.x+16,foot+72,11,muted)
    gpu.text(systemIcons.title,side.x+16,foot+89,13,ink,face:.semibold)
    let auth=iconAuthorization,pack=draft.pack ?? systemIcons
    smallButton(Box(side.x+14,foot+107,side.w-29,26),"Set for All Users…",enabled:auth.enabled && draft.letters==nil && pack != systemIcons){setSystemIcons(pack)}
    gpu.text(gpu.fitted(auth.reason,side.w-24,11),side.cx,foot+151,11,muted,center:true)
}

private var iconSlots=[(Box,IconRole)]()
private var heldIcon:(source:IconRole,x:Int,y:Int,moved:Bool)?
private var previousPick:(IconRole,Double)?
private func iconSlot(_ cell:Box,_ role:IconRole)->Bool {
    if drawing==page {iconSlots.append((cell.intersection(gpu.clip),role))}
    return button(cell) {
        heldIcon=(role,pointerX,pointerY,false)
        slide={_ in
            guard let held=heldIcon else {return}
            if abs(held.x-pointerX)+abs(held.y-pointerY)>=6 {heldIcon?.moved=true}
        }
    }
}
private func destination()->(Box,IconRole)? {
    if let slot=iconSlots.last(where:{$0.0.has(pointerX,pointerY)}) {return slot}
    return scope == .one && iconBin.has(pointerX,pointerY) ? (iconBin,selectedRole):nil
}
func drawIconDrag() {
    guard let held=heldIcon,held.moved else {return}
    if let (cell,role)=destination(),role != held.source {gpu.outline(cell.inset(1),9,tint);gpu.outline(cell.inset(2),9,tint)}
    face(held.source,pointerX+12,pointerY+12,48,draft)
}
func cancelIconDrag()->Bool {
    guard heldIcon != nil else {return false}
    heldIcon=nil;slide=nil;dirty();return true
}
private func finishIconDrag() {
    guard let held=heldIcon else {return}
    heldIcon=nil
    guard page=="iconpreview",overlay.isEmpty,let (_,target)=destination() else {dirty();return}
    if scope == .some && !held.moved && IconRole.files.contains(target)==showFiles {tick(target);return}
    if IconRole.files.contains(target) != showFiles {switchTab(!showFiles)}
    pick(target)
    if held.moved && target != held.source {
        edit{draft.copyIcon(from:held.source,to:target,system:systemIcons)}
        previousPick=nil
    } else if !held.moved {
        if let last=previousPick,last.0==target,frame_time()-last.1<doubleClickTime {openIconLibrary();previousPick=nil}
        else {previousPick=(target,frame_time())}
    }
}
private func grid(_ l:IconStudioLayout) {
    let matches=roles
    gridLimit=l.overflow(matches.count);gridOffset=min(gridLimit,max(0,gridOffset))
    if matches.isEmpty {
        gpu.text(showFiles ? "No matching folders or files":"No matching apps",l.grid.cx,l.grid.cy-14,15,ink,center:true,face:.semibold)
        smallButton(Box(l.grid.cx-60,l.grid.cy+8,120,26),"Clear Search",findRole)
    }
    gpu.clipped(l.grid) {
        for (i,role) in matches.enumerated() {
            let cell=l.cell(i,scroll:gridOffset)
            if cell.bottom<l.grid.y {continue}
            if cell.y>l.grid.bottom {break}
            let on=scope == .one ? role==selectedRole:scope == .all || ticked.contains(role),over=iconSlot(cell,role)
            if on || over {gpu.rect(cell,on ? tint:ink,9,on ? 0.13:0.05)}
            if on {gpu.outline(cell,9,tint,0.8)}
            face(role,cell.cx,cell.y+46,64,draft)
            if scope == .some {
                let dot=cell.child(8,8,14,14)
                if on {gpu.rect(dot,tint,7)} else {gpu.outline(dot,7,ink,0.45)}
            }
            let name=gpu.fitted(role.title,cell.w-14,12,face:on ? .semibold:.regular)
            gpu.text(name,cell.cx,cell.y+93,12,ink,center:true,face:on ? .semibold:.regular)
            if draft.isChanged(role) {gpu.rect(cell.child(cell.w-14,8,6,6),tint,3)}
        }
    }
    if l.grid.has(pointerX,pointerY) {scrollIndicator(l.grid.inset(4),gridOffset,gridLimit,inside:true){gridOffset=$0}}
}

/// The first icons of the Dock in the draft.
private func dockStrip(_ l:IconStudioLayout) {
    let d=l.dock
    gpu.paint(d.child(0,0,d.w,1),colors.line)
    let ids=pins.compactMap{id in id=="launcher" ? IconRole.launcher:IconRole(rawValue:app(id).icon)}+[.downloads,.trash]
    let size=44,pitch=size+Metric.dockGap,depth=Metric.dockDepth(size)
    let count=min(ids.count,(d.w-60)/pitch),shown=Array(ids.prefix(count))
    let w=count*pitch-Metric.dockGap+2*Metric.dockPad
    let plate=Box(d.cx-w/2,d.cy-depth/2,w,depth)
    dockPlate(plate,Metric.dockPad+size/4)
    gpu.iconSurface=dockDesign.iconSurface
    defer {gpu.iconSurface=nil}
    for (i,role) in shown.enumerated() {
        let spot=plate.child(Metric.dockPad-Metric.dockGap/2+i*pitch,Metric.dockPad,size+Metric.dockGap,size)
        _=iconSlot(spot,role)
        face(role,spot.cx,spot.cy,size,draft)
    }
}

private func inspector(_ l:IconStudioLayout) {
    let p=l.inspector
    gpu.paint(p.child(0,0,1,p.h),colors.line)
    guard !roles.isEmpty else {iconBin=Box(0,0,0,0);return}
    let x=p.x+16,w=p.w-32
    var y=l.page.y-pageOffset
    let role=selectedRole
    gpu.clipped(l.page) {
        if scope != .one {
            iconBin=Box(0,0,0,0)
            let shown=scope == .some ? Array(roles.filter(ticked.contains).prefix(3)):showFiles ? Array(roles.prefix(3)):[.finder,.pictures,.settings]
            for (i,r) in shown.enumerated() {face(r,p.cx+(2*i-shown.count+1)*31,y+54,56,draft)}
        } else {
            let bin=Box(x,y+4,w,96)
            iconBin=bin.intersection(l.page)
            button(bin,openIconLibrary)
            gpu.outline(bin,10,tint,0.44)
            face(role,p.cx,y+52,84,draft)
        }
        gpu.text(scope == .all ? (showFiles ? "All Folders & Files":"All Apps"):scope == .some ? (ticked.count==1 ? "1 Icon":"\(ticked.count) Icons"):gpu.fitted(role.title,w,15,face:.bold),p.cx,y+112,15,ink,center:true,face:.bold)
        gpu.text(scope == .all ? "A change reaches every icon":scope == .some ? "Click icons to add or remove them":"Choose an icon or drop a PNG here",p.cx,y+131,11,muted,center:true)
        y+=146
        segmentedControl(Box(x,y,w,26),["This Icon","Selected","All"],scope.rawValue){
            scope=Scope(rawValue:$0) ?? .one
            if scope == .some && ticked.isEmpty {ticked=[selectedRole]}
            dirty()
        }
        y+=40
        if scope == .some {
            smallButton(Box(x,y-6,w/2-4,26),"Select All",enabled:!roles.allSatisfy(ticked.contains)){ticked.formUnion(roles);dirty()}
            smallButton(Box(x+w/2+4,y-6,w/2-4,26),"Select None",enabled:!ticked.isEmpty){ticked=[];dirty()}
            y+=34
            if ticked.isEmpty {gpu.text("No icons selected",p.cx,y+18,12,muted,center:true);y+=40;pageLimit=0;pageOffset=0;return}
        }
        if scope == .one {
            let now=draft.asset(role,system:systemIcons)
            if role == .finder {
                heading("Letter or Symbol",x,y+6);y+=18
                for (i,mark) in ["F","★","◆","♥"].enumerated() {
                    let b=Box(x+i*36,y,34,32),selected=draft.finderSymbol==mark
                    let hover=button(b){choosePicture("mark:"+mark)}
                    gpu.rect(b,selected ? tint:ink,7,selected ? 0.15:hover ? 0.10:0.05)
                    if selected {gpu.outline(b,7,tint,0.8)}
                    gpu.text(mark,b.cx,b.cy,17,ink,center:true,face:.bold)
                }
                smallButton(Box(x+146,y+3,w-146,26),"Custom…") {
                    finding=false
                    showPrompt("Finder Letter or Symbol","Type or paste one character to preview it on the Finder icon.","Preview",draft.finderSymbol ?? "F"){text in
                        guard let name=IconRole.finderMark(text) else {return "Enter one visible letter or symbol."}
                        choosePicture(name);return nil
                    }
                }
                y+=44
            }
            heading("Picture",x,y+6);y+=18
            for (i,name) in role.thumbnails(current:now).enumerated() {
                let b=Box(x+i*36,y,34,34),on=name==now && (role.installed || draft.letters==nil || draft.overrides[role] != nil || IconRole.files.contains(role))
                let over=button(b){choosePicture(name)}
                if on || over {gpu.rect(b,on ? tint:ink,7,on ? 0.15:0.06)}
                if on {gpu.outline(b,7,tint,0.8)}
                thumbnail(name,b.cx,b.cy,27)
            }
            let more=Box(x+w-34,y,34,34)
            if button(more,openIconLibrary) {gpu.rect(more,ink,7,0.06)}
            gpu.outline(more,7,ink,0.16);symbol("fine-dots",more.cx,more.cy,16,ink)
            y+=48
        }
        let split=finish.dark != nil,toggle=Box(x,y,w,20)
        button(toggle) {
            let night=night
            if !split {editingDark=dark}
            restyle{f in if split {f=IconFinish(f.style(dark:night))} else if f.dark==nil {f.dark=f.light}}
        }
        let box=Box(x,y+3,14,14)
        if split {gpu.rect(box,tint,7)} else {gpu.outline(box,7,ink,0.45)}
        gpu.text("Different in dark mode",x+22,y+10,12,ink)
        y+=28
        if split {segmentedControl(Box(x,y,w,26),["Light","Dark"],night ? 1:0){editingDark=$0==1;dirty()};y+=34}
        y+=6
        let s=style
        heading("Shape",x,y+6);y+=18
        for (i,shape) in IconShape.allCases.enumerated() {
            let b=Box(x+i*w/4,y,w/4-(i==3 ? 0:6),40),on=s.shape==shape
            let over=button(b){setStyle{$0.shape=shape}}
            gpu.rect(b,on ? tint:ink,7,on ? 0.15:over ? 0.1:0.05)
            if on {gpu.outline(b,7,tint,0.8)}
            let m=Box(b.cx-9,b.cy-9,18,18)
            if shape == .original {gpu.text("Off",b.cx,b.cy,12,ink,center:true,face:.medium)}
            else {gpu.rect(m,ink,shape == .circle ? 9:shape == .square ? 2:5,0.75)}
        }
        y+=54
        heading("Size",x,y+6);gpu.text("\(s.size) %",x+w-gpu.measure("\(s.size) %",11),y+6,11,muted)
        let rail=Box(x+7,y+18,w-14,20),span=IconStyle.sizes.count-1
        let at=rail.x+rail.w*(s.size-IconStyle.sizes.lowerBound)/span
        gpu.paint(Box(rail.x,rail.cy-2,rail.w,4),colors.track,2)
        gpu.rect(Box(rail.x,rail.cy-2,at-rail.x,4),tint,2)
        gpu.rect(Box(at-8,rail.cy-7,16,16),0,8,0.18);gpu.rect(Box(at-7,rail.cy-7,14,14),0xffffff,7)
        slider(rail){v in
            sliding=true
            setStyle{$0.size=IconStyle.sizes.lowerBound+(v*span+rail.w/2)/rail.w}
        }
        y+=50
        heading("Background",x,y+6);swatches(x-2,y+17,s.background){name in setStyle{$0.background=name}};y+=80
        heading(scope == .one && gpu.iconFace(role,draft).mark != nil ? "Symbol Color":"Tint",x,y+6);swatches(x-2,y+17,s.tint){name in setStyle{$0.tint=name}};y+=80
        heading("Shadow",x,y+6)
        let shadows=IconShadow.allCases
        segmentedControl(Box(x,y+18,w,26),shadows.map(\.title),shadows.firstIndex(of:s.shadow) ?? 0){i in setStyle{$0.shadow=shadows[i]}}
        y+=58
        switch scope {
        case .one:smallButton(Box(x,y,w,26),"Reset Icon",enabled:draft.isChanged(role),resetIcon)
        case .some:smallButton(Box(x,y,w,26),"Reset Selected Icons",enabled:ticked.contains(where:draft.isChanged)){edit{for r in ticked {draft.reset(r)}}}
        case .all where showFiles:smallButton(Box(x,y,w,26),"Reset Folders & Files",enabled:IconRole.files.contains(where:draft.isChanged)){edit{for r in IconRole.files {draft.reset(r)}}}
        case .all:smallButton(Box(x,y,w,26),"Reset All Icons",enabled:draft != IconSelection.desktop(),resetAll)
        }
        y+=42
    }
    pageLimit=max(0,y+pageOffset-l.page.bottom);pageOffset=min(pageLimit,max(0,pageOffset))
    if p.has(pointerX,pointerY) {scrollIndicator(l.page.child(0,0,l.page.w-1,l.page.h),pageOffset,pageLimit,inside:true){pageOffset=$0}}
}

func iconPreview(_ b:Box) {
    let l=IconStudioLayout(b)
    guard b.w>=IconStudioLayout.least.0,b.h>=IconStudioLayout.least.1 else {
        gpu.text("Enlarge this window to change icons.",b.cx,b.cy,14,ink,center:true)
        return
    }
    if drawing==page {iconSlots.removeAll(keepingCapacity:true)}
    sidebar(l)
    grid(l)
    dockStrip(l)
    inspector(l)
    // Drawn last, so that nothing which is scrolled shows over them.
    if !compactFrames {gpu.text("Icon Studio",b.x+86,b.y+26,14,ink,face:.semibold)}
    if compactFrames && !showFiles {
        smallButton(l.sidebar.child(14,13,171,26),"Change Finder Icon…"){pick(.finder);openIconLibrary()}
    }
    let active=finding && drawing==page && overlay.isEmpty
    button(l.search){finding=true;dirty()}
    studioSearch(l.search,roleQuery,showFiles ? "Find a folder or file":"Find an app",active,findRole)
    segmentedControl(l.tabs,["Apps","Folders & Files"],showFiles ? 1:0){switchTab($0==1)}
    smallButton(l.inspector.child(16,13,132,26),"Icon Library…",enabled:scope == .one && !roles.isEmpty,openIconLibrary)
    for (i,name) in ["fine-undo","fine-redo"].enumerated() {
        let spot=Box(l.inspector.right-76+i*32,b.y+12,28,28),live=i==0 ? position>0:position+1<steps.count
        if live,button(spot,{go(i==0 ? -1:1)}) {gpu.paint(spot,colors.fill,6)}
        gpu.icon("pk-"+name,spot.cx,spot.cy,16,ink,live ? 1:0.35)
    }
    gpu.paint(Box(l.sidebar.right,b.y+51,b.w-l.sidebar.w-1,1),colors.line)
    let f=l.footer,changed=draft != savedIcons
    gpu.paint(f.child(0,0,f.w,1),colors.line)
    smallButton(f.child(14,14,153,26),sample ? "End Preview":"Preview on Desktop",enabled:changed){
        sample.toggle();refreshIconStyle();dirty()
    }
    gpu.text(changed ? "Not applied yet":savedIcons==IconSelection.desktop() ? "Using the default":"Applied",f.x+181,f.cy,12,muted)
    smallButton(f.child(f.w-186,14,80,26),"Revert",enabled:changed,revert)
    smallButton(f.child(f.w-96,14,80,26),"Apply",enabled:changed,primary:true,commitIcons)
}

// MARK: Icon Library

private var collection=IconCollection.all,libraryQuery="",highlighted:Int?
private var pictures:[String] {
    let results=collection.pictures(matching:libraryQuery,favorites:favoriteIcons)
    guard selectedRole == .finder,collection == .all,libraryQuery.isEmpty else {return results}
    let first=Array(IconRole.finder.artwork.prefix(6))
    return first+results.filter{!first.contains($0)}
}

/// A contrasting surface for transparent black artwork in the picker only.
private func thumbnail(_ name:String,_ x:Int,_ y:Int,_ size:Int) {
    if dark && ["cube-black","cube-outline","finder-outline"].contains(name) {
        gpu.rect(Box(x-size/2,y-size/2,size,size),0xbfc0c6,size/5)
    }
    if !dark && name=="finder-monochrome" {
        let side=size*7/8+2
        gpu.rect(Box(x-side/2,y-side/2,side,side),0xd5d6db,side/5)
    }
    gpu.face(IconFace(asset:name,finish:IconFinish()),x,y,size,dark:night)
}

private func choosePicture(_ name:String) {
    overlay="";finding=false
    edit{draft.overrides[selectedRole]=(selectedRole.installed || draft.letters==nil) && name==draft.usual(selectedRole,system:systemIcons) ? nil:name}
}
func openIconLibrary() {
    guard scope == .one,!roles.isEmpty else {return}
    finding=false
    collection = selectedRole == .downloads ? .files:.all
    filterPictures(selectedRole == .downloads ? "Downloads":"")
    if selectedRole == .downloads {highlighted=pictures.firstIndex(of:draft.asset(selectedRole,system:systemIcons))}
    popup("iconLibrary")
}
private func filterPictures(_ text:String) {
    libraryQuery=String(text.prefix(48).filter{!$0.isNewline && $0 != "\t"})
    shelfOffset=0;highlighted=nil;dirty()
}
private func toggleFavorite(_ name:String) {
    if favoriteIcons.remove(name)==nil {favoriteIcons.insert(name)}
    highlighted=nil;nativePrefs.changed();dirty()
}
func iconLibraryKey(_ key:Int32,_ code:Int32) {
    guard let frame=windowBox("iconpreview") else {return}
    switch key {
    case 0xff1b:overlay=""
    case 0xff08:filterPictures(String(libraryQuery.dropLast()))
    case 0xff0d:
        let names=pictures
        if let i=highlighted,names.indices.contains(i) {choosePicture(names[i])}
        else if let first=names.first,!libraryQuery.isEmpty {choosePicture(first)}
    case 0xff51...0xff54:
        let l=IconStudioLayout(frame),names=pictures
        guard !names.isEmpty else {return}
        let delta=key==0xff51 ? -1:key==0xff53 ? 1:key==0xff52 ? -l.libraryColumns:l.libraryColumns
        let start=highlighted ?? (libraryQuery.isEmpty ? nil:0)
        let i=max(0,min(names.count-1,start.map{$0+delta} ?? 0))
        highlighted=i
        let cell=l.picture(i,scroll:shelfOffset)
        if cell.y<l.shelf.y+8 {shelfOffset-=l.shelf.y+8-cell.y}
        if cell.bottom>l.shelf.bottom-8 {shelfOffset+=cell.bottom-l.shelf.bottom+8}
    default:
        if code>=32,code != 127,let c=Unicode.Scalar(Int(code)) {filterPictures(libraryQuery+String(c))}
    }
    dirty()
}

private func studioSearch(_ b:Box,_ value:String,_ hint:String,_ active:Bool,_ clearText:@escaping ()->Void) {
    gpu.paint(b,colors.s_search,6);gpu.outline(b,6,active ? tint:colors.s_line.rgb)
    symbol("search",b.x+16,b.cy,15,muted)
    let x=b.x+30,text=gpu.fittedEnd(value,b.w-58,13)
    gpu.text(text.isEmpty ? hint:text,x,b.cy,13,text.isEmpty ? muted:ink)
    if active {gpu.rect(Box(x+gpu.measure(text,13),b.cy-8,1,16),tint)}
    if !value.isEmpty {
        let clear=b.child(b.w-24,2,22,22)
        button(clear,clearText)
        gpu.rect(clear.inset(4),muted,7)
        symbol("close",clear.cx,clear.cy,10,colors.s_page.rgb)
    }
}

private func library() {
    guard let frame=windowBox("iconpreview") else {overlay="";return}
    let l=IconStudioLayout(frame),b=l.library,a=l.shelf,names=pictures
    gpu.rect(frame,0,Metric.windowRadius,0.28)
    shadow(b,12);gpu.paint(b,colors.window,12);gpu.outline(b,12,dark ? 0xffffff:0,dark ? 0.16:0.14);button(b){}
    gpu.text("Icon Library",b.x+20,b.y+28,16,ink,face:.bold)
    gpu.text("Choose an icon for \(selectedRole.title)",b.x+138,b.y+28,13,muted)
    studioSearch(b.child(b.w-258,14,238,28),libraryQuery,"Search icons",true){filterPictures("")}
    let groups=IconCollection.allCases
    segmentedControl(b.child(20,54,b.w-40,28),groups.map{$0.rawValue},groups.firstIndex(of:collection) ?? 0) {i in
        collection=groups[i];filterPictures(libraryQuery)
    }
    card(a,8,colors.pane.rgb,colors.line.rgb)
    shelfLimit=l.libraryOverflow(names.count);shelfOffset=min(shelfLimit,max(0,shelfOffset))
    let now=draft.asset(selectedRole,system:systemIcons)
    var hint="Click a heart to save a favorite."
    if names.isEmpty {
        let empty=collection == .favorites && favoriteIcons.isEmpty
        gpu.text(empty ? "No favorites yet":"No matching icons",a.cx,a.cy-13,15,ink,center:true,face:.semibold)
        gpu.text(empty ? "Click the heart on an icon to keep it here.":"Try another name or category.",a.cx,a.cy+12,13,muted,center:true)
    }
    gpu.clipped(a.inset(1)) {
        for (i,name) in names.enumerated() {
            let cell=l.picture(i,scroll:shelfOffset)
            if cell.bottom<a.y {continue}
            if cell.y>a.bottom {break}
            let on=name==now && (draft.letters==nil || draft.overrides[selectedRole] != nil || IconRole.files.contains(selectedRole)),over=button(cell){choosePicture(name)}
            let active=highlighted==i || (highlighted==nil && !libraryQuery.isEmpty && i==0)
            if on || active || over {gpu.rect(cell,on || active ? tint:ink,9,on || active ? 0.13:0.06)}
            if active || (on && highlighted==nil && libraryQuery.isEmpty) {gpu.outline(cell,9,tint,0.85)}
            thumbnail(name,cell.cx,cell.y+35,60)
            let title=IconRole.title(ofArtwork:name),parts=title.split(separator:",",maxSplits:1)
            let label=gpu.fitted(String(parts[0]),cell.w-6,12,face:.medium)
            gpu.text(label,cell.cx,cell.y+(parts.count==2 ? 74:81),12,ink,center:true,face:.medium)
            if parts.count==2 {
                gpu.text(gpu.fitted(String(parts[1].dropFirst()),cell.w-4,11),cell.cx,cell.y+90,11,muted,center:true)
            }
            if over || active {hint=title}
            let saved=favoriteIcons.contains(name)
            if saved || over {
                let heart=cell.child(cell.w-23,1,22,22)
                let hover=button(heart){toggleFavorite(name)}
                if hover {hint=saved ? "Remove from Favorites":"Add to Favorites"}
                symbol("heart",heart.cx,heart.cy,hover ? 17:14,saved || hover ? 0xfa4261:muted)
            }
        }
    }
    scrollIndicator(a.inset(3),shelfOffset,shelfLimit,inside:true){shelfOffset=$0}
    let count=names.count==1 ? "1 icon":"\(names.count) icons"
    gpu.text(count,b.x+22,b.bottom-27,12,ink,face:.semibold)
    gpu.text(hint,b.x+104,b.bottom-27,12,muted)
    smallButton(Box(b.right-100,b.bottom-40,80,26),"Cancel"){overlay=""}
}

private var iconBin=Box(0,0,0,0)
func iconArtworkDrop(_ drag:FileDrag)->DropArea? {
    guard let frame=windowBox("iconpreview") else {return nil}
    let layout=IconStudioLayout(clientWindow("iconpreview",frame))
    var bin=iconBin,role=selectedRole
    if layout.grid.has(pointerX,pointerY),let i=roles.indices.first(where:{layout.cell($0,scroll:gridOffset).has(pointerX,pointerY)}) {
        bin=layout.cell(i,scroll:gridOffset).intersection(layout.grid);role=roles[i]
    } else if layout.dock.has(pointerX,pointerY),let hit=destination() {
        (bin,role)=hit
    } else if scope != .one || roles.isEmpty {return nil}
    return artworkDrop(drag,bin,"iconpreview",.icon){id,_ in
        openPage("iconpreview");pick(role);choosePicture(id)
    }
}

func applyDockIconSet(_ basis:DockIconSet) {
    savedIcons=basis.applying(to:savedIcons)
    if stack.contains("iconpreview") || stashed.contains("iconpreview") {
        edit{draft=basis.applying(to:draft)}
    } else {refreshIconStyle()}
}
