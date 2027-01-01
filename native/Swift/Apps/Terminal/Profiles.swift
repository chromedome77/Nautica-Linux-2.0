import Glibc
import PacificNativeKit

private typealias Shell=TerminalProfile.Shell
private enum Field:Int,CaseIterable {case name,folder}
private var draft=TerminalProfiles(),index=0,field:Field?,entry=TextBuffer()
private var shells=[Shell]()
private var profile:TerminalProfile {
    get {draft.list[index]}
    set {draft.list[index]=newValue}
}
private var systemPalette:TerminalTheme {
    TerminalTheme(dark ? 0x14171d:0xffffff,dark ? 0xe1e6ef:0x1d1d22,blend(dark ? 0xffffff:0,tint,0.58))
}
private func focus(_ next:Field?) {
    field=next
    if let next {
        entry=TextBuffer(next == .name ? profile.name:profile.folder)
        entry.select(entry.chars.indices)
    }
}
func openTerminalProfiles() {
    draft=terminalProfiles
    shells=Shell.allCases.filter{$0 == .bash || access("/usr/bin/"+$0.rawValue,X_OK)==0}
    let current=currentTerminalProfile.id
    index=draft.list.firstIndex{$0.id==current} ?? 0
    leaveControls();focus(nil);popup("terminalProfiles")
}
private func addProfile() {
    var number=2
    while draft.list.contains(where:{$0.name=="Profile \(number)"}) {number+=1}
    var next=TerminalProfile("Profile \(number)")
    next.theme=profile.theme;next.shell=profile.shell;next.folder=profile.folder
    draft.list.append(next);index=draft.list.count-1;focus(.name)
}
private func removeProfile() {
    let removed=draft.list.remove(at:index)
    index=min(index,draft.list.count-1)
    if removed.id==draft.preferred {draft.preferred=profile.id}
    focus(nil)
}
private func save(_ launch:Bool) {
    guard let raw=draft.saved,shells.contains(profile.shell) else {beep();return}
    terminalProfiles=draft;prefs["terminalProfiles"]=raw
    refreshTerminalThemes()
    overlay=""
    if launch {newTerminal(tab:true,profile:profile)}
    dirty()
}
func setTerminalColor(_ n:Int,_ rgb:Int) {
    var theme=profile.theme ?? systemPalette
    switch n {case 0:theme.paper=rgb;case 1:theme.ink=rgb;default:theme.accent=rgb}
    profile.theme=theme
}
func terminalProfilesKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    defer {dirty()}
    if key==0xff1b {overlay="";return}
    if key==0xff0d || key==0xff8d {save(command);return}
    if command && key==110 && draft.list.count<8 {addProfile();return}
    if key==0xff09 || key==0xfe20 {
        let reverse=key==0xfe20 || shift_pressed() != 0
        focus(field==nil ? (reverse ? .folder:.name):field == .name ? .folder:.name)
        return
    }
    if key==0xff52 || key==0xff54 {
        index=max(0,min(draft.list.count-1,index+(key==0xff52 ? -1:1)));focus(nil);return
    }
    guard let field else {return}
    func type(_ text:String) {
        guard text.unicodeScalars.allSatisfy({$0.value>=32 && $0.value != 127}),
              entry.text.utf8.count-entry.selected.utf8.count+text.utf8.count<=2048 else {beep();return}
        entry.insert(text)
    }
    let extend=shift_pressed() != 0
    switch key {
    case 97 where command:entry.select(entry.chars.indices)
    case 99 where command:pasteboard=entry.selected
    case 120 where command:pasteboard=entry.selected;if !entry.selection.isEmpty {entry.delete()}
    case 118 where command:type(pasteboard)
    case 122 where command:if extend {entry.redo()} else {entry.undo()}
    case 0xff08,0xffff:entry.delete(key==0xff08)
    case 0xff50:entry.move(0,extend:extend)
    case 0xff57:entry.move(entry.chars.count,extend:extend)
    case 0xff51,0xff53:
        let left=key==0xff51
        let edge=left ? 0:entry.chars.count
        let caret=extend || entry.selection.isEmpty ? entry.caret+(left ? -1:1):left ? entry.selection.lowerBound:entry.selection.upperBound
        entry.move(command ? edge:caret,extend:extend)
    default:if !command,code>=32,let c=Unicode.Scalar(Int(code)) {type(String(c))}
    }
    if field == .name {profile.name=entry.text} else {profile.folder=entry.text}
}

private func edit(_ r:Box,_ kind:Field,_ value:String,_ hint:String) {
    let active=field==kind
    card(r,6,colors.field.rgb,active ? tint:colors.keyline.rgb)
    button(r){focus(kind)}
    let clip=r.inset(6)
    gpu.clipped(clip) {
        var x=clip.x+2
        if active {
            func prefix(_ n:Int)->Int {gpu.measure(String(entry.chars.prefix(n)),13)}
            let caret=prefix(entry.caret)
            x-=max(0,caret-clip.w+6)
            if entry.selection.isEmpty {gpu.rect(Box(x+caret,r.cy-8,1,16),tint)}
            else {
                let start=prefix(entry.selection.lowerBound),end=prefix(entry.selection.upperBound)
                gpu.rect(Box(x+start,r.cy-9,end-start,18),tint,2,0.34)
            }
        }
        gpu.text(value.isEmpty ? hint:value,x,r.cy,13,value.isEmpty ? muted:ink)
    }
}

func drawTerminalProfiles() {
    let parent=windowBox(page) ?? full
    let b=DesktopLayout.constrained(Box(parent.cx-316,parent.cy-227,632,454),to:full)
    let left=174,x=left+20,w=b.w-x-20
    gpu.rect(full,0,0,0.22);sheet(b);button(b){focus(nil)}
    gpu.text("Terminal Profiles",b.x+18,b.y+24,16,ink,face:.bold)
    gpu.rect(b.child(0,46,b.w,1),ink,0,0.12)
    gpu.rect(b.child(left,47,1,349),ink,0,0.12)
    for (i,p) in draft.list.enumerated() {
        let r=b.child(9,56+37*i,left-18,34)
        let over=button(r){index=i;focus(nil)}
        let active=i==index,fg=active ? 0xffffff:ink
        if active || over {gpu.rect(r,active ? tint:ink,8,active ? 1:0.07)}
        let t=p.theme ?? systemPalette
        let icon=r.child(8,7,22,20)
        gpu.rect(icon,t.paper,5);gpu.outline(icon,5,fg,0.24)
        gpu.text(">_",icon.cx,icon.cy,11,t.accent,center:true,face:.monoBold)
        gpu.text(gpu.fitted(p.name.isEmpty ? "Untitled":p.name,r.w-61,13,face:.medium),r.x+37,r.cy,13,fg,face:.medium)
        if draft.preferred==p.id {symbol("check",r.right-13,r.cy,13,fg)}
    }
    smallButton(b.child(12,358,69,26),"+ New",enabled:draft.list.count<8,addProfile)
    smallButton(b.child(87,358,75,26),"Remove",enabled:draft.list.count>1,removeProfile)
    func row(_ name:String,_ y:Int)->Box {
        gpu.text(name,b.x+x,b.y+y+14,13,ink)
        return b.child(x+103,y,w-103,28)
    }
    edit(row("Name",60),.name,profile.name,"Profile name")
    segmentedControl(row("Shell",96),shells.map(\.title),shells.firstIndex(of:profile.shell) ?? -1){i in profile.shell=shells[i];focus(nil)}
    edit(row("Start folder",132),.folder,profile.folder,"~")
    gpu.text("Use ~ for home or a folder such as ~/Projects.",b.x+x+103,b.y+174,11,muted)
    let theme=profile.theme ?? systemPalette
    let presets=TerminalTheme.presets
    for (i,item) in presets.enumerated() {
        let step=(w+6)/3
        let r=b.child(x+(i%3)*step,193+(i/3)*34,step-6,28)
        let chosen=profile.theme==item.1,palette=item.1 ?? systemPalette
        let over=button(r){profile.theme=item.1;focus(nil)}
        gpu.rect(r,palette.paper,7)
        gpu.outline(r,7,ink,0.15)
        if chosen || over {gpu.outline(r.inset(-1),8,tint,chosen ? 1:0.6)}
        gpu.text(">_",r.x+9,r.cy,12,palette.accent,face:.monoBold)
        gpu.text(item.0,r.x+33,r.cy,12,palette.ink,face:.medium)
        if chosen {symbol("check",r.right-13,r.cy,13,palette.accent)}
    }
    let sample=b.child(x,267,w,65)
    gpu.rect(sample,theme.paper,9);gpu.outline(sample,9,ink,0.13)
    gpu.text(gpu.fitted(profile.folder.isEmpty ? "~":profile.folder,w-167,13,face:.monoBold),sample.x+14,sample.y+19,13,theme.accent,face:.monoBold)
    let caption=presets.contains(where:{$0.1==profile.theme}) ? profile.shell.title:"Custom · "+profile.shell.title
    gpu.text(caption,sample.right-14-gpu.measure(caption,12,face:.mono),sample.y+19,12,theme.ink,face:.mono)
    gpu.text("> echo Hello",sample.x+14,sample.y+43,13,theme.ink,face:.mono)
    gpu.rect(sample.child(113,35,2,16),theme.accent)
    for (i,well) in [("Background",theme.paper),("Text",theme.ink),("Accent",theme.accent)].enumerated() {
        let r=b.child(x+i*(w+5)/3,342,(w+5)/3-5,34)
        card(r,7,colors.field.rgb,colors.keyline.rgb)
        let circle=r.child(9,7,20,20)
        gpu.rect(circle,well.1,10);gpu.outline(circle,10,ink,0.25)
        gpu.text(well.0,r.x+37,r.cy,12,ink)
        if button(r,{focus(nil);chooseTerminalColor(i,well.1)}) {gpu.outline(r,7,tint)}
    }
    gpu.rect(b.child(0,396,b.w,1),ink,0,0.12)
    let issue=draft.issue ?? (shells.contains(profile.shell) ? nil:"Choose an installed shell.")
    let preferred=draft.preferred==profile.id
    smallButton(b.child(12,411,149,28),preferred ? "Default Profile":"Make Default",enabled:!preferred){draft.preferred=profile.id;focus(nil)}
    let note=issue ?? "Shell and folder apply to new tabs."
    gpu.text(gpu.fitted(note,b.w-398,11),b.x+176,b.y+425,11,issue==nil ? muted:0xe66554)
    smallButton(b.child(b.w-219,411,66,28),"Cancel"){overlay=""}
    smallButton(b.child(b.w-147,411,70,28),"New Tab",enabled:issue==nil){save(true)}
    smallButton(b.child(b.w-71,411,58,28),"Save",enabled:issue==nil,primary:true){save(false)}
}
