import PacificNativeKit

var settingsSearch:SettingsSearch {settingsCatalog.search}
func refreshModuleSearch() {lastQuery=""}
private var secondaryInk:Int {sidebarDetailInk ?? muted}
var revealedPane=""
private var sidebarScroll=0,sidebarLimit=0,sidebarHeight=0
private var resultScroll=0,resultIndex=0,resultHeight=0
private var lastQuery="",paneHits=[SettingsSearch.Match]()

func findSettings() {
    if sideHidden("settings") {toggleSide("settings")}
    leaveTitleControls()
    focusField="panes";query=""
    dirty()
}

func endSettingsSearch() {
    focusField="";query=""
    dirty()
}

private var searchingPanes:Bool {focusField=="panes" && query.contains{!$0.isWhitespace}}

private func updateResults() {
    guard lastQuery != query else {return}
    lastQuery=query;paneHits=settingsSearch.matches(query)
    resultIndex=0;resultScroll=0
}

private func showResult(_ match:SettingsSearch.Match) {
    let fonts=match.row[0]=="appearance" && SettingsSearch.fontTopics.contains(match.detail)
    settingsPage(fonts ? "systemfont":match.row[0])
}

func settingsSearchKey(_ key:Int32)->Bool {
    guard page=="settings",focusField=="panes",overlay.isEmpty,pending==nil else {return false}
    switch key {
    case 0xff1b:endSettingsSearch()
    case 0xff0d,0xff52,0xff54,0xff09,0xfe20:
        updateResults()
        guard !paneHits.isEmpty else {return true}
        if key==0xff0d {showResult(paneHits[resultIndex]);return true}
        let back=key==0xff52 || key==0xfe20 || (key==0xff09 && shift_pressed() != 0)
        resultIndex=min(paneHits.count-1,max(0,resultIndex+(back ? -1:1)))
        resultHeight=0
        dirty()
    case 0xff51,0xff53:break
    default:return false
    }
    return true
}

func scrollSettingsSidebar(_ frame:Box,_ delta:Int)->Bool {
    let layout=SettingsLayout(frame,compact:compactFrames)
    guard !sideHidden("settings"),layout.list.has(pointerX,pointerY) else {return false}
    if searchingPanes {
        resultScroll=min(layout.results.overflow(paneHits.count),max(0,resultScroll+delta))
    } else {sidebarScroll=min(sidebarLimit,max(0,sidebarScroll+delta))}
    dirty();return true
}

private func searchResults(_ layout:SettingsLayout) {
    updateResults()
    let list=layout.list,grid=layout.results
    guard !paneHits.isEmpty else {
        let y=list.y+min(72,list.h/3)
        symbol("search",list.cx,y,26,secondaryInk)
        gpu.text("No settings found",list.cx,y+30,13,ink,center:true,face:.semibold)
        gpu.text("Try a different word.",list.cx,y+49,12,secondaryInk,center:true)
        return
    }
    let limit=grid.overflow(paneHits.count)
    if resultHeight != grid.bounds.h {
        resultHeight=grid.bounds.h
        resultScroll=layout.revealResult(resultIndex,offset:resultScroll)
    }
    resultScroll=min(resultScroll,limit)
    gpu.text(paneHits.count==1 ? "1 Result":"\(paneHits.count) Results",list.x+17,list.y+10,11,secondaryInk,face:.semibold)
    gpu.clipped(grid.bounds) {
        for (i,match) in paneHits.enumerated() {
            let row=grid.cell(i,scroll:resultScroll)
            if row.bottom<=grid.bounds.y || row.y>=grid.bounds.bottom {continue}
            let p=match.row,key=p[0],selected=i==resultIndex
            let over=button(row){showResult(match)}
            if selected {gpu.rect(row,tint,8)}
            else if over {gpu.paint(row,colors.fill,8)}
            let parent=SettingsNavigation.parent(key)
            let section=parent != key ? panes.first{$0.first==parent}?[1] ?? "":""
            let detail=[section,match.detail].filter{!$0.isEmpty}.joined(separator:"  ›  ")
            gpu.rect(Box(row.x+8,row.cy-12,24,24),Int(p[2],radix:16) ?? tint,6)
            gpu.icon("pref-"+key,row.x+20,row.cy,16)
            let width=row.w-48
            gpu.text(gpu.fitted(p[1],width,13,face:.semibold),row.x+40,row.cy-(detail.isEmpty ? 0:8),13,selected ? 0xffffff:ink,face:.semibold)
            if !detail.isEmpty {
                gpu.text(gpu.fitted(detail,width,11),row.x+40,row.cy+9,11,selected ? 0xffffff:secondaryInk)
            }
        }
    }
    scrollIndicator(Box(list.x,grid.bounds.y,list.w,grid.bounds.h),resultScroll,limit,inside:true){resultScroll=$0}
}

func settingsSidebar(_ frame:Box) {
    let sidebarRows=settingsCatalog.sidebar
    let sidebarGaps=sidebarRows.indices.filter{sidebarRows[$0].count<3}
    func gapsBefore(_ index:Int)->Int {sidebarGaps.prefix(while:{$0<index}).count}
    let layout=SettingsLayout(frame,compact:compactFrames,categories:sidebarRows.count-sidebarGaps.count,breaks:sidebarGaps.count)
    guard !sideHidden("settings") else {return}
    searchBox(layout.categorySearch,"panes","Search Settings")
    if searchingPanes {searchResults(layout);return}
    lastQuery=""
    let selected=SettingsNavigation.root(pane)
    let visible=sidebarRows
    sidebarLimit=max(0,layout.row(visible.count,gaps:sidebarGaps.count).y+8-layout.list.bottom)
    sidebarScroll=min(sidebarScroll,sidebarLimit)
    if pane != revealedPane || layout.list.h != sidebarHeight {
        if let index=visible.firstIndex(where:{$0.first==selected}) {
            let gaps=gapsBefore(index)
            sidebarScroll=layout.reveal(index,offset:sidebarScroll,gaps:gaps)
            if sidebarScroll<52 && layout.reveal(index,offset:0,gaps:gaps)==0 {sidebarScroll=0}
        }
        revealedPane=pane
        sidebarHeight=layout.list.h
    }
    gpu.clipped(layout.list) {
        let account=layout.account.offset(0,-sidebarScroll)
        if button(account,myAccount) {gpu.paint(account.inset(-4),colors.fill,9)}
        drawProfile(Box(account.x,account.cy-18,36,36))
        gpu.text(gpu.fitted(user,account.w-45,13,face:.bold),account.x+45,account.cy-8,13,ink,face:.bold)
        gpu.text("Local Account",account.x+45,account.cy+9,11,secondaryInk)
        for (index,p) in visible.enumerated() where p.count>=3 {
            let row=layout.row(index,scroll:sidebarScroll,gaps:gapsBefore(index))
            if row.bottom<=layout.list.y || row.y>=layout.list.bottom {continue}
            let key=p[0],on=key==selected
            let hover=button(row){settingsPage(key)}
            if on {gpu.rect(row,tint,Metric.settingsRadius)}
            else if hover {gpu.paint(row,colors.fill,Metric.settingsRadius)}
            gpu.rect(Box(row.x+8,row.cy-10,20,20),Int(p[2],radix:16) ?? tint,5)
            gpu.icon("pref-"+key,row.x+18,row.cy,14)
            gpu.text(gpu.fitted(p[1],row.w-40,13),row.x+36,row.cy,13,on ? 0xffffff:ink)
        }
    }
    scrollIndicator(layout.list,sidebarScroll,sidebarLimit,inside:true){sidebarScroll=$0}
}
