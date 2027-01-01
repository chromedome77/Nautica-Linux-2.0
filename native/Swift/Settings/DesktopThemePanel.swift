import PacificNativeKit

var showDesktopThemes=false
private typealias Part=DesktopTheme.Part
private var library=[String:DesktopTheme](),previous:DesktopTheme?
private var selected=0,first=0,capacity=1
private var parts=Set(Part.allCases)
private var names:[String] {
    ["Current"]+(previous==nil ? []:["Previous"])+library.keys.sorted{$0.lowercased()<$1.lowercased()}
}
private func select(_ index:Int) {
    selected=max(0,min(names.count-1,index))
    first=max(0,min(selected,max(first,selected-capacity+1)))
    dirty()
}
func openDesktopThemes() {
    showDesktopThemes=false
    do {library=try nativePrefs.desktopLibrary()}
    catch {complain("Couldn’t open Desktop Themes.");return}
    parts=Set(Part.allCases)
    showDesktopThemes=true
    select(0)
}
func scrollDesktopThemes(_ by:Int) {
    first=max(0,min(names.count-capacity,first+by));dirty()
}
private var available:Set<Part> {
    let name=names[selected]
    let choice=name=="Previous" ? previous:library[name]
    return choice != nil && choice?.values["pointerStyle"]==nil ? Set(Part.allCases).subtracting([.cursor]):Set(Part.allCases)
}
private func togglePart(_ index:Int) {
    guard Part.allCases.indices.contains(index) else {return}
    let part=Part.allCases[index]
    guard available.contains(part) else {return}
    if !parts.insert(part).inserted {parts.remove(part)}
    dirty()
}
private func applyProfile() {
    guard selected>0,names.indices.contains(selected),!parts.isDisjoint(with:available) else {return}
    let name=names[selected]
    guard let choice=name=="Previous" ? previous:library[name] else {return}
    previous=DesktopTheme.current()
    choice.apply(parts)
    overlay=""
}
func desktopThemeKey(_ key:Int32) {
    switch key {
    case 0xff1b:overlay=""
    case 0xff09,0xfe20:showDesktopThemes=false
    case 0xff52:select(selected-1)
    case 0xff54:select(selected+1)
    case 49...54:togglePart(Int(key)-49)
    case 0xff0d:applyProfile()
    case 115,83:saveProfile()
    default:return
    }
    dirty()
}
private func saveProfile() {
    let theme=DesktopTheme.current()
    showPrompt("Save Desktop Theme","Save all styles. Choose which ones to apply later.","Save","My Desktop"){entry in
        let name=entry.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
        guard !name.isEmpty,name.count<=40 else {return "Use a name of 1 to 40 characters."}
        guard DesktopTheme(record:theme.record) != nil else {return "This appearance cannot be saved."}
        guard !(names+["Previous"]).contains(where:{$0.lowercased()==name.lowercased()}) else {return "Choose a different name."}
        do {
            library=try nativePrefs.desktopLibrary{values in
                guard !values.keys.contains(where:{$0.lowercased()==name.lowercased()}) else {throw PreferenceError.invalidValue}
                values[name]=theme.record
            }
            select(names.firstIndex(of:name) ?? 0);overlay="barThemes"
            return nil
        } catch {return "Couldn’t save. Check free space or choose another name."}
    }
}
private func editProfile(_ name:String,remove:Bool) {
    guard let before=library[name] else {return}
    let next=DesktopTheme.current()
    let action=remove ? "Delete":"Replace"
    ask(action+" “"+name+"”?",remove ? "Your current appearance will stay the same.":"Replace all styles with your current appearance?",[action,"Cancel"],destroys:true){index,_ in
        if index==0 {
            do {
                library=try nativePrefs.desktopLibrary{values in
                    guard values[name]==before.record,remove || DesktopTheme(record:next.record) != nil else {throw PreferenceError.invalidValue}
                    values[name]=remove ? nil:next.record
                }
                select(names.firstIndex(of:name) ?? 0)
            } catch {complain("Couldn’t update this theme. Reopen Desktop Themes and try again.");return}
        }
        overlay="barThemes"
    }
}
func drawDesktopThemes(_ b:Box) {
    let w=b.w,h=b.h
    gpu.text("Desktop Themes",b.x+20,b.y+28,18,ink,face:.bold)
    smallButton(b.child(213,15,146,27),"Bar Themes"){showDesktopThemes=false;dirty()}
    smallButton(b.child(w-161,15,142,27),"Save Current…",primary:selected==0,saveProfile)
    let list=b.child(16,58,185,h-124),panel=b.child(217,58,w-233,h-124)
    gpu.paint(list,colors.pane,10)
    let entries=names,live=DesktopTheme.current()
    func item(_ name:String)->DesktopTheme {name=="Previous" ? previous ?? live:library[name] ?? live}
    capacity=max(1,(list.h-12)/38)
    first=min(first,max(0,entries.count-capacity))
    for i in first..<min(first+capacity,entries.count) {
        let r=list.child(6,6+38*(i-first),list.w-12,37),entry=entries[i]
        let over=button(r){select(i)}
        if i==selected {gpu.rect(r,blend(0x000000,tint,0.7),7)}
        else if over {gpu.rect(r,ink,7,0.08)}
        let dot=Box(r.x+10,r.cy-7,14,14)
        gpu.rect(dot,colors.accent(item(entry).values["accent"] ?? "blue"),7)
        gpu.outline(dot,7,0xffffff,0.7)
        gpu.text(gpu.fitted(entry,r.w-41,13,face:.medium),r.x+32,r.cy,13,i==selected ? 0xffffff:ink,face:.medium)
    }
    scrollIndicator(list,first,max(0,entries.count-capacity),inside:true){first=$0}
    let name=entries[selected],fields=item(name).values
    let style=(fields["dark"]=="1" ? "Dark":"Light")+"   ·   "+(fields["systemFont"] ?? "Inter")
    let widgets=fields["widgetTheme"] ?? "Standard"
    gpu.text(selected==0 ? "Save your current appearance":"Choose what to apply",panel.x+4,panel.y+18,16,ink,face:.bold)
    gpu.text(style+"   ·   "+widgets+" widgets",panel.x+4,panel.y+43,13,muted,limit:panel.w-8)
    let step=min(43,(panel.h-98)/Part.allCases.count)
    for (i,part) in Part.allCases.enumerated() {
        let r=panel.child(0,60+i*step,panel.w,step-2)
        gpu.rect(r,ink,7,0.05)
        if part == .cursor && fields["pointerStyle"]==nil {
            gpu.controlLabel("6    Cursor · Keep current",r,13,muted,x:r.x+13,face:.regular)
            continue
        }
        let label=part == .cursor ? "Cursor · "+(fields["pointerStyle"] ?? ""):part.rawValue
        option(r,String(i+1)+"    "+label,parts.contains(part)){togglePart(i)}
    }
    gpu.text("↑ ↓  Select     1–6  Toggle     S  Save     Tab  Bar themes",panel.x+4,panel.bottom-16,12,muted,limit:panel.w-8)
    if library[name] != nil {
        smallButton(b.child(18,h-48,86,28),"Replace…"){editProfile(name,remove:false)}
        smallButton(b.child(112,h-48,84,28),"Delete…"){editProfile(name,remove:true)}
    }
    smallButton(b.child(w-207,h-48,88,28),"Cancel"){overlay=""}
    smallButton(b.child(w-110,h-48,91,28),"Apply",enabled:selected>0 && !parts.isDisjoint(with:available),primary:true,applyProfile)
}
