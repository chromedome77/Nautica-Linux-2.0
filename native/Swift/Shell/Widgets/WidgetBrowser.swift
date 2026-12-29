import PacificNativeKit

private(set) var inspectingWidget=false
private var priorGrid:(query:String,offset:Int)?

func allWidgets() {
    inspectingWidget=false
    if let saved=priorGrid {
        scroll=saved.offset
        if !saved.query.isEmpty {focusField="widgets";query=saved.query}
    }
    priorGrid=nil
    dirty()
}
func inspectWidget(_ widget:Widget) {
    if !inspectingWidget {priorGrid=(focusField=="widgets" ? query:"",scroll)}
    inspectingWidget=true
    clearInput()
    choosePreview(widget)
    dirty()
}
func widgetGallery(_ b:Box) {
    if inspectingWidget {widgetInspector(b);return}
    let term=focusField=="widgets" ? query:""
    let grid=WidgetGrid(b,query:term,scroll:scroll)
    maxScroll=grid.overflow
    scroll=grid.offset
    gpu.frost(b,11)
    gpu.rect(b,dark ? 0x191b22:0xf0f2f7,11,dark ? 0.91:0.88)
    let x=b.x+(compactFrames ? 20:86)
    let field=min(228,max(142,b.w/4))
    let search=b.child(b.w-field-100,15,field,29)
    gpu.text("Widget Gallery",x,b.y+21,16,ink,face:.bold)
    let hint=search.x-x<325 ? "Drag to place. Click to enlarge.":"Drag to the desktop, click to enlarge, or use + to add."
    gpu.text(gpu.fitted(hint,search.x-x-10,12),x,b.y+41,12,muted)
    searchBox(search,"widgets","Search Widgets")
    smallButton(b.child(b.w-88,15,70,29),"Done",primary:true,id:ControlID(windowScope("widgets"),"done")){closePage("widgets")}
    gpu.rect(b.child(0,59,b.w,1),ink,0,0.10)
    gpu.clipped(grid.viewport) {
        if grid.tiles.isEmpty {
            symbol("search",grid.viewport.cx,grid.viewport.cy-26,34)
            gpu.text("No Widgets Found",grid.viewport.cx,grid.viewport.cy+12,17,ink,center:true,face:.semibold)
            gpu.text("Try a different name.",grid.viewport.cx,grid.viewport.cy+36,13,muted,center:true)
        }
        for item in grid.tiles where item.caption.bottom>grid.viewport.y && item.preview.bounds.y-8<grid.viewport.bottom {
            widgetTile(item)
        }
        scrollIndicator(grid.viewport.inset(3),grid.offset,grid.overflow,inside:true){scroll=$0}
    }
}

private func widgetTile(_ item:WidgetGrid.Tile) {
    let w=item.widget,b=item.preview.bounds,label=item.caption
    let surface=WidgetSurface(w,b.x,b.y,scale:item.preview.scale,mode:.thumbnail)
    surface.draw()
    let inspect={inspectWidget(w)}
    let start=hits.count
    let over=windowTool(b,"preview-"+w.glyph,"Preview "+w.rawValue,pressable:true){
        widgetPress(w,from:b,click:inspect)
    }
    if hits.count>start {
        hits[start].semantic=inspect
        hits[start].pointer="grab"
    }
    let name=label.child(0,0,label.w-34,label.h)
    let hoverName=button(name){widgetPress(w,click:inspect)}
    let hot=(over || hoverName) && drawing==page && overlay.isEmpty && !asking
    if hot {
        gpu.outline(b.inset(-3),surface.radius+3,tint,0.95)
        gpu.outline(b.inset(-4),surface.radius+4,tint,0.45)
    }
    let title=w.rawValue
    gpu.text(title,name.x+2,name.cy,14,hot ? tint:ink,face:.semibold)
    let end=name.x+gpu.measure(title,14,face:.semibold)+10
    let pinned=desktopWidgets.contains(w)
    if pinned || surface.sample {
        let status=pinned ? "On Desktop":"Sample"
        if end+gpu.measure(status,11,face:.medium)<=name.right {gpu.text(status,end,name.cy,11,muted,face:.medium)}
    }
    let action=item.action
    let adding=windowTool(action,"place-"+w.glyph,(pinned ? "Remove ":"Add ")+title,pressable:true){toggleWidget(w)}
    let active=adding && drawing==page && overlay.isEmpty
    let color=pinned ? (active ? 0xe54441:dark ? 0x55dbae:0x128355):dark && !active ? 0x81bcff:tint
    gpu.rect(action.inset(4),color,12,active ? 1:0.14)
    symbol(pinned ? (active ? "minus":"check-heavy"):"plus",action.cx,action.cy,16,active ? 0xffffff:color)
}

func widgetWheel(_ b:Box,_ lines:Int) {
    if placingWidget || !b.has(pointerX,pointerY) {return}
    if !inspectingWidget {shift(lines*20);return}
    if pointerX<b.x+GalleryPreview.sidebar {shift(lines>0 ? 1:-1);return}
    let preview=GalleryPreview(b,galleryWidget,previewZoom,density:gpu.scale,panX:panX,panY:panY)
    panY=max(0,min(preview.overflowY,preview.panY+(lines>0 ? 48:-48)))
    dirty()
}
func widgetKey(_ key:Int32)->Bool {
    if inspectingWidget {
        if key==0xff1b {allWidgets();return true}
        return false
    }
    if key==0xff1b && focusField=="widgets" {clearInput();dirty();return true}
    if key==0xff0d && focusField=="widgets",let w=WidgetGrid.matches(query).first {
        inspectWidget(w);return true
    }
    switch key {
    case 0xff52,0xff54:shift(key==0xff54 ? 60:-60)
    case 0xff55,0xff56:
        let step=max(60,(windowBox("widgets")?.h ?? 0)-110)
        shift(key==0xff56 ? step:-step)
    case 0xff50,0xff57:shift(key==0xff57 ? maxScroll:-maxScroll)
    default:return false
    }
    return true
}
