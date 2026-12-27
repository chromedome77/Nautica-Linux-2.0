import PacificNativeKit

private func shortcutRow(_ title:String,_ keys:[String])->PrefRow {
    {r in
        var x=r.right-13
        for key in keys.reversed() {
            let separator=key=="or" || key=="then"
            let w=max(24,gpu.measure(key,12,face:.medium)+(separator ? 4:14))
            let cap=Box(x-w,r.cy-11,w,22)
            if !separator {
                gpu.paint(cap,colors.fill,5)
                gpu.outline(cap,5,ink,0.06)
            }
            gpu.text(key,cap.cx,cap.cy,12,separator ? muted:ink,center:true,face:.medium)
            x-=w+4
        }
        gpu.text(gpu.fitted(title,x-r.x-22,13),r.x+13,r.cy,13,ink)
    }
}

func screenshotSections()->[PrefSection] {
    let folder=segmented("Save to",captureFolders,captureFolders.firstIndex(of:captureFolder) ?? 0,default:0){
        prefs["captureFolder"]=captureFolders[$0]
    }
    let delay=captureTimers.firstIndex{$0.0==number("captureDelay",0)} ?? 0
    let timer=segmented("Timer",captureTimers.map{$0.1},delay,default:0){prefs["captureDelay"]=String(captureTimers[$0].0)}
    let tools:PrefRow={r in
        gpu.rect(Box(r.x+13,r.cy-13,26,26),0x5e5ce6,7)
        gpu.icon("pref-screenshots",r.x+26,r.cy,18)
        gpu.text("Capture a screen, window or area",r.x+49,r.cy,13,ink,limit:r.w-243)
        smallButton(Box(r.right-188,r.cy-14,175,28),"Open Screenshot Tools",primary:true){openCaptureBar()}
    }
    return [
        ("",[tools,folder,timer,prefAction("Saved screenshots","Show in Finder"){navigate(captureFolder)}]),
        ("Options",[prefSwitch("Remember last selection",!on("captureForget"),default:true){toggle("captureForget")},
                    prefSwitch("Show floating thumbnail",!on("captureNoThumb"),default:true){toggle("captureNoThumb")},
                    prefToggle("Show a notification after saving","captureNotice")]),
        ("Keyboard Shortcuts",[shortcutRow("Entire screen",["⇧","⌘","3"]),
                               shortcutRow("Selected portion",["⇧","⌘","4"]),
                               shortcutRow("Window",["⇧","⌘","4","then","Space"]),
                               shortcutRow("Screenshot tools",["⇧","⌘","5","or","Print Screen"])])
    ]
}

func keyboardShortcuts()->[PrefSection] {
    let navigation=(finderGo+finderBars).map(\.item).filter{!$0.hint.isEmpty}+finderTabItems
    let finderKeys=navigation.map{readout($0.title,$0.hint)}
    return [
        ("System",[readout("Spotlight","⌘Space or Ctrl + Space"),readout("Search","⌘F or Ctrl + F"),
                   readout("Minimize","⌘M or Ctrl + M"),readout("Close","⌘W or Ctrl + W"),
                   readout("Screenshots","⇧⌘5 or Print Screen"){settingsPage("screenshots")}]),
        ("Apps and Windows",[readout("Switch Apps","⌘Tab"),readout("Next Window","⌘`"),readout("Hide App","⌘H"),
                             readout("Hide Others","⌥⌘H"),readout("Full Screen","⌃⌘F"),readout("Show Desktop","F11")]),
        ("Finder",[readout("Rename","Return or F2"),readout("Quick Look","Space or ⌘Y"),readout("New Window","⌘N"),
                   readout("New Tab","⌘T"),readout("New Folder","⇧⌘N")]+finderKeys)]
}
