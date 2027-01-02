import PacificNativeKit

var album="", pickedPhoto:Int?
func pictures(_ b:Box) {
    let layout=PicturesLayout(b)
    let left=DesktopLayout.sidebar("pictures")
    if !compactFrames {
        gpu.clipped(b.child(left,0,b.w-left,52)) {gpu.paint(b,colors.bar,Metric.windowRadius)}
    }
    let gallery=b.child(left,52,b.w-left,b.h-52)
    gpu.paint(gallery,colors.pane,compactFrames ? DiminutiveTitleBar.inner:Metric.windowRadius)
    gpu.outline(gallery,compactFrames ? DiminutiveTitleBar.inner:Metric.windowRadius,ink,0.07)
    let groups=shownArt.reduce(into:[String]()){if !$0.contains(artwork[$1].group) {$0.append(artwork[$1].group)}}
    if !album.isEmpty && !groups.contains(album) {album=""}
    let items=shownArt.filter{album=="" || artwork[$0].group==album}
    for (i,name) in (["Pictures"]+groups).enumerated() {
        let row=layout.row(i)
        let on=i==0 ? album=="":name==album
        if on {gpu.paint(row.child(10,0,row.w-20,row.h),colors.chosen,8)}
        symbol(i==0 ? "pictures":"folder",row.x+27,row.cy,18,tint)
        gpu.text(gpu.fitted(name,140,13),row.x+45,row.cy,13,ink,face:on ? .bold:.medium)
        button(row){album=i==0 ? "":name;scroll=0;pickedPhoto=nil}
    }
    let title=album.isEmpty ? "Pictures":album
    if !compactFrames {
        let tools=pictureTools()
        let start=b.w-190-tools.count*32
        let label=gpu.fitted(title,max(0,min(220,start-216)),15,face:.bold)
        let dx=gpu.measure(label,15,face:.bold)
        gpu.text(label,b.x+208,b.y+26,15,ink,face:.bold)
        if start-214-dx>90 {gpu.text("\(items.count) pictures",b.x+214+dx,b.y+26,12,muted)}
        for (i,tool) in tools.enumerated() {
            let hit=b.child(start+i*32,11,30,30)
            let over=button(hit){if tool.enabled {tool.run(hit)}}
            if over && tool.enabled {gpu.rect(hit,ink,7,0.08)}
            gpu.icon(tool.symbol,hit.cx,hit.cy,19,ink,tool.enabled ? 1:0.32)
        }
        smallButton(b.child(b.w-181,12,164,28),"Set as Wallpaper",enabled:pickedPhoto != nil,primary:true) {
            if let idx=pickedPhoto {choosePaper(idx)}
        }
    }
    let grid=layout.grid
    maxScroll=(grid.overflow(items.count)+grid.pitch-1)/grid.pitch
    gpu.clipped(grid.bounds){
        for (i,idx) in items.enumerated() {
            let r=grid.cell(i,scroll:min(grid.overflow(items.count),scroll*grid.pitch))
            if r.bottom<grid.bounds.y || r.y>=grid.bounds.bottom {continue}
            let selected=pickedPhoto==idx
            if selected {gpu.paint(r,colors.fill,9)}
            pictureAreas.append((r.intersection(gpu.clip),idx))
            button(r){
                let now=frame_time()
                if selected && now-lastClick<doubleClickTime { choosePaper(idx) }
                pickedPhoto=idx;lastClick=now;dirty()
            }
            gpu.thumbnail(idx,Box(r.cx-74,r.y+37,148,84),0)
            let name=gpu.fitted(artwork[idx].title,r.w-10,12)
            gpu.text(name,r.cx,r.y+164,12,ink,center:true)
        }
    }
}

let pictureEdits:[(symbol:String,label:String,tool:PhotoTool)]=[
    ("pk-photo-adjust","Adjust a Copy",.edit),("pk-photo-crop","Crop a Copy",.crop),
    ("pk-fine-look-turn","Rotate a Copy Left",.rotate)]
func pictureShortcut(_ key:Int32,_ shift:Bool)->Bool {
    if key==122 || key==90 {turnFiles(back:!shift);return true}
    guard key==0xff08 || key==0xffff,!shift,let i=pickedPhoto else {return false}
    trashPicture(i);return true
}
func pictureTools()->[TitleTool] {
    pictureEdits.map {edit in
        TitleTool(edit.symbol,edit.label,enabled:pickedPhoto != nil){_ in
            if let i=pickedPhoto {editPictureCopy(i,edit.tool)}
        }
    }+[TitleTool("pk-trash","Move to Trash",enabled:canTrashPicture){_ in if let i=pickedPhoto {trashPicture(i)}}]
}
/// Pictures that come with the system stay.
var canTrashPicture:Bool {pickedPhoto.map{artPlaces[$0] != nil} ?? false}
func pictureFileMenu()->[MenuItem] {
    [MenuItem("Quick Look",enabled:pickedPhoto != nil){if let i=pickedPhoto {quickLook("photo:"+String(i))}},.divider,
     MenuItem("Move to Trash","⌘⌫",enabled:canTrashPicture){if let i=pickedPhoto {trashPicture(i)}},.divider,
     MenuItem("Close","⌘W"){closePage("pictures")}]
}
