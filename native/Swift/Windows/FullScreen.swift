import PacificNativeKit

/// Windows that have the whole screen. As on a Mac, such a window is a place of its own: it is there while it is in front, and with
/// another window in front the desktop is back. The menu bar and the Dock come when the pointer touches their edge.
private var fullScreen=Set<String>(),barShown=0.0,barFrame=0.0
func isFull(_ id:String)->Bool {fullScreen.contains(id)}
/// The window that has the screen now.
var fullPage:String? {isFull(page) && outsideFront==nil && !showingOverview ? page:nil}
/// The windows that can be seen, from back to front.
var shownStack:[String] {showingDesktop || placingWidget ? []:fullPage.map{[$0]} ?? (showingOverview ? stack:stack.filter{!isFull($0)})}
/// The bar pushes the window down a little instead of covering its title.
var barDrop:Int {Int((barShown*Double(Metric.barHeight)).rounded())}
var hidesDock:Bool {autoHide || fullPage != nil}
func canZoom(_ id:String)->Bool {!id.isEmpty && id != "about" && !isSticky(id) && (id != "math" || calculatorGraph)}
func toggleFull(_ id:String) {
    guard canZoom(id) else {beep();return}
    if fullScreen.remove(id)==nil {fullScreen.insert(id);barShown=0;focus(id)}
    dirty()
}
func leaveFull(_ id:String) {fullScreen.remove(id)}
func fullScreenItem()->MenuItem {
    let outside=outsideFront
    return MenuItem((outside?.fullscreen ?? isFull(page)) ? "Exit Full Screen":"Enter Full Screen","⌃⌘F",enabled:outside != nil || canZoom(page)) {
        if let front=outside {tellOutside("full",[front.number])} else {toggleFull(page)}
    }
}
/// The window of another app that has the screen. It leaves the menu bar and a slim Dock free, see windowserver/include/panes.h.
var outsideFull:OutsideWindow? {
    if showingOverview || showingDesktop {return nil}
    if let front=outsideFront {return front.fullscreen ? front:nil}
    guard page.isEmpty,let last=outsideWindows.last(where:{!$0.minimized && parkedOutside($0.number)==nil}) else {return nil}
    return last.fullscreen ? last:nil
}
/// The bar as it is now, or nil while it is out of sight.
func stepBar()->Bool {
    guard fullPage != nil else {barShown=1;return true}
    let menu = !overlay.isEmpty && !["quick","spotlight","launcher","tags"].contains(overlay)
    let wanted:Double=menu || pointerY<=(barShown>0 ? Metric.barHeight+Metric.titleUnified:0) && pointerY>=0 ? 1:0
    let now=frame_time(),dt=min(0.033,max(0.004,now-barFrame))
    barFrame=now
    barShown=on("reduceMotion") ? wanted:barShown<wanted ? min(wanted,barShown+dt*7):max(wanted,barShown-dt*7)
    if barShown != wanted {dirty()}
    return barShown>0
}
