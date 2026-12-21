import PacificNativeKit

var savedIcons=IconSelection(),systemIcons=IconPack.whiteSur
var desktopIconsStyle=[String:String]()
private var draft=IconSelection(),sample=false,showFiles=false,selectedRole=IconRole.finder
private var selectedPack:IconPack {draft.pack ?? systemIcons}
private var roles:[IconRole] {showFiles ? IconRole.files:IconRole.apps}

func refreshIconStyle() {
    desktopIconsStyle=(sample ? draft:savedIcons).assets(system:systemIcons)
}
func beginIconPreview() {
    if !stack.contains("iconpreview") && !stashed.contains("iconpreview") {draft=savedIcons;sample=false}
    refreshIconStyle()
}
func endIconPreview() {
    sample=false;draft=savedIcons;refreshIconStyle()
}
private func commitIcons(){
    savedIcons=draft;sample=false;refreshIconStyle()
    nativePrefs.changed();dirty()
}
private func editIcons(_ update:()->Void) {
    update()
    if draft==savedIcons {sample=false}
    refreshIconStyle();dirty()
}
private func switchTab(_ files:Bool) {
    showFiles=files
    selectedRole=roles[0]
    dirty()
}
func iconPreviewKey(_ key:Int32)->Bool {
    let i=roles.firstIndex(of:selectedRole) ?? 0
    switch key {
    case 0xff09:switchTab(!showFiles)
    case 0xff51,0xff52,0xff53,0xff54:
        let step=key==0xff51 ? -1:key==0xff52 ? -4:key==0xff53 ? 1:4
        selectedRole=roles[min(roles.count-1,max(0,i+step))]
    case 0xff0d:commitIcons()
    case 32:if draft != savedIcons {sample.toggle();refreshIconStyle()}
    default:return false
    }
    dirty()
    return true
}

private func packChooser(_ side:Box) {
    gpu.paint(side,colors.side,Metric.windowRadius)
    gpu.paint(side.child(side.w-14,0,14,side.h),colors.side)
    gpu.paint(side.child(side.w-1,0,1,side.h),colors.line)
    gpu.text("Icon Sets",side.x+19,side.y+68,14,ink,face:.bold)
    let rowH=min(84,max(56,(side.h-253)/3))
    for (i,pack) in IconPack.allCases.enumerated() {
        let r=side.child(10,87+i*rowH,side.w-20,rowH-6)
        let on=pack==selectedPack
        let over=button(r){if !on {editIcons {draft.pack=pack}}}
        if on || over {gpu.rect(r,on ? tint:ink,9,on ? 0.16:0.05)}
        if on {gpu.outline(r,9,tint,0.78)}
        let big=rowH>70
        let dim=big ? 38:32
        if big {
            for (k,role) in [IconRole.folder,.finder,.pictures].enumerated() {
                gpu.icon(pack.asset(role),r.x+30+k*39,r.y+24,dim)
            }
        } else {gpu.icon(pack.asset(.folder),r.x+23,r.cy,32)}
        let x=r.x+(big ? 13:44)
        gpu.text(pack.title,x,big ? r.bottom-17:r.cy,13,ink,face:on ? .bold:.medium)
        if on && (big || r.w>=178) {
            let cx=r.right-17,cy=big ? r.y+18:r.cy
            gpu.rect(Box(cx-8,cy-8,16,16),tint,8)
            gpu.text("✓",cx,cy,11,0xffffff,true,center:true)
        }
    }
    let y=side.bottom-156
    gpu.paint(Box(side.x+16,y,side.w-32,1),colors.line)
    gpu.text("Computer default",side.x+18,y+22,12,muted,face:.medium)
    gpu.text(systemIcons.title,side.x+18,y+44,14,ink,face:.bold)
    smallButton(Box(side.x+16,y+63,side.w-32,28),"Use Default",enabled:draft != IconSelection()){
        editIcons {draft=IconSelection()}
    }
    let auth=iconAuthorization
    smallButton(Box(side.x+16,y+99,side.w-32,28),"Set for All Users…",enabled:auth.enabled && selectedPack != systemIcons){
        setSystemIcons(selectedPack)
    }
    gpu.text(gpu.fitted(auth.reason,side.w-18,11),side.cx,y+141,11,muted,center:true)
}

private func iconInspector(_ r:Box) {
    gpu.paint(r.child(0,0,r.w,1),colors.line)
    let role=selectedRole
    let source=draft.theme(role,system:systemIcons)
    gpu.icon(source.asset(role),r.x+30,r.cy,54)
    gpu.text(role.title,r.x+65,r.cy-10,14,ink,face:.bold)
    gpu.text(draft.overrides[role]==nil ? "Follows icon set":source.title,r.x+65,r.cy+10,12,muted)
    let w=min(100,(r.w-190)/4)
    for (i,pack) in ([nil]+IconPack.allCases.map{Optional($0)}).enumerated() {
        let slot=Box(r.right-(4-i)*w,r.cy-30,w-4,60)
        let on=pack==draft.overrides[role]
        let over=button(slot){editIcons {draft.overrides[role]=pack}}
        if on || over {gpu.rect(slot,on ? tint:ink,7,on ? 0.13:0.05)}
        if on {gpu.outline(slot,7,tint,0.75)}
        gpu.icon((pack ?? selectedPack).asset(role),slot.cx,slot.cy-8,33)
        let label=["Auto","WhiteSur","Mojave","Tela"][i]
        gpu.text(label,slot.cx,slot.cy+17,11,ink,center:true,face:on ? .bold:.medium)
    }
}

func iconPreview(_ b:Box) {
    let layout=IconPreviewLayout(b)
    guard b.w>=636,b.h>=425 else {
        gpu.text("Enlarge this window to preview icons.",b.cx,b.cy,14,ink,center:true)
        return
    }
    packChooser(layout.sidebar)
    let body=layout.grid
    gpu.text("Icon Preview",body.x+4,b.y+26,16,ink,face:.bold)
    let bar=Box(body.right-200,b.y+13,200,28)
    gpu.rect(bar,ink,8,0.075)
    for (i,name) in ["Apps","Folders & Files"].enumerated() {
        let r=bar.child(i==0 ? 2:80,2,i==0 ? 78:118,24)
        if showFiles==(i==1) {card(r,6,colors.key.rgb,colors.keyline.rgb)}
        gpu.text(name,r.cx,r.cy,13,ink,center:true,face:.medium)
        button(r){switchTab(i==1)}
    }
    gpu.paint(Box(layout.sidebar.right,b.y+52,b.w-layout.sidebar.w-1,1),colors.line)
    for (i,role) in roles.enumerated() {
        let box=layout.cell(i).inset(3)
        let size=min(84,min(box.w-16,box.h-29))
        let over=button(box){selectedRole=role;dirty()}
        let selected=role==selectedRole
        if selected || over {gpu.rect(box,selected ? tint:ink,10,selected ? 0.12:0.05)}
        if selected {gpu.outline(box,10,tint,0.85)}
        gpu.icon(draft.theme(role,system:systemIcons).asset(role),box.cx,box.cy-10,size)
        gpu.text(role.title,box.cx,box.cy+size/2+2,12,ink,center:true,face:selected ? .bold:.medium)
        if draft.overrides[role] != nil {gpu.rect(box.child(box.w-13,7,6,6),tint,3)}
    }
    iconInspector(layout.inspector)
    let f=layout.footer
    gpu.paint(f.child(0,0,f.w,1),colors.line)
    let changed=draft != savedIcons
    smallButton(f.child(18,14,153,28),sample ? "End Preview":"Preview on Desktop",enabled:changed){
        sample.toggle();refreshIconStyle();dirty()
    }
    if f.w>540 {
        let status=changed ? "Unsaved changes":draft==IconSelection() ? "Using default":"Applied"
        gpu.text(status,f.x+185,f.cy,12,muted)
    }
    smallButton(f.child(f.w-212,14,82,28),"Revert",enabled:changed){endIconPreview();dirty()}
    smallButton(f.child(f.w-120,14,101,28),"Apply to Me",enabled:changed,primary:true){commitIcons()}
}
