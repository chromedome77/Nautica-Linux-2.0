import PacificNativeKit

private enum Scope:Int,CaseIterable {
    case all,applications,files,actions,clipboard
    var title:String {["All","Applications","Files","Actions","Clipboard"][rawValue]}
    var icon:String {["search","apps","folder","bolt","documents"][rawValue]}
}
private var scope=Scope.all
private let actions:[(App,()->Void)]=[
    (App("task:finder","New Finder Window","files",words:"folder"),{newFinderWindow()}),
    (App("task:document","New Text Document","textedit",words:"write"),{editDocument()}),
    (App("task:note","New Sticky Note","stickies",words:"stickies"),{newSticky()}),
    (App("task:capture","Open Screenshot Toolbar","screenshot",words:"record screen capture"),{openCaptureBar()}),
    (App("task:desktop","Show Desktop","launcher",words:"hide windows"),{showDesktop()})
]

func spotlightScope(_ index:Int) {
    scope=Scope(rawValue:index) ?? .all
    cursor = -1
    if scope == .clipboard {receiveHistory()}
    dirty()
}
func performSpotlightItem(_ id:String)->Bool {
    if id.hasPrefix("clip:") {
        restoreCopy(String(id.dropFirst(5)))
    } else if id.hasPrefix("task:"),let (_,run)=actions.first(where:{$0.0.id==id}) {
        clearInput();run()
    } else {return false}
    dirty();return true
}
func spotlightResults(_ base:[App])->[App] {
    let term=query.lowercased()
    switch scope {
    case .applications:return base
    case .files:
        let folders=["Desktop","Documents","Downloads","Pictures","Music","Videos"].filter{indexByFolder[$0] != nil}
        var keys=on("hideRecents") ? []:matchingDocuments(term,limit:100)
        keys+=folders.filter{term.isEmpty || $0.lowercased().contains(term)}.prefix(100-keys.count)
        keys+=matchingPictures(term,limit:100-keys.count)
        return keys.map{
            App("match:"+$0,itemTitle($0),folders.contains($0) ? "folder":localPhotos[$0] != nil ? "pictures":"file")
        }
    case .actions:
        let tasks=actions.map{$0.0}.filter{term.isEmpty || ($0.name.lowercased()+" "+$0.words).contains(term)}
        let settings=term.isEmpty ? settingsCatalog.visible:settingsSearch.matches(term).map{$0.row}
        return tasks+settings.map{App("settings:"+$0[0],$0[1],"settings")}
    case .clipboard:return matchingCopies(term)
    case .all:break
    }
    if query.isEmpty {return []}
    if query.hasPrefix(":s ") {
        let destination=query.dropFirst(3).lowercased()
        return settingsCatalog.visible.filter{($0[0]==destination || $0[1].lowercased()==destination)}.map{App("settings:"+$0[0],$0[1],"settings")}
    }
    var items=[App]()
    if let number=Arithmetic.evaluate(query) {
        var value=String(number)
        if value.hasSuffix(".0") {value.removeLast(2)}
        items.append(App("answer:"+value,value,"math"))
    }
    items+=base
    if term=="about pacific os" {items.append(app("about"))}
    if term.count>=2 {
        for result in settingsSearch.matches(term) {
            items.append(App("settings:"+result.row[0],result.row[1],"settings"))
        }
    }
    if !on("hideRecents") && items.count<7 {
        items+=matchingDocuments(term,limit:7-items.count).map{App("match:"+$0,itemTitle($0),"file")}
    }
    // Nautica AI is always one of the results, so that every question can be asked from here.
    let question=App("ask:"+query,"Ask Nautica AI: “"+query+"”","assistant")
    return asksSomething(query) ? [question]+items.prefix(7):Array(items.prefix(7))+[question]
}

func moveSpotlight(_ by:Int) {
    let count=matches.count
    cursor=min(count-1,max(0,max(0,cursor)+by))
    dirty()
}
func spotlightKey(_ key:Int32)->Bool {
    switch key {
    case 0xff51,0xff53:
        spotlightScope((scope.rawValue+(key==0xff51 ? 4:1))%5)
    case 0xff08 where query.isEmpty && scope != .all:spotlightScope(0)
    case 0xff52,0xff54,0xff09:moveSpotlight(key==0xff52 ? -1:1)
    default:return false
    }
    return true
}
private func label(_ item:App)->String {
    let id=item.id
    if id.hasPrefix("clip:") {return "Copy"}
    if id.hasPrefix("task:") {return "Action"}
    if id.hasPrefix("ask:") {return "AI"}
    if id.hasPrefix("settings:") {return "Setting"}
    if id.hasPrefix("match:snapshot:") {return "Hybrid copy"}
    if id.hasPrefix("match:") {return item.icon=="folder" ? "Folder":"Document"}
    if id.hasPrefix("answer:") {return "Calculator"}
    return isException(id) ? outsideKind(id):"Application"
}
func spotlight() {
    let results=matches
    let empty=results.isEmpty && scope != .all
    let w=min(680,width-36),h=Metric.resultHeight
    let rows=min(results.count,8,max(1,(height-160)/h)),space=empty ? 56:rows*h+(rows>0 ? 10:0)
    let b=Box((width-w)/2,min(height/5,height-117-space),w,100+space)
    titleShadow(b,19)
    gpu.frost(b,19);gpu.rect(b,dark ? 0x202127:0xfafafb,19,0.94);rim(b,19)
    button(b){}
    textAreas.append((b.child(0,0,w,54),"","spotlight"))
    symbol("search",b.x+26,b.y+28,20)
    let hint=scope == .all ? "Search or ask a question":"Search "+scope.title
    gpu.text(gpu.fittedEnd(query.isEmpty ? hint:query,w-70,21),b.x+48,b.y+28,21,query.isEmpty ? muted:ink)
    let shortcuts=w>=635,icons=w>=515
    var left=b.x+12
    for s in Scope.allCases {
        let right=b.x+12+(w-24)*[12,39,56,76,100][s.rawValue]/100
        let r=Box(left,b.y+56,right-left-3,33),chosen=s==scope
        let over=button(r){spotlightScope(s.rawValue)}
        if chosen || over {gpu.rect(r,chosen ? tint:hover,9)}
        let color=chosen ? 0xffffff:ink
        let detail=shortcuts && s != .all ? "⌘"+String(s.rawValue):""
        let text=gpu.fitted(s.title,r.w-(icons ? 29:5)-(detail.isEmpty ? 0:32),13)
        let size=gpu.measure(text,13)+(icons ? 22:0)+(detail.isEmpty ? 0:30)
        let x=r.cx-size/2
        if icons {symbol(s.icon,x+7,r.cy,16,chosen ? 0xffffff:muted)}
        gpu.text(text,x+(icons ? 22:0),r.cy,13,color,face:.medium)
        if !detail.isEmpty {gpu.text(detail,x+size-21,r.cy,11,chosen ? 0xffffff:muted)}
        left=right
    }
    if space>0 {gpu.rect(b.child(12,98,w-24,1),stroke)}
    if empty {
        let message=query.isEmpty && scope == .clipboard ? "Nothing copied yet":"No matching "+scope.title.lowercased()+" items"
        gpu.text(message,b.cx,b.y+125,13,muted,center:true)
        return
    }
    let current=min(results.count-1,max(0,cursor)),start=max(0,current-rows+1)
    let selected=launcherTarget.isEmpty ? current:results.firstIndex{$0.id==launcherTarget} ?? current
    for (i,item) in results.enumerated().dropFirst(start).prefix(rows) {
        let row=b.child(9,104+(i-start)*h,w-18,h)
        if apps.contains(where:{$0.id==item.id}) {launcherAreas.append((row,item.id))}
        let over=button(row){select(item)} && launcherTarget.isEmpty
        if i==selected || over {gpu.rect(row,i==selected ? tint:hover,8)}
        gpu.icon(item.icon,row.x+23,row.cy,28)
        gpu.text(gpu.fitted(item.name,row.w-161,13),row.x+48,row.cy,13,i==selected ? 0xffffff:ink)
        let kind=label(item)
        gpu.text(kind,row.right-17-gpu.measure(kind,12),row.cy,12,i==selected ? 0xffffff:muted)
    }
    if results.count>rows {
        let length=max(12,rows*h*rows/results.count)
        gpu.rect(b.child(w-7,104+(rows*h-length)*start/(results.count-rows),4,length),muted,2,0.55)
    }
}
