import PacificNativeKit
import FoundationEssentials

var dockFolders=[DockFolder("Downloads")] {didSet {updateDockContents()}}
private var sortedItems=[String:[String]]()
func dockFolderOrder(_ path:String)->[String]? {sortedItems[path]}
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
private var imagesOnly=false
private var allItems:[String] {sortedItems[stackPath] ?? []}
private var stackContents:[String] {imagesOnly ? allItems.filter{!isFolderItem($0) && isPictureFile($0)}:allItems}
func openStack(_ path:String) {
    refreshNativeFiles()
    guard canDock(path) else {complain("This folder is unavailable.");return}
    if terminal_modifiers()&8 != 0 {navigate(path);return}
    if OtherPlace.has(path) {_=otherItems(path)} else {_=homeItems(path)}
    stackPath=path;imagesOnly=false;offset=0;chosen = -1;popup("downloads")
}
func scrollStack(_ step:Int) {offset=min(limit,max(0,offset+step));chosen = -1;dirty()}
private func launch(_ i:Int) {
    overlay=""
    if i==stackContents.count {navigate(stackPath)}
    else if stackContents.indices.contains(i) {enterFolder(stackContents[i])}
}
func stackKey(_ key:Int32) {
    let layout=plan(),fan=layout?.mode == .fan
    switch key {
    case 0xff1b:overlay=""
    case 0xff0d,32:if chosen>=0 {launch(chosen)}
    case 0xff51...0xff54:
        let step=key==0xff51 ? -1:key==0xff53 ? 1:((key==0xff52)==fan ? columns:-columns)
        let last=stackContents.count-(layout?.mode == .grid ? 1:0)
        guard last>=0 else {return}
        chosen=chosen<0 ? min(last,offset*columns):min(last,max(0,chosen+step))
        let rows=max(1,((layout?.count ?? 1)+columns-1)/columns)
        offset=max(0,min(limit,min(chosen/columns,max(offset,chosen/columns-rows+1))))
    default:return
    }
    dirty()
}
private func plan()->DownloadLayout? {
    guard let folder=entry(stackPath) else {return nil}
    let depth=Metric.dockFloor+dockHeight
    return DownloadLayout(mode:imagesOnly ? .grid:folder.style,items:stackContents.count,anchorX:stackAnchor.cx,dockTop:height-depth,screen:full,edge:dockEdge,anchorY:stackAnchor.cy)
}

private func stackPress(_ key:String) {
    let paths=filePaths([key])+otherPaths([key])
    guard !paths.isEmpty else {overlay="";enterFolder(key);return}
    let x=pointerX,y=pointerY,source=stackPath
    beginDrag(move:{
        if fileDrag==nil {
            overlay=""
            fileDrag=FileDrag(paths:paths,lead:key,x:x,y:y)
        }
        _=fileMotion(pointerX,pointerY)
    },click:{
        guard overlay=="downloads",source==stackPath,stackContents.contains(key) else {return}
        overlay="";enterFolder(key)
    },drop:fileLift,cancel:{_=cancelFileDrag()})
}

private func stackIcon(_ key:String,_ x:Int,_ y:Int,_ size:Int) {
    guard !isFolderItem(key) else {fileIcon(key,x,y,size);return}
    let ext=ending(key)
    if isPictureFile(key) {
        if !on("noPreview") {
            if isOtherFile(key),sharedThumbnail(key,Box(x-50,y-34,100,68)) {return}
            if let index=localPhotos[key],gpu.localThumbnail(index,photoPath(key),x,y,size) {return}
        }
        gpu.icon("pk-pictures",x,y-5,44,tint)
    } else {fileIcon(key,x,y,size)}
    guard !ext.isEmpty,ext.count<=6,ext.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber)}) else {return}
    let color:Int
    switch ext {
    case "csv","tsv","xls","xlsx":color=0x218357
    case "pdf":color=0xc14243
    case "gz","tar","zip","bz2","xz","zst","7z":color=0x956127
    case "pkg","deb","img","iso","bundle":color=0x7255af
    case "sh","py","swift","html","js":color=0x43516a
    default:color=0x266bbb
    }
    let label=ext.uppercased(),w=gpu.measure(label,10,face:.semibold)+12
    gpu.rect(Box(x-w/2,y+10,w,16),color,4)
    gpu.text(label,x,y+18,10,0xffffff,center:true,face:.semibold)
}

func folderStack() {
    guard let layout=plan() else {overlay="";return}
    let b=layout.bounds,fan=layout.mode == .fan,grid=layout.mode == .grid
    let items=stackContents
    var detail=""
    columns=layout.columns
    limit=max(0,(items.count+columns-(grid ? 1:0))/columns-(layout.count+columns-1)/columns)
    offset=min(offset,limit)
    var ink=ink,muted=muted
    if !fan {
        let look=menuMaterial(b,12)
        ink=look.text;muted=look.secondary
        button(b){}
        for n in 0..<10 {
            let half=10-n
            let line=dockEdge == .bottom ? Box(layout.tipX-half,b.bottom+n,2*half,1):
                Box(dockEdge == .left ? b.x-1-n:b.right+n,layout.tipY-half,1,2*half)
            if menuFollowsFrame {gpu.menuSurface(line,0,look)} else {gpu.paint(line,colors.menu)}
        }
        let title=NativeVolume.name(stackPath)
        if grid {
            gpu.text(gpu.fittedMiddle(title,b.w-232,15,face:.semibold),b.x+19,b.y+22,15,ink,face:.semibold)
            let filter=b.child(b.w-206,9,72,26)
            smallButton(filter,imagesOnly ? "All Files":"Images"){imagesOnly.toggle();offset=0;chosen = -1}
            smallButton(b.child(b.w-126,9,111,26),"Open in Finder",primary:true){overlay="";navigate(stackPath)}
            gpu.rect(b.child(0,42,b.w,1),stroke)
            gpu.rect(b.child(0,b.h-34,b.w,1),stroke)
            if items.isEmpty {gpu.text(imagesOnly ? "No images in this folder":"Empty folder",b.cx,b.cy,14,muted,center:true)}
        } else {
            gpu.text(gpu.fittedMiddle(title+(items.isEmpty ? "  ·  Empty":""),b.w-22,12,face:.semibold),b.cx,b.y+17,12,ink,center:true,face:.semibold)
        }
    }
    for i in 0..<layout.count {
        let more=items.count-layout.count+1
        let index=fan && i==layout.count-1 ? items.count:offset*columns+i
        if index>items.count || (grid && index==items.count) {break}
        let open=index==items.count,r=layout.cell(i),onLeft=fan && dockEdge == .left
        let title=open ? (fan && more>0 ? "\(more) More in Finder":"Open in Finder"):itemTitle(items[index])
        let cx=fan ? (onLeft ? r.x+31:r.right-31):grid ? r.cx:r.x+18
        let cy=grid ? r.y+40:r.cy
        let size=fan ? 60:grid ? 66:22
        let angle=layout.angle(i)
        let text=gpu.fittedMiddle(title,fan ? 192:r.w-8,12)
        let labelW=gpu.measure(text,12)+20
        let label=Box(onLeft ? cx+39:cx-labelW-39,cy-14,labelW,28)
        let target=fan ? Box(onLeft ? cx-31:label.x,cy-31,labelW+70,62):r
        let key=open ? "":items[index]
        let hit=Hit(box:target,window:drawing,action:{if open {launch(index)} else {stackPress(key)}},pivot:fan ? (cx,cy,angle):nil)
        hits.append(hit)
        let over=hit.contains(pointerX,pointerY) || chosen==index
        if grid && over {detail=title}
        let fg=over && !grid ? 0xffffff:ink
        gpu.rotated(cx,cy,angle) {
            if !fan && over {gpu.rect(r,tint,8,grid ? 0.17:0.78);if grid {gpu.outline(r,8,tint,0.5)}}
            if fan {
                gpu.rect(label.offset(0,1).inset(-1),0,5,0.12)
                card(label,4,over ? tint:dark ? 0x343437:0xf4f4f4,over ? tint:dark ? 0x69696b:0xd4d4d4)
                gpu.text(text,label.cx,label.cy,12,fg,center:true)
            }
            if open {
                let radius=fan ? 29:10
                let ring=Box(cx-radius,cy-radius,radius*2,radius*2)
                if fan {card(ring,radius,over ? tint:tile,stroke)}
                else {gpu.outline(ring,radius,fg)}
                symbol("finder-arrow",cx,cy,radius*5/4,fan && !over ? muted:fg)
            } else if grid {stackIcon(key,cx,cy,size)} else {
                if fan {shadow(Box(cx-size/2+6,cy-size/3,size-12,size*2/3),5)}
                fileIcon(items[index],cx,cy,size)
            }
            if grid {gpu.text(text,r.cx,r.y+86,12,fg,center:true)}
            else if !fan {gpu.text(gpu.fittedMiddle(title,r.w-43,13),r.x+37,r.cy,13,fg)}
        }
    }
    if grid {
        let count=items.count
        let amount=limit>0 ? "\(offset*columns+1)–\(min(count,offset*columns+layout.count)) of \(count)":"\(count) "+(count==1 ? "item":"items")
        let w=gpu.measure(amount,12)
        gpu.text(amount,b.right-w-17,b.bottom-17,12,muted)
        gpu.text(gpu.fittedMiddle(detail.isEmpty ? "Drag a file to an app or click to open it.":detail,b.w-w-52,12),b.x+17,b.bottom-17,12,detail.isEmpty ? muted:ink)
    }
    if !fan && limit>0 {
        let pitch=layout.pitch
        scrollIndicator(b.child(0,grid ? 45:28,b.w-2,b.h-(grid ? 82:36)),offset*pitch,limit*pitch,inside:true){offset=($0+pitch/2)/pitch}
    }
}
