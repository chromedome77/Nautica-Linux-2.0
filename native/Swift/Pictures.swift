import PacificNativeKit

var album="", pickedPhoto:Int?
func pictures(_ b:Box) {
    let layout=PicturesLayout(b)
    let left=DesktopLayout.sidebar("pictures")
    gpu.clipped(b.child(left,0,b.w-left,52)) {
        gpu.paint(b,colors.bar,Metric.windowRadius)
        gpu.paint(b.child(left,51,b.w-left,1),colors.line)
    }
    let groups=artwork.reduce(into:[String]()){if !$0.contains($1.group) {$0.append($1.group)}}
    let items=artwork.indices.filter{album=="" || artwork[$0].group==album}
    for (i,name) in (["Pictures"]+groups).enumerated() {
        let row=layout.row(i)
        let on=i==0 ? album=="":name==album
        if on {gpu.paint(row.child(10,0,row.w-20,row.h),colors.chosen,8)}
        symbol(i==0 ? "pictures":"folder",row.x+27,row.cy,18,tint)
        gpu.text(gpu.fitted(name,140,13),row.x+45,row.cy,13,ink,face:on ? .bold:.medium)
        button(row){album=i==0 ? "":name;scroll=0;pickedPhoto=nil}
    }
    let title=album.isEmpty ? "Pictures":album
    gpu.text(title,b.x+208,b.y+26,15,ink,limit:220,face:.bold)
    let dx=min(220,gpu.measure(title,15,face:.bold))
    gpu.text("\(items.count) pictures",b.x+214+dx,b.y+26,12,muted)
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
    if let idx=pickedPhoto {
        action(b.child(b.w-181,12,164,28),"Set as Wallpaper"){choosePaper(idx)}
    }
}
