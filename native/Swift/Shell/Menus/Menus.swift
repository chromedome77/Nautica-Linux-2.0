import PacificNativeKit

struct MenuItem {
    let title:String, hint:String, enabled:Bool, checked:Bool, children:[MenuItem], action:()->Void
    init(_ title:String,_ hint:String="",enabled:Bool=true,checked:Bool=false,children:[MenuItem]=[],action:@escaping ()->Void={}) {
        self.title=title;self.hint=hint;self.enabled=enabled;self.checked=checked
        self.children=children;self.action=action
    }
    var detailRow:(text:String,color:Int)?
    var swatch:Int?
    var icon:String?
    static let divider=MenuItem("-",enabled:false)
    static let tags=MenuItem("",enabled:false)
    var height:Int {detailRow != nil ? 46:swatch != nil ? 38:title=="-" ? MenuLayout.separator:title.isEmpty ? MenuLayout.tags:MenuLayout.row}
}
var currentMenuName:String {currentMenu}
private var currentMenu="", rootItems=[MenuItem](), activeRow = -1, childRow = -1
private var usingKeys=false, menuScroll=0, menuOverflow=0
func resetMenu() {
    currentMenu="";rootItems=[];activeRow = -1;childRow = -1;usingKeys=false;menuScroll=0;menuOverflow=0
}
func menuMotion() {
    if usingKeys {usingKeys=false;dirty()}
}
func scrollMenu(_ step:Int)->Bool {
    guard !currentMenu.isEmpty,overlay==currentMenu,menuOverflow>0 else {return false}
    menuScroll=min(menuOverflow,max(0,menuScroll+step*MenuLayout.row))
    activeRow = -1;childRow = -1;usingKeys=false;dirty();return true
}
private func invoke(_ item:MenuItem) {
    guard item.enabled && (item.children.isEmpty || item.detailRow != nil) else {return}
    dismissOverlay();resetMenu();item.action()
}
func menuKey(_ key:Int32)->Bool {
    guard !currentMenu.isEmpty,overlay==currentMenu else {return false}
    let children=rootItems.indices.contains(activeRow) ? rootItems[activeRow].children:[]
    let nested=childRow>=0 && !children.isEmpty
    switch key {
    case let arrow where (arrow==0xff51 || arrow==0xff53) && !nested && rootItems.first?.swatch != nil:
        let count=rootItems.prefix{$0.swatch != nil}.count
        if activeRow<count {activeRow=MenuLayout.next(activeRow,by:key==0xff51 ? -1:1,enabled:Array(repeating:true,count:count))}
    case 0xff1b,0xff51:
        if nested {childRow = -1} else if key==0xff1b {dismissOverlay();resetMenu();return true}
    case 0xff52,0xff54:
        let step=key==0xff52 ? -1:1
        if nested {childRow=MenuLayout.next(childRow,by:step,enabled:children.map{$0.enabled})}
        else {activeRow=MenuLayout.next(activeRow,by:step,enabled:rootItems.map{$0.enabled})}
    case 0xff0d,0xff53:
        if nested {
            if key==0xff0d && children.indices.contains(childRow) {invoke(children[childRow]);return true}
        } else if key==0xff0d && rootItems.indices.contains(activeRow) && rootItems[activeRow].detailRow != nil {
            invoke(rootItems[activeRow]);return true
        } else if !children.isEmpty {childRow=MenuLayout.next(-1,by:1,enabled:children.map{$0.enabled})}
        else if key==0xff0d && rootItems.indices.contains(activeRow) {invoke(rootItems[activeRow]);return true}
    default:return false
    }
    usingKeys=true;dirty();return true
}

func windowBox(_ id:String)->Box? {
    // One that has the screen is nowhere while another window is in front.
    if isFull(id) {return showingOverview ? full:id==fullPage ? full.offset(0,barDrop):nil}
    return tiledFrame(id) ?? frames[id]
}
enum MenuSurface {
    case plain, acrylic(TitleBarTheme.Material), frost(Color)
    var colors:MenuColors? {
        switch self {
        case .plain:return nil
        case .acrylic(let m):return MenuColors(on:m,accent:tint,contrast:on("contrast"))
        case .frost(let color):return MenuColors(on:color,accent:tint,contrast:on("contrast"))
        }
    }
    static var window:Self {
        titleTheme != nil || frameAppearance.standardTint ? .acrylic(frameAppearance.material):.plain
    }
}
func menuMaterial(_ b:Box,_ radius:Int,child:Bool=false,paper:Int?=nil,surface:MenuSurface = .window)->MenuColors {
    let contrast=on("contrast")
    gpu.rect(Box(b.x-32,b.y-30,b.w+64,b.h+64),0,radius,dark ? 0.26:0.14,-3)
    if paper==nil,let look=surface.colors {
        gpu.menuSurface(b,radius,surface,look)
        gpu.outline(b,radius,look.text,contrast ? 0.64:0.22)
        return look
    }
    let covered=child || shownStack.contains { id in
        guard let box=windowBox(id)?.intersection(b) else {return false}
        return box.w>0 && box.h>0
    } || (dockBox.intersection(b).w>0 && dockBox.intersection(b).h>0)
    let palette=MenuColors(dark:dark,accent:tint,overWindow:covered,opaque:on("reduceTransparency"),contrast:contrast)
    if let paper {
        let surface=blend(dark ? 0x101217:0xffffff,paper,dark ? 0.10:0.33)
        gpu.acrylic(b,radius,surface,contrast ? 0.90:0.82)
        gpu.outline(b,radius,palette.text,contrast ? 0.64:0.20)
        return palette
    }
    if palette.useWallpaper {gpu.frost(b,radius)}
    gpu.paint(b,palette.background,radius)
    gpu.outline(b,radius,colors.menuline.rgb,contrast ? 0.52:colors.menuline.opacity)
    return palette
}
func drawMenu(_ name:String,_ entries:[MenuItem],minimum:Int=175,paper:Int?=nil,surface requested:MenuSurface = .window) {
    if currentMenu != name {resetMenu();currentMenu=name}
    rootItems=entries
    let dock=name=="dockItem" || name=="dockBar"
    let surface=dock ? dockDesign.menuSurface:requested
    let screen=Box(4,Metric.barHeight,width-8,max(1,height-Metric.barHeight-4))
    func panel(_ items:[MenuItem],at y:Int,parent:Box?=nil) {
        let nested=parent != nil
        let swatches=items.prefix{$0.swatch != nil}.count
        var w=max(nested ? 148:minimum,swatches*38+2*MenuLayout.inset)
        for item in items {
            let suffix=item.children.isEmpty ? item.hint.isEmpty ? 0:gpu.measure(item.hint,13)+22:22
            w=max(w,MenuLayout.label+(item.icon==nil ? 0:24)+gpu.measure(item.title,13)+suffix+MenuLayout.trailing)
        }
        let detailed=items.contains{$0.detailRow != nil}
        let heights=items.map{$0.height}
        // A menu of the Dock stands above its icon, in the middle of it, and stays there while the icons get smaller again.
        var x=menuX,y=y
        if !nested && dock {
            let icon=name=="dockItem" ? dockItems.first{$0.1==dockTarget}?.0:nil
            let depth=Metric.dockFloor+dockHeight
            if dockEdge == .bottom {
                (x,y)=MenuLayout.overDock(center:icon?.cx ?? menuX,top:min(icon?.y ?? height,height-depth),width:min(362,w),heights:heights)
            } else {
                x=dockEdge == .left ? depth+6:width-depth-min(362,w)-6
                y=(icon?.cy ?? menuY)-heights.reduce(10,+)/2
            }
        }
        func layout()->MenuLayout {
            MenuLayout(screen:screen,x:x,y:y,width:detailed ? min(432,max(280,screen.w-214)):min(362,w),heights:heights,parent:parent,scroll:nested ? 0:menuScroll,swatches:swatches,trailing:menuTrailing)
        }
        var plan=layout()
        if !nested {
            menuOverflow=plan.overflow
            if usingKeys && plan.rows.indices.contains(activeRow) && plan.overflow>0 {
                let box=plan.rows[activeRow]
                menuScroll+=min(0,box.y-plan.frame.y-5)+max(0,box.bottom-plan.frame.bottom+5)
                menuScroll=min(plan.overflow,max(menuScroll,0));plan=layout()
            }
        }
        let b=plan.frame, palette=menuMaterial(b,paper==nil ? 6:11,child:nested,paper:paper,surface:surface)
        if !nested && !usingKeys,let hover=plan.rows.firstIndex(where:{$0.has(pointerX,pointerY)}) {
            activeRow=hover;childRow = -1
        }
        button(b){}
        let content=Box(b.x,b.y+5,b.w,b.h-10)
        gpu.clipped(content) {
            for (i,entry) in items.enumerated() {
                let box=plan.rows[i]
                if box.intersection(content).h==0 {continue}
                if let rgb=entry.swatch {
                    let over=button(box){invoke(entry)}
                    let circle=Box(box.cx-13,box.cy-13,26,26)
                    gpu.rect(circle,rgb,13)
                    gpu.outline(circle,13,0,on("contrast") ? 0.5:0.18)
                    if entry.checked {
                        let x=Double(box.cx),y=Double(box.cy),ink=MenuColors.luminance(rgb)>0.18 ? 0:0xffffff
                        gpu.stroke(x-5,y,x-1,y+4,2,ink)
                        gpu.stroke(x-1,y+4,x+6,y-4,2,ink)
                    }
                    if usingKeys ? activeRow==i:over {gpu.outline(circle.inset(-3),16,palette.highlight)}
                    continue
                }
                if entry.title=="-" {
                    gpu.rect(Box(b.x+14,box.cy,b.w-28,1),palette.text,0,on("contrast") ? 0.33:0.14)
                    continue
                }
                if entry.title.isEmpty {tagPalette(selectedItem,box,quick:true);continue}
                let over=button(box) {
                    guard entry.enabled else {return}
                    if entry.children.isEmpty || (entry.detailRow != nil && pointerX<box.right-30) {invoke(entry)}
                    else {activeRow=i;childRow = -1}
                }
                if nested && over && !usingKeys {childRow=i}
                let active=entry.enabled && (usingKeys ? (nested ? childRow:activeRow)==i:over || (!nested && !entry.children.isEmpty && i==activeRow))
                let fg=active ? palette.selected:entry.enabled ? palette.text:palette.disabled
                let detail=active || !entry.enabled ? fg:palette.secondary
                if active {gpu.rect(box,palette.highlight,4)}
                if let row=entry.detailRow {
                    let x=b.x+MenuLayout.label,end=b.right-36,span=max(0,end-x)
                    let hint=gpu.fitted(entry.hint,span*2/3,12)
                    let hintWidth=gpu.measure(hint,12)
                    gpu.dot(Double(b.x+16),Double(box.cy-9),4,active ? fg:row.color)
                    gpu.text(gpu.fitted(entry.title,max(0,span-hintWidth-10),13,face:.semibold),x,box.cy-9,13,fg,face:.semibold)
                    gpu.text(hint,end-hintWidth,box.cy-9,12,detail)
                    gpu.text(gpu.fittedMiddle(row.text,span,12),x,box.cy+9,12,detail)
                    gpu.text("▶",b.right-24,box.cy,10,fg)
                    continue
                }
                if entry.checked {symbol("check",b.x+17,box.cy,13,fg)}
                let right=b.right-MenuLayout.trailing
                let suffix=entry.children.isEmpty ? entry.hint:"▶"
                let size=entry.children.isEmpty ? 13:10
                let hintWidth=gpu.measure(suffix,size)
                if !suffix.isEmpty {gpu.text(suffix,right-hintWidth,box.cy,size,detail)}
                var x=b.x+MenuLayout.label
                if let icon=entry.icon {
                    gpu.icon(icon,x+10,box.cy,20)
                    x+=24
                }
                gpu.text(gpu.fitted(entry.title,max(0,right-x-hintWidth-(suffix.isEmpty ? 0:12)),13),x,box.cy,13,fg)
            }
        }
        if !nested && items.indices.contains(activeRow) && items[activeRow].enabled && !items[activeRow].children.isEmpty && (!usingKeys || childRow>=0) {
            panel(items[activeRow].children,at:plan.rows[activeRow].y-5,parent:b)
        }
    }
    if !usingKeys {childRow = -1}
    panel(entries,at:menuY)
}

let editRows=["Undo","Redo","-","Cut","Copy","Paste","Paste and Match Style","-","Select All","Find…"]
func commandMenu(_ current:String,_ rows:[String])->[MenuItem] {
    let menu=current=="contextEdit" ? "Edit":current
    var keys=["Undo":"⌘Z","Redo":"⇧⌘Z","Cut":"⌘X","Copy":"⌘C","Paste":"⌘V","Paste and Match Style":"⇧⌘V","Select All":"⌘A","Find…":"⌘F",
              "Show Drafts":"⇧⌘D","Hide Drafts":"⇧⌘D","Find in Code…":"⌘F","Find and Replace…":"⌥⌘F","Find Next":"⌘G","Find Previous":"⇧⌘G",
              "New":"⌘N","New Finder Window":"⌘N","New Document":"⌥⌘N","New Folder":"⇧⌘N","Open…":"⌘O","Open":"⌘O","Get Info":"⌘I","Add to Sidebar":"⌃⌘T","Quick Look":"⌘Y","Duplicate":"⌘D","Move to Trash":"⌘⌫","Empty Trash…":"⇧⌘⌫",
              "Save":"⌘S","Save As…":"⇧⌘S","New Tab":"⌘T","Rename":"F2","Show View Options":"⌘J",
              "as Icons":"⌘1","as List":"⌘2","as Columns":"⌘3","as Gallery":"⌘4","Minimize":"⌘M","Close Window":"⌘W","Close":"⌘W","Show All Windows":"F3","Show Desktop":"F11"]
    if menu=="File" && isFinder(page) && tabs.tabs.count>1 {
        keys["Close Tab"]="⌘W";keys["Close Window"]="⇧⌘W"
    }
    let windows=menuWindows(),fixed=rows.count-windows.count
    return rows.enumerated().map { index,row in
        if current=="Window" && index>=fixed {
            let id=windows[index-fixed]
            return MenuItem(row,checked:id==page){openPage(id)}
        }
        if current=="recent" {let key=recentKeys[index];return MenuItem(row){enterFolder(key)}}
        if row=="-" {return .divider}
        if current=="system" && row=="Recent Items" {
            return MenuItem(row,enabled:!recentKeys.isEmpty,children:recentKeys.prefix(10).map { key in MenuItem(itemTitle(key)){enterFolder(key)} })
        }
        let checked=(menu=="sort" && row==fileSort) || (menu=="groupBy" && row==fileGroup) || (menu=="viewMode" && index==finderView.rawValue)
        let hint=["Edit","File","View","viewMode","tools","Window"].contains(menu) ? keys[row] ?? "":""
        return MenuItem(row,hint,enabled:!disabledAction(menu,row),checked:checked){activateMenu(menu,row)}
    }
}
