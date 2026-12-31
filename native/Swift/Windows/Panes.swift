import PacificNativeKit

/// Where Native's windows are, for the window server of a login session. It shows each of them in its own place among the
/// windows of other apps, the wallpaper below them all, and the Dock, the menu bar and menus above. See windowserver/README.md.
/// Without a login session of Native, front_service.py ignores it.
private var raises=0,raised=1,said=""
var paneIDs=PaneIdentifiers()
var paneBoxes=[Pane]()
private var dragPanes=[Pane]()

// Position-only frames must keep the outer seat's clipping and input in sync.
func sendMovingPane() {
    guard let id=tintedWindow,let box=frames[id] else {return}
    let number=paneIDs.number(id)
    guard let index=dragPanes.firstIndex(where:{$0.id==number}) else {return}
    dragPanes[index]=Pane(id:number,box:box,radius:8)
    publishPanes(dragPanes)
}

/// The last `count` windows were asked for, so they come in front of the windows of other apps too.
func raisePanes(_ count:Int=1) {
    raises=(raises+1)%1_000_000_000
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
        // A hot corner under another app's window would never hear of the pointer.
        // Always sent, so that a change of focus alone is no new layout.
        let r=HotCorners.reach
        for i in HotCorners.keys.indices where cornerAction(i) != .none {
            paneBoxes.append(Pane(id:0,box:Box(i%2==0 ? 0:width-r,i<2 ? 0:height-r,r,r),radius:0))
        }
        if barDrop>0 {paneBoxes.append(Pane(id:0,box:Box(0,0,width,Metric.barHeight),radius:0))}
    }
    dragPanes=tintedWindow==nil ? []:paneBoxes
    publishPanes(paneBoxes)
    paneBoxes.removeAll(keepingCapacity:true)
}
private func publishPanes(_ boxes:[Pane]) {
    // A click beside an open menu or a question belongs to Native, wherever it is.
    let grab=(activeFileSheet != nil || !overlay.isEmpty || layered || alerting || pending != nil) && overlay != "notifications"
    let text=Pane.layout(boxes,screen:full,grab:grab,desktop:showingDesktop,
                         keeping:Pane.keeping(bar:Metric.barHeight,slim:Metric.dockSlim,edge:dockEdge),serial:raises,raised:raised)
    if text != said && sendSetting("front",text+";") {said=text}
}
