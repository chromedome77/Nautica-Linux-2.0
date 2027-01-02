// Everything that Bridge.c reports arrives in onInput, at the end. One function for each kind of event.
import PacificNativeKit
import FoundationEssentials
import Glibc

/// The pointer moved. Whatever is being dragged takes it first.
private func pointerMoved(_ x:Int,_ y:Int) {
    if moveTintedWindow(x,y) {return}
    let old=hitIndex(), was=dockBox.has(pointerX,pointerY)
    if borderless && (page=="preview" || overlay=="quick") {dirty()}
    pointerX=x; pointerY=y
    if desktopDragMotion() {return}
    if overviewMotion(x,y) {return}
    menuMotion();desktopPickerMotion()
    if switchBarMenu(at:x,y,click:false) {return}
    cornerMotion(x,y)
    settlePointer()
    if captureMotion(x,y) {return}
    if calculatorMotion(x,y) {return}
    if fileMotion(x,y) {return}
    previewPointer()
    if toolbarDrag != nil || draggedTab != nil || draggingTerminalTab {dirty();return}
    if terminalSelecting {terminalPoint(x,y);return}
    if trackingText {editor.point(x,y,drag:true);return}
    if let r=resizing {
        let work=desktopWork
        placed.insert(r.id)
        var next=DesktopLayout.resize(r.id=="preview" ? previewKind():r.id=="math" ? calculatorKind:appID(r.id),from:r.start,edges:r.edges,dx:x-r.x,dy:y-r.y,in:work)
        if r.id=="preview" {
            // The panel keeps the shape of its photo. The edges that were not grabbed stay put.
            let shaped=previewShaped(next)
            next=Box(r.edges.contains(.left) ? next.right-shaped.w:next.x,r.edges.contains(.top) ? next.bottom-shaped.h:next.y,shaped.w,shaped.h)
        }
        customSize[r.id]=next;frames[r.id]=next
        dirty();return
    }
    if let slide=slide {slide(x);dirty();return}
    if let drag=drag, var r=frames[drag.id] {
        r.x=x-drag.x; r.y=y-drag.y
        placed.insert(drag.id)
        frames[drag.id]=DesktopLayout.constrained(r,to:desktopWork)
        dirty()
    } else if old != hitIndex() || was || overDockChooser(x,y) || dockBox.has(x,y) || dockEdge.distance(x,y,in:full)<=3 || (hidesDock && showDock) || (fullPage != nil && (y<=0 || barDrop>0)) { dirty() }
}
/// The main button went down.
private func pointerPressed(_ x:Int,_ y:Int) {
    leaveTitleControls();leaveControls()
    cancelDesktopDrag()
    pointerDown=true
    pointerX=x; pointerY=y
    if renameClick(x,y) {return}
    if switchBarMenu(at:x,y,click:true) {return}
    if let index=hitIndex() {
        let hit=hits[index],order=stack
        if !hit.window.isEmpty && page != hit.window { clearInput(); focus(hit.window) }
        else if !hit.window.isEmpty && overlay.isEmpty {outsideLeft();raisePanes()}
        hit.action(); adoptFileDrag();holdBack(hit.window,order); dirty()
    } else if alerting || pending != nil {beep()}
}
/// The wheel turned, down when a is above 0. What lies on top scrolls.
private func wheelTurned(_ a:Int32) {
    let lines=(a>0 ? 1:-1)*preferenceNumber("scrollLines")
    if overlay=="spotlight" {moveSpotlight(a>0 ? 2:-2);return}
    if overlay=="barThemes" {scrollThemes(a>0 ? 1:-1);return}
    if overlay=="barEditor" {scrollBarEditor(a>0 ? 2:-2);return}
    if scrollMenu(a>0 ? 1:-1) {return}
    if scrollWifi(a>0 ? 1:-1) {return}
    if overlay=="displayActions" {scrollDisplayMenu(a>0 ? 1:-1);return}
    if asking && overlay.isEmpty {return}
    if overlay=="extensionAsk" {scrollExtensionQuestion(a>0 ? 1:-1);return}
    if overlay.isEmpty && page=="github" {gitScroll(lines);return}
    if overlay.isEmpty && page=="aifigure" {currentFigure?.scroll(lines);return}
    if overlay.isEmpty && page=="aibrief" {insightScroll(lines);return}
    if overlay.isEmpty && page==HydraReader.id {HydraReader.scroll(lines);return}
    if overlay.isEmpty && page=="uifix" {uiFix.scroll(lines);return}
    if overlay=="writing" || (overlay.isEmpty && page=="assistant") {scrollAssistant(lines);return}
    if inWindowStack && !alerting && pending==nil {windowStack.step(a>0 ? 1:-1);return}
    if showingOverview {return}
    if calculatorScroll(a>0 ? 1:-1) {return}
    if overlay=="clipboard" {scrollClipboard(a>0 ? 1:-1);return}
    if overlay=="downloads" {scrollStack(a>0 ? 1:-1);return}
    if overlay=="quick",let quickTable {quickTable.scroll(lines);return}
    if overlay=="quick",let reader=quickMarkdown {reader.move(a>0 ? 60:-60);return}
    if overlay=="quick" {quickScroll=max(0,min(quickMax,quickScroll+(lines)));dirty();return}
    if isTerminal(page) && overlay.isEmpty && pending==nil {scrollTerminal(-lines);return}
    if isEditor(page) && overlay.isEmpty && editor.drawer.wheel(lines) {return}
    if overlay.isEmpty,isEditor(page),editor.previewArea?.has(pointerX,pointerY)==true {editor.markdown?.move(lines*18);return}
    if isText(page) && overlay.isEmpty && editor.reading {editor.markdown?.move(a>0 ? 60:-60);return}
    if isEditor(page),overlay.isEmpty,let web=editor.webView {web.scroll(a>0 ? 64:-64);return}
    if isText(page) && overlay.isEmpty {editor.offset=max(0,editor.offset+(lines));dirty();return}
    if overlay=="notifications" || (overlay=="date" && on("date_notifications") && pointerY>Metric.widgetSize+42) {scrollNotices(a>0 ? 1:-1);return}
    if cameraScroll(a>0 ? 1:-1) || previewScroll(a>0 ? 1:-1) || iconScroll(a>0 ? 1:-1) || activityScroll(a>0 ? 1:-1) {return}
    if page=="networkanalysis" && overlay.isEmpty {shift(lines);return}
    if overlay=="date" {monthDelta=max(-1200,min(1200,monthDelta+(a>0 ? 1:-1)));dirty();return}
    if overlay=="launcher" && pending==nil {shift(a>0 ? 1:-1);return}
    if !overlay.isEmpty {return}
    if pending==nil {
        let frame=windowBox(page).map{clientWindow(page,$0)}
        if page=="widgets",let r=frame {widgetWheel(r,lines)} else if isFinder(page),let r=frame,pointerX<r.x+finderWidth {
            sideOffset=min(maxSideOffset,max(0,sideOffset+(a>0 ? 56:-56)));dirty()
        } else if page=="report",let r=frame,pointerX<r.x+DesktopLayout.sidebar("report") {
            reportOffset=max(0,min(reportLimit,reportOffset+(a>0 ? 2:-2)*ReportLayout.rowHeight));dirty()
        } else if page=="settings",let r=frame,scrollSettingsSidebar(r,a>0 ? 56:-56) {return}
        else { shift(a>0 ? 1 : -1) }
    }
}
/// A key together with ⌘.
private func commandPressed(_ a:Int32,_ b:Int32) {
    if overlay=="terminalProfiles" {terminalProfilesKey(a,b,true);return}
    if overlay=="frameColor" {frameColorKey(a,b,true);return}
    if overlay=="routerSetup" {routerKey(a,b,true);return}
    if overlay=="writing" {suggestion?.key(a,b,command:true);return}
    if overlay=="displayPreview" || overlay=="aiSetup" {return}
    if overlay=="firewallSheet" {firewallKey(a,b,true);return}
    if overlay=="networkSheet" {networkKey(a,b,true);return}
    if overlay=="server" {serverKey(a,b,true);return}
    if asking && overlay.isEmpty && !questionPasses(a) {questionKey(a,b,command:true);return}
    guard pending==nil else { return }
    if renameKey(a,b,true) {return}
    if overlay=="spotlight" && (48...52).contains(a) {spotlightScope(Int(a-48));return}
    if page=="player",overlay.isEmpty,playerSearchKey(a,b,command:true) {return}
    if appShortcut(a) {return}
    if frontID=="files" && overlay.isEmpty && finderCommand(a) {return}
    if page=="widgets",a==102,overlay.isEmpty {allWidgets();focusField="widgets";query="";scroll=0;return}
    if page=="networkanalysis",a==102,overlay.isEmpty {findConnection();return}
    if page=="player",a==118,overlay.isEmpty {pastePlayerLink();return}
    if page=="player",a==102,overlay.isEmpty {searchMusic();return}
    if page=="settings",a==102,overlay.isEmpty {findSettings();return}
    if compactFrames,a==102,overlay.isEmpty,let field=titleSearchField(page) {
        focusField=field;query="";dirty();return
    }
    if isTerminal(page) && overlay.isEmpty && terminalShortcut(a,b) {return}
    if queryShortcut(a) || shortcut(a) {return}
    if a==32 { popup("spotlight") }
    if a==113 && !page.isEmpty { if isSticky(page) {quitStickies()} else {closePage(page)} }
    if a==119 { if overlay.isEmpty {if !page.isEmpty {closePage(page)}} else {dismissOverlay()} }
    if a==102 && page != "settings" { focusField=page=="activity" ? "activity":"files"; query=""; dirty() }
    if a==109 && !page.isEmpty { closePage(page,true) }
}
/// The main button came up: everything that follows the pointer ends.
private func pointerReleased(_ x:Int,_ y:Int) {
    finishTintedMove()
    overviewRelease(x,y)
    calculatorLift()
    captureRelease(x,y)
    pointerDown=false
    frontReleased()
    liftTerminal(x,y)
    desktopDrop(x,y)
    finishFinderDrag(x,y)
    if let id=resizing?.id ?? drag?.id {rememberPlacement(id,appID(id))}
    drag=nil
    slide=nil
    dividing=""
    if let r=resizing,editors[r.id]?.webView != nil {dirty()}
    resizing=nil
    trackingText=false
    documentLift()
    previewLift()
    iconLift()
    soundLift()
    playerLift()
    volumeLift()
    extensionLift()
    settlePointer()
}
/// The other button went down.
private func secondaryPressed(_ x:Int,_ y:Int) {
    if let i=hitIndex(),!hits[i].window.isEmpty,questions[hits[i].window] != nil {return}
    guard !alerting && pending==nil && overlay != "firewallSheet" && overlay != "networkSheet" && overlay != "displayPreview" else {return}
    if overlay=="writing" || overlay=="aiSetup" || overlay=="routerSetup" || overlay=="frameColor" || overlay=="terminalProfiles" {return}
    if showingOverview {overlay="";dirty();return}
    if noticeContext(x,y) {dirty();return}
    if thumbContext(x,y) {dirty();return}
    contextClick(x,y)
}
/// A service answered. The numbers are those of the channels in Bridge.c.
private func serviceAnswered(_ type:Int32) {
    switch type {
    case 10:observedAt=0;dirty()
    case 11:receiveFirewall();dirty()
    case 12:receiveNetwork();dirty()
    case 45:receiveShield();dirty()
    case 44:receiveMail();dirty()
    case 43:receiveArchUpdates();dirty()
    case 13:receiveSystem();dirty()
    case 47:receiveStorage();dirty()
    case 49:folderUsage.receive();dirty()
    case 50:receiveNoteScene()
    case 48:receiveBootUSB();dirty()
    case 14:receiveHardware();dirty()
    case 46:soundChanged()
    case 15:receivePatchReview();receivePatchLog();dirty()
    case 41:receiveTraffic();dirty()
    case 51:receiveThroughput()
    case 42:receiveBluetooth();dirty()
    case 40:receiveDocument()
    case 39:receiveGitHub();dirty()
    case 38:receiveInsight();dirty()
    case 16:receiveAssistant();dirty()
    case 23:receiveKnowledge();dirty()
    case 24:receiveWindows();dirty()
    case 17:receiveApplications();dirty()
    case 18:receiveActivity();dirty()
    case 36:receiveAudio()
    case 37:receiveListeners()
    case 19:receivePlayer();dirty()
    case 52:receiveMusic();dirty()
    case 21:receiveCamera();dirty()
    case 22:receivePreview();dirty()
    case 25:receiveExtensions()
    case 26:receiveFront()
    case 28:receiveClipboard()
    case 35:receiveHistory()
    case 33:provideClipboard()
    case 34:clipboardAnswer()
    case 29:receiveOutsideWindows()
    case 30:receiveVariants()
    case 32:receiveScreen()
    case 31:receivePilot();dirty()
    default: break
    }
}
@_cdecl("input")
func onInput(_ type:Int32,_ a:Int32,_ b:Int32) {
    if SheetPosition.input(type,a,b) {return}
    if tintedWindow != nil {
        // Handle the release even if a sheet opened while the button was down.
        if type==7 {pointerReleased(Int(a),Int(b)); nativePrefs.changed(); return}
        if type==0 || type==2 || type==4 || type==5 || type==8 || type==9 || (type==27 && a != 0) {
            let escape=type==4 && a==0xff1b
            finishTintedMove(cancel:escape)
            drag=nil
            pointerDown=false
            if escape {return}
        }
    }
    if noteProcess && sceneInput(type,a) {return}
    if monitorProcess {
        if type==9 || (type==5 && (a==113 || a==119)) {leave();return}
        if type==5 && ![97,99,102,118,120].contains(a) {return}
        if type==6 {return}
    }
    if type==8 || (type==27 && a != 0) {leaveControls()}
    defer {if type==2 || type==4 || type==5 || type==7 {nativePrefs.changed()}}
    settleLayer()
    // The keys of the number pad do what the others with the same name do.
    let pad:[Int32:Int32]=[0xff8d:0xff0d,0xff95:0xff50,0xff96:0xff51,0xff97:0xff52,0xff98:0xff53,0xff99:0xff54,0xff9a:0xff55,0xff9b:0xff56,0xff9c:0xff57,0xff9e:0xff63,0xff9f:0xffff]
    let a=type==4 || type==5 ? pad[a] ?? a:a
    if activeFileSheet?.input(type,a,b)==true {return}
    if type==4 || type==5 || type==8 {
        switch overlay {
        case "barIcon":if a==0xff1b {cancelBarIcon();dirty()};return
        case "barThemes":if type==4 {barThemeKey(a)};return
        case "barEditor","titleEditor":if a==0xff1b || a==0xff0d {overlay="";dirty()};return
        default:break
        }
    }
    if overlay=="document" {
        if type==3 {documentScroll(a>0 ? 1:-1);return}
        if type==4 || type==5 {documentKey(a,b,type==5);return}
        if type==8 {return}
    }
    if overlay=="quick",let quickTable,type==5,!layered,quickTable.key(a,b,command:true) {return}
    if type==5 && desktopShortcut(a) {return}
    if type==4 && optionTyped(a,b) {return}
    if type==5 && a==32 && [12,6].contains(terminal_modifiers()&14) {openCharacters();return}
    if type==8 && textContext(Int(a),Int(b)) {return}
    if type==5,a==114,terminal_modifiers()&7==0,["spotlight","launcher","launcherItem"].contains(overlay) {revealSearchResult();return}
    if layered {
        if type==4 {characterKey(a,b);return}
        if type==5 {return}
        if type==3 {characterScroll(a>0 ? 1:-1);return}
    }
    let x=Int(a), y=Int(b)
    switch type {
    case 0: width=x; height=y; dirty()
    case 1: pointerMoved(x,y)
    case 2: pointerPressed(x,y)
    case 3: wheelTurned(a)
    case 4: keyPress(a,b)
    case 5: commandPressed(a,b)
    case 6:
        message = a==100 ? "" : "Workspace unavailable. Isolated Bash stayed closed."
        postNotice("Isolated Bash",a==100 ? "The temporary workspace was closed.":message,"terminal")
        dirty()
    case 7: pointerReleased(x,y)
    case 8: secondaryPressed(x,y)
    case 27:commandReleased(a != 0)
    case 20:terminalReply(x,y);dirty()
    case 9:if !alerting {exitAfterSaving(leave)}
    default: serviceAnswered(type)
    }
}
