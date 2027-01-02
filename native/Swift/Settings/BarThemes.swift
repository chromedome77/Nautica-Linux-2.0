import PacificNativeKit

private typealias Scope=BarTheme.Scope
private var saved=[String:BarTheme](),selected=0,first=0,capacity=1
private var scope=Scope.both
private var previous:BarTheme?
private let presets=[
    ("Midnight Tide","aurora","0B2946","GrayAcrylic","Ocean",32,26,28),
    ("Solar Flare","solar","522139","Classic","Rose",42,34,36),
    ("Sea Glass","prism","C8F0E7","Crystal","Lagoon",37,30,32)
]
private var names:[String] {saved.keys.sorted{$0.lowercased()<$1.lowercased()}}
private var allNames:[String] {["Current"]+(previous==nil ? []:["Previous"])+presets.map{$0.0}+names}

func currentBars()->BarTheme {
    var values=prefs
    values["titleBarTheme"]=titleTheme?.id ?? "Standard"
    values["windowControls"]=windowControls.rawValue
    values["bar_background"]=barBackground ? "1":"0"
    values["hidden"]=hidden.sorted().joined(separator:",")
    values["modules"]=visibleModules.map(\.rawValue).sorted().joined(separator:",")
    return BarTheme(values)
}
private func look(_ name:String)->BarTheme {
    if name=="Previous",let previous {return previous}
    if let item=saved[name] {return item}
    var settings=currentBars().values
    guard let (_,mark,rgb,style,swatch,pitch,buttons,tools)=presets.first(where:{$0.0==name}) else {return BarTheme(settings)}
    let prefix="frame."+style+"."
    for key in settings.keys where key.hasPrefix(prefix) {settings[key]=nil}
    settings["titleBarTheme"]=style
    settings["windowControls"]=TitleBarTheme.resolve(style)?.preferred.rawValue
    settings[prefix+"color"]=swatch
    settings[prefix+"buttonPitch"]=String(buttons)
    settings[prefix+"toolPitch"]=String(tools)
    settings["bar_background"]="1";settings["logo"]=mark
    settings["bar.color"]=rgb;settings["bar.strength"]="100";settings["bar.opacity"]="92"
    settings["bar.pitch"]=String(pitch)
    return BarTheme(settings)
}
private func modules(_ values:[String:String])->Set<Widget> {
    Set((values["modules"] ?? "").split(separator:",").compactMap{Widget(rawValue:String($0))})
}
private func exclusions(_ values:[String:String])->Set<String> {
    Set((values["hidden"] ?? "").split(separator:",").map(String.init)).intersection(barOrder)
}
private func applySelected() {
    guard selected>0,allNames.indices.contains(selected) else {return}
    let choice=look(allNames[selected])
    previous=currentBars()
    choice.apply(to:&prefs,scope:scope)
    if scope != .title {
        hidden=exclusions(prefs);visibleModules=modules(prefs)
        barBackground=prefs["bar_background"] != "0"
        if !logoSaved {prefs["logo"]=nil}
        refreshSecondClock()
    }
    if scope != .menu {
        chooseTitleTheme(choice.style)
        if let mode=prefs["windowControls"] {windowControls=WindowControls(saved:mode)}
    }
    gpu.forgetOwnPictures()
    overlay="";dirty()
}
func barThemesRow(_ initial:BarTheme.Scope,primary:Bool=true)->PrefRow {
    prefAction("Desktop and bar themes","Themes…",primary:primary){openBarThemes(initial)}
}
func openBarThemes(_ initial:BarTheme.Scope) {
    do {saved=try nativePrefs.barLibrary()}
    catch {complain("Couldn’t read your bar themes.");return}
    scope=initial;selected=0;first=0;popup("barThemes")
    if initial == .title {openDesktopThemes()} else {showDesktopThemes=false}
}
private func selectTheme(_ index:Int) {
    selected=max(0,min(allNames.count-1,index))
    first=max(0,min(selected,max(first,selected-capacity+1)))
    dirty()
}
func scrollThemes(_ by:Int) {
    if showDesktopThemes {scrollDesktopThemes(by);return}
    first=min(max(0,allNames.count-capacity),max(0,first+by));dirty()
}
func barThemeKey(_ key:Int32) {
    if showDesktopThemes {desktopThemeKey(key);return}
    if key==0xff09 || key==0xfe20 {openDesktopThemes();return}
    switch key {
    case 0xff1b:overlay="";dirty()
    case 0xff52,0xff54:selectTheme(selected+(key==0xff52 ? -1:1))
    case 0xff0d:applySelected()
    default:break
    }
}
private func saveCurrent() {
    let item=currentBars()
    showPrompt("Save Bar Theme","Save both bars as they look now. You can apply either one later.","Save","My Theme"){entry in
        let name=entry.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ")
        guard !name.isEmpty,name.count<=40 else {return "Use a name of 1 to 40 characters."}
        guard !(allNames+["Previous"]).contains(where:{$0.lowercased()==name.lowercased()}) else {return "That name is taken. Choose another name."}
        do {
            saved=try nativePrefs.barLibrary{values in
                guard values[name]==nil else {throw PreferenceError.invalidValue}
                values[name]=item.record
            }
            selectTheme(allNames.firstIndex(of:name) ?? 0);overlay="barThemes"
            return nil
        } catch {return "Couldn’t save. Check free space or try another name."}
    }
}
private func revise(_ name:String,remove:Bool) {
    guard let before=saved[name] else {return}
    var values=before.values
    currentBars().apply(to:&values,scope:scope)
    let updated=remove ? nil:BarTheme(values).record
    let target=scope == .menu ? "the menu bar":scope == .title ? "the title bars":"both bars"
    ask((remove ? "Delete “":"Replace “")+name+"”?",remove ? "You’ll keep your current settings.":"Update "+target+" in this theme with your current settings.",[remove ? "Delete":"Replace","Cancel"],destroys:true){index,_ in
        if index==0 {
            do {
                saved=try nativePrefs.barLibrary{values in
                    guard values[name]==before.record else {throw PreferenceError.invalidValue}
                    values[name]=updated
                }
                if remove {selectTheme(0)}
            } catch {complain("Couldn’t change this theme. Reopen Bar Themes and try again.");return}
        }
        overlay="barThemes"
    }
}

func barThemes() {
    let w=min(690,width-28),h=min(452,height-54)
    gpu.rect(full,0,0,0.24)
    let b=movableSheet(Box((width-w)/2,(height-h+24)/2,w,h),54)
    if showDesktopThemes {drawDesktopThemes(b);return}
    gpu.text("Bar Themes",b.x+20,b.y+28,18,ink,face:.bold)
    smallButton(b.child(213,15,146,27),"Desktop Themes",openDesktopThemes)
    smallButton(b.child(w-161,15,142,27),"Save Current…",primary:selected==0,saveCurrent)
    let list=b.child(16,58,185,h-124)
    let panel=b.child(217,58,w-233,h-124)
    gpu.paint(list,colors.pane,10)
    let entries=allNames,name=entries[selected],original=currentBars(),theme=look(name)
    capacity=max(1,(list.h-12)/38)
    first=min(first,max(0,entries.count-capacity))
    for i in first..<min(first+capacity,entries.count) {
        let r=list.child(6,6+38*(i-first),list.w-12,37),entry=entries[i]
        let over=button(r){selectTheme(i)}
        if i==selected {gpu.rect(r,0x0867d9,7)}
        else if over {gpu.rect(r,ink,7,0.08)}
        let color=i==selected ? 0xffffff:ink
        let values=look(entry).values
        drawMark(values["logo"] ?? "box",r.x+19,r.cy,color)
        gpu.text(gpu.fitted(entry,r.w-47,13,face:.medium),r.x+38,r.cy,13,color,face:.medium)
    }
    scrollIndicator(list,first,max(0,entries.count-capacity),inside:true){first=$0}
    var merged=original.values
    theme.apply(to:&merged,scope:scope)
    let sample=BarTheme(merged)
    segmented("Apply to",["Menu Bar","Title Bars","Both"],scope.rawValue){scope=Scope(rawValue:$0)!}(panel.child(-11,0,panel.w+23,38))
    let scene=panel.child(0,47,panel.w,min(184,panel.h-134))
    gpu.clipped(scene){themeSample(scene,sample)}
    let y=scene.bottom+24
    let kind=selected==0 ? "Current settings":name=="Previous" ? "Before the last change":saved[name]==nil ? "Built-in theme":"Saved theme"
    gpu.text(kind,panel.x+3,y,13,ink,face:.semibold)
    let hint=selected==0 ? "Save Current captures both bars, including custom icons.":scope == .both ? "The menu bar and window title bars will change.":scope == .menu ? "Window title bars will stay as they are.":"The desktop menu bar will stay as it is."
    gpu.text(hint,panel.x+3,y+22,12,muted,limit:panel.w-8)
    var distances=["Menu icons  "+String(BarSpacing.pitch(merged))+" pt"]
    if let theme=sample.theme {
        let style=FrameAppearance(theme:theme,dark:dark,settings:merged)
        distances+=["Buttons  "+String(style.buttonPitch)+" pt","Tools  "+String(style.toolPitch)+" pt"]
    }
    gpu.text(distances.joined(separator:"     ·     "),panel.x+3,y+49,12,ink,limit:panel.w-6,face:.medium)
    if saved[name] != nil {
        smallButton(b.child(18,h-48,86,28),"Replace…"){revise(name,remove:false)}
        smallButton(b.child(112,h-48,84,28),"Delete…"){revise(name,remove:true)}
    }
    smallButton(b.child(w-207,h-48,88,28),"Cancel"){overlay=""}
    smallButton(b.child(w-110,h-48,91,28),"Apply",enabled:selected>0,primary:true,applySelected)
}

private func themeSample(_ scene:Box,_ look:BarTheme) {
    let values=look.values,theme=look.theme
    let appearance=FrameAppearance(theme:theme,dark:dark,settings:values)
    gpu.thumbnail(max(0,gpu.wallpaperID),scene,11)
    let items=statusItems(values,modules:modules(values),excluding:exclusions(values))
    drawBarSample(scene.child(7,7,scene.w-14,34),settings:values,mark:values["logo"] ?? "box",background:values["bar_background"] != "0",items:items)
    let window=scene.child(20,60,scene.w-40,scene.h-47)
    let tools=TitleToolOrder(["Search","More","New Window"],saved:values["frame.tools.terminal"]).visible
    let bar=appearance.titleBar(window,tools:tools.count)
    let m=appearance.material
    titleShadow(window,14)
    gpu.rect(window,m.fallback,14)
    if appearance.strokeEnabled {gpu.outline(window,14,appearance.strokeColor)}
    if let theme {
        _=titleMarks(theme,bar,WindowControls(saved:values["windowControls"]),true,[.close,.minimize,.enter],style:appearance,settings:values)
        for (name,box) in zip(tools,bar.tools.reversed()) {
            if !drawBarIcon(values[toolIconKey("terminal",name)],box,m.tools,size:17) {
                if name=="More" {for dx in [-4,0,4] {gpu.rect(Box(box.cx+dx-1,box.cy-1,2,2),m.tools,1)}}
                else {symbol(name=="Search" ? "search":"plus",box.cx,box.cy,14,m.tools)}
            }
        }
    } else {
        for i in 0..<3 {gpu.rect(window.child(12+i*20,15-appearance.buttonSize/2,appearance.buttonSize,appearance.buttonSize),[0xff6059,0xffbe2e,0x28c941][i],10)}
    }
    gpu.text("Terminal",bar.title.x,bar.title.cy,12,m.text,limit:bar.title.w,face:.bold)
    gpu.rect(bar.content,0x181921,9)
    gpu.text("~  ❯",bar.content.x+13,bar.content.y+22,14,0x84dfc4,face:.mono)
    gpu.rect(bar.content.child(54,15,7,15),0xf4f4fa)
}
