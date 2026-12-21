import PacificNativeKit
import Glibc

var iconSize=64
var mathText="0", op="", accumulator:Double=0, fresh=true

func zoom(_ id:String) {
    if expanded.contains(id) { expanded.remove(id) }
    else if !["about","math",""].contains(id) { expanded.insert(id) }
}
func lights(_ id:String,_ b:Box) {
    let over=DesktopLayout.light(b,appID(id),0).inset(-4)
    let hovered=Box(over.x,over.y,60,over.h).has(pointerX,pointerY)
    for i in 0..<3 {
        let enabled=i==0 || (id != "about" && (id != "math" || i==1))
        let r=DesktopLayout.light(b,appID(id),i)
        button(r.inset(-3)){
            if i==0 {closePage(id)}
            else if i==1 && enabled {closePage(id,true)}
            else if enabled {zoom(id)}
        }
        let mode = !enabled || (id != page && !hovered) ? (dark ? "dark":"light")
                     : hovered ? (expanded.contains(id) ? "restore":"hover"):"on"
        gpu.light(i,mode,r.cx,r.cy,r.w)
    }
}
func drawWindow(_ id:String) {
    let work=DesktopLayout.workArea(full,dock:dockSize,hidden:autoHide)
    let initial=id=="about" ? ComputerLayout.window(in:work):DesktopLayout.window(appID(id),in:work)
    var b=placed.contains(id) ? (frames[id] ?? initial):initial
    let tiled=expanded.contains(id)
    if tiled { b=work }
    else {
        b.w=min(work.w,customSize[id]?.w ?? initial.w); b.h=min(work.h,customSize[id]?.h ?? initial.h)
        b=DesktopLayout.constrained(b,to:work)
        frames[id]=b
    }
    let radius=tiled ? 0 : id=="about" || id=="math" ? Metric.calcRadius:Metric.windowRadius
    if !tiled {shadow(b,radius)}
    button(b){focusField=""}
    button(Box(b.x,b.y,b.w,isEditor(id) ? 34:Metric.titleUnified)){
        if !tiled {drag=(id,pointerX-b.x,pointerY-b.y)}
    }
    gpu.clipped(b) {
        let side=id=="files" ? finderWidth:DesktopLayout.sidebar(id)
        if side>0 {
            let color=id=="files" || id=="pictures" || id=="report" ? colors.pane:colors.s_page
            gpu.frost(b,radius)
            let material=Color(dark ? 0x1e2023:0xe7e8ea,id=="report" ? 0.96:0.89)
            gpu.paint(b,id=="files" ? colors.f_side:["settings","report"].contains(id) ? material:colors.side,radius)
            gpu.paint(Box(b.x+side,b.y,b.w-side,b.h),color,radius)
            gpu.paint(Box(b.x+side,b.y,12,b.h),color)
            gpu.paint(Box(b.x+side-1,b.y,1,b.h),id=="files" ? colors.f_edge:colors.line)
            if id=="files" { finder(b) }
            else if id=="settings" { preferences(b) }
            else if id=="report" { systemReport(b) }
            else if id=="pictures" { pictures(b) }
            else { portal(b) }
        } else {
            if id=="about" {about(b)} else {gpu.rect(b,id=="math" ? colors.wide.rgb:panel,radius)}
            if id=="weather" {weatherWindow(b)}
            if id=="player" {playerWindow(b)}
            if id=="care" {careWindow(b)}
            if id=="terminal" {terminalWindow(b)}
            if id=="activity" {activityWindow(b)}
            if id=="assistant" {assistantWindow(b)}
            if id=="iconpreview" {iconPreview(b)}
            if id=="widgets" {widgetGallery(b)}
            if id=="math" {calculator(b)}
            editors[id]?.draw(b)
        }
        lights(id,b)
        if editors[id]?.modified==true {gpu.rect(b.child(15,14,4,4),0x6c1617,2)}
        if !tiled && !["math","about"].contains(id) {
            button(b.child(b.w-12,b.h-12,12,12)) {resizing=(id,b.right-pointerX,b.bottom-pointerY)}
        }
    }
    if !tiled {
        gpu.outline(b,radius,0xffffff,dark ? 0.13:0.5)
        gpu.outline(b.inset(-1),radius+1,colors.ring.rgb,colors.ring.opacity)
    }
}
func searchBox(_ b:Box,_ field:String,_ hint:String="Search") {
    let active=field==focusField && drawing==page && overlay.isEmpty
    let edge=field=="files" ? colors.f_rule:colors.s_line
    let fill=field=="files" ? colors.f_search:colors.s_search
    gpu.paint(b,fill,6)
    gpu.outline(b,6,active ? tint:edge.rgb)
    if active {gpu.outline(b.inset(-1),7,tint,0.35)}
    symbol("search",b.x+17,b.cy,16,muted)
    let text=active && !query.isEmpty ? query:hint
    gpu.text(text,b.x+31,b.cy,13,active && !query.isEmpty ? ink:0x88888b,limit:b.w-(field=="panes" ? 59:36))
    if active {
        let x=min(b.right-5,b.x+31+gpu.measure(query,13))
        gpu.rect(Box(x,b.cy-8,1,16),tint)
    }
    button(b){ focusField=field; query=""; scroll=0 }
    if field=="panes" && active && !query.isEmpty {
        let clear=b.child(b.w-24,3,22,22)
        gpu.rect(clear.inset(4),muted,7)
        symbol("close",clear.cx,clear.cy,10,colors.s_page.rgb)
        button(clear){clearInput()}
    }
}
func navigate(_ name:String) {
    tabs.visit(name);openPage("files")
}
let homeFolders=[("Applications","folder"),("Desktop","desktop"),("Documents","documents"),("Downloads","downloads"),("Music","music"),("Pictures","pictures-folder"),("Videos","videos")]
func finder(_ r:Box) {
    let layout=FinderLayout(r,sidebar:finderWidth)
    let content=Box(r.x+finderWidth,r.y,r.w-finderWidth,r.h)
    let y=r.y
    let active=folder=="home" ? user:NativeVolume.name(folder)
    gpu.clipped(r.child(0,52,finderWidth,r.h-52)){finderSide(r,active)}
    let left=content.x
    button(Box(left-3,y+52,7,r.h-56)){slide={xx in finderWidth=max(148,min(258,xx-r.x))}}
    if toolbar.items != FolderToolbar.standard {customTools(content.child(0,0,content.w,56),active)}
    else {
    for (i,icon) in ["back","forward"].enumerated() {
        let px=left+34+i*35
        let allowed=i==0 ? !tabs.current.backward.isEmpty:!tabs.current.forward.isEmpty
        symbol(icon,px,y+28,17,allowed ? ink:0x606064)
        button(Box(px-16,y+10,32,36)){
            folderStep(i==0 ? -1:1)
        }
    }
    gpu.text(active,left+98,y+28,15,colors.f_title.rgb,limit:max(70,content.w-543),face:.bold)
    let right=r.x+r.w
    for (i,s) in ["grid","list","columns","gallery","arrange","share","tag","ellipsis"].enumerated() {
        let px=right-[517,477,437,397,345,280,245,210][i]
        if px<left+180 {continue}
        symbol(i==7 ? "more-circle":s,px,y+28,19,i==finderView.rawValue ? tint:(i==5 || i==6) && selectedItem.isEmpty ? (dark ? 0x505052:0xb4b4b8):colors.f_tool.rgb)
        if i<3 {gpu.paint(Box(px+20,y+19,1,17),colors.f_rule)}
        if i==4 || i==7 {symbol("down",px+19,y+28,13,colors.f_tool.rgb)}
        if i<4 {button(Box(px-17,y+11,34,34)){setView(i)}}
        if i==4 {button(Box(px-17,y+11,46,34)){popup("sort",px-18,y+45)}}
        if i==5 || i==6 {
            let area=Box(px-17,y+11,34,34)
            button(area){runTool(i==5 ? "Share":"Edit Tags",area)}
        }
        if i==7 {button(Box(px-17,y+11,46,34)){contextFolder=folder;popup("item",px-18,y+45)}}
    }
    let search=layout.search
    searchBox(Box(search.x,search.y+6,search.w,28),"files")
    }
    let bottom=y+r.h
    for h in [56,28] {gpu.paint(Box(left,bottom-h,content.w,1),colors.f_rule)}
    pathBar(Box(left,bottom-55,content.w,27))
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
                    append(contents(dir),depth+1)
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
    let view=FinderLayout(r.child(0,tabHeight,r.w-pw,r.h-tabHeight),sidebar:finderWidth)
    button(view.body){selectedItem="";focusField=""}
    if on("background"){gpu.rect(view.body,tint,0,0.08)}
    gpu.clipped(view.body) {
        if finderView == .list || finderView == .columns {tableView(view,items)}
        else {iconView(view,items)}
    }
    if pw>0 {
        let detail=Box(view.body.right,view.body.y,pw,view.body.h)
        gpu.rect(Box(detail.x,detail.y,1,detail.h),stroke)
        button(Box(detail.x-4,detail.y,9,detail.h)){slide={xx in inspectorWidth=max(160,min(360,r.right-xx))}}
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
    if focusField=="files" && !query.isEmpty {
        action(Box(left+9,bottom-26,76,24),"Save…"){
            if query.contains("|") {message="Choose a search without a vertical bar.";return}
            if !savedSearches.contains(query) {savedSearches.append(query)}
            navigate("Search "+query)
        }
    }
    let selection=items.contains(where:{$0.0==selectedItem}) ? "1 of ":""
    gpu.text(selection+"\(items.count) "+(items.count==1 ? "item":"items")+", "+(prefs["free"] ?? "")+" GB available",content.cx,bottom-13,11,muted,center:true)
    if finderView != .icons {return}
    let rail=layout.sizeSlider
    gpu.rect(Box(rail.x+2,rail.cy-1,92,3),colors.track.rgb,2)
    gpu.rect(Box(rail.x+(iconSize-32)-7,rail.cy-7,14,14),0xffffff,7)
    slider(rail){position in iconSize=min(124,position+32);scroll=0}
}
func portal(_ r:Box) {
    let left=r.x+224
    gpu.text("Compatibility Portal",left+23,r.y+27,15,ink,true)
    searchBox(Box(r.x+r.w-211,r.y+12,190,29),"portal")
    gpu.text("Linux Compatibility",r.x+20,r.y+81,13,muted,true)
    for (i,title) in filters.enumerated() {
        let b=Box(r.x+10,r.y+98+29*i,204,28)
        if i==filter {gpu.rect(b,0x0a7aff,6)}
        gpu.icon("portal",b.x+18,b.cy,20)
        gpu.text(title,b.x+36,b.cy,13,i==filter ? 0xffffff:ink)
        button(b){filter=i;query="";cursor = -1}
    }
    gpu.text("Temporary, offline workspaces",left+22,r.y+73,14,ink,true)
    gpu.text("Files and settings are erased when the workspace closes.",left+22,r.y+97,13,muted)
    let items=results(portal:true)
    let rows=max(1,(r.h-119)/51)
    maxScroll=max(0,items.count-rows)
    for (i,a) in items.enumerated() {
        let row=i-min(maxScroll,scroll)
        if row<0 {continue}
        let b=Box(left+22,r.y+119+row*51,r.w-268,49)
        guard b.y+b.h<r.y+r.h else {continue}
        let over=button(b){select(a)}
        gpu.rect(b,over || cursor==i ? hover:tile,8)
        gpu.icon(a.icon,b.x+28,b.cy,36)
        gpu.text(a.name,b.x+55,b.cy,14,ink)
        gpu.text(a.toolkit,b.x+b.w-162,b.cy,12,muted)
        symbol("forward",b.x+b.w-15,b.cy,14)
    }
}
func calculate(_ key:String) {
    let k=["/":"÷","*":"×","-":"−"][key] ?? key
    let value=Double(mathText) ?? 0
    func display(_ n:Double) {
        var formatted=String(n)
        if formatted.hasSuffix(".0") {formatted.removeLast(2)}
        mathText=n.isFinite ? formatted:"Error"
    }
    switch k {
    case "0"..."9",".":
        if fresh || mathText=="Error" {mathText="0";fresh=false}
        if k=="." && mathText.contains(".") {return}
        if mathText=="0" && k != "." {mathText=""}
        if mathText.count<17 {mathText+=k}
    case "⌫": if mathText.count>1 && mathText != "Error" {mathText.removeLast()} else {mathText="0"}
    case "AC","c":mathText="0"; op=""; fresh=true; accumulator=0
    case "%":display(value/100)
    case "±":display(-value)
    case "+","−","×","÷","=":
        if !fresh {
            switch op {
            case "+":display(accumulator+value)
            case "−":display(accumulator-value)
            case "×":display(accumulator*value)
            case "÷":display(accumulator/value)
            default:break
            }
        }
        accumulator=Double(mathText) ?? 0
        op=k=="=" ? "":k; fresh=true
    default:return
    }
    dirty()
}
func calculator(_ b:Box) {
    gpu.text("Calculator",b.x+307,b.y+19,12,colors.wide_dim.rgb)
    gpu.text(mathText,b.x+b.w-gpu.measure(mathText,24)-16,b.y+100,24,colors.wide_ink.rgb)
    for (i,k) in ["AC","±","%","÷","7","8","9","×","4","5","6","−","1","2","3","+","⌫","0",".","="].enumerated() {
        let r=DesktopLayout.key(b,i)
        let over=button(r){ calculate(k) }
        let color=i%4==3 ? 0xff9500:i<3 ? colors.wide_tool.rgb:colors.wide_digit.rgb
        gpu.rect(r,color,Metric.keyRadius)
        if over {gpu.rect(r,0xffffff,12,0.16)}
        gpu.text(k,r.cx,r.cy+1,18,i%4==3 ? 0xffffff:colors.wide_ink.rgb,center:true)
    }
}
