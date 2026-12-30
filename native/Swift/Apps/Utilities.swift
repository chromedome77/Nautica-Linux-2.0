import PacificNativeKit
import Glibc

private var diagnostics=[(String,Bool)](),checkTime=""
func healthCheck() {
    _=sendRecord("health","refresh")
    nextCare=0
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
private let careTabs=["Overview","History","Checks","Repairs"]
private var careTab=0,nextCare=0.0,careRows=[[String]]()
func careKey(_ key:Int32)->Bool {
    switch key {
    case 0xff51,0xff53:careTab=(careTab+(key==0xff51 ? 3:1))%4
    case 0xff0d:healthCheck()
    default:return false
    }
    dirty()
    return true
}
private func careReset() {
    for key in prefs.keys.filter({$0.hasPrefix("placement.")}) {prefs[key]=nil}
    frames.removeAll();placed.removeAll();customSize.removeAll();expanded.removeAll()
    healthCheck();message="Window positions and sizes restored."
}
func careWindow(_ b:Box) {
    let current=frame_time()
    if current>=nextCare {
        careRows=readRows("/run/health/status").filter{$0.count==4}
        nextCare=current+1
    }
    pulse_at(nextCare)
    let stamp=careRows.first.flatMap{Int($0[1])} ?? 0
    let live=careRows.first?.first=="state" && abs(Int(time(nil))-stamp)<6
    let head=live ? careRows[0][2]:"Monitoring unavailable"
    var rows=careRows.filter{$0[0]==["now","past","checks","review"][careTab]}
    var headline=head,detail=live ? careRows[0][3]:"Waiting for a current report"
    if !live {rows=[]}
    if careTab==2 {
        rows=diagnostics.map{["checks",$0.1 ? "ok":"warn",$0.0,$0.1 ? "Passed":"Check"]}
        headline="Desktop checks"
        detail="\(diagnostics.filter{$0.1}.count) of 6 passed  ·  Checked at "+checkTime
    } else if live && careTab==1 {
        headline="Recent events";detail="Last six changes  ·  Local time"
    } else if live && careTab==3 {
        headline="Independent review";detail="Preview only  ·  Installation disabled"
    }
    gpu.text("Nautica Care",b.cx,b.y+24,15,ink,true,center:true)
    let pad=20,w=b.w-pad*2
    gpu.icon("care",b.x+pad+24,b.y+73,46)
    gpu.text(gpu.fitted(headline,w-192,17),b.x+pad+60,b.y+62,17,ink,face:.semibold)
    gpu.text(gpu.fitted(detail,w-192,12),b.x+pad+60,b.y+84,12,muted)
    smallButton(b.child(b.w-pad-118,57,118,31),careTab==2 ? "Check Again":"Refresh",primary:true){healthCheck();dirty()}
    segmentedControl(b.child(pad,109,w,29),careTabs,careTab){careTab=$0;dirty()}
    let panel=b.child(pad,151,w,max(108,b.h-211))
    if rows.isEmpty {
        card(panel,10,tile,stroke)
        gpu.text(live ? "No events recorded yet":"No current data",panel.cx,panel.cy,14,muted,center:true)
    } else {
        let n=min(6,rows.count),pitch=min(52,panel.h/n)
        let group=SettingsGroup(panel,n,pitch:pitch,offset:0)
        group.draw()
        for i in 0..<n {
            let r=group.row(i),a=rows[i]
            let color=a[1]=="ok" ? 0x30b36a:a[1]=="warn" ? 0xe69321:a[1]=="bad" ? 0xec514a:a[1]=="info" ? tint:muted
            gpu.rect(r.child(14,r.h/2-4,8,8),color,4)
            let left=min(172,r.w*37/100)
            gpu.text(gpu.fitted(a[2],left-34,13),r.x+32,r.cy,13,ink,face:.medium)
            let value=gpu.fitted(a[3],r.w-left-18,13)
            gpu.text(value,r.right-15-gpu.measure(value,13),r.cy,13,muted)
        }
    }
    let y=b.h-44
    if careTab==2 {
        smallButton(b.child(pad,y,148,28),"Software Update…"){settingsPage("update")}
        smallButton(b.child(b.w-pad-177,y,177,28),"Reset Window Layout"){careReset()}
    } else {
        smallButton(b.child(pad,y,144,28),"Crash Reports"){showCrashReports()}
        smallButton(b.child(b.w-pad-150,y,150,28),"Activity Monitor"){openPage("activity")}
        if b.w>=530 {gpu.text("←   Switch tabs   →",b.cx,b.y+y+14,12,muted,center:true)}
    }
}
