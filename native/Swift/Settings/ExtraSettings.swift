import Glibc
import PacificNativeKit

let generalPages=["about","update","storage","login","apps","extensions","datetime","language","sharing"]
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
private func extraSections()->[PrefSection] {
    switch pane {
    case "sound":return soundEffectRows()+hostSections()
    case "accessibility":
        return [("Vision",[prefToggle("Reduce transparency","reduceTransparency"),prefToggle("Increase contrast","contrast"),
                            readout("Screen size and brightness","Displays"){settingsPage("displays")}]),
                ("Motion",[prefToggle("Reduce motion","reduceMotion")]),
                ("Input",[readout("Key repeat and delay","Keyboard"){settingsPage("keyboard")},readout("Pointer buttons and scrolling","Mouse"){settingsPage("mouse")}])]
    case "appearance":
        return [("",themeOptions()+[prefAction("App and folder icons","Icon Studio…"){openPage("iconpreview")},dockAppearanceRow(),accentRow,prefToggle("Reduce transparency","reduceTransparency"),prefToggle("Increase contrast","contrast")]),
                ("Finder",[prefSwitch("Color folders using tags",!on("noTagTint"),default:true){toggle("noTagTint")},readout("Desktop background","Wallpaper"){settingsPage("wallpaper")}])]
    case "screenshots":
        let folders=["Screenshots","Desktop","Documents","Pictures"]
        let timers=[0,5,10]
        return [("",[segmented("Save to",folders,folders.firstIndex(of:captureFolder) ?? 0,default:1){prefs["captureFolder"]=folders[$0]},
                     segmented("Timer",["None","5 Seconds","10 Seconds"],timers.firstIndex(of:number("captureDelay",0)) ?? 0,default:0){prefs["captureDelay"]=String(timers[$0])},
                     prefSwitch("Show Floating Thumbnail",!on("captureNoThumb"),default:true){toggle("captureNoThumb")},
                     prefSwitch("Remember Last Selection",!on("captureForget"),default:true){toggle("captureForget")},
                     prefToggle("Show a notification after saving","captureNotice")]),
                ("Nautica OS Native",[prefAction("Screenshot tools","Open"){openCaptureBar()},
                                   prefAction("Saved pictures","Show in Finder"){navigate(captureFolder)}]),
                ("Keyboard Shortcuts",[readout("Entire screen","⌘ / Win + Shift + 3"),readout("Selected portion (Space: a window)","⌘ / Win + Shift + 4"),
                                       readout("Screenshot tools","⌘ / Win + Shift + 5 or Print Screen"),readout("To the clipboard","add Ctrl")])]
    case "games":
        return [("",[prefAction("Steam and other exceptions","Applications…"){settingsPage("apps")}]),("Rendering",[readout("Graphics",String(cString:graphics_card())),readout("Desktop renderer","OpenGL ES · EGL")])]+hostSections()
    case "privacy":
        return audioPrivacy()+hostSections()+[("",[readout("Firewall",""){settingsPage("firewall")},readout("Traffic Monitor",""){settingsPage("traffic")},prefSwitch("Show recent files in Finder and Spotlight",!on("hideRecents"),default:true){toggle("hideRecents")},
                     readout("Applications and Spotlight",exceptionSummary){settingsPage("apps")}])]
    case "email":return mailPane()
    case "users":return usersPane()
    case "keyboard":
        let navigation=(finderGo+finderBars).map(\.item).filter{!$0.hint.isEmpty}+finderTabItems
        let finderKeys=navigation.map{readout($0.title,$0.hint)}
        return [("",[scalar("Key repeat rate","keyRate",25,5,60," /s"),scalar("Delay until repeat","keyDelay",600,150,1000," ms"),
                     prefAction("Repeat settings","Use System Defaults"){prefs["keyRate"]=nil;prefs["keyDelay"]=nil;configureInput()}]),
                ("Input",[readout("Keyboard layout","System (Wayland)"),readout("Shortcuts","Control or Command")]),
                ("Shortcuts",[readout("Spotlight","⌘Space or Ctrl + Space"),readout("Search","⌘F or Ctrl + F"),readout("Minimize","⌘M or Ctrl + M"),readout("Close","⌘W or Ctrl + W"),readout("Screenshots","⇧⌘5 or Print Screen"){settingsPage("screenshots")}]),
                ("Apps and Windows",[readout("Switch Apps","⌘Tab"),readout("Next Window","⌘`"),readout("Hide App","⌘H"),readout("Hide Others","⌥⌘H"),readout("Full Screen","⌃⌘F"),readout("Show Desktop","F11")]),
                ("Finder",[readout("Rename","Return or F2"),readout("Quick Look","Space or ⌘Y"),readout("New Window","⌘N"),readout("New Tab","⌘T"),readout("New Folder","⇧⌘N")]+finderKeys)]
    case "mouse":
        return [("Buttons",[prefToggle("Swap left and right buttons","leftHanded"),scalar("Double-click interval","clickDelay",460,200,800," ms")]),
                ("Scrolling",[prefToggle("Natural scrolling","naturalScroll")]),("Pointer",[readout("Tracking and acceleration","Wayland compositor")])]
    case "update":
        return archSections()+patchLogSections()+[("Desktop Check",[prefAction("Claude looks for faults","Check Desktop…",checkDesktop)])]+patchSections()+hostSections()
    case "login":
        let rows=loginIDs.filter{id in apps.contains{$0.id==id}}.map{id in
            prefSwitch(app(id).name,loginApps.contains(id),default:false){
                if loginApps.contains(id) {loginApps.remove(id)} else {loginApps.insert(id)}
            }
        }
        return [("Open at Login",rows),("Background Items",[readout("External autostart","Blocked")])]
    case "defaults":return defaultAppSections()
    case "apps":
        if !reviewedID.isEmpty {return packageSections()}
        return [("",[readout("Default Apps",""){settingsPage("defaults")},readout("Pacman Repositories",""){inspectPackage("repositories")}])]+exceptionSections()+[
                ("More",[prefAction("Applications","Open in Finder"){navigate("Applications")}])]
    case "extensions":
        return extensionSections()+[("Menu Bar Modules",moduleRows()+[prefAction("Built-in widgets","Widget Gallery…"){showGallery(.display)}])]
    case "datetime":return hostSections()+[("Clock",clockRows())]
    case "language":
        return [("",[readout("Interface language","English"),segmented("First day of the week",["Sunday","Monday"],on("monday") ? 1:0,default:0){prefs["monday"]=String($0)},
                     segmented("Menu bar date",["Dec 31","31 Dec"],on("dayFirst") ? 1:0,default:0){prefs["dayFirst"]=String($0)},
                     segmented("Temperature",["°F","°C"],weatherCelsius ? 1:0,default:0){weatherCelsius=($0==1)},
                     readout("Time format","Date & Time"){settingsPage("datetime")}])]+hostSections()
    case "energy":
        return [("",[readout("Power source",powerLevel.map{"\($0)%  ·  "+powerStatus} ?? "Power Adapter"),
                     prefToggle("Low Power Mode for Dock effects","lowPower"),prefAction("Battery widget","Preview…"){showGallery(.battery)}]),
                ("Lock Screen",lockRows())]+hostSections()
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
                ("Virtual Desktops",[prefAction("Switch, move windows or merge desktops","Manage…"){popup("desktops",pointerX-174,pointerY)}]),
                ("Hot Corners",cornerRows()),
                ("Apps",[readout("Applications and Spotlight",exceptionSummary){settingsPage("apps")}])]
    case "ai":return knowledgeSections()
    case "sharing":return sharingSections()
    case "windows":return windowsSections()
    case "menubar":
        let background=prefSwitch("Show menu bar background",barBackground,default:nativePrefs.inherited["bar_background"] != "0"){barBackground.toggle()}
        return [("",[menuBarLogoRow,background]),
                ("Show in Menu Bar",barOrder.map(statusRow)+moduleRows(utilityModules)),
                ("Menu Bar & Control Center",moduleRows(optionalModules)+[prefAction("Preview widgets","Widget Gallery…"){showGallery(.display)}]),
                ("Menu Bar Appearance",BarStyle().rows),("Clock",clockRows())]
    default:return []
    }
}
private let descriptions=[
    "sound":"Choose sound effects and devices. Mute the output to silence everything.",
    "accessibility":"Adjust the display, motion, and input controls.","screenshots":"Capture the Native session and save a PNG in Finder.",
    "games":"Check the graphics driver and installed gaming tools.","privacy":"Control recent files and review app access.","ai":"Ask about this computer, its security and its programs.","windows":"Programs for Windows, each in a sealed folder of its own.",
    "keyboard":"Adjust how keys repeat in Nautica OS Native.",
    "mouse":"Change clicking and scrolling in Nautica OS Native.","update":"Updates install themselves and are used after the next login.",
    "login":"Select Native apps to open when this session starts.","apps":"External apps start isolated and offline. Permissions reset at logout.",
    "extensions":"Small helpers for the menu bar. Each one runs in a protected area of its own.","datetime":"Review the system clock and customize its display.",
    "sharing":"Finder shows the folders of Pacific-Hybrid like those of another computer.","language":"Choose calendar and measurement formats.","energy":"Manage power use and choose when the screen locks."
]
func extraPane(_ b:Box,_ title:String) {
    let sections=extraSections()
    let header=descriptions[pane]
    let offset=header != nil ? 153:pane=="appearance" ? 334:pane=="menubar" ? 108:0
    let compact=pane=="defaults"
    let (pitch,headingHeight,gap)=compact ? (34,26,10):(45,32,14)
    let area=compact ? b.child(0,40,b.w,b.h-40):b
    let h=sections.reduce(offset){$0+($1.0.isEmpty ? 0:headingHeight)+$1.1.count*pitch+gap}
    if compact {
        defaultAppTools(b,h-gap,pitch,area.h)
        scroll=min(scroll,(max(0,h-area.h)+23)/24)
    }
    settingsScroll(area,h){p in
        if let subtitle=header {
            let r=p.child(0,10,p.w,129)
            card(r,7,tile,colors.s_line.rgb)
            let hex=panes.first{$0.first==pane}?[2] ?? ""
            gpu.rect(Box(r.cx-26,r.y+11,52,52),Int(hex,radix:16) ?? tint,13)
            gpu.icon("pref-"+pane,r.cx,r.y+37,33)
            gpu.text(title,r.cx,r.y+82,19,ink,true,center:true)
            gpu.text(gpu.fitted(subtitle,r.w-22,13),r.cx,r.y+109,13,muted,center:true)
        } else if pane=="appearance" {appearanceChoices(p)}
        else if pane=="menubar" {menuBarPreview(p)}
        var y=offset
        for (heading,rows) in sections {
            if pane=="menubar" && heading=="Menu Bar Appearance" {barColorOffset=min(maxScroll,y/24)}
            if !heading.isEmpty {gpu.text(heading,p.x+13,p.y+y+12,14,ink,true);y+=headingHeight}
            let group=SettingsGroup(p,rows.count,pitch:pitch,offset:y)
            group.draw()
            for (i,draw) in rows.enumerated(){
                let r=group.row(i)
                if r.bottom>area.y && r.y<area.bottom {draw(r)}
            }
            y+=group.box.h+gap
        }
    }
}
