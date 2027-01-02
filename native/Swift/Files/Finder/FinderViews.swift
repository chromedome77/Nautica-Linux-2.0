import PacificNativeKit

enum FinderView:Int {
    case icons, list, columns, gallery
}
var finderView=FinderView.icons
func setView(_ index:Int) {
    guard let value=FinderView(rawValue:index) else {return}
    finderView=value;scroll=0
    if !isFinder(page) {openPage(finderID)}
}
func fileKind(_ item:(String,String))->String {
    if isOtherFile(item.0) {return otherKind(item.0)}
    if item.0==OtherPlace.name {return "Computer"}
    if imageID(item.0) != nil || localPhotos[item.0] != nil {return "Image"}
    if isExtension(item.0) {return "Extension"}
    if let kind=foreignKind(item.0) {return kind}
    if item.0.hasPrefix("snapshot:") {return "Hybrid copy"}
    if item.0.hasPrefix("app:") {let id=String(item.0.dropFirst(4));return isException(id) ? outsideKind(id):isWindowsApp(id) ? "Windows App":"Application"}
    return item.1=="file" ? textKind(item.0):"Folder"
}
/// grip is what drags the item. A drag that starts beside it draws a box, as in the rows of a list.
func handleFile(_ key:String,_ box:Box,grip:Int?=nil) {
    let target=box.intersection(gpu.clip)
    fileAreas.append((target,key,drawing))
    var hit=Hit(box:target,window:drawing,action:{
        focusField=focusField=="files" && query.isEmpty ? "":focusField
        let fresh = !fileSelection.contains(key)
        pressItem(key)
        if let grip=grip,pointerX>grip,fresh,isFinder(page) {fileDrag=nil;let row=fileSelection;startMarquee(finder:true);choose(row,lead:key)}
    })
    itemControl(&hit,key,itemTitle(key),selected:fileSelection.contains(key)){
        // Selecting a row must never start a drag or count as half of a double-click.
        lastClick=0;collapseTo=""
        choose([key],lead:key,anchor:key)
    }
    hits.append(hit)
}

private func preview(_ item:(String,String)?,_ image:Box,_ title:Box,_ kind:Box) {
    let name=item.map{itemTitle($0.0)} ?? "Select an item"
    gpu.text(gpu.fittedMiddle(name,title.w-20,13,face:.semibold),title.cx,title.cy,13,ink,true,center:true)
    guard let item=item else {return}
    var detail=fileKind(item)
    if let size=itemInfo[item.0]?.size,size != "--" {detail+="  ·  "+size}
    gpu.text(detail,kind.cx,kind.cy,12,muted,center:true)
    let size=min(96,image.w,image.h)
    if size<12 {return}
    if let index=imageID(item.0) ?? localPhotos[item.0] {gpu.fullPreview(index,image,path:photoPath(item.0))}
    else {itemIcon(item.0,item.1,image.cx,image.cy,size)}
    button(image){if canPreview(item.0) {quickLook(item.0)} else {enterFolder(item.0)}}
}
private func columnItems(_ rect:Box,_ entries:[(String,String)],highlight:String="",place:String="") {
    // Each column stands for its own folder, also when something is dropped on it.
    dropPlace(rect.inset(1),place,3)
    for (index,item) in entries.prefix(max(0,(rect.h-4)/26)).enumerated() {
        let row=rect.child(1,4+index*26,rect.w-2,26)
        if highlight==item.0 {gpu.rect(row,hover)}
        button(row){enterFolder(item.0)}
        if fileKind(item)=="Folder" {dropPlace(row,item.0.hasPrefix("group:") ? String(item.0.dropFirst(6)):item.0)}
        if itemTags[item.0] != nil || folderSymbols[item.0] != nil {
            itemIcon(item.0,item.1,row.x+17,row.cy,16)
        } else if item.0 != "home" {symbol(fileKind(item)=="Folder" ? "folder":"documents",row.x+17,row.cy,16,muted)}
        let name=item.0=="home" ? "Home":itemTitle(item.0)
        gpu.text(gpu.fittedMiddle(name,row.w-56,13),row.x+32,row.cy,13,ink)
        if fileKind(item)=="Folder" {gpu.text("›",row.right-14,row.cy,14,muted)}
    }
}

private var revealKey=""
func revealApplication(_ id:String) {
    guard apps.contains(where:{$0.id==id}) else {return}
    revealInFinder("app:"+id,in:applicationFolder(id))
}
func revealInFinder(_ key:String,in folder:String) {
    frontChosen();navigate(folder)
    selectedItem=key;lastClick=0;collapseTo=""
    revealKey=selectedItem
}
// Sorting, expanded folders and the window's current grid all affect the destination row.
private func finderStart()->Int {
    if !revealKey.isEmpty,drawing==page {
        if revealKey==selectedItem,let index=shownKeys.firstIndex(of:revealKey) {revealFinderRow(index)}
        revealKey=""
    }
    return min(scroll,maxScroll)
}
func revealFinderRow(_ index:Int) {
    let columns=max(1,fileColumns),row=index/columns
    let visible=(shownKeys.count+columns-1)/columns-maxScroll
    scroll=max(0,min(row,max(scroll,row-visible+1)))
}
func tableView(_ layout:FinderLayout,_ items:[(String,String)]) {
    let body=layout.body
    let columns=finderView == .columns
    let positions=layout.listEdges
    let first=layout.nameCell(0,columns:columns)
    let last=columns ? layout.detail.x:body.right
    let top=first.y-4
    let limit=max(1,(body.bottom-top)/29)
    fileColumns=1
    maxScroll=max(0,items.count-limit)
    let offset=finderStart()
    finderPitch=29;finderOffset=offset
    finderSpot={i in Box(first.x-2,first.y-4+(i-offset)*29,last-first.x+2,29)}
    if columns {
        let parent=NativeVolume.parent(folder)
        let ancestors=folder=="home" ? [("Applications","apps"),("home","home")]:folder==OtherPlace.name ? finderContents("Computer"):finderContents(parent.isEmpty ? "home":parent)
        columnItems(layout.parents,ancestors,highlight:folderKey(folder),place:parent.isEmpty ? "home":parent)
        gpu.rect(Box(layout.parents.right-1,body.y,1,body.h),stroke)
        gpu.rect(Box(layout.detail.x,body.y,1,body.h),stroke)
        let selection=items.first{$0.0==selectedItem}
        let right=layout.detail
        if let entry=selection,fileKind(entry)=="Folder",!packageMember(entry.0) {
            let destination=entry.0.hasPrefix("group:") ? String(entry.0.dropFirst(6)):entry.0
            columnItems(right,finderContents(destination),place:destination)
        } else {
            preview(selection,right.child(10,8,right.w-20,right.h-78),
                    right.child(0,right.h-61,right.w,17),right.child(0,right.h-38,right.w,15))
        }
    } else {
        let header=body.child(0,0,body.w,31)
        gpu.paint(header,colors.window)
        for (i,name) in ["Name","Date Modified","Size","Kind"].prefix(positions.count-1).enumerated() {
            let b=Box(positions[i],body.y,positions[i+1]-positions[i],31)
            button(b){fileSort=name;scroll=0}
            gpu.text(name,b.x+(i==0 ? 12:8),b.cy,12,muted,true)
            if fileSort==name {symbol("down",b.right-16,b.cy,12)}
        }
    }
    for i in 0..<limit where i+offset<items.count {
        let item=items[i+offset]
        let cell=layout.nameCell(i,columns:columns)
        let row=Box(first.x-2,cell.y-4,last-first.x+2,29)
        let selected = !page.isEmpty && fileSelection.contains(item.0)
        let fg=selected ? 0xffffff:ink
        if selected {gpu.rect(row,tint)}
        handleFile(item.0,row,grip:columns ? nil:cell.x+30+min(max(0,cell.w-76),120,(listDepth[item.0] ?? 0)*16)+gpu.measure(itemTitle(item.0),13)+14)
        let expand = !columns && !packageMember(item.0) && fileKind(item)=="Folder" && !desktopFolders.contains(item.0)
        let indent=min(max(0,cell.w-76),120,(listDepth[item.0] ?? 0)*16)+(expand ? 14:0)
        if expand {
            let arrow=Box(cell.x+indent-14,cell.cy-10,14,20)
            symbol(expandedFolders.contains(item.0) ? "down":"forward",arrow.cx,arrow.cy,12,fg)
            button(arrow){if !expandedFolders.insert(item.0).inserted {expandedFolders.remove(item.0)}}
        }
        itemIcon(item.0,item.1,cell.x+10+indent,cell.cy,18)
        let reserve=itemTags[item.0]==nil ? 0:28
        if !renameField(item.0,Box(cell.x+20+indent,cell.cy-11,cell.w-28-indent-reserve,22),13) {gpu.text(gpu.fittedMiddle(itemTitle(item.0),cell.w-32-indent-reserve,13),cell.x+24+indent,cell.cy,13,fg)}
        tagDots(item.0,right:cell.right-6,y:cell.cy,inList:true)
        if !columns {
            let info=itemInfo[item.0]
            if positions.count>2 {gpu.text(info?.date ?? "--",positions[1]+8,cell.cy,13,fg,limit:180)}
            if positions.count>3 {gpu.text(info?.size ?? "--",positions[2]+8,cell.cy,13,fg,limit:75)}
            if positions.count>4 {gpu.text(gpu.fitted(fileKind(item),positions[4]-positions[3]-13,13),positions[3]+8,cell.cy,13,fg)}
        }
    }
    // After the rows and the preview, so that it wins over both.
    if columns {divider(Box(layout.detail.x,body.y,1,body.h)){x in lastColumnWidth=layout.detailWidth(body.right-x)}}
    if items.isEmpty {gpu.text(emptyFolder,first.cx,body.cy,13,muted,center:true)}
}

func nameLabel(_ lines:[String],_ x:Int,_ y:Int,_ font:Int,center:Bool,chosen:Bool,face:Typeface = .regular,shadow:Bool=false) {
    for (i,line) in lines.enumerated() {
        let at=y+i*(font+3),w=gpu.measure(line,font,face:face)
        if chosen {gpu.rect(Box(center ? x-w/2-4:x-4,at-font/2-2,w+8,font+4),tint,4)}
        else if shadow {gpu.text(line,x,at+1,font,0,center:center,alpha:0.75,face:face)}
        gpu.text(line,x,at,font,chosen || shadow ? 0xffffff:ink,center:center,face:face)
    }
}
func iconView(_ layout:FinderLayout,_ items:[(String,String)]) {
    let gallery=finderView == .gallery
    let right=on("rightLabel") && !gallery
    let extra=on("itemInfo") && !gallery
    let basic=layout.grid(iconSize)
    let grid=gallery ? layout.strip:Flow(basic.bounds,minimum:iconSize+(right ? 124:28),
        rowHeight:iconSize+(right ? 12:30+fileFont-12+fileFont+3+(extra ? 14:0)),gap:fileSpacing,spacing:fileSpacing)
    let size=gallery ? 64:iconSize
    if gallery {
        if isFinder(page) && !items.contains(where:{$0.0==selectedItem}) {selectedItem=items.first?.0 ?? ""}
        preview(items.first(where:{$0.0==selectedItem}),layout.galleryImage,layout.galleryTitle,layout.galleryKind)
    }
    fileColumns=grid.columns
    let rows=gallery ? 1:max(1,(layout.body.h-5)/grid.pitch)
    maxScroll=max(0,(items.count+grid.columns-1)/grid.columns-rows)
    let offset=finderStart()
    let start=offset*grid.columns
    finderPitch=gallery ? 0:grid.pitch;finderOffset=offset
    finderSpot={i in grid.cell(i,scroll:offset*grid.pitch).inset(6)}
    for n in start..<min(items.count,start+grid.columns*rows) {
        let item=items[n]
        let box=grid.cell(n,scroll:offset*grid.pitch)
        let selected = !page.isEmpty && fileSelection.contains(item.0)
        let cx=right ? box.x+size/2+4:box.cx
        if selected {gpu.paint(Box(cx-size/2-4,box.y+2,size+8,size+8),colors.f_box,6)}
        handleFile(item.0,box)
        if let index=imageID(item.0),!on("noPreview") {
            gpu.thumbnail(index,Box(cx-size/2,box.y+6+size*3/16,size,size*5/8),4)
        } else {itemIcon(item.0,item.1,cx,box.y+6+size/2,size)}
        tagDots(item.0,right:cx+size/2,y:box.y+11)
        // Two files of one name can stand beside each other: Native's own, and the one of the ordinary home folder.
        if item.0.hasPrefix("snapshot:") || (isOther(item.0) && !OtherPlace.has(folder) && ["local:","group:"].contains{itemInfo[$0+folder+"/"+itemTitle(item.0)] != nil}) {
            let badge=Box(cx+size/2-19,box.y+size-8,39,15)
            gpu.rect(badge,muted,6)
            gpu.text("Hybrid",badge.cx,badge.cy,10,panel,center:true)
        }
        let font=gallery ? 12:fileFont
        let room=box.w-(right ? size+16:8),lines=gpu.nameLines(itemTitle(item.0),room,font)
        let tx=right ? box.x+size+12:box.cx
        let first=right ? box.cy-(lines.count-1)*(font+3)/2:box.y+size+20,ty=first+(lines.count-1)*(font+3)
        if !renameField(item.0,Box(right ? tx-4:tx-room/2-2,first-font/2-4,room+4,font+8),font,grows:!right) {
            nameLabel(lines,tx,first,font,center:!right,chosen:selected)
        }
        if extra {
            let note=itemInfo[item.0]?.size ?? fileKind(item)
            gpu.text(note,right ? tx:box.cx,ty+font+3,10,muted,center:!right)
        }
    }
    drawWideField()
    if items.isEmpty && !gallery {
        gpu.text(query.isEmpty ? emptyFolder:"No matches",layout.body.cx,layout.body.cy,14,muted,center:true)
    }
}
