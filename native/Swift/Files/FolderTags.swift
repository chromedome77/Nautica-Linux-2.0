import PacificNativeKit

let tagColors=FolderTags.colors
var itemTags=[String:FolderTags]()
var folderSymbols=[String:String]()
/// The icon of a tag, by its color. Every item with the tag shows it.
var tagIcons=[String:String]()
func tagDisc(_ name:String,_ x:Int,_ y:Int,_ size:Int) {
    guard let color=tagColors.first(where:{$0.0==name})?.1 else {return}
    gpu.rect(Box(x-size/2,y-size/2,size,size),color,size/2)
    if let icon=tagIcons[name] {symbol("tag-"+icon,x,y,size*7/10,name=="Yellow" ? 0x5b4400:0xffffff)}
}

func isFolderItem(_ key:String)->Bool {
    !key.isEmpty && !key.hasPrefix("member:") && !key.hasPrefix("app:") && !key.hasPrefix("snapshot:") &&
    !key.hasPrefix("local:") && !key.hasPrefix("photo:") && !isOtherFile(key)
}
func folderKey(_ path:String)->String {path.contains("/") && !OtherPlace.has(path) ? "group:"+path:path}

func canTag(_ key:String)->Bool {
    if packageMember(key) {return false}
    if !isOther(key) {return !key.isEmpty}
    // Finder owns the color even when the shared folder is read-only.
    return otherShown && OtherPlace.has(key) && OtherPlace.accountPath(OtherPlace.inner(key))
}
func tagMenu(_ keys:[String])->[MenuItem] {
    guard let key=keys.first,keys.allSatisfy(canTag) else {return []}
    var rows:[MenuItem]=[.divider,.tags]
    if keys.count==1 {
        rows.append(MenuItem(isFolderItem(key) ? "Customize Folder…":"Edit Tags…"){
            selectedItem=key;popup("tags",menuX,menuY)
        })
    }
    return rows
}
func setTag(_ keys:[String],_ color:String) {
    guard keys.allSatisfy(canTag) else {return}
    // All that are chosen get the tag, or lose it when every one has it.
    let remove=keys.allSatisfy{itemTags[$0]?.names.contains(color)==true}
    for key in keys {
        var value=itemTags[key] ?? FolderTags()
        if value.names.contains(color)==remove {value.toggle(color)}
        itemTags[key]=value.names.isEmpty ? nil:value
    }
}
func itemIcon(_ key:String,_ fallback:String,_ x:Int,_ y:Int,_ size:Int) {
    if isExtension(key) {extensionIcon(key,x,y,size);return}
    if fallback=="file",size<=20 {
        let ext=ending(key)
        let glyph=DelimitedTable.extensions.contains(ext) ? "pk-grid":["sh":"pk-code","md":"pk-documents","markdown":"pk-documents"][ext]
        if let glyph {gpu.icon(glyph,x,y,size-2,fileSelection.contains(key) ? 0xffffff:tint);return}
    }
    if let index=localPhotos[key],!isOtherFile(key),size>=20,!on("noPreview"),gpu.localThumbnail(index,photoPath(key),x,y,size) {return}
    let name=on("noTagTint") ? nil:itemTags[key]?.tint
    let mark=folderSymbols[key] ?? (isFolderItem(key) ? name.flatMap{tagIcons[$0]}.map{"tag-"+$0}:nil)
    guard isFolderItem(key),name != nil || mark != nil else {
        gpu.icon(fallback,x,y,size)
        return
    }
    gpu.icon("tag-folder-"+(name ?? "Default"),x,y,size)
    let defaults=["Desktop":"desktop","Documents":"documents","Downloads":"downloads","Pictures":"pictures","Music":"music","Videos":"videos","Applications":"apps"]
    if size>=24,let glyph=mark ?? defaults[key] {
        let cy=y+size*6/64,d=size*37/100
        gpu.icon("pk-"+glyph,x,cy+max(1,size/80),d,0xffffff,0.32)
        gpu.icon("pk-"+glyph,x,cy,d,0x111828,0.34)
    }
}
func tagDots(_ key:String,right:Int,y:Int,inList:Bool=false) {
    guard let names=itemTags[key]?.names else {return}
    // A large folder icon shows its one tag by itself.
    if names.count==1 && isFolderItem(key) && !on("noTagTint") && !(inList && tagIcons[names[0]] != nil) {return}
    for (i,name) in names.suffix(3).reversed().enumerated() {
        let size=tagIcons[name]==nil ? 10:16,x=right-5-i*(size==10 ? 7:11)
        gpu.rect(Box(x-size/2-1,y-size/2-1,size+2,size+2),panel,size/2+1)
        tagDisc(name,x,y,size)
    }
}
func tagPalette(_ key:String,_ b:Box,quick:Bool) {
    let keys=targets(key)
    let pitch=quick ? 22:b.w/7
    for (i,color) in tagColors.enumerated() {
        let hit=b.child((b.w-pitch*7)/2+pitch*i,0,pitch,b.h)
        let active=keys.allSatisfy{itemTags[$0]?.names.contains(color.0)==true}
        let size=quick ? 14:22
        let circle=Box(hit.cx-size/2,hit.cy-size/2,size,size)
        let over=button(hit) {
            setTag(keys,color.0)
            if quick {overlay=""}
        }
        if over || active {gpu.outline(circle.inset(-3),size/2+3,color.1,active ? 1:0.65)}
        tagDisc(color.0,hit.cx,hit.cy,size)
        if active && tagIcons[color.0]==nil {symbol("check",hit.cx,hit.cy,size-2,i==2 ? 0x5b4400:0xffffff)}
    }
}
func tagPanel() {
    let key=selectedItem
    let folder=isFolderItem(key)
    let tag=itemTags[key]?.tint,more=tag==nil ? 0:82
    let h=(folder ? 376:146)+more
    let b=Box(max(8,min(width-336,menuX-48)),max(36,min(height-h-10,menuY)),328,h)
    let look=menuMaterial(b,15),ink=look.text,muted=look.secondary
    let tint=MenuColors.ratio(tint,look.background.rgb)<3 ? look.text:tint
    button(b){}
    gpu.text(folder ? "Customize Folder":"Edit Tags",b.x+18,b.y+23,14,ink,true)
    gpu.text("Done",b.right-51,b.y+23,13,tint,true)
    button(b.child(b.w-68,5,60,36),dismissOverlay)
    if folder {
        fileIcon(key,b.cx,b.y+91,104)
        gpu.text(gpu.fitted(itemTitle(key),b.w-36,13,face:.semibold),b.cx,b.y+151,13,ink,true,center:true)
    }
    let top=folder ? 167:39
    tagPalette(key,b.child(13,top,b.w-26,34),quick:false)
    let names=itemTags[key]?.names.joined(separator:", ") ?? "No tags"
    gpu.text(gpu.fitted(names,208,12),b.x+19,b.y+top+53,12,muted)
    if itemTags[key] != nil {
        gpu.text("Clear Tags",b.right-79,b.y+top+53,12,tint)
        button(b.child(b.w-89,top+37,80,32)){itemTags[key]=nil}
    }
    if let tag {
        let y=b.y+top+69
        gpu.rect(Box(b.x+15,y,b.w-30,1),stroke)
        gpu.text("Icon for \(tag)",b.x+19,y+14,12,muted)
        for (i,icon) in ([""]+FolderTags.icons).enumerated() {
            let r=Box(b.x+15+i%11*27,y+25+i/11*27,27,27),on=(tagIcons[tag] ?? "")==icon
            let over=button(r){tagIcons[tag]=icon.isEmpty ? nil:icon}
            if on || over {gpu.rect(r.inset(1),on ? tint:hover,7)}
            if icon.isEmpty {gpu.outline(Box(r.cx-6,r.cy-6,12,12),6,on ? 0xffffff:muted,1)}
            else {symbol("tag-"+icon,r.cx,r.cy,16,on ? 0xffffff:ink)}
        }
    }
    let bottom=b.bottom-22
    gpu.rect(Box(b.x+15,bottom-20,b.w-30,1),stroke)
    if folder {
        gpu.rect(b.child(15,239+more,b.w-30,1),stroke)
        for (i,name) in FolderTags.symbols.enumerated() {
            let r=b.child(20+36*(i%8),249+more+38*(i/8),35,35)
            let active=folderSymbols[key]==name
            let over=button(r){folderSymbols[key]=active ? nil:name}
            if active || over {gpu.rect(r,active ? tint:hover,9)}
            symbol(name,r.cx,r.cy,21,active ? 0xffffff:ink)
        }
    }
    let track=Box(b.right-48,bottom-8,30,16)
    let enabled = !on("noTagTint")
    gpu.text("Tint folders based on tags",b.x+19,bottom,13,ink)
    gpu.rect(track,enabled ? tint:colors.track.rgb,8)
    gpu.rect(track.child(enabled ? 15:1,1,14,14),0xffffff,7)
    button(Box(b.x+12,bottom-16,b.w-24,32)){toggle("noTagTint")}
}
/// The bin of the chosen set, full or empty, in its style. Artwork from elsewhere has no full version and stays as it is.
func trashIcon(_ x:Int,_ y:Int,_ size:Int) {
    let worn=desktopIconsStyle["trash"],asset=worn?.asset ?? "trash"
    guard trashFull,asset.hasSuffix("trash") else {gpu.icon("trash",x,y,size);return}
    gpu.face(IconFace(asset:asset+"-full",finish:worn?.finish ?? IconFinish()),x,y,size,dark:dark)
}
