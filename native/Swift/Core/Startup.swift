// What happens once, before the first picture.
import PacificNativeKit
import FoundationEssentials
import Glibc

let safeMode=getenv("PACIFIC_SAFE_MODE").map{String(cString:$0)}

func setup() {
    for row in readRows("/run/desktop/appearance") where !row.isEmpty {
        if row[0]=="hidden" { hidden=Set(row.dropFirst()) }
        else if row[0]=="pins" {pins=Array(row.dropFirst())}
        else if row[0]=="order" {
            let defaults=barOrder
            var order=[String]()
            for key in row.dropFirst() where defaults.contains(key) && !order.contains(key) { order.append(key) }
            for (i,key) in defaults.enumerated() where !order.contains(key) {
                order.insert(key,at:i==0 ? 0:(order.firstIndex(of:defaults[i-1]) ?? -1)+1)
            }
            barOrder=order
        }
        else if row[0]=="art" && row.count==4 { artwork.append((row[1],row[2]));artKeys.append(row[3]) }
        else if row[0]=="artPlace" && row.count==3 {
            if let i=Int(row[1]),artwork.indices.contains(i),OtherPlace.accountPath(row[2]) {artPlaces[i]=OtherPlace.path(row[2])}
        }
        else if row[0]=="desktop" && row.count==2 { desktopFolders.append(row[1]) }
        else if row.count==2 { prefs[row[0]]=row[1] }
    }
    panes=SettingsPage.rows((try? Data(contentsOf:URL(filePath:"icons/panes.plist"))) ?? Data())
    refreshNativeFiles()
    weatherSetup()
    nativePrefs.restore()
    if safeMode != nil {
        prefs["reduceMotion"]="1"
        prefs["reduceTransparency"]="1"
        prefs["dock_magnify"]="0"
        prefs["dock_hide"]="0"
        prefs["night"]="0"
        prefs["tone"]="0"
        prefs["brightness"]="100"
        prefs["stage"]="0"
        desktopWidgets=DesktopWidgets("")
    }
    dark=prefs["dark"] != "0"
    dockSize=min(96,max(32,Int(prefs["dock_size"] ?? "") ?? 52))
    magnify=prefs["dock_magnify"] != "0"; autoHide=prefs["dock_hide"]=="1"
    dockShown=autoHide ? 0:1
    barBackground=prefs["bar_background"] != "0"
    second_clock(prefs["clock_seconds"]=="1" ? 1:0)
    while desktopPapers[1]>=0 && !gpu.setWallpaper(desktopPapers[1]) {desktopPapers.decoded(desktopPapers[1],success:false)}
    configureInput()
    nativePrefs.start()
    setupLock()
    setupKnowledge()
    scheduleAudit()
    setupAudio()
    if getenv("PACIFIC_OPEN_RECORDER") != nil {openPage("recorder");return}
    _=terminal_hydra()
    if getenv("PACIFIC_OPEN_TERMINAL") != nil {openPage("terminal");return}
    if prefs["openAssistant"]=="1" {openPage("assistant");return}
    if prefs["openIcons"]=="1" {openPage("iconpreview");return}
    if let mode=safeMode {
        message=mode=="software" ? "Safe Mode with Networking · Software rendering":"Safe Mode with Networking"
        return
    }
    for id in loginIDs where loginApps.contains(id) {
        if let item=apps.first(where:{$0.id==id}) {select(item)}
    }
    reopenApps()
}
