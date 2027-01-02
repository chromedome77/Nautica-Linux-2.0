import PacificNativeKit
import Glibc

var iconSize=64

func zoom(_ id:String) {
    if let note=stickies[id] {note.fit();return}
    if isFull(id) {toggleFull(id);return}
    if restoreTile(id) {return}
    if expanded.contains(id) { expanded.remove(id) }
    else if id != "" && id != "about" && (id != "math" || calculatorGraph) { expanded.insert(id) }
}
func lights(_ id:String,_ b:Box) {
    let over=DesktopLayout.lightTarget(DesktopLayout.light(b,appID(id),0))
    let hovered=Box(over.x,over.y,3*over.w,over.h).has(pointerX,pointerY)
    for i in 0..<3 {
        let enabled=i==0 || (id != "about" && (id != "math" || i==1 || calculatorGraph))
        let r=DesktopLayout.light(b,appID(id),i)
        button(DesktopLayout.lightTarget(r)){
            if monitorProcess {
                if i==0 {leave()} else {panel_state(i==1 ? 1:0)}
                return
            }
            let all=terminal_modifiers()&2 != 0     // with ⌥ for all windows of the app
            if i==0 {if all {closeAll()} else {closePage(id)}}
            else if i==1 && enabled {if all {minimizeAll()} else {closePage(id,true)}}
            else if enabled {if all {zoom(id)} else {toggleFull(id)}}       // ⌥ only fills the space, as on a Mac
        }
        let mode = !enabled || ((id != page || outsideFront != nil) && !hovered) ? (dark ? "dark":"light")
                     : hovered ? (isTiled(id) ? "restore":"hover"):"on"
        gpu.light(i,mode,r.cx,r.cy,r.w)
        if i==0 && !hovered && editors[id]?.modified==true {gpu.rect(Box(r.cx-2,r.cy-2,4,4),0x6c1617,2)}
    }
}
private func regularFrame(_ id:String)->Box {
    let work=desktopWork,kind=id=="math" ? calculatorKind:appID(id)
    let size=customSize[id] ?? DesktopLayout.window(kind,in:work)
    var b:Box
    let opening = !placed.contains(id)
    if !opening,let old=frames[id] {
        b=id=="player" ? old:DesktopLayout.constrained(Box(old.x,old.y,size.w,size.h),to:work)
    } else {
        // Windows opened on stage get their ordinary positions only when they return.
        let assign = !on("stage") && !showingOverview && stack.contains(id)
        let others=assign ? stack.filter{placed.contains($0) || isTiled($0) || isSticky($0)}.compactMap(windowBox):[]
        let fixed=isTerminal(id) || id=="about" || id=="math" || !assign
        let minimum=fixed ? (size.w,size.h):DesktopLayout.least(kind)
        b=DesktopLayout.opening(size,in:work,among:others,minimum:minimum)
        if assign {
            placed.insert(id)
            if b.w<min(size.w,work.w) || b.h<min(size.h,work.h) {customSize[id]=b}
        }
    }
    if id=="player" {b=playerFrame(b,in:work,opening:opening)}
    frames[id]=b
    return b
}
func drawWindow(_ id:String) {
    if isFinder(id) && id != finderID {asFinder(id){drawWindow(id)};return}
    if isSticky(id) {stickies[id]?.draw();return}
    if id=="preview" {previewFlight()}
    let tiled=isTiled(id)
    let b=tiled ? (windowBox(id) ?? desktopWork):regularFrame(id)
    let radius=tiled ? 0 : compactFrames ? DiminutiveTitleBar.corner:id=="about" ? 20:id=="math" ? Metric.calcRadius:id=="preview" ? PreviewLayout.corner:Metric.windowRadius
    let title=id=="preview" ? PreviewLayout.bar:DesktopLayout.headerHeight(appID(id))
    let resize=id != "about" && (id != "math" || calculatorGraph)
    managedFrame(id,b,radius,title:title,tiled:tiled,edges:resize ? .all:[],stroke:id != "preview" && !isFull(id)) {active in
        if let theme=titleTheme,id != "preview" {
            let body=DiminutiveTitleBar.content(b,tiled:tiled)
            gpu.clipped(body) {
                // Capture the sidebar before painting any part of this window's content.
                if !isFinder(id) && id != "settings" {gpu.rect(body,panel)}
                drawClient(id,clientWindow(id,b),0)
            }
            windowHeader(id).draw(b,theme,id:id,tiled:tiled,active:active)
        } else {
            gpu.clipped(b) {
                drawClient(id,b,radius)
                if id != "preview" && !isFull(id) {gpu.standardMaterial(b,radius,height:title)}
                if id != "preview" && (!isFull(id) || barDrop>0) {lights(id,b)}
            }
            if !tiled && id != "preview" && (dark || on("contrast")) {
                gpu.outline(b,radius,0xffffff,dark ? 0.13:0.5)
                gpu.outline(b.inset(-1),radius+1,colors.ring.rgb,colors.ring.opacity)
            }
        }
    }
}

// The frame owns drag, focus, shadow and hit geometry. Clients supply their content and available edges.
func managedFrame(_ id:String,_ b:Box,_ radius:Int,title:Int,tiled:Bool=false,edges:WindowEdges = .all,
                  stroke:Bool=true,doublePress:(()->Bool)?=nil,content:(Bool)->Void) {
    let active=page==id && outsideFront==nil
    if !tiled {titleShadow(b,radius,active:active)}
    button(b){focusField=""}
    button(b.child(0,0,b.w,compactFrames ? DiminutiveTitleBar.height:title)) {
        if !tiled && doublePress?() != true {drag=(id,pointerX-b.x,pointerY-b.y)}
    }
    if !tiled {hits[hits.count-1].pointer="grab"}
    content(active)
    if active && stroke && !overlayLayers.contains("quick") {activeWindowStroke(b,radius)}
    if !tiled && !edges.isEmpty {grips(id,b,edges)}
    drawSockets(id)
}
private func drawClient(_ id:String,_ b:Box,_ radius:Int) {
    let side=isFinder(id) ? finderWidth:DesktopLayout.sidebar(id)
    if side>0 {
        let color=["files","pictures","report","imagecapture"].contains(appID(id)) ? colors.pane:colors.s_page
        if !compactFrames {gpu.frost(b,radius)}
        let material=Color(dark ? 0x1e2023:0xe7e8ea,0.96)
        if compactFrames {
            if (isFinder(id) || id=="settings"),!sideHidden(id),let tint=sidebarGlass {
                let area=b.child(0,0,side,b.h).intersection(gpu.clip)
                if area.w>0 && area.h>0 {gpu.acrylic(area,0,tint.rgb,tint.opacity,blur:frameAppearance.blur)}
            } else {gpu.rect(b,dark ? 0x2b2c30:0xe8e9ed)}
        } else {gpu.paint(b,isFinder(id) ? colors.f_side:id=="report" ? material:colors.side,radius)}
        if id != "pictures" {
            gpu.paint(Box(b.x+side,b.y,b.w-side,b.h),color,radius)
            gpu.paint(Box(b.x+side,b.y,12,b.h),color)
            gpu.paint(Box(b.x+side-1,b.y,1,b.h),isFinder(id) ? colors.f_edge:colors.line)
        }
        if isFinder(id) { finder(b) }
        else if id=="settings" { preferences(b) }
        else if id=="report" { systemReport(b) }
        else if id=="pictures" { pictures(b) }
        else if id=="imagecapture" { cameraWindow(b) }
    } else {
        if id=="about" {about(b)} else if id != "preview" {gpu.rect(b,id=="math" ? colors.wide.rgb:panel,radius)}
        if id=="weather" {weatherWindow(b)}
        if id=="preview" {previewWindow(b)}
        if id=="player" {playerWindow(b)}
        if id=="recorder" {recorderWindow(b)}
        if id=="care" {careWindow(b)}
        if id=="uifix" {uiFix.draw(b)}
        if isTerminal(id) {terminalWindow(id,b)}
        if id=="activity" {activityWindow(b)}
        if id=="networkanalysis" {analysisWindow(b)}
        if id=="github" {gitWindow(b)}
        if id=="aifigure" {currentFigure?.draw(b)}
        if id=="aibrief" {reportWindow(b)}
        if id==HydraReader.id {HydraReader.draw(b)}
        if id=="assistant" {assistantWindow(b)}
        if id=="iconpreview" {iconPreview(b)}
        if id=="widgets" {widgetGallery(b)}
        if id=="math" {calculatorWindow(b)}
        editors[id]?.draw(b)
    }
}
func searchBox(_ b:Box,_ field:String,_ hint:String="Search") {
    let active=field==focusField && drawing==page && overlay.isEmpty
    let settings=field=="panes"
    let edge=settings ? colors.keyline:field=="files" ? colors.f_rule:colors.s_line
    let fill=settings ? colors.field:field=="files" ? colors.f_search:colors.s_search
    gpu.paint(b,fill,6)
    gpu.outline(b,6,active && !resultFocus ? tint:edge.rgb)
    let typing=active && !resultFocus
    if typing {gpu.outline(b.inset(-1),7,tint,0.35)}
    textAreas.append((b.intersection(gpu.clip),drawing,field))
    symbol("search",b.x+17,b.cy,16,settings && active ? tint:muted)
    let populated=(active || ((settings || field=="networkanalysis") && focusField==field)) && !query.isEmpty
    if settings && !active && !populated {
        let key=b.child(b.w-36,5,30,19)
        gpu.paint(key,colors.fill,5)
        gpu.text("⌘F",key.cx,key.cy,11,muted,center:true,face:.medium)
    }
    let closable=active && ((settings || field=="accessFilter" || field=="networkanalysis" || field=="widgets") && populated || compactFrames && ["terminalFind","files","activity"].contains(field))
    let room=max(0,b.w-(closable ? 59:36))
    let text=populated ? gpu.fittedEnd(query,room,13):hint
    gpu.text(text,b.x+31,b.cy,13,populated ? ink:settings ? muted:0x88888b,limit:room)
    if typing {
        let x=b.x+31+min(room,query.isEmpty ? 0:gpu.measure(text,13))
        gpu.rect(Box(x,b.cy-8,1,16),tint)
    }
    button(b){
        if focusField==field {resultFocus=false}
        else if settings {findSettings()}
        else {focusField=field;query="";scroll=0}
    }
    if closable {
        let clear=b.child(b.w-25,(b.h-22)/2,22,22)
        gpu.rect(clear.inset(4),muted,7)
        symbol("close",clear.cx,clear.cy,10,colors.s_page.rgb)
        button(clear){
            if settings {endSettingsSearch();return}
            if field=="activity" {_=activityKey(0xff1b)}
            clearInput()
        }
    }
}
func navigate(_ name:String) {
    tabs.visit(name);openPage(finderID)
}
let homeFolders=[("Applications","folder"),("Desktop","desktop"),("Documents","documents"),("Downloads","downloads"),("Music","music"),("Pictures","pictures-folder"),("Videos","videos")]
func finder(_ r:Box) {
    let layout=FinderLayout(r,sidebar:finderWidth,path:!on("hidePathBar"),status:!on("hideStatusBar"))
    let content=Box(r.x+finderWidth,r.y,r.w-finderWidth,r.h)
    let y=r.y
    let active=folder=="home" ? user:NativeVolume.name(folder)
    gpu.clipped(r.child(0,52,finderWidth,r.h-52)){finderSide(r,active)}
    let left=content.x
    divider(Box(left,y+52,1,r.h-56)){x in finderWidth=max(148,min(258,x-r.x))}
    if !compactFrames {
        if toolbar.items != FolderToolbar.standard {customTools(content.child(0,0,content.w,56),active)}
        else {
            for (i,icon) in ["back","forward"].enumerated() {
                let px=left+34+i*35
                let allowed=i==0 ? !tabs.current.backward.isEmpty:!tabs.current.forward.isEmpty
                symbol(icon,px,y+28,17,allowed ? ink:0x606064)
                windowTool(Box(px-16,y+10,32,36),"tool."+icon,i==0 ? "Back":"Forward",enabled:allowed){
                    folderStep(i==0 ? -1:1)
                }
            }
            gpu.text(active,left+98,y+28,15,colors.f_title.rgb,limit:max(70,content.w-543),face:.bold)
            let right=r.x+r.w
            for (i,s) in ["grid","list","columns","gallery","arrange","share","tag","ellipsis"].enumerated() {
                let px=right-[517,477,437,397,345,280,245,210][i]
                if px<left+180 {continue}
                symbol(i==7 ? "more-circle":s,px,y+28,19,i==finderView.rawValue ? tint:(i==5 || i==6) && fileSelection.isEmpty ? (dark ? 0x505052:0xb4b4b8):colors.f_tool.rgb)
                if i<3 {gpu.paint(Box(px+20,y+19,1,17),colors.f_rule)}
                if i==4 || i==7 {symbol("down",px+19,y+28,13,colors.f_tool.rgb)}
                if i<4 {TitleTool.viewMode(i).register(Box(px-17,y+11,34,34));continue}
                let name=["Arrange","Share","Edit Tags","More"][i-4]
                let key="tool."+s
                if i==4 {windowTool(Box(px-17,y+11,46,34),key,name){popup("sort",px-18,y+45)}}
                if i==5 || i==6 {
                    let area=Box(px-17,y+11,34,34)
                    windowTool(area,key,name,enabled:!fileSelection.isEmpty){runTool(name,area)}
                }
                if i==7 {windowTool(Box(px-17,y+11,46,34),key,name){contextFolder=folder;popup("item",px-18,y+45)}}
            }
            let search=layout.search
            searchBox(Box(search.x,search.y+6,search.w,28),"files")
        }
    }
    var items=finderItems()
    listDepth.removeAll(keepingCapacity:true)
    if finderView == .list && !expandedFolders.isEmpty {
        var nested=[(String,String)]()
        func append(_ children:[(String,String)],_ depth:Int) {
            for item in children where nested.count<2500 {
                listDepth[item.0]=depth
                nested.append(item)
                if expandedFolders.contains(item.0) && depth<10 {
                    let dir=item.0.hasPrefix("group:") ? String(item.0.dropFirst(6)):item.0
                    append(finderContents(dir),depth+1)
                }
            }
        }
        append(items,0)
        items=nested
    }
    shownKeys=items.map{$0.0}
    let tabHeight=tabs.tabs.count>1 ? 28:0
    if tabHeight>0 {tabBar(content.child(0,56,content.w,28))}
    let pw=showPreview && (finderView == .icons || finderView == .list) ? layout.inspector(inspectorWidth):0
    let view=FinderLayout(r.child(0,tabHeight,r.w-pw,r.h-tabHeight),sidebar:finderWidth,path:layout.pathBar != nil,status:layout.statusBar != nil,lastColumn:lastColumnWidth)
    button(view.body){
        if focusField=="files" && !query.isEmpty {resultFocus=true} else {focusField=""}
        startMarquee(finder:true)
    }
    finderBody=view.body
    if on("background"){gpu.rect(view.body,tint,0,0.08)}
    gpu.clipped(view.body) {
        if finderView == .list || finderView == .columns {tableView(view,items)}
        else {iconView(view,items)}
    }
    if pw>0 {
        let detail=Box(view.body.right,view.body.y,pw,view.body.h)
        gpu.rect(Box(detail.x,detail.y,1,detail.h),stroke)
        divider(Box(detail.x,detail.y,1,detail.h)){x in inspectorWidth=max(160,min(360,r.right-x))}
        gpu.clipped(detail) {
            guard let item=items.first(where:{$0.0==selectedItem}) else {
                gpu.text("Select an item",detail.cx,detail.cy,13,muted,center:true)
                return
            }
            let key=item.0
            let top=min(170,max(36,detail.h-157))
            fileIcon(key,detail.cx,detail.y+top/2+5,min(top-10,148,pw-20))
            let base=detail.y+top
            gpu.text(gpu.fitted(itemTitle(key),pw-16,14,face:.semibold),detail.cx,base+17,14,ink,true,center:true)
            gpu.text(gpu.fitted(fileKind(item),pw-16,13),detail.cx,base+41,13,muted,center:true)
            if let info=itemInfo[key] {gpu.text(info.size,detail.cx,base+68,12,muted,center:true)}
            action(Box(detail.cx-56,base+90,112,27),"Get Info"){inspect(key)}
            if canPreview(key) {action(Box(detail.cx-56,base+126,112,27),"Quick Look"){quickLook(key)}}
        }
    }
    if maxScroll>0 {
        let track=view.body
        let h=max(26,track.h/(maxScroll+1))
        let top=track.y+(track.h-h)*min(scroll,maxScroll)/maxScroll
        gpu.rect(Box(track.right-9,top,6,h),muted,3,0.62)
        button(Box(track.right-11,track.y,11,track.h)){
            slide={_ in scroll=max(0,min(maxScroll,(pointerY-track.y-h/2)*maxScroll/max(1,track.h-h)))}
            slide?(pointerX)
        }
    }
    if let path=layout.pathBar {
        gpu.paint(Box(path.x,path.y-1,path.w,1),colors.f_rule)
        pathBar(path)
    }
    guard let status=layout.statusBar else {return}
    gpu.paint(status.child(0,0,status.w,1),colors.f_rule)
    if focusField=="files" && !query.isEmpty {action(status.child(9,2,76,24),"Save…"){saveFinderSearch()}}
    let chosen=page.isEmpty ? 0:items.filter{fileSelection.contains($0.0)}.count
    gpu.text((chosen>0 ? "\(chosen) of \(items.count) selected":"\(items.count) "+(items.count==1 ? "item":"items"))+(unshown[folder].map{", \($0) not shown"} ?? "")+", "+(prefs["free"] ?? "")+" GB available",content.cx,status.cy+1,11,muted,center:true)
    if finderView != .icons {return}
    let rail=layout.sizeSlider
    gpu.rect(Box(rail.x+2,rail.cy-1,92,3),colors.track.rgb,2)
    gpu.rect(Box(rail.x+(iconSize-32)-7,rail.cy-7,14,14),0xffffff,7)
    slider(rail){position in iconSize=min(124,position+32);scroll=0}
}
