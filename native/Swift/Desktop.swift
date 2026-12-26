import PacificNativeKit
import Glibc

var desktopAreas=[(Box,String)]()
func desktopIcons() {
    if prefs["desktop_icons"]=="0" { return }
    let size=max(32,min(128,Int(prefs["desktop_icon_size"] ?? "") ?? 64))
    let cell=max(104,size+40), pitch=size+52
    let perColumn=max(1,(height-Metric.barHeight-110)/pitch)
    let items=desktopItems()
    desktopRows=items.map{$0.0};desktopPerColumn=perColumn
    for (n,(key,icon)) in items.enumerated() {
        let name=itemTitle(key)
        let x=width-14-cell/2-cell*(n/perColumn), y=Metric.barHeight+16+size/2+pitch*(n%perColumn)
        if x<48 { break }
        let b=Box(x-cell/2+8,y-size/2-4,cell-16,pitch)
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
func dock() {
    let gap=Metric.dockGap, pad=Metric.dockPad, floor=Metric.dockFloor
    // A pinned app from outside waits until the host has named it.
    let pins=dockPins(pins.filter{id in !isException(id) || apps.contains{$0.id==id}})
    var seen=Set(pins)
    let activeIDs=(stack+stashed).map(appID)+lingering+runningOutside
    let running=activeIDs.filter{seen.insert($0).inserted && $0 != movedIcon}
    let ids=pins+running+["divider","downloads"]+stashed.filter(isMinimized).map{"min:"+$0}+["trash"]
    let size=min(dockSize,max(24,(width-60)/(ids.count-1)-gap))
    let plate=size+2*pad+5
    dockHeight=plate
    let rest=Double((size+gap)*(ids.count-1)+10)
    let start=(Double(width)-rest)/2
    let now=frame_time()
    let near=(dockBox.has(pointerX,pointerY) || (pointerY>=height-3 && pointerY<height && abs(pointerX-width/2)<Int(rest/2))) && overlay.isEmpty && pending==nil
    let visibility:Double = !hidesDock || near || overlay=="downloads" || overlay=="dockItem" ? 1:0
    let target:Double=near && magnify && movedIcon==nil && !on("reduceMotion") && !on("lowPower") ? 1:0
    let dt=lastFrame==0 ? 0.016 : min(0.033,now-lastFrame)
    lastFrame=now
    scaleUp=scaleUp<target ? min(target,scaleUp+dt*7):max(target,scaleUp-dt*6)
    dockShown=dockShown<visibility ? min(visibility,dockShown+dt*5):max(visibility,dockShown-dt*4)
    showDock=dockShown>0
    if scaleUp != target || dockShown != visibility { dirty() }
    let bottom=height-floor+Int(pow(1-dockShown,3)*Double(plate+floor+4))
    let base=bottom-pad-5
    let at=min(start+rest,max(start,Double(pointerX)))
    var edge=start, left=at
    var sizes=[Double]()
    for id in ids {
        let cell:Double=id=="divider" ? 10:Double(size)
        let away=min(1,abs(edge+cell/2-at)/(Metric.dockReach*Double(size+gap)))
        let wave=pow(cos(away*Double.pi/2),2)
        let w=cell*(id=="divider" ? 1:1+(Metric.dockGrow-1)*wave*scaleUp)
        left-=max(0,min(1,(at-edge)/(cell+Double(gap))))*(w+Double(gap))
        sizes.append(w)
        edge+=cell+Double(gap)
    }
    let total=Int(sizes.reduce(0,+).rounded())+gap*(ids.count-1)
    let b=Box(Int(left.rounded())-pad,bottom-plate,total+2*pad,plate)
    let grow=Int(Double(size)*(Metric.dockGrow-1)*scaleUp)
    dockBox=Box(b.x,b.y-grow,b.w,b.h+grow+floor)
    guard showDock else { return }
    let radius=Int((Double(size)*0.42).rounded())
    for n in 0..<8 {gpu.rect(b.inset(-n).offset(0,3),0,radius+n,0.022)}
    gpu.frost(b,radius)
    gpu.rect(b,dark ? 0x191923:0xf7f7ff,radius,dark ? 0.42:0.34)
    gpu.outline(b,radius,0xffffff,0.26)
    var x=left
    for (n,id) in ids.enumerated() {
        let dim=Int(sizes[n].rounded()), cx=Int((x+sizes[n]/2).rounded())
        x+=sizes[n]+Double(gap)
        if id=="divider" { gpu.rect(Box(cx,b.y+12,1,b.h-24),0xffffff,0,0.32); continue }
        if id==movedIcon {continue}
        var hopping=false
        let window=minimizedWindow(id)
        let target = id=="launcher" ? launcher:app(window.map(appID) ?? id)
        let special=id=="downloads" || id=="trash"
        let name=special ? (id=="downloads" ? "Downloads":"Trash"):window.map(windowTitle) ?? target.name
        let hit=Box(cx-dim/2-4,base-dim-9,dim+8,dim+23)
        dockItems.append((hit,id))
        if special {dropPlace(hit,name,9,window:"dock")}
        let isOver=button(hit){
            if id=="downloads" {refreshNativeFiles();popup("downloads",cx,b.y)}
            else if special { navigate(name) }
            else if let window=window {openPage(window)}
            else {dockPress(id) {if !activeIDs.contains(id) && id != "launcher" {startBounce(id)};bringForward(target)}}
        }
        if id=="downloads" && overlay=="downloads" {
            menuX=cx;menuY=b.y
            let glyph=Box(cx-dim/2,base-dim,dim,dim).inset(2)
            gpu.outline(glyph,7,barInk,0.85)
            symbol("down",cx,glyph.cy,dim*2/3,barInk)
        } else if id=="downloads" {itemIcon("Downloads",id,cx,base-dim/2,dim)}
        else if id=="trash" {trashIcon(cx,base-dim/2,dim)}
        else if let window=window {
            gpu.drawMinimized(window,Box(cx-dim/2,base-dim,dim,dim))
            gpu.icon(target.icon,cx+dim/3,base-dim/5,max(12,dim*2/5))
        } else {
            let up=bounceHeight(id,dim,open:activeIDs.contains(id))
            gpu.icon(target.icon,cx,base-dim/2-up,dim)
            hopping=up>0
        }
        if !on("noIndicators") && activeIDs.contains(id) { gpu.rect(Box(cx-2,bottom-8,4,4),0xffffff,2,0.92) }
        if isOver && near && overlay != "downloads" && movedIcon==nil && !hopping {
            let w=gpu.measure(name,13)+24
            let hint=Box(cx-w/2,base-dim-39,w,27)
            card(hint,7,tile,stroke)
            gpu.text(name,hint.cx,hint.cy,13,ink,center:true)
        }
    }
    drawMovedIcon(size)
}
// One physical pixel along the outside of Pacific's glass panels.
func rim(_ b:Box,_ radius:Int) { gpu.outline(b,radius,dark ? 0xffffff:0x15151e,dark ? 0.26:0.18) }

func timeLabel()->String {
    var date=[String]()
    if prefs["clock_day"] != "0" { date.append("%a") }
    if prefs["clock_date"] != "0" { date.append(on("dayFirst") ? "%-d %b":"%b %-d") }
    let fullDay=prefs["clock_24h"]=="1"
    var fmt=fullDay ? "%H:%M":"%-I:%M"
    if prefs["clock_seconds"]=="1" { fmt+=":%S" }
    if !fullDay && prefs["clock_ampm"] != "0" { fmt+=" %p" }
    if !date.isEmpty { fmt=date.joined(separator:" ")+"  "+fmt }
    return String(cString:clock_text(fmt))
}
/// The menus of what is in front.
var menuTitles:[String] {
    let front = outsideFront != nil ? outsideFront!.name:frontID=="files" ? "Finder" : app(frontID).name
    let ownView=isEditor(page) || ["activity","imagecapture","iconpreview","math"].contains(page)
    return outsideFront != nil ? [front,"Window","Help"]:windowless ? [front,barApp=="terminal" ? "Shell":"File","Window","Help"]:isSticky(page) ? [front,"File","Edit","Font","Color","Window","Help"]:page=="preview" ? [front,"File","Edit","View","Photo","Window","Help"]:isTerminal(page) ? [front,"Shell","Edit","View","Window","Help"]:front=="Finder" ? ["Finder","File","Edit","View","Go","Window","Help"]:isEditor(page) ? [front,"File","Edit","Format","View","Window","Help"]:ownView ? [front,"File","Edit","View","Window","Help"]:[front,"File","Edit","Window","Help"]
}
func topBar() {
    let bar=Box(0,0,width,Metric.barHeight)
    if barBackground || fullPage != nil {
        gpu.frost(bar,0)
        gpu.rect(bar,gpu.lightTop ? 0xffffff:0,0,0.15)
        gpu.rect(Box(0,bar.h-1,width,1),0,0,0.12)
    }
    let logo=Box(Metric.barInset,0,39,bar.h)
    button(logo){ popup("system") }
    if overlay=="system" { gpu.rect(logo,barInk,5,gpu.lightTop ? 0.1:0.2) }
    drawLogo(27,15,barInk)
    let labels=menuTitles
    var x=logo.right
    for (i,label) in labels.enumerated() {
        let font:Typeface=i==0 ? .bold:.medium
        let w=gpu.measure(label,13,face:font)+22
        if x+w>width-140 { break }
        let b=Box(x,0,w,30)
        button(b){ popup(i==0 ? "front":label,b.x) }
        if overlay==(i==0 ? "front":label) { gpu.rect(b,barInk,5,0.14) }
        gpu.text(label,x+11,15,13,barInk,face:font)
        x+=w
    }
    let now=timeLabel(), tw=gpu.measure(now,13,face:.medium)
    var right=width-tw-18
    if overlay=="date" {gpu.rect(Box(right-8,0,tw+17,30),barInk,5,0.1)}
    gpu.text(now,right,15,13,barInk,face:.medium)
    dateArea=Box(right-7,0,tw+20,30)
    button(dateArea){popup("date",width-326);noticeOffset=0}
    right-=8
    if !audioListeners.isEmpty {
        right-=20
        let dot=Box(right,0,20,30)
        gpu.rect(dot.child(5,10,10,10),0xff9022,5)
        gpu.outline(dot.child(5,10,10,10),5,0x562300,0.4)
        button(dot){showModules=false;popup("controls",width-330)}
    }
    let icons=["Control Center":"controls","Search":"search","Network":"wifi","Sound":"speaker",
               "Bluetooth":"bluetooth","Focus":"moon","Screenshot":"camera"]
    let extra=(optionalModules+utilityModules).filter{visibleModules.contains($0) && offered($0)}.map{$0.rawValue}
    for title in (extra+barOrder+["Control Center"]).reversed() {
        if extra.contains(title) {
            let span=title=="Battery" ? 80:title=="Weather" ? weatherBarWidth:35
            if right-span>=x && utilityBar(title,Box(right-span,0,span,30)) {right-=span}
            continue
        }
        guard let span=Metric.statusWidths[title],let glyph=icons[title] else {continue}
        if hidden.contains(title) || right-span<x || (title=="Focus" && prefs["do_not_disturb"] != "1") { continue }
        let b=Box(right-span,0,span,30)
        right-=span
        button(b){
            switch title {
            case "Search":popup("spotlight")
            case "Control Center":showModules=false;popup("controls",width-330)
            case "Network":openWidget(.wifi,b.x)
            case "Bluetooth":openWidget(.bluetooth,b.x)
            case "Focus":openWidget(.focus,b.x)
            case "Sound":openWidget(.sound,b.x)
            case "Screenshot":openCaptureBar()
            default: settingsPage(["Network":"wifi","Sound":"sound","Bluetooth":"bluetooth","Focus":"notifications","Screenshot":"screenshots"][title] ?? "menubar")
            }
        }
        let opens=["Network":Widget.wifi,"Sound":.sound,"Bluetooth":.bluetooth,"Focus":.focus][title]
        if overlay=="controls" ? title=="Control Center":overlay=="widget" && opens==activeWidget {gpu.rect(Box(b.x-4,0,b.w+8,b.h),barInk,5,gpu.lightTop ? 0.1:0.2)}
        symbol(title=="Network" ? wifiBarSymbol:"bar-"+glyph,b.cx,15,18,barInk)
    }
    extensionBar(from:x,to:right)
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
        button(hit){select(a)}
        launcherAreas.append((hit,a.id))
        if i==cursor { gpu.rect(hit,0xffffff,13,0.16) }
        gpu.icon(a.icon,x,y,80)
        let label=trim(a.name,17)
        gpu.text(label,x,y+57,13,0x18181d,center:true,alpha:0.50)
        gpu.text(label,x,y+56,13,0xffffff,center:true)
    }
}
func spotlight() {
    let results=query.isEmpty ? []:Array(matches.prefix(8))
    let w=min(640,width-60)
    let b=Box((width-w)/2,height/5,w,54+results.count*Metric.resultHeight+(results.isEmpty ? 0:8))
    shadow(b,14)
    gpu.frost(b,14); gpu.rect(b,dark ? 0x17171c:0xfafafb,14,0.92); rim(b,14)
    button(b){}
    textAreas.append((b.child(0,0,b.w,52),"","spotlight"))
    symbol("search",b.x+21,b.y+26,17)
    gpu.text(query.isEmpty ? "Search or ask a question":gpu.fittedEnd(query,b.w-56,21),b.x+34,b.y+26,21,query.isEmpty ? muted:ink)
    for (i,a) in results.enumerated() {
        let row=Box(b.x+9,b.y+53+i*Metric.resultHeight,b.w-18,Metric.resultHeight)
        let selected=max(0,cursor)==i
        let over=button(row){select(a)}
        if selected || over { gpu.rect(row,selected ? tint:hover,6) }
        gpu.icon(a.icon,row.x+23,row.cy,28)
        gpu.text(gpu.fitted(a.name,row.w-156,13),row.x+48,row.cy,13,selected ? 0xffffff:ink)
        gpu.text(a.id.hasPrefix("ask:") ? "AI":a.id.hasPrefix("settings:") ? "Setting":a.id.hasPrefix("match:snapshot:") ? "Hybrid copy":a.id.hasPrefix("match:") ? "Document":a.id.hasPrefix("answer:") ? "Calculator":isException(a.id) ? outsideKind(a.id):"Application",row.x+row.w-92,row.cy,13,selected ? 0xffffff:muted)
    }
}
func drawOverlay() {
    let current=overlay
    hits.removeAll(keepingCapacity:true)
    button(full){ if !showingOverview {clearInput()}; overlay="" }
    switch current {
    case "writingTools":drawMenu(current,writingItems());return
    case "assistantModel":drawMenu(current,modelItems());return
    case "aiSetup":drawAISetup();return
    case "writing":writingReview();return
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
    case "downloads":downloadsPanel();return
    case "options":folderOptions();return
    case "server":serverPanel();return
    case "info":fileInfo();return
    case "clipboard":clipboardPanel();return
    case "extensionAsk":extensionQuestion();return
    case "extensionMenu":extensionMenu();return
    case "extensionChoice":extensionChoices();return
    default:break
    }
    if current=="widget" {menuWidget();return}
    if current=="quick" {quickView();return}
    if current=="spotlight" { spotlight(); return }
    if current=="date" || current=="controls" { controlPanel(current); return }
    if calculatorOverlay(current) || captureOverlay(current) || cameraOverlay(current) || previewOverlay(current) || iconOverlay(current) || activityOverlay(current) || windowMenu(current) {return}
    if current=="alertSounds" {alertSoundMenu();return}
    if let items=stickyMenu(current) {drawMenu(current,items);return}
    if let items=wifiRowMenu() {drawMenu(current,items,minimum:190);return}
    if let items=windowlessMenu(current) {drawMenu(current,items,minimum:200);return}
    var rows:[String]
    switch current {
    case "system": rows=["About This Computer","-","System Settings…","App Store…","-","Recent Items","-","Ask Nautica AI…","Force Quit…","-","Sleep","Restart…","Shut Down…","-","Lock Screen","Log Out "+user+"…"]
    case "Edit" where page=="assistant":drawMenu(current,assistantMenu());return
    case "File" where page=="assistant":drawMenu(current,assistantFileMenu());return
    case "Edit" where page=="recorder":drawMenu(current,recorderEditMenu());return
    case "File" where page=="recorder":drawMenu(current,recorderFileMenu());return
    case "File" where !isEditor(page) && frontID != "files":rows=["Close"]
    case "File": rows=isEditor(page) ? ["New","Open…","-","Close","Save","Save As…"]:["New Finder Window","New Folder","New Tab","New Document","-","Open","Get Info","Rename","Duplicate","Quick Look","-","Add to Sidebar","-","Move to Trash","Empty Trash…","-","Close Tab","Close Window"]
    case "item":drawMenu(current,fileMenu(chosenItem,contextFolder),minimum:chosenItem.isEmpty ? 201:204);return
    case "sidebarRow":drawMenu(current,sidebarRowMenu(),minimum:180);return
    case "sidebarAdd":drawMenu(current,sidebarAddMenu(),minimum:180);return
    case "dockItem":drawMenu(current,dockEntries(),minimum:120);return
    case "dockBar":drawMenu(current,dockBarMenu(),minimum:120);return
    case "sort":rows=sortFields
    case "groupBy":rows=["None","Kind","Application","Tags"]
    case "share":rows=["Copy Name","Copy Path","AirDrop"]
    case "tags":tagPanel();return
    case "viewMode":rows=["as Icons","as List","as Columns","as Gallery"]
    case "tools":rows=["Customize Toolbar…","Show View Options"]
    case "path":rows=ancestors()
    case "location":rows=locations
    case "recent":rows=recentKeys.prefix(10).map{itemTitle($0)}
    case "Shell":drawMenu(current,shellMenu());return
    case "Edit" where isTerminal(page):drawMenu(current,terminalMenu());return
    case "View" where isTerminal(page):drawMenu(current,terminalViewMenu());return
    case "Edit" where (isFinder(page) || page.isEmpty) && !searchTyping:drawMenu(current,finderEditMenu()+[clipboardItem,.divider,symbolsItem]);return
    case "Edit","contextEdit":rows=editRows
    case "View": rows=isEditor(page) ? ["Larger","Smaller","Actual Size"]:!page.isEmpty && app(page).name != "Finder" ? ["Light","Dark","-","Show Desktop"]:["as Icons","as List","as Columns","as Gallery","-","Show View Options",showPreview ? "Hide Preview":"Show Preview","Customize Toolbar…","-","Light","Dark","-","Show Desktop"]
    case "Go": rows=["Documents","Desktop","Downloads","Home","Pictures","Applications","Utilities","Non-Native Apps","-","Go to Folder…","Connect to Server…","-","Linux Desktop…"]
    case "Window": rows=["Minimize","Zoom","Show All Windows","-","Bring All to Front"]+(menuWindows().isEmpty ? []:["-"])+menuWindows().map(windowTitle)
    case "Format":drawMenu(current,editor.formatItems(),minimum:190);return
    case "editorOptions":drawMenu(current,editor.modeItems(),minimum:160);return
    case "Help": rows=["Ask Nautica AI…","Check Desktop…","-","About This Computer","System Settings…"]
    case "desktop":drawMenu(current,desktopMenu(),minimum:206);return
    case "collections":rows=["All Collections"]+artwork.reduce(into:[String]()){if !$0.contains($1.group){$0.append($1.group)}}
    default: rows=[]
    }
    var entries=commandMenu(current,rows)
    if (current=="Edit" || current=="contextEdit") && isEditor(page) {
        entries += [.divider,MenuItem("Writing Tools",children:writingItems())]
    }
    if current=="Edit" || current=="contextEdit" {entries += [clipboardItem,.divider,symbolsItem]}
    if current=="View" && !page.isEmpty || current=="Window" && !["View"].contains(where:menuTitles.contains) {entries += [.divider,fullScreenItem()]}
    drawMenu(current,entries)
}
func activateMenu(_ menu:String,_ label:String) {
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
    if menu=="collections" { group=label=="All Collections" ? "":label; scroll=0; return }
    if label.hasPrefix("About ") { openPage("about"); return }
    if label.hasPrefix("Log Out ") { select(exitItem); return }
    switch label {
    case "Settings…":
        // The page that has to do with the app in front.
        switch appID(page) {
        case "","files":settingsPage("dock")
        case "textedit","stickies","terminal":settingsPage("keyboard")
        case "recorder":settingsPage("privacy")
        case "player":settingsPage("sound")
        case "pictures":settingsPage("wallpaper")
        case "imagecapture","preview":settingsPage("storage")
        case "iconpreview":settingsPage("appearance")
        default:openPage("settings")
        }
    case "Utilities" where menu=="Go":navigate(utilityFolder)
    case "Non-Native Apps" where menu=="Go":navigate(outsideFolder)
    case "System Settings…":openPage("settings")
    case "Lock Screen":lockScreen()
    case "Ask Nautica AI…":openPage("assistant")
    case "Check Desktop…":checkDesktop()
    case "Change Wallpaper…":settingsPage("wallpaper")
    case "Desktop & Dock Settings…":settingsPage("dock")
    case "New Tab":newTab(folder)
    case "Close Tab":closeTab()
    case "Connect to Server…":serverDialog()
    case "Go to Folder…":folderPrompt()
    case "Show View Options":popup("options")
    case "Customize Toolbar…":popup("toolbar")
    case "Show Preview","Hide Preview":showPreview.toggle();openPage(finderID)
    case "Get Info":inspect(chosenItem)
    case "Add to Sidebar":addToSidebar()
    case "Open","Quick Look","Rename","Duplicate","Move to Trash":fileAction(label,chosenItem)
    case "Empty Trash…":emptyTrash()
    case "New":editDocument()
    case "Open…":openEditorPanel()
    case "Save":saveEditor()
    case "Save As…":saveEditor(as:true)
    case "New Finder Window":newFinderWindow()
    case "Home":navigate("home")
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
    case "Linux Desktop…":openGnome()
    default:
        if menu=="Window",let a=apps.first(where:{$0.name==label}) { select(a) }
        else { navigate(label) }
    }
}
