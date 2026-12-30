import PacificNativeKit
import FoundationEssentials
import Glibc

for arg in CommandLine.arguments.dropFirst() {
    if arg.hasPrefix("document:") { docs.append(String(arg.dropFirst(9))); continue }
    let p=arg.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
    if p.count==3 { apps.append(App(p[0],p[1],p[2])) }
}
guard connect_desktop() != 0 else { exit(1) }
gpu.prepare()
if noteProcess {runNoteScene();exit(0)}
if monitorProcess {
    page="activity";stack=[page]
    prefs["activity_tab"]="gpu"
    while wait_for_events() != 0 {
        hits.removeAll(keepingCapacity:true)
        drawing="activity";frames[drawing]=full
        gpu.receiveImages()
        activityTick()
        gpu.paint(full,colors.window,0)
        button(full.child(0,0,full.w,52)){move_panel()}
        activityWindow(full)
        lights("activity",full)
        windowQuestion("activity",from:0)
        drawing=""
        drawOverlay()
        settlePointer()
        gpu.flush(width,height)
    }
    exit(0)
}
if panelProcess {
    FinderSheet.start()
    while wait_for_events() != 0 {gpu.receiveImages();activeFileSheet?.draw();gpu.flush(width,height)}
    exit(0)
}
setup()
restoreDrafts()
applicationRequest("list")
windowsRequest("list")
receivePatchReview()
receiveArchUpdates()
receivePatchLog()
receiveExtensions()
while true {
    let event=wait_for_events()
    if event==0 {break}
    if event==2 {sendMovingPane();preview_present()}
    else {draw()}
}

endTerminals();collectStickies();keepDrafts(now:true);nativePrefs.finish();finishCapture()
