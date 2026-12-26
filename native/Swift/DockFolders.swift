import PacificNativeKit
import FoundationEssentials

var dockFolders=[DockFolder("Downloads")] {didSet {updateDockContents()}}
private var sortedItems=[String:[String]]()
private var added=[String:Int]()
private func entry(_ path:String)->DockFolder? {dockFolders.first{$0.path==path}}
func canDock(_ path:String)->Bool {DockFolder.valid(path) && (OtherPlace.has(path) ? otherShown && otherKey(path)==path:indexByFolder[path] != nil)}
func dockFolderID(_ path:String)->String {"folder:"+path}
func dockFolderPath(_ id:String)->String? {id.hasPrefix("folder:") ? String(id.dropFirst(7)):nil}
var downloadsStyle:StackStyle {entry("Downloads")?.style ?? .automatic}
var savedDockFolders:String {
    let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
    return String(decoding:(try? encoder.encode(dockFolders)) ?? Data(),as:UTF8.self)
}
func restoreDockFolders(_ record:String?,legacy:String?) {
    if let record,let list=try? JSONDecoder().decode([DockFolder].self,from:Data(record.utf8)) {
        dockFolders=DockFolder.unique(list)
    } else {dockFolders=[DockFolder("Downloads",style:legacy.flatMap(StackStyle.init) ?? .automatic)]}
}
func updateDockContents() {
    var dates=[String:Int]()
    sortedItems.removeAll(keepingCapacity:true)
    for folder in dockFolders {
        let path=folder.path
        let local=indexByFolder[path] ?? []
        var keys=localItems(path)
        for (row,key) in zip(local,keys) {dates[key.0]=added[key.0] ?? row.changed}
        keys+=sharedDockItems(path)
        func recent(_ k:String)->Int {dates[k] ?? ((itemInfo[k]?.time ?? 0) &* 1_000_000_000)}
        sortedItems[path]=keys.sorted{a,b in
            switch folder.sort {
            case .added:return recent(a.0)>recent(b.0)
            case .modified:return (itemInfo[a.0]?.time ?? 0)>(itemInfo[b.0]?.time ?? 0)
            case .size:return (itemInfo[a.0]?.bytes ?? 0)>(itemInfo[b.0]?.bytes ?? 0)
            case .kind:return fileKind(a)<fileKind(b)
            case .name:return itemTitle(a.0).lowercased()<itemTitle(b.0).lowercased()
            }
        }.map{$0.0}
    }
    added=dates
}
func moveDockFolders(_ move:(String)->String) {
    let next=DockFolder.unique(dockFolders.map{item in var f=item;f.path=move(f.path);return f})
    if next != dockFolders {dockFolders=next}
}
func pinFolders(_ paths:[String],at index:Int?=nil) {
    let moving=DockFolder.unique(paths.filter(canDock).map{entry($0) ?? DockFolder($0)})
    guard !moving.isEmpty else {return}
    var next=dockFolders.filter{!paths.contains($0.path)}
    next.insert(contentsOf:moving,at:min(index ?? next.count,next.count))
    dockFolders=next
}
func unpinFolder(_ path:String) {dockFolders.removeAll{$0.path==path};hear(.poof)}
func dockFolderItem(_ path:String)->MenuItem {
    entry(path) != nil ? MenuItem("Remove from Dock"){unpinFolder(path)}:MenuItem("Add to Dock"){pinFolders([path])}
}
func downloadsPreference()->PrefRow {
    guard entry("Downloads") != nil else {return prefAction("Downloads","Add to Dock"){pinFolders(["Downloads"])}}
    return segmented("Downloads",StackStyle.allCases.map{$0.rawValue},StackStyle.allCases.firstIndex(of:downloadsStyle) ?? 0,default:0){i in
        if let index=dockFolders.firstIndex(where:{$0.path=="Downloads"}) {dockFolders[index].style=StackStyle.allCases[i]}
    }
}
func dockFolderMenu(_ path:String)->[MenuItem] {
    guard let f=entry(path) else {return []}
    func set<T>(_ key:WritableKeyPath<DockFolder,T>,_ value:T) {
        if let i=dockFolders.firstIndex(where:{$0.path==path}) {dockFolders[i][keyPath:key]=value}
    }
    let sorts=StackSort.allCases.map{sort in MenuItem(sort.rawValue,checked:f.sort==sort){set(\.sort,sort)}}
    let views=StackStyle.allCases.map{mode in MenuItem(mode.rawValue,checked:f.style==mode){set(\.style,mode)}}
    let display=[false,true].map{stack in MenuItem(stack ? "Stack":"Folder",checked:stack==f.stack){set(\.stack,stack)}}
    return [MenuItem("Open in Finder",enabled:canDock(path)){navigate(path)},.divider,
            MenuItem("Sort By",children:sorts),MenuItem("Display As",children:display),MenuItem("View Content As",children:views),
            .divider,dockFolderItem(path)]
}
func folderPinDrop(_ paths:[String])->DropArea? {
    guard !paths.isEmpty,paths.allSatisfy(canDock),folderStrip.has(pointerX,pointerY) else {return nil}
    let edge=dockEdge,at=edge.axis(pointerX,pointerY)
    let boxes=dockItems.filter{dockFolderPath($0.1) != nil}.map{$0.0}
    // Keep dropping files onto folders and the Trash distinct from pinning in the gaps.
    if let (b,id)=dockItems.last(where:{$0.0.has(pointerX,pointerY)}),id=="trash" || dockFolderPath(id) != nil {
        if abs(edge.axis(b.cx,b.cy)-at)<edge.axis(b.w,b.h)/3 {return nil}
    }
    let centers=boxes.map{edge.axis($0.cx,$0.cy)}
    let slot=DockIcons.slot(x:at,centers:centers)
    let start=edge.axis(folderStrip.x,folderStrip.y)+10
    let u=slot==0 ? start:edge.axis(boxes[slot-1].right,boxes[slot-1].bottom)
    let mark=edge.box(u-1,Metric.dockFloor+7,3,dockHeight-14,in:full)
    return DropArea(box:mark,folder:"",radius:1,window:"dock",tab:nil,line:true){pinFolders(paths,at:slot)}
}
func drawDockFolder(_ path:String,_ r:Box) {
    if entry(path)?.stack==true,let keys=sortedItems[path],!keys.isEmpty {
        let step=max(1,r.w/15)
        for (i,key) in keys.prefix(3).enumerated().reversed() {
            let shift=(1-i)*step,side=max(1,r.w-2*step-i*step)
            fileIcon(key,r.cx+(dockEdge == .left ? -shift:dockEdge == .right ? shift:0),r.cy+(dockEdge == .bottom ? shift:0),side)
        }
    } else {itemIcon(folderKey(path),path=="Downloads" ? "downloads":"folder",r.cx,r.cy,r.w)}
}
var stackPath="",stackAnchor=Box(0,0,0,0)
private var offset=0,limit=0,columns=1,chosen = -1
private var contents:[String] {sortedItems[stackPath] ?? []}
func openStack(_ path:String) {
    refreshNativeFiles()
    guard canDock(path) else {complain("This folder is unavailable.");return}
    if terminal_modifiers()&8 != 0 {navigate(path);return}
    if OtherPlace.has(path) {_=otherItems(path)} else {_=homeItems(path)}
    stackPath=path;offset=0;chosen = -1;popup("downloads")
}
func scrollStack(_ step:Int) {offset=min(limit,max(0,offset+step));chosen = -1;dirty()}
private func launch(_ i:Int) {
    overlay=""
    if i==contents.count {navigate(stackPath)}
    else if contents.indices.contains(i) {enterFolder(contents[i])}
}
func stackKey(_ key:Int32) {
    let fan=plan()?.mode == .fan
    switch key {
    case 0xff1b:overlay=""
    case 0xff0d,32:if chosen>=0 {launch(chosen)}
    case 0xff51...0xff54:
        let step=key==0xff51 ? -1:key==0xff53 ? 1:((key==0xff52)==fan ? columns:-columns)
        chosen=chosen<0 ? offset*columns:min(contents.count,max(0,chosen+step))
        let rows=max(1,((plan()?.count ?? 1)+columns-1)/columns)
        offset=max(0,min(limit,min(chosen/columns,max(offset,chosen/columns-rows+1))))
    default:return
    }
    dirty()
}
private func plan()->DownloadLayout? {
    guard let folder=entry(stackPath) else {return nil}
    let depth=Metric.dockFloor+dockHeight
    return DownloadLayout(mode:folder.style,items:contents.count,anchorX:stackAnchor.cx,dockTop:height-depth,screen:full,edge:dockEdge,anchorY:stackAnchor.cy)
}

func folderStack() {
    guard let layout=plan() else {overlay="";return}
    let b=layout.bounds,fan=layout.mode == .fan,grid=layout.mode == .grid
    columns=layout.columns
    limit=max(0,(contents.count+columns)/columns-(layout.count+columns-1)/columns)
    offset=min(offset,limit)
    if !fan {
        _=menuMaterial(b,12);button(b){}
        for n in 0..<10 {
            let half=10-n
            let line=dockEdge == .bottom ? Box(layout.tipX-half,b.bottom+n,2*half,1):
                Box(dockEdge == .left ? b.x-1-n:b.right+n,layout.tipY-half,1,2*half)
            gpu.paint(line,colors.menu)
        }
        let title=NativeVolume.name(stackPath)+(contents.isEmpty ? "  ·  Empty":"")
        gpu.text(gpu.fittedMiddle(title,b.w-22,12,face:.semibold),b.cx,b.y+(grid ? 13:17),12,ink,center:true,face:.semibold)

    }
    for i in 0..<layout.count {
        let more=contents.count-layout.count+1
        let index=fan && i==layout.count-1 ? contents.count:offset*columns+i
        if index>contents.count {break}
        let open=index==contents.count,r=layout.cell(i),onLeft=fan && dockEdge == .left
        let title=open ? (fan && more>0 ? "\(more) More in Finder":"Open in Finder"):itemTitle(contents[index])
        let cx=fan ? (onLeft ? r.x+31:r.right-31):grid ? r.cx:r.x+18
        let cy=grid ? r.y+49:r.cy
        let size=fan ? 60:grid ? 74:22
        let angle=layout.angle(i)
        let text=gpu.fittedMiddle(title,fan ? 192:r.w-5,fan ? 12:10)
        let labelW=gpu.measure(text,12)+20
        let label=Box(onLeft ? cx+39:cx-labelW-39,cy-14,labelW,28)
        let target=fan ? Box(onLeft ? cx-31:label.x,cy-31,labelW+70,62):r
        let hit=Hit(box:target,window:drawing,action:{launch(index)},pivot:fan ? (cx,cy,angle):nil)
        hits.append(hit)
        let over=hit.contains(pointerX,pointerY) || chosen==index
        let fg=over ? 0xffffff:ink
        gpu.rotated(cx,cy,angle) {
            if !fan && over {gpu.rect(r,tint,6,0.78)}
            if fan {
                gpu.rect(label.offset(0,1).inset(-1),0,5,0.12)
                card(label,4,over ? tint:dark ? 0x343437:0xf4f4f4,over ? tint:dark ? 0x69696b:0xd4d4d4)
                gpu.text(text,label.cx,label.cy,12,fg,center:true)
            }
            if open {
                let radius=grid ? 25:fan ? 29:10
                let ring=Box(cx-radius,cy-radius,radius*2,radius*2)
                if fan {card(ring,radius,over ? tint:tile,stroke)}
                else {gpu.outline(ring,radius,fg);if grid {gpu.outline(ring.inset(1),radius-1,fg)}}
                symbol("finder-arrow",cx,cy,radius*5/4,fan && !over ? muted:fg)
            } else {
                if fan || grid {shadow(Box(cx-size/2+6,cy-size/3,size-12,size*2/3),5)}
                fileIcon(contents[index],cx,cy,size)
            }
            if grid {gpu.text(text,r.cx,r.y+96,10,fg,center:true)}
            else if !fan {gpu.text(gpu.fittedMiddle(title,r.w-43,13),r.x+37,r.cy,13,fg)}
        }
    }
    if !fan && limit>0 {
        let pitch=grid ? 110:32
        scrollIndicator(b.child(0,28,b.w-2,b.h-36),offset*pitch,limit*pitch,inside:true){offset=($0+pitch/2)/pitch}
    }
}
