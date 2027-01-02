import PacificNativeKit
import Glibc

var desktopAreas=[(Box,String)]()
private var desktopIconSize:Int {max(32,min(128,Int(prefs["desktop_icon_size"] ?? "") ?? 64))}
private var iconRows:Int {max(1,(desktopWork.h-26)/(desktopIconSize+52))}
func desktopIconBoxes(_ count:Int)->[Box] {
    if prefs["desktop_icons"]=="0" {return []}
    let work=desktopWork,size=desktopIconSize
    let cell=max(104,size+40),pitch=size+52
    let perColumn=iconRows
    var result=[Box]()
    for n in 0..<count {
        let x=work.right-14-cell/2-cell*(n/perColumn)
        if x<work.x+48 {break}
        result.append(Box(x-cell/2+8,work.y+12+pitch*(n%perColumn),cell-16,pitch))
    }
    return result
}
func desktopIcons() {
    if prefs["desktop_icons"]=="0" { return }
    let size=desktopIconSize,cell=max(104,size+40)
    let items=desktopItems()
    desktopRows=items.map{$0.0};desktopPerColumn=iconRows
    for (b,(key,icon)) in zip(desktopIconBoxes(items.count),items) {
        let name=itemTitle(key)
        let x=b.cx,y=b.y+size/2+4
        desktopAreas.append((b,key))
        button(b){
            if !page.isEmpty || windowless {focus("");clearInput()}
            pressItem(key)
        }
        let chosen=page.isEmpty && fileSelection.contains(key)
        if chosen {gpu.rect(Box(x-size/2-6,b.y,size+12,size+10),0,9,0.28)}
        itemIcon(key,icon,x,y,size)
        tagDots(key,right:x+size/2,y:y-size/2+7)
        if !renameField(key,Box(x-cell/2+3,y+size/2+7,cell-6,20),12,grows:true) {
            nameLabel(gpu.nameLines(name,cell-6,12,face:.medium),x,y+size/2+17,12,center:true,chosen:chosen,face:.medium,shadow:true)
        }
    }
    drawWideField()
}
// One physical pixel along the outside of Pacific's glass panels.
func rim(_ b:Box,_ radius:Int) { gpu.outline(b,radius,dark ? 0xffffff:0x15151e,dark ? 0.26:0.18) }

func timeLabel(_ settings:[String:String]=prefs)->String {
    var date=[String]()
    if settings["clock_day"] != "0" { date.append("%a") }
    if settings["clock_date"] != "0" { date.append(settings["dayFirst"]=="1" ? "%-d %b":"%b %-d") }
    let fullDay=settings["clock_24h"]=="1"
    var fmt=fullDay ? "%H:%M":"%-I:%M"
    if settings["clock_seconds"]=="1" { fmt+=":%S" }
    if !fullDay && settings["clock_ampm"] != "0" { fmt+=" %p" }
    if !date.isEmpty { fmt=date.joined(separator:" ")+"  "+fmt }
    return String(cString:clock_text(fmt))
}
// Reserve the wide C-locale day and month in Inter. The neighboring click targets
// must stay put across midnight, the 9th to the 10th, and the AM/PM change.
func menuClockWidth(_ settings:[String:String])->Int {
    var sample=settings["clock_day"]=="0" ? "":"Wed "
    if settings["clock_date"] != "0" {sample+="May 00 "}
    if !sample.isEmpty {sample+=" "}
    sample+="00:00"
    if settings["clock_seconds"]=="1" {sample+=":00"}
    if settings["clock_24h"] != "1" && settings["clock_ampm"] != "0" {sample+=" AM"}
    return gpu.measure(sample,13,face:.medium)+8
}
private let statusSymbols=["Control Center":"bar-controls","Search":"bar-search","Sound":"bar-speaker",
                           "Bluetooth":"bar-bluetooth","Focus":"bar-moon","Screenshot":"bar-camera"]
func statusSymbol(_ title:String)->String {
    title=="Network" ? wifiBarSymbol:statusSymbols[title] ?? "controls"
}
/// The menus of what is in front.
var menuTitles:[String] {
    if noteProcess || noteMenuActive {return noteMenuTitles}
    let front = outsideFront != nil ? outsideFront!.name:frontID=="files" ? "Finder" : app(frontID).name
    let ownView=isEditor(page) || ["activity","imagecapture","iconpreview","math"].contains(page)
    return outsideFront != nil ? [front,"Window","Help"]:windowless ? [front,barApp=="terminal" ? "Shell":"File","Window","Help"]:isSticky(page) ? noteMenuTitles:page=="preview" ? [front,"File","Edit","View","Photo","Window","Help"]:isTerminal(page) ? [front,"Shell","Edit","View","Window","Help"]:front=="Finder" ? ["Finder","File","Edit","View","Go","Window","Help"]:isEditor(page) ? [front,"File","Edit","Format","View","Window","Help"]:ownView ? [front,"File","Edit","View","Window","Help"]:[front,"File","Edit","Window","Help"]
}
private var menuHeads=[(box:Box,name:String)]()
func switchBarMenu(at x:Int,_ y:Int,click:Bool)->Bool {
    guard menuY==Metric.barHeight,!overlay.isEmpty,overlay==currentMenuName,
          !alerting,pending==nil,activeFileSheet==nil,!layered,
          menuHeads.contains(where:{$0.name==overlay}),
          let target=menuHeads.first(where:{$0.box.has(x,y)}) else {return false}
    if click || target.name != overlay {popup(target.name,target.box.x)}
    return true
}
private var barGap=0..<0
private let barTrailing=9
func showBarContext(_ x:Int,_ y:Int) {
    guard barDrop>0,(0..<Metric.barHeight).contains(y),(0..<width).contains(x),
          barGap.contains(x) || x<Metric.barInset || x>=width-barTrailing,
          !captureCovers,!asking,!alerting,pending==nil,!showingOverview,
          overlay.isEmpty || overlay==currentMenuName else {return}
    endRename()
    overlay=""
    popup("barContext",x,Metric.barHeight)
}
func topBar() {
    let bar=Box(0,0,width,Metric.barHeight)
    if !noteProcess {BarStyle().paint(bar)}
    button(bar){
        if terminal_modifiers()&4 != 0 {showBarContext(pointerX,pointerY)}
        else if let front=outsideFront {tellOutside("show",[front.number])}
    }
    let logoBox=Box(Metric.barInset,0,39,bar.h)
    menuHeads=[(logoBox,"system")]
    let overLogo=button(logoBox){ popup("system") }
    if overlay=="system" { gpu.rect(logoBox,barInk,5,gpu.lightTop ? 0.1:0.2) }
    if !noteProcess {drawMenuLogo(27,15,barInk,hovered:overLogo)}
    let labels=barLabels(menuTitles,prefs)
    var x=logoBox.right
    for (i,label) in labels.enumerated() {
        let font:Typeface=i==0 ? .bold:.medium
        let w=menuWidth(label,i==0,prefs)
        if x+w>width-140 { break }
        let b=Box(x,0,w,30)
        menuHeads.append((b,i==0 ? "front":label))
        button(b){ popup(i==0 ? "front":label,b.x) }
        if overlay==(i==0 ? "front":label) { gpu.rect(b,barInk,5,0.14) }
        if noteProcess {scene_target(Int32(x),0,Int32(w),30)}
        else if i==0 || !barPicture(label,b) {gpu.text(label,b.cx,15,13,barInk,center:true,face:font)}
        x+=w
    }
    if noteProcess {return}
    dateArea=Box(0,0,0,0)
    var right=width-barTrailing
    if !audioListeners.isEmpty {
        right-=20
        let dot=Box(right,0,20,30)
        gpu.rect(dot.child(5,10,10,10),0xff9022,5)
        gpu.outline(dot.child(5,10,10,10),5,0x562300,0.4)
        button(dot){showModules=false;popup("controls",width-330)}
    }
    if archPending>0 {
        let text="Arch ↑ "+String(archPending),w=gpu.measure(text,12,face:.semibold)+18
        if right-w>=x {
            let b=Box(right-w,4,w,22)
            gpu.rect(b,0x0869d6,11)
            gpu.text(text,b.cx,b.cy,12,0xffffff,center:true,face:.semibold)
            button(b){overlay="";settingsPage("update")}
            right=b.x-3
        }
    }
    right=galleyBar(right,x)
    let items=statusItems().reversed().map{title -> (String,String?,Int) in
        if hasBarIcon(prefs[iconKey(title)]) {return (title,nil,0)}
        if title=="Clock" {return (title,timeLabel(),menuClockWidth(prefs))}
        if title==statsTitle {return (title,nil,statsWidth)}
        if let text=extensionBarTitle(title) {
            let label=gpu.fitted(text,150,13,face:.medium)
            return (title,label,gpu.measure(label,13,face:.medium)+16)
        }
        return (title,nil,title=="Battery" ? 80:title=="Weather" ? weatherBarWidth:0)
    }
    let pitch=BarSpacing.fitted(BarSpacing.pitch(prefs),icons:items.filter{$0.2==0}.count,available:right-x-items.reduce(0){$0+$1.2})
    for (title,label,fixed) in items {
        var span=fixed==0 ? pitch:fixed
        if title==statsTitle && right-span<x {span=pitch}
        guard right-span>=x else {continue}
        let b=Box(right-span,0,span,30)
        right=b.x
        if title=="Clock" {
            if overlay=="date" {gpu.rect(b,barInk,5,0.1)}
            if let label {gpu.text(label,b.cx,15,13,barInk,center:true,face:.medium)}
            else {statusIcon(title,b,barInk)}
            dateArea=b;button(b){popup("date",width-326);noticeOffset=0}
            continue
        }
        if title==statsTitle {statsBar(b);continue}
        if title.hasPrefix("extension:") {extensionBar(title,label ?? "",b);continue}
        if let module=Widget(rawValue:title),module.group != .core,utilityBar(title,b) {continue}
        button(b){
            switch title {
            case "Desktops":showDesktops(b.cx)
            case "Search":popup("spotlight")
            case "Control Center":showModules=false;popup("controls",width-330)
            case "Stage Manager":openWidget(.stage,b.x)
            case "Display":openWidget(.display,b.x)
            case "Network":openWidget(.wifi,b.x)
            case "Bluetooth":openWidget(.bluetooth,b.x)
            case "Focus":openWidget(.focus,b.x)
            case "Sound":openWidget(.sound,b.x)
            case "Screenshot":openCaptureBar()
            default: settingsPage(["Network":"wifi","Sound":"sound","Bluetooth":"bluetooth","Focus":"notifications","Screenshot":"screenshots"][title] ?? "menubar")
            }
        }
        let opens=["Network":Widget.wifi,"Sound":.sound,"Stage Manager":.stage,"Display":.display,"Bluetooth":.bluetooth,"Focus":.focus][title]
        if overlay=="controls" ? title=="Control Center":overlay=="widget" && opens==activeWidget {gpu.rect(b,barInk,5,gpu.lightTop ? 0.1:0.2)}
        let desktops=title=="Desktops" && overlay=="desktops" && !hasBarIcon(prefs[iconKey(title)])
        if desktops {gpu.rect(Box(b.x,b.cy-12,b.w,25),colors.accent("blue"),5)}
        statusIcon(title,b,desktops ? 0xffffff:barInk)
    }
    barGap=x..<max(x,right)
}
func launchpad() {
    button(full){overlay=""; clearInput()}
    gpu.rect(full,0,0,0.22)
    let field=Box(width/2-125,64,250,32)
    gpu.rect(field,0x14141b,11,0.38)
    gpu.outline(field,11,0xffffff,0.2)
    button(field){}
    textAreas.append((field,"","launcher"))
    symbol("search",field.x+17,field.cy,16,0xffffff)
    gpu.text(query.isEmpty ? "Search":query,field.x+31,field.cy,13,query.isEmpty ? 0xd0cdd0:0xffffff)
    let items=matches
    let cols=launchColumns
    let x0=(width-160*(cols-1))/2
    maxScroll=max(0,(items.count+cols-1)/cols-launchRows)
    let first=min(scroll,maxScroll)
    scrollIndicator(Box(width-22,130,12,launchRows*141-20),first*141,maxScroll*141,inside:true){scroll=($0+70)/141}
    for (i,a) in items.enumerated() where i/cols>=first && i/cols<first+launchRows {
        let x=x0+i%cols*160,y=183+(i/cols-first)*141
        let hit=Box(x-67,y-53,134,123)
        if a.id.hasPrefix("match:group:") {button(hit){select(a)}}
        else {button(hit){dockPress(a.id,fromApps:true){select(a)}}}
        launcherAreas.append((hit,a.id))
        if i==cursor { gpu.rect(hit,0xffffff,13,0.16) }
        gpu.icon(a.icon,x,y,80)
        let label=trim(a.name,17)
        gpu.text(label,x,y+57,13,0x18181d,center:true,alpha:0.50)
        gpu.text(label,x,y+56,13,0xffffff,center:true)
    }
}
func drawOverlay() {
    for current in overlayLayers {
        // Only the front panel receives input. Dismissing a child preserves the owner's selection and scroll.
        hits.removeAll(keepingCapacity:true)
        button(full) {
            if overlayLayers.count==1 && !showingOverview && !["titleActions","barContext","barEditor","barIcon"].contains(overlay) {clearInput()}
            dismissOverlay()
        }
        drawOverlay(current)
    }
}
private func drawOverlay(_ current:String) {
    switch current {
    case "controlVisibility":drawVisibilityMenu();return
    case "desktops":desktopPicker();return
    case "barIcon":barIconPicker();return
    case "barThemes":barThemes();return
    case "barContext":drawMenu(current,barContextMenu());return
    case "barEditor":barEditor();return
    case "document":documentViewer();return
    case "terminalProfiles":drawTerminalProfiles();return
    case "frameColor":frameColorPicker();return
    case "titleEditor":titleEditor();return
    case "defaultChoice":defaultAppMenu();return
    case "titleActions":drawMenu(current,titleMenuItems);return
    case "writingTools":drawMenu(current,writingItems());return
    case "assistantModel":drawMenu(current,modelItems());return
    case "routerSetup":drawRouter();return
    case "aiSetup":drawAISetup();return
    case "writing":suggestion?.draw();return
    case "nightShift":nightShiftSheet();return
    case "notificationChoice":notificationChoices();return
    case "notifications":notificationCenter();return
    case "overview","overviewApp":overviewChoices();return
    case "apps":appSwitcher();return
    case "front":drawMenu(current,outsideMenu(current) ?? appMenu(),minimum:200);return
    case "Window" where outsideFront != nil:drawMenu(current,outsideMenu(current) ?? [],minimum:200);return
    case "notificationMenu":notificationMenu();return
    case "displayActions","displayPreview","displayArrange":displayOverlay(current);return
    case "networkSheet":networkSheet();return
    case "firewallSheet":firewallSheet();return
    case "firewallPresets":firewallPresets();return
    case "toolbar":customizeToolbar();return
    case "downloads":folderStack();return
    case "options":folderOptions();return
    case "server":serverPanel();return
    case "info":fileInfo();return
    case "clipboard":clipboardPanel();return
    case "extensionAsk":extensionQuestion();return
    case "extensionMenu":extensionMenu();return
    case "menuStats":menuStats();return
    case "extensionChoice":extensionChoices();return
    default:break
    }
    if current=="widget" {menuWidget();return}
    if current=="quick" {quickView();return}
    if current=="spotlight" { spotlight(); return }
    if current=="date" || current=="controls" { controlPanel(current); return }
    if calculatorOverlay(current) || captureOverlay(current) || cameraOverlay(current) || previewOverlay(current) || iconOverlay(current) || activityOverlay(current) || windowMenu(current) {return}
    if current=="alertSounds" {alertSoundMenu();return}
    if let items=stickyMenu(current) {
        drawMenu(current,items,paper:items.first?.swatch==nil ? nil:stickies[page]?.note.color.paper)
        return
    }
    if let items=wifiRowMenu() {drawMenu(current,items,minimum:190);return}
    if let items=windowlessMenu(current) {drawMenu(current,items,minimum:200);return}
    var rows:[String]
    switch current {
    case "system": rows=["About This Computer","-","System Settings…","App Store…","-","Recent Items","-","Ask Nautica AI…","Force Quit…","-","Sleep","Restart…","Shut Down…","-","Lock Screen","Log Out "+user+"…"]
    case "File" where page=="uifix":drawMenu(current,uiFix.fileMenu);return
    case "Edit" where page=="uifix":drawMenu(current,uiFix.editMenu);return
    case "Edit" where page=="assistant":drawMenu(current,assistantMenu());return
    case "File" where page=="assistant":drawMenu(current,assistantFileMenu());return
    case "Edit" where page=="recorder":drawMenu(current,recorderEditMenu());return
    case "File" where page=="recorder":drawMenu(current,recorderFileMenu());return
    case "File" where page=="pictures":drawMenu(current,pictureFileMenu());return
    case "File" where !isEditor(page) && frontID != "files":rows=["Close"]
    case "File": rows=isEditor(page) ? ["New","Open…","-","Close","Save","Save As…"]:["New Finder Window","New Folder","New Tab","New Document","-","Open","Get Info","Rename","Duplicate","Quick Look","-","Add to Sidebar","-","Move to Trash","Empty Trash…","-","Close Tab","Close Window"]
    case "item":drawMenu(current,fileMenu(chosenItem,contextFolder),minimum:chosenItem.isEmpty ? 201:204);return
    case "sidebarRow":drawMenu(current,sidebarRowMenu(),minimum:180);return
    case "sidebarAdd":drawMenu(current,sidebarAddMenu(),minimum:180);return
    case "dockItem":drawMenu(current,dockEntries(),minimum:120);return
    case "dockBar":drawMenu(current,dockBarMenu(),minimum:120);return
    case "sort":rows=sortFields
    case "groupBy":rows=["None","Kind","Application","Tags"]
    case "share":rows=["Email…","-","Copy Name","Copy Path","AirDrop"]
    case "tags":tagPanel();return
    case "viewMode":rows=["as Icons","as List","as Columns","as Gallery"]
    case "tools":rows=["Customize Toolbar…","Show View Options"]
    case "path":rows=ancestors()
    case "location":rows=locations
    case "recent":rows=recentKeys.prefix(10).map{itemTitle($0)}
    case "Shell":drawMenu(current,shellMenu());return
    case "Edit" where page=="settings":
        let edit=searchTyping ? queryMenu():[symbolsItem]
        drawMenu(current,[MenuItem("Find…","⌘F",action:findSettings),.divider,clipboardItem]+edit);return
    case "Edit" where isTerminal(page):drawMenu(current,terminalMenu());return
    case "View" where isTerminal(page):drawMenu(current,terminalViewMenu());return
    case "Edit" where (isFinder(page) || page.isEmpty) && !searchTyping:drawMenu(current,finderEditMenu()+[clipboardItem,.divider,symbolsItem]);return
    case "Edit","contextEdit":
        if isEditor(page),let web=editor.webView {
            drawMenu(current,commandMenu("Edit",["Undo","Redo","-"])+web.items+commandMenu("Edit",["-","Find in Code…"]))
            return
        }
        rows=isEditor(page) ? editRows+["Find and Replace…","Find Next","Find Previous"]:editRows
    case "View" where frontID=="files":
        var view=commandMenu("View",["as Icons","as List","as Columns","as Gallery","-"])+finderBars.map(\.item)
        view+=commandMenu("View",["-","Show View Options","Customize Toolbar…","-","Light","Dark","-","Show Desktop"])
        if isFinder(page) {view += [.divider,fullScreenItem()]}
        drawMenu(current,view);return
    case "View": rows=isEditor(page) ? [editor.drawer.visible ? "Hide Drafts":"Show Drafts","-","Larger","Smaller","Actual Size"]:["Light","Dark","-","Show Desktop"]
    case "Go":drawMenu(current,finderGo.map(\.item));return
    case "Window": rows=["Minimize","Zoom","Show All Windows","-","Bring All to Front"]+(menuWindows().isEmpty ? []:["-"])+menuWindows().map(windowTitle)
    case "Format":drawMenu(current,editor.formatItems(),minimum:190);return
    case "editorOptions":drawMenu(current,editor.modeItems(),minimum:160);return
    case "Help": rows=["Ask Nautica AI…","Check Desktop…","-","About This Computer","System Settings…"]
    case "desktop":drawMenu(current,desktopMenu(),minimum:206);return
    case "collections":rows=shownArt.reduce(into:["All Collections",solidGroup]){if !$0.contains(artwork[$1].group){$0.append(artwork[$1].group)}}
    default: rows=[]
    }
    var entries=commandMenu(current,rows)
    if current=="Edit",isEditor(page),!editor.reading {
        entries.insert(contentsOf:[
            MenuItem("Restore Previous Version"){editor.recover(true)},
            MenuItem("Revert to Saved",enabled:editor.modified && !editor.source.isEmpty){editor.recover(false)}
        ],at:2)
    }
    if current=="Window" && isFinder(page) {entries.insert(contentsOf:finderTabItems+[.divider],at:4)}
    if current=="File" && isFinder(page) && focusField=="files" && !query.isEmpty {
        entries += [.divider,MenuItem("Save Search",action:saveFinderSearch)]
    }
    if (current=="Edit" || current=="contextEdit") && isEditor(page) && !editor.reading {
        entries += [.divider,MenuItem(editor.code ? "Code Tools":editor.mode == .html ? "HTML Design":"Writing Tools",children:writingItems())]
    }
    if current=="Edit" || current=="contextEdit" {entries += [clipboardItem,.divider,symbolsItem]}
    if current=="View" && !page.isEmpty || current=="Window" && !["View"].contains(where:menuTitles.contains) {entries += [.divider,fullScreenItem()]}
    if current=="system",archPending>0 {
        entries.insert(MenuItem("Arch Linux Updates…  ("+String(archPending)+")"){settingsPage("update")},at:3)
    }
    drawMenu(current,entries)
}
func activateMenu(_ menu:String,_ label:String) {
    if noteProcess && menu=="front" && label=="Settings…" {
        overlay="";_=sendRecord("notes","settings");panel_state(1);return
    }
    if menu=="location",let id=locations.firstIndex(of:label) {
        var next=chosenPlaces
        if let old=next.firstIndex(of:id) {next.swapAt(cityIndex,old)} else {next[cityIndex]=id}
        if weatherEnabled {commitWeather(next,true)} else {chosenPlaces=next}
        return
    }
    if menu=="dockItem" {dockAction(label);return}
    if menu=="path" {navigate(label);return}
    if menu=="groupBy" {fileGroup=label;scroll=0;overlay="options";return}
    if menu=="share" {
        if label=="Email…" {shareFile(chosenKeys.count>1 ? "":selectedItem,itemTitle(selectedItem));return}
        if label=="AirDrop" {openWidget(.airdrop,menuX)}
        else {pasteboard=label=="Copy Name" ? itemTitle(selectedItem):String(selectedItem.split(separator:":").last ?? "");message="Copied."}
        return
    }
    if menu=="sort" {fileSort=label;scroll=0;return}
    if menu=="Edit" && isText(page) {stickies[page]?.typing=nil;editor.edit(label);return}
    if menu=="View" && isEditor(page) {editor.edit(label);return}
    let destination=menu=="item" ? contextFolder:page.isEmpty ? "Desktop":targetFolder
    if label=="New Folder" {newFolder(destination);return}
    if label=="New Document" {editDocument(in:destination);return}
    if menu=="item" && label != "New Finder Window" {fileAction(label,chosenItem);return}
    if menu=="collections" {clearInput();group=label=="All Collections" ? "":label;return}
    if label.hasPrefix("About ") { openPage("about"); return }
    if label.hasPrefix("Log Out ") { select(exitItem); return }
    switch label {
    case "Settings…":
        // The page that has to do with the app in front.
        switch appID(page) {
        case "","files":settingsPage("dock")
        case "terminal":openTerminalProfiles()
        case "textedit","stickies":settingsPage("keyboard")
        case "recorder":settingsPage("privacy")
        case "player":settingsPage("sound")
        case "pictures":settingsPage("wallpaper")
        case "imagecapture","preview":settingsPage("storage")
        case "iconpreview":settingsPage("appearance")
        default:openPage("settings")
        }
    case "System Settings…":openPage("settings")
    case "Lock Screen":lockScreen()
    case "Sleep":sleepNow()
    case "Restart…":askToLeave(.restart)
    case "Shut Down…":askToLeave(.shutdown)
    case "Ask Nautica AI…":openPage("assistant")
    case "Check Desktop…":checkDesktop()
    case "Change Wallpaper…":settingsPage("wallpaper")
    case "Desktop & Dock Settings…":settingsPage("dock")
    case "New Tab":newTab(folder)
    case "Close Tab":closeTab()
    case "Show View Options":popup("options")
    case "Customize Toolbar…":if compactFrames {customizeTitles(finderID)} else {popup("toolbar")}
    case "Get Info":inspect(chosenItem)
    case "Add to Sidebar":addToSidebar()
    case "Open","Quick Look","Rename","Duplicate","Move to Trash":fileAction(label,chosenItem)
    case "Empty Trash…":emptyTrash()
    case "New":editDocument()
    case "Open…":openEditorPanel()
    case "Save":saveEditor()
    case "Save As…":saveEditor(as:true)
    case "New Finder Window":newFinderWindow()
    case "Force Quit…":quitApp(frontID)
    case "Bring All to Front":activateApp(frontID)
    case "Close Window","Close":closePage(page)
    case "Minimize":closePage(page,true)
    case "Zoom":zoom(page)
    case "Light","Dark":dark=label=="Dark"
    case "Show Desktop":showDesktop()
    case "Show All Windows":showOverview("overview")
    case "as Icons":setView(0)
    case "as List":setView(1)
    case "as Columns":setView(2)
    case "as Gallery":setView(3)
    default:
        if menu=="Window",let a=apps.first(where:{$0.name==label}) { select(a) }
        else { navigate(label) }
    }
}
