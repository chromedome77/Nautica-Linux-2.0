import PacificNativeKit
import Glibc

private var diagnostics=[(String,Bool)](),checkTime=""
func healthCheck() {
    var s=stat()
    let privateVolume=stat("/run/native-data",&s)==0 && s.st_uid==geteuid() && s.st_mode & 0o077==0
    let builtins=apps.filter{!opensOutside($0.id)}
    let assets=builtins.allSatisfy{access("icons/"+$0.icon+".png",R_OK)==0}
    let channels=["system","hardware","network","applications","player","activity","windows"].allSatisfy{
        lstat("/run/"+$0+"/request",&s)==0 && s.st_mode & S_IFMT == S_IFIFO
    }
    diagnostics=[("Wayland display",getenv("WAYLAND_DISPLAY") != nil),
                 ("Private workspace",privateVolume && volume.available),
                 ("Native icons",assets),("Settings services",channels),
                 ("File access",access("/run/native-data/Documents",R_OK|W_OK)==0),
                 ("Audio tools",access("/usr/bin/ffmpeg",X_OK)==0 && access("/usr/bin/pacat",X_OK)==0)]
    checkTime=String(cString:clock_text("%H:%M:%S"))
}
func careWindow(_ b:Box) {
    gpu.text("Nautica Care",b.cx,b.y+24,15,ink,true,center:true)
    let passed=diagnostics.filter{$0.1}.count
    gpu.icon("care",b.x+58,b.y+83,58)
    gpu.text("\(passed) of \(diagnostics.count) desktop checks passed",b.x+107,b.y+73,17,ink,true)
    gpu.text("Last checked at "+checkTime,b.x+107,b.y+96,13,muted)
    smallButton(b.child(b.w-136,67,114,30),"Check Again",primary:true){healthCheck()}
    let pitch=min(49,max(21,(b.h-190)/6))
    let group=SettingsGroup(b.child(20,124,b.w-40,b.h-176),diagnostics.count,pitch:pitch,offset:0)
    group.draw()
    for (i,test) in diagnostics.enumerated() {
        let row=group.row(i)
        gpu.rect(row.child(15,row.h/2-5,10,10),test.1 ? 0x32ba64:0xff9629,5)
        gpu.text(test.0,row.x+37,row.cy,13,ink)
        gpu.text(test.1 ? "Passed":"Check",row.right-77,row.cy,13,muted)
    }
    let y=b.h-48
    smallButton(b.child(20,y,152,29),"Software Update…"){settingsPage("update")}
    smallButton(b.child(182,y,152,29),"Activity Monitor"){openPage("activity")}
    smallButton(b.child(b.w-210,y,190,29),"Reset Window Layout"){
        frames.removeAll();placed.removeAll();customSize.removeAll();expanded.removeAll()
        healthCheck();message="Window positions and sizes restored."
    }
}
