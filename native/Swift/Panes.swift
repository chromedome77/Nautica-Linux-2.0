import PacificNativeKit

/// Where Native's windows are, for the window server of a login session. It shows each of them in its own place among the
/// windows of other apps, the wallpaper below them all, and the Dock, the menu bar and menus above. See windowserver/README.md.
/// Without a login session of Native, front_service.py ignores it.
struct Pane {let id:Int,box:Box,radius:Int}
private var numbers=[String:Int](),raises=0,raised=1,said=""
var paneBoxes=[Pane]()

/// The last `count` windows were asked for, so they come in front of the windows of other apps too.
func raisePanes(_ count:Int=1) {
    raises+=1
    // Floating notes sort above the key window and occupy the last slots.
    let floating=stack.lastIndex(of:page).map{stack.count-1-$0} ?? 0
    raised=count+floating
}
/// 0 stands for everything above the windows.
func paneNumber(_ window:String)->Int {
    if window.isEmpty {return 0}
    if let n=numbers[window] {return n}
    let n=numbers.count+1
    numbers[window]=n
    return n
}
func paneWindow(_ number:Int)->String? {numbers.first{$0.value==number}?.key}
/// The whole screen belongs to Native while it shows all windows, Launchpad or the choice of a screenshot.
private var whole:Bool {showingDesktop || showingOverview || ["launcher","displayPreview"].contains(overlay) || captureCovers}
/// Called after everything was drawn. Only a change is sent.
func sendPanes() {
    // The windows behind one that has the screen keep their places: the server takes a window that comes back for a new one and
    // puts it in front of the program that was just asked for. The pane of the front window covers them meanwhile.
    if let front=fullPage,!whole {
        paneBoxes.insert(contentsOf:stack.filter{!isFull($0) && $0 != front}.compactMap{id in
            windowBox(id).map{Pane(id:paneNumber(id),box:$0,radius:Metric.windowRadius)}},at:0)
    }
    if whole {paneBoxes.append(Pane(id:0,box:full,radius:0))}
    else if barDrop>0 {paneBoxes.append(Pane(id:0,box:Box(0,0,width,Metric.barHeight),radius:0))}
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
