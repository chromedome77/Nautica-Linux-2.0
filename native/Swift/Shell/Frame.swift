// One picture of the desktop, from the back to the front.
import PacificNativeKit
import FoundationEssentials
import Glibc

func dialog(_ app:App) {
    hits.removeAll(keepingCapacity:true)
    gpu.rect(Box(0,0,width,height),0x000000,0,0.56)
    windowsDialog()
}
private var windowsDrawn=0
private(set) var frameAppearance=FrameAppearance(theme:nil,dark:true,settings:[:])
var sidebarGlass:Color? {frameAppearance.sidebar(contrast:on("contrast"),reduceTransparency:on("reduceTransparency"))}
var sidebarDetailInk:Int? {sidebarGlass == nil ? nil:dark ? 0xdde1e9:0x262932}
func draw() {
    frameAppearance=FrameAppearance(theme:titleTheme,dark:dark,settings:prefs)
    settleLayer()
    drawBeneath(noteProcess ? drawDocumentScene:drawDesktop)
    drawLayer()
    activeFileSheet?.draw()
    SheetPosition.validate()
    finishControls()
    settlePointer()
    if !noteProcess {sendPanes(since:windowsDrawn)}
    gpu.flush(width,height)
}
private func drawDocumentScene() {
    let active=scene_begin() != 0
    updateSceneFocus(active)
    collectStickies();nativePrefs.check();clipboardTick()
    gpu.receiveImages()
    hits.removeAll(keepingCapacity:true)
    dropAreas.removeAll(keepingCapacity:true);textAreas.removeAll(keepingCapacity:true)
    paneBoxes.removeAll(keepingCapacity:true)
    gpu.prepareAtlas()
    gpu.drawWindows()
    drawing=""
    for id in stack {
        if let box=frames[id]?.inset(-5) {scene_target(Int32(box.x),Int32(box.y),Int32(box.w),Int32(box.h))}
    }
    if active {
        topBar()
        if !overlay.isEmpty {drawOverlay()}
        if !overlay.isEmpty || asking || alerting {scene_target(0,0,Int32(width),Int32(height))}
        alertView()
    }
    if !message.isEmpty {
        let box=Box(32,36,max(1,width-64),36)
        card(box,9,tile,stroke);gpu.text(message,box.cx,box.cy,13,ink,center:true)
        scene_target(Int32(box.x),Int32(box.y),Int32(box.w),Int32(box.h))
        button(box){message="";dirty()}
    }
}
private func drawDesktop() {
    // The window went away by itself, for example because the program in it ended.
    for id in questions.keys where !id.isEmpty && !stack.contains(id) && !stashed.contains(id) {questions[id]=nil}
    activityTick();gitTick();applicationTick();assistantTick();insightTick();extensionTick();frontTick();clipboardTick();outsideTick();outsideFrontTick();variantsTick();accessTick();reopenTick();sleepTick();networkTick();bluetoothTick();trafficTick();arrivalTick()
    documentTick();readConditions();checkFocusTimer();agendaTick()
    collectStickies();keepDrafts()
    gpu.receiveImages()
    nativePrefs.check();checkCapture();stepFiles()
    validateTintedMove()
    dropAreas.removeAll(keepingCapacity:true)
    hits.removeAll(keepingCapacity:true)
    textAreas.removeAll(keepingCapacity:true);launcherAreas.removeAll(keepingCapacity:true);pictureAreas.removeAll(keepingCapacity:true);desktopAreas.removeAll(keepingCapacity:true);fileAreas.removeAll(keepingCapacity:true);dockItems.removeAll(keepingCapacity:true)
    gpu.background(width,height,overlay=="launcher" || (inWindowStack && !on("reduceTransparency")))
    windowsDrawn=gpu.drawn
    allowInputMeter(page=="settings" && pane=="sound" && overlay != "launcher")
    if overlay=="launcher" { launchpad() }
    else {
        drawing=""
        button(full) { focus(""); clearInput(); startMarquee(finder:false) }
        systemNavigation();hardwareNavigation();mailNavigation();dnsNavigation((stack.contains("settings") || stashed.contains("settings")) && (pane=="vpn" || (pane=="network" && networkOverview && analysisVisible)))
        if !showingOverview && (fullPage==nil || placingWidget) {desktopIcons();drawDesktopWidgets();widgetPlacementBar()}
        maxScroll=0
        if showingOverview {gpu.drawOverview()} else {if fullPage==nil {drawWires()};gpu.drawWindows()}
        windowsDrawn=gpu.drawn
        dock()
        gpu.rememberDock()
        if stepBar() {topBar()}
        // The capture tools lie over the windows and the bar, under their own menus.
        drawCapture()
        if !showingOverview {tilePicker();dockChooser()}
        if !overlay.isEmpty {drawOverlay()}
        else if pending==nil && !alerting && appTest==nil {notificationBanner()}
    }
    if overlay != "titleActions" {titleMenuItems=[]}
    if !message.isEmpty {
        let b=Box(width/2-249,39,498,36)
        button(b,{message=""})
        card(b,9,tile,stroke)
        gpu.text(message+"   ×",b.cx,b.cy,13,ink,center:true)
    }
    if let item=pending { dialog(item) }
    filePanel()
    drawLooseWire();drawTerminalTabDrag();drawFileDrag();drawSidebarDrag();drawIconDrag();drawCarriedWidget()
    appTest?.draw()
    alertView()
    leaveView()
}
