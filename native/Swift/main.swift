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
while wait_for_events() != 0 { draw() }

endTerminals();collectStickies();keepDrafts(now:true);nativePrefs.finish();finishCapture()
