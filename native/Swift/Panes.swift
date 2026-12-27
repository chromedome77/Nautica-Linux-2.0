import PacificNativeKit

/// Where Native's windows are, for the window server of a login session. It shows each of them in its own place among the
/// windows of other apps, the wallpaper below them all, and the Dock, the menu bar and menus above. See windowserver/README.md.
/// Without a login session of Native, front_service.py ignores it.
struct Pane {let id:Int,box:Box,radius:Int}
private var raises=0,raised=1,said=""
var paneIDs=PaneIdentifiers()
var paneBoxes=[Pane]()

/// The last `count` windows were asked for, so they come in front of the windows of other apps too.
func raisePanes(_ count:Int=1) {
    raises+=1
    // Floating notes sort above the key window and occupy the last slots.
    let floating=stack.lastIndex(of:page).map{stack.count-1-$0} ?? 0
    raised=count+floating
}
/// The whole screen belongs to Native while it shows all windows, Launchpad or the choice of a screenshot.
private var whole:Bool {placingWidget || showingDesktop || showingOverview || ["launcher","displayPreview"].contains(overlay) || captureCovers}
/// Called after everything was drawn. Only a change is sent.
func sendPanes(since start:Int) {
    if whole {
        // A single full-screen pane already covers every icon. Each additional rounded pane
        // would make the compositor clip and composite the same surface in dozens of strips.
        paneBoxes.removeAll(keepingCapacity:true)
        paneBoxes.append(Pane(id:0,box:full,radius:0))
    } else {
        gpu.collectPanes("",since:start,from:10)
        // Retain the places behind a maximized window so the server won't raise them on return.
        if let front=fullPage {
            paneBoxes.insert(contentsOf:stack.filter{!isFull($0) && $0 != front}.compactMap{id in
                windowBox(id).map{Pane(id:paneIDs.number(id),box:$0,radius:Metric.windowRadius)}},at:0)
        }
        if barDrop>0 {paneBoxes.append(Pane(id:0,box:Box(0,0,width,Metric.barHeight),radius:0))}
    }
    // A click beside an open menu or a question belongs to Native, wherever it is.
    let grab=(activeFileSheet != nil || !overlay.isEmpty || layered || alerting || pending != nil) && overlay != "notifications"
    var text="panes \(width) \(height) \(grab ? 1:0) \(raises) \(raised)"
    for p in paneBoxes.suffix(150) {
        let part="|\(p.id),\(p.box.x),\(p.box.y),\(p.box.w),\(p.box.h),\(p.radius)"
        if text.utf8.count+part.utf8.count>3900 {break}
        text+=part
    }
    paneBoxes.removeAll(keepingCapacity:true)
    if text != said && sendSetting("front",text+";") {said=text}
}
