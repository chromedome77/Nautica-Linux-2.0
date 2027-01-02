import PacificNativeKit

private let placeIcons=["AirDrop":"airdrop","Recents":"recent","Applications":"apps","Desktop":"desktop","Documents":"documents","Downloads":"downloads","Pictures":"pictures","Music":"music","Videos":"videos","Wallpapers":"pictures"]
func favoriteIcon(_ item:String)->String {item.hasPrefix("Search ") ? "search":placeIcons[item] ?? "folder"}
/// The rows as they are drawn, and where favorites can be dropped: from their heading to a little below the last one.
private var rowsShown=[(box:Box,item:String,group:Int)](),favoriteArea=Box(0,0,0,0),sideBox=Box(0,0,0,0)
private var favoriteRows:[Box] {rowsShown.filter{$0.group==0}.map(\.box)}
/// Of the Finder window in use, see FinderWindows.swift.
var sidebarPlaces:(rows:[(box:Box,item:String,group:Int)],area:Box,side:Box) {
    get {(rowsShown,favoriteArea,sideBox)}
    set {(rowsShown,favoriteArea,sideBox)=(newValue.rows,newValue.area,newValue.side)}
}
private var target=(item:"",group:0)
/// A favorite that is held. Like a Dock icon it opens on release, unless it was moved.
private struct Hold {let item:String;var moving=false}
private var hold:Hold?

/// A folder of Hybrid counts until its list says that it is a file: at sign-in, when the favorites are read, no list is there yet.
func canBeFavorite(_ path:String)->Bool {
    if OtherPlace.has(path) {return !path.contains("|") && otherKey(path)==path}
    return Favorites.standard.contains(path) || [developerFolder,utilityFolder,outsideFolder,"Wallpapers"].contains(path) ||
        (indexByFolder[path] != nil && path != "Trash" && !path.hasPrefix("Trash/") && !path.contains("|"))
}
func sidebarItem(_ path:String)->MenuItem {
    favorites.has(path) ? MenuItem("Remove from Sidebar"){favorites.remove(path)}
        :MenuItem("Add to Sidebar","⌃⌘T",enabled:canBeFavorite(path)){favorites.place([path])}
}
/// The chosen folders, or the open one when nothing is chosen.
func sidebarCandidates()->[String] {
    let keys=chosenKeys.isEmpty ? [isFinder(page) ? folder:"Desktop"]:chosenKeys
    return keys.map{$0.hasPrefix("group:") ? String($0.dropFirst(6)):$0}.filter{canBeFavorite($0) && !favorites.has($0)}
}
func addToSidebar() {favorites.place(sidebarCandidates());dirty()}

// MARK: Menus

func sidebarContext(_ x:Int,_ y:Int)->String {
    guard let row=rowsShown.last(where:{$0.box.has(x,y)}) else {return "sidebarAdd"}
    target=(row.item,row.group);return "sidebarRow"
}
func openSide(_ item:String) {
    if item=="AirDrop" {openWidget(.airdrop,sideBox.x+40)}
    else if item=="Network" || item=="Shared" {serverDialog()}
    else {navigate(item)}
}
func sidebarRowMenu()->[MenuItem] {
    let item=target.item,place = !["AirDrop","Network","Shared"].contains(item)
    var rows=[MenuItem("Open"){openSide(item)}]
    if place {rows.append(MenuItem("Open in New Tab"){newTab(item)})}
    if item.contains("/") && !item.hasPrefix("Search ") && target.group==0 {
        rows.append(MenuItem("Show in Enclosing Folder"){navigate(NativeVolume.parent(item));selectedItem=folderKey(item)})
    }
    if writableFolder(item) {rows += [.divider,MenuItem("Get Info"){inspect(folderKey(item))}]}
    if canDock(item) {rows.append(dockFolderItem(item))}
    if item=="Trash" {rows += [.divider,MenuItem("Empty Trash…",enabled:trashFull){emptyTrash()}]}
    if target.group==0 {rows += [.divider,MenuItem("Remove from Sidebar"){favorites.remove(item)}]}
    return rows
}
/// Behind “+”: the open folder, and the standard favorites that were removed.
func sidebarAddMenu()->[MenuItem] {
    let name=folder=="home" ? user:NativeVolume.name(folder)
    var rows=[MenuItem("Add “\(name)”",enabled:canBeFavorite(folder) && !favorites.has(folder)){favorites.place([folder])}]
    if !favorites.missing.isEmpty {rows += [.divider]+favorites.missing.filter{$0 != folder}.map{item in MenuItem("Add “\(item)”"){favorites.place([item])}}}
    return rows+[.divider,MenuItem("Restore Standard Favorites",enabled:Array(favorites.items.prefix(Favorites.standard.count)) != Favorites.standard){favorites.reset()}]
}

// MARK: Dragging

private func line(_ slot:Int)->Box {
    let rows=favoriteRows
    let y=rows.indices.contains(slot) ? rows[slot].y:rows.last?.bottom ?? favoriteArea.bottom-8
    return Box(sideBox.x+12,y-1,sideBox.w-24,2)
}
/// Files over the favorites: between two rows a folder is added, on a row the files go into it.
func sidebarDrop(_ paths:[String],into:Bool)->DropArea? {
    guard favoriteArea.has(pointerX,pointerY),paths.contains(where:canBeFavorite),
          let slot=Favorites.slot(y:pointerY,rows:favoriteRows,into:into) else {return nil}
    return DropArea(box:line(slot),folder:"",radius:1,window:finderID,tab:nil,line:true){favorites.place(paths.filter(canBeFavorite),at:slot)}
}
private var heldSlot:Int? {favoriteArea.has(pointerX,pointerY) ? Favorites.slot(y:pointerY,rows:favoriteRows,into:false):nil}
/// Only beside the sidebar. Over its other rows nothing happens, so that a slip of the hand removes nothing.
private var heldLeaves:Bool {pointerX<sideBox.x-12 || pointerX>sideBox.right+12 || pointerY<sideBox.y-60 || pointerY>sideBox.bottom+12}
private func holdFavorite(_ item:String) {
    hold=Hold(item:item)
    beginDrag(move:{hold?.moving=true},click:sidebarLift,drop:sidebarLift,cancel:{hold=nil})
}
func sidebarLift() {
    guard let h=hold else {return}
    hold=nil;dirty()
    if !h.moving {openSide(h.item)}
    else if dockBox.has(pointerX,pointerY) {folderPinDrop([h.item])?.take?()}
    else if let slot=heldSlot {favorites.place([h.item],at:slot)}
    else if heldLeaves {favorites.remove(h.item);hear(.poof)}
}
/// Drawn last, over everything.
func drawSidebarDrag() {
    guard let h=hold,h.moving else {return}
    let dock=dockBox.has(pointerX,pointerY)
    if dock,let target=folderPinDrop([h.item]) {gpu.rect(target.box,tint,1)}
    else if let slot=heldSlot {gpu.rect(line(slot),tint,1)}
    let name=gpu.fitted(NativeVolume.name(h.item),150,13),x=pointerX,y=pointerY
    let chip=Box(x-14,y-14,gpu.measure(name,13)+42,28)
    card(chip,6,tile,stroke)
    symbol(favoriteIcon(h.item),x+2,y,18,tint)
    gpu.text(name,x+18,y,13,ink)
    if !dock && heldSlot==nil && heldLeaves {
        let w=gpu.measure("Remove",13)+24,hint=Box(chip.cx-w/2,y-46,w,27)
        card(hint,7,tile,stroke);gpu.text("Remove",hint.cx,hint.cy,13,ink,center:true)
    }
}

func finderSide(_ r:Box,_ active:String) {
    var locations=[("Shared","shared"),(user,"home")]
    if let projects=projectsFolder,!favorites.has(projects) {locations.append((projects,"folder"))}
    locations += [("Computer","computer")]+(otherShown ? [(OtherPlace.name,"computer")]:[])+[("Network","network"),("Trash","trash")]
    let groups=[favorites.items.map{($0,favoriteIcon($0))},locations,tagColors.map{($0.0,"")}]
    let count=groups.indices.reduce(0){$0+(collapsed.contains($1) ? 0:groups[$1].count)}
    maxSideOffset=max(0,52+groups.count*30+count*28+8-r.h)
    sideOffset=min(sideOffset,maxSideOffset)
    rowsShown=[];sideBox=r.child(0,52,finderWidth,r.h-52)
    let detail=sidebarDetailInk
    let heading=detail ?? colors.f_head.rgb,label=detail==nil ? colors.f_ink.rgb:ink
    var y=r.y+52-sideOffset
    for (i,rows) in groups.enumerated() {
        let header=Box(r.x+10,y,finderWidth-20,30),shut=collapsed.contains(i)
        button(header){if !collapsed.insert(i).inserted {collapsed.remove(i)}}
        gpu.text(["Favorites","Locations","Tags"][i],r.x+14,y+18,11,heading,face:.bold)
        if i<2 || shut {gpu.text(shut ? "›":i==0 ? "+":"…",r.x+finderWidth-27,y+18,13,heading,true)}
        if i==0 && !shut {
            let plus=header.child(header.w-25,2,25,26)
            button(plus){popup("sidebarAdd",plus.x,plus.bottom)}
        }
        y+=30
        if i==0 {favoriteArea=shut ? Box(0,0,0,0):Box(r.x,header.y,finderWidth,30+rows.count*28+8).intersection(sideBox)}
        if shut {continue}
        for (j,entry) in rows.enumerated() {
            let row=Box(r.x,y,finderWidth-1,28),cy=row.cy
            y+=28
            if cy>r.bottom-3 {break}
            let target=i==2 ? "Tag "+entry.0:i==1 && entry.0==user ? "home":entry.0
            rowsShown.append((row,target,i))
            if folder==target {gpu.paint(row.child(10,0,row.w-20,28),colors.f_on,5)}
            button(row){if i==0 {holdFavorite(target)} else {openSide(target)}}
            if i<2 {dropPlace(row.child(10,0,row.w-20,28),target)}
            if i==2 {tagDisc(tagColors[j].0,r.x+26,cy,tagIcons[tagColors[j].0]==nil ? 12:16)}
            else if let name=itemTags[folderKey(target)]?.tint,!on("noTagTint"),let color=tagColors.first(where:{$0.0==name}) {symbol(entry.1,r.x+26,cy,18,color.1)}
            else {symbol(entry.1,r.x+26,cy,18,i==0 || j==0 ? (dark && tint==0x0a7aff ? 0x0091ff:tint):(detail ?? muted))}
            gpu.text(gpu.fitted(NativeVolume.name(entry.0),finderWidth-49,13),r.x+42,cy,13,label)
        }
    }
}
