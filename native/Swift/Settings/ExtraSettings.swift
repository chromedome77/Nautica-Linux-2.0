import Glibc
import PacificNativeKit

let loginIDs=["activity","files","pictures","imagecapture","preview","weather","widgets","stickies","math","settings","about","report"]
var loginApps=Set<String>()
var doubleClickTime:Double {Double(number("clickDelay",460))/1000}
private func accentRow(_ row:Box) {
    func accent(_ name:String?)->String {name.flatMap{accentNames.contains($0) ? $0:nil} ?? "blue"}
    let initial=accent(nativePrefs.inherited["accent"]),selected=accent(prefs["accent"])
    let r=resetSpace(row,selected != initial){prefs["accent"]=initial}
    gpu.text("Accent color",r.x+13,r.cy,13,ink)
    for (i,name) in accentNames.enumerated(){
        let box=Box(r.right-246+i*29,r.cy-10,20,20)
        gpu.rect(box,colors.accent(name),10)
        if selected==name {symbol("check",box.cx,box.cy,14,0xffffff)}
        button(box.inset(-3)){prefs["accent"]=name}
    }
}
private func clockRows()->[PrefRow] {
    [readout("Now",timeLabel()),prefToggle("Show the day of the week","clock_day"),
     prefToggle("Show the date","clock_date"),prefToggle("24-hour clock","clock_24h"),
     prefToggle("Show AM and PM in 12-hour time","clock_ampm"),prefToggle("Show seconds","clock_seconds")]
}
private func moduleRows(_ modules:[Widget]=optionalModules+utilityModules)->[PrefRow] {
    modules.filter(offered).map {m in
        barSwitch(m.rawValue,m.symbol,visibleModules.contains(m),default:m == .weather || m == .battery){
            if visibleModules.contains(m) {visibleModules.remove(m)} else {visibleModules.insert(m)}
        }
    }
}
var barColorOffset=0
private func styleChoices(_ keys:[String])->[PrefRow] {
    keys.compactMap{nativePrefs.book.fields[$0]}.map{field in
        let names=field.names
        return segmented(field.title,names,names.firstIndex(of:prefs[field.key] ?? "") ?? 0,default:0){prefs[field.key]=names[$0]}
    }
}
private let pointerStyles:PrefRow={r in
    guard let field=nativePrefs.book.fields["pointerStyle"] else {return}
    let names=field.names,chosen=prefs[field.key]
    let row=resetSpace(r,chosen != names[0]){prefs[field.key]=names[0]}
    gpu.text(field.title,row.x+13,row.cy,13,ink)
    let w=min(96,(row.w-gpu.measure(field.title,13)-47)/names.count)
    for (i,name) in names.enumerated() {
        let cell=Box(row.right-14-w*(names.count-i)+3,row.y+4,w-6,row.h-8),on=name==chosen
        let hover=windowTool(cell,"pointer."+name,field.title+" "+name,checked:on){prefs[field.key]=name}
        // Every style has to stand out from the tile, also black on dark.
        gpu.rect(cell,0x8fa3b8,7,hover ? 0.75:0.55)
        if on {gpu.outline(cell,7,tint,1);gpu.outline(cell.inset(1),6,tint,1)}
        gpu.icon("pointer-"+name,cell.x+17,cell.cy,24)
        let face:Typeface=on ? .semibold:.medium
        gpu.controlLabel(gpu.fitted(name,cell.w-34,12,face:face),cell,12,ink,x:cell.x+32,face:face)
    }
}
private func extraSections()->[PrefSection] {
    switch pane {
    case "sound":return hostSections()+soundEffectRows()
    case "accessibility":
        return [("Vision",[prefToggle("Reduce transparency","reduceTransparency"),prefToggle("Increase contrast","contrast"),
                            paneLink("displays","Size and brightness")]),
                ("Motion",[prefToggle("Reduce motion","reduceMotion"),
                           prefToggle("Use a tinted preview when moving windows","tintedDrag")]),
                ("Input",[paneLink("keyboard","Key repeat and delay"),paneLink("mouse","Buttons and scrolling")])]
    case "appearance":
        return [("Styles",appearanceStyles()),
                ("Background",[wallpaperRow,segmented("Mode",["Light","Dark"],dark ? 1:0,default:nativePrefs.inherited["dark"]=="0" ? 0:1){dark=$0==1},accentRow]),
                ("Customize",[prefAction("Interface text","System Font…"){settingsPage("systemfont")},
                    prefAction("App and folder icons","Icon Studio…"){openPage("iconpreview")},
                    prefAction("Dock background and texture","Dock Theme…"){settingsPage("docktheme")},
                    prefAction("Menu bar logo","Logo Gallery…",openLogoGallery)]),
                ("Window details",themeOptions()),
                ("Visibility",[prefToggle("Reduce transparency","reduceTransparency"),prefToggle("Increase contrast","contrast"),
                    prefSwitch("Color folders using tags",!on("noTagTint"),default:true){toggle("noTagTint")}])]
    case "screenshots":return screenshotSections()
    case "games":
        return [("Graphics",[readout("Graphics processor",String(cString:graphics_card())),readout("Renderer","OpenGL ES · EGL")])]+hostSections()
    case "privacy":
        return [("Privacy",[prefSwitch("Show recent files in Finder and Spotlight",!on("hideRecents"),default:true){toggle("hideRecents")},
                            paneLink("apps",exceptionSummary)]),
                ("Network Security",[paneLink("appaccess"),paneLink("firewall"),paneLink("traffic")])]+audioPrivacy()+hostSections()
    case "email":return mailPane()
    case "users":return usersPane()+[("Internet Accounts",[paneLink("email","Gmail")])]
    case "shortcuts":return keyboardShortcuts()
    case "keyboard":
        return [("Key Repeat",[scalar("Key repeat rate","keyRate",25,5,60," /s"),scalar("Delay until repeat","keyDelay",600,150,1000," ms"),
                              prefAction("Repeat settings","Use System Defaults"){prefs["keyRate"]=nil;prefs["keyDelay"]=nil;configureInput()}]),
                ("Input",[readout("Keyboard layout","System default"),readout("Shortcut keys","Control or Command")]),
                ("",[paneLink("shortcuts"),paneLink("screenshots","⇧⌘5")])]
    case "mouse":
        return [("Buttons",[prefToggle("Swap left and right buttons","leftHanded"),scalar("Double-click interval","clickDelay",460,200,800," ms")]),
                ("Scrolling",[prefToggle("Natural scrolling","naturalScroll")]),("Pointer",[pointerStyles,readout("Tracking and acceleration","System default")])]
    case "update":
        if reviewingPackage {return packageSections()}
        return patchLogSections()+archSections()+patchSections()+hostSections()+[
            ("Desktop Check",[prefAction("Check for problems with Claude","Check Desktop…",checkDesktop)])]
    case "login":
        let rows=loginIDs.filter{id in apps.contains{$0.id==id}}.map{id in
            prefSwitch(app(id).name,loginApps.contains(id),default:false){
                if loginApps.contains(id) {loginApps.remove(id)} else {loginApps.insert(id)}
            }
        }
        return [("Open at Login",rows),("Background Items",[readout("External apps","Blocked at login"),paneLink("extensions")])]
    case "defaults":return defaultAppSections()
    case "apps":
        if reviewingPackage {return packageSections()}
        let tools=[paneLink("appaccess"),paneLink("defaults")]+SettingsNavigation.compatibility.map{paneLink($0)}
        return [("",tools),("",[prefAction("Applications folder","Show in Finder"){navigate("Applications")},
                                readout("Package repositories","Pacman"){inspectPackage("repositories")}])]+exceptionSections()
    case "extensions":
        return extensionSections()+[("Menu Bar Modules",moduleRows()+[prefAction("Built-in widgets","Widget Gallery…"){showGallery()}])]
    case "datetime":return hostSections()+[("Menu Bar Clock",clockRows())]
    case "language":
        return [("Regional Formats",[readout("Interface language","English"),segmented("First day of the week",["Sunday","Monday"],on("monday") ? 1:0,default:0){prefs["monday"]=String($0)},
                     segmented("Menu bar date",["Dec 31","31 Dec"],on("dayFirst") ? 1:0,default:0){prefs["dayFirst"]=String($0)},
                     segmented("Temperature",["°F","°C"],weatherCelsius ? 1:0,default:0){weatherCelsius=($0==1)},
                     readout("Time format","Date & Time"){settingsPage("datetime")}])]+hostSections()
    case "energy":
        return [("Lock Screen",lockRows()),("Power",[readout("Power source",powerLevel.map{"\($0)%  ·  "+powerStatus} ?? "Power Adapter"),
                     prefToggle("Low Power Mode for Dock effects","lowPower"),prefAction("Battery widget","Preview…"){showGallery(.battery)}])]+hostSections()
    case "dock":
        let size=min(96,max(32,Int(nativePrefs.inherited["dock_size"] ?? "") ?? 52))
        let sizeRow=resettable(prefScale("Size",dockSize,32,96," pt"){dockSize=$0},dockSize != size){dockSize=size}
        return [("Dock",[dockAppearanceRow(),sizeRow,
                         segmented("Position on screen",DockEdge.allCases.map{$0.rawValue},DockEdge.allCases.firstIndex(of:dockEdge) ?? 1,default:0){dockEdge=DockEdge.allCases[$0]},
                         prefSwitch("Magnification",magnify,default:nativePrefs.inherited["dock_magnify"] != "0"){magnify.toggle()},
                         prefSwitch("Automatically hide and show the Dock",autoHide,default:nativePrefs.inherited["dock_hide"]=="1"){autoHide.toggle()},
                         prefSwitch("Show indicators for open applications",!on("noIndicators"),default:true){toggle("noIndicators")},
                         prefSwitch("Window previews on hover",on("dockPreviews"),default:false){toggle("dockPreviews")},
                         downloadsPreference()]),("",[iconStudioRow()]),
                ("Desktop & Stage Manager",[prefToggle("Show items on desktop","desktop_icons"),scalar("Icon size","desktop_icon_size",64,32,128," px"),
                                           prefSwitch("Stage Manager",on("stage"),default:false){widgetAction(.stage)}]),
                ("Widgets",styleChoices(["widgetTheme"])+[prefAction("Edit desktop widgets","Widget Gallery…"){showGallery()}]),
                ("Virtual Desktops",[prefAction("Switch desktops or move windows","Manage…"){popup("desktops",pointerX-174,pointerY)}]),
                ("Hot Corners",cornerRows()),
                ("Apps",[paneLink("defaults","Web browser and files"),paneLink("apps",exceptionSummary)])]
    case "ai":return knowledgeSections()
    case "sharing":return [lanSection(),pairedSection()]+sharingSections()+[("Mail",[paneLink("email","Gmail")])]
    case "windows":return windowsSections()
    case "menubar":
        let style=BarStyle()
        return [("",[barThemesRow(.menu),menuBarLogoRow,
                     spacingRow("Icon spacing","bar.pitch",BarSpacing.pitch(prefs),35,24...56),
                     spacingRow("Menu padding","bar.padding",BarSpacing.padding(prefs),11,4...20)]+style.backgroundRows),
                ("Allow in Menu Bar",[statsRow]+extensionMenuRows()),
                ("Show in Menu Bar",barOrder.map(statusRow)+moduleRows(utilityModules)),
                ("Menu Bar & Control Center",moduleRows(optionalModules)+[prefAction("Preview widgets","Widget Gallery…"){showGallery()}]),
                ("Menu Bar Appearance",style.colorRows),("Clock",clockRows())]
    default:return []
    }
}
func extraPane(_ b:Box) {
    let sections=extraSections().filter{!$0.1.isEmpty}
    let offset=pane=="menubar" ? 108:pane=="energy" ? 162:0
    let footer=pane=="screenshots" ? "⌘ is the Windows key. Hold Ctrl while capturing to copy instead of saving.":""
    let compact=pane=="defaults"
    let (pitch,headingHeight,gap)=compact ? (34,26,10):pane=="screenshots" ? (41,30,13):(45,32,14)
    let area=compact ? b.child(0,40,b.w,b.h-40):b
    let appearance=pane=="appearance"
    let preview=appearance ? 216+gap:0
    func rowPitch(_ name:String)->Int {appearance && (name=="Styles" || name=="Background") ? 50:pitch}
    let h=sections.reduce(offset+preview+(footer.isEmpty ? 0:29)){$0+($1.0.isEmpty ? 0:headingHeight)+$1.1.count*rowPitch($1.0)+gap}
    if compact {
        defaultAppTools(b,h-gap,pitch,area.h)
        scroll=min(scroll,(max(0,h-area.h)+23)/24)
    }
    settingsScroll(area,h){p in
        if pane=="menubar" {menuBarPreview(p)}
        else if pane=="energy" {lockGallery(p)}
        var y=offset
        for (heading,rows) in sections {
            if pane=="menubar" && heading=="Menu Bar Appearance" {barColorOffset=min(maxScroll,y/24)}
            if !heading.isEmpty {gpu.text(gpu.fitted(heading,p.w-12,14,face:.semibold),p.x+4,p.y+y+12,14,ink,face:.semibold);y+=headingHeight}
            if appearance && heading=="Styles" {
                smallButton(p.child(p.w-100,y-headingHeight,100,26),"Themes…",primary:frameAppearance.overrides(contrast:on("contrast"),reduceTransparency:on("reduceTransparency")).isEmpty,id:ControlID(windowScope(drawing),"themes")){openBarThemes(.title)}
            }
            if appearance && heading=="Window details" {
                let scene=p.child(0,y,p.w,216)
                if scene.intersection(area).h>0 {gpu.clipped(scene){themePreview(scene)}}
                y+=preview
            }
            let group=SettingsGroup(p,rows.count,pitch:rowPitch(heading),offset:y)
            group.draw()
            for (i,draw) in rows.enumerated(){
                let r=group.row(i)
                if r.bottom>area.y && r.y<area.bottom {draw(r)}
            }
            y+=group.box.h+gap
        }
        if !footer.isEmpty {gpu.text(footer,p.x+5,p.y+y+3,12,muted,limit:p.w-10)}
    }
}
