import PacificNativeKit

private(set) var activeDesktop=1
var desktopPapers=DesktopWallpapers(keys:[])
var desktopCount:Int {desktopPapers.count}
var desktopStrip:DesktopStrip {DesktopStrip(full,count:desktopCount)}
private var canAdd:Bool {desktopCount<DesktopWallpapers.limit}
private var canChange:Bool {!asking && !alerting && pending==nil && activeFileSheet==nil}
private var parked=[String:Int](),outsideDesks=[Int:Int]()
func parkedDesktop(_ id:String)->Int? {parked[id]}
func forgetDesktop(_ id:String) {parked[id]=nil}
func followWindow(_ id:String) {
    if let target=parked[id] {switchDesktop(target)}
}
func followOutside(_ n:Int) {
    if let target=outsideDesks[n] {switchDesktop(target)}
}
func reconcileDesktops() {
    let live=Set(outsideWindows.map(\.number))
    outsideDesks=outsideDesks.filter{live.contains($0.key)}
    for w in outsideWindows where w.active && !w.minimized {outsideDesks[w.number]=nil}
}

// The per-desktop stack is independent of Hide, Minimize and Stage Manager.
func switchDesktop(_ next:Int,moving:Bool=false) {
    guard (1...desktopCount).contains(next),next != activeDesktop,canChange else {return}
    if overlay=="overview" {overviewPicked="desktop"}
    let id=moving && outsideFront==nil ? page:""
    let keep=moving ? outsideFront?.number:nil
    let away=stack.filter{$0 != id}
    for key in away {parked[key]=activeDesktop}
    let returning=stashed.filter{parked[$0]==next}
    for key in returning {parked[key]=nil}
    stashed.removeAll{returning.contains($0)}
    stashed+=away
    stack=returning+(id.isEmpty ? []:[id])
    let hide=outsideWindows.filter{!$0.minimized && $0.number != keep && outsideDesks[$0.number]==nil}.map(\.number)
    for n in hide {outsideDesks[n]=activeDesktop}
    let show=outsideWindows.map(\.number).filter{outsideDesks[$0]==next}
    for n in show {outsideDesks[n]=nil}
    tellOutside("hide",hide)
    tellOutside("show",show)
    activeDesktop=next
    if !id.isEmpty {rememberPlacement(id,appID(id))}
    endRename();outsideLeft();leaveDesktop();frontChosen()
    overlay="";barApp="";clearInput();useWindow(stack.last ?? "")
    if !page.isEmpty {touch(appID(page));raisePanes(stack.count)}
    dirty()
}

private func addDesktop(_ moving:Bool) {
    guard canAdd,canChange else {return}
    desktopPapers.add()
    switchDesktop(desktopCount,moving:moving)
}
private func removeDesktop() {
    let old=activeDesktop
    guard desktopCount>1,canChange else {return}
    let destination=old==1 ? 2:old-1
    for key in stack {parked[key]=destination}
    stashed+=stack;stack=[]
    for w in outsideWindows where !w.minimized && outsideDesks[w.number]==nil {outsideDesks[w.number]=destination}
    switchDesktop(destination)
    desktopPapers.remove(old)
    forgetPlacementDesktop(old)
    if activeDesktop>old {activeDesktop-=1}
    parked=parked.mapValues{$0>old ? $0-1:$0}
    outsideDesks=outsideDesks.mapValues{$0>old ? $0-1:$0}
}
private var moveWindow=false,desktopFocus:Int?
private var columns:Int {desktopCount<=3 ? desktopCount:(desktopCount+1)/2}
private var canMove:Bool {!page.isEmpty || outsideFront != nil}

func showDesktops(_ center:Int) {
    moveWindow=false
    desktopFocus=nil
    popup("desktops",center,Metric.barHeight+3)
}
private enum DesktopTool:String,CaseIterable {
    case overview="grid",move="move-window",merge="minus",add="plus"
    var enabled:Bool {
        switch self {
        case .overview:return true
        case .move:return canMove
        case .merge:return !moveWindow && desktopCount>1
        case .add:return canAdd
        }
    }
}
private func chooseDesktopItem(_ index:Int) {
    let carry=moveWindow && canMove
    if index<desktopCount {
        dismissOverlay()
        switchDesktop(index+1,moving:carry)
        return
    }
    let tools=DesktopTool.allCases,offset=index-desktopCount
    guard tools.indices.contains(offset),tools[offset].enabled else {return}
    if tools[offset] == .move {
        moveWindow.toggle()
        desktopFocus=nil
        dirty()
        return
    }
    dismissOverlay()
    switch tools[offset] {
    case .overview:showOverview("overview")
    case .merge:removeDesktop()
    case .add:addDesktop(carry)
    case .move:break
    }
}
func desktopPickerMotion() {
    if overlay=="desktops",desktopFocus != nil {desktopFocus=nil;dirty()}
}
func desktopPickerKey(_ key:Int32)->Bool {
    guard overlay=="desktops" else {return false}
    let n=desktopCount,selected=desktopFocus ?? activeDesktop-1
    let enabled=Array(repeating:true,count:n)+DesktopTool.allCases.map(\.enabled)
    switch key {
    case 0xff1b where moveWindow:moveWindow=false;desktopFocus=nil
    case 0xff0d,32:chooseDesktopItem(selected)
    case 0xff51,0xff53,0xff09,0xfe20:
        let back=key==0xff51 || key==0xfe20 || (key==0xff09 && shift_pressed() != 0)
        desktopFocus=MenuLayout.next(selected,by:back ? -1:1,enabled:enabled)
    case 0xff54:
        if selected>=n {desktopFocus=min(selected-n,columns-1)}
        else if selected+columns<n {desktopFocus=selected+columns}
        else {
            let tool=n+selected%columns
            desktopFocus=enabled[tool] ? tool:n
        }
    case 0xff52:
        if selected>=n {desktopFocus=min(n-1,((n-1)/columns)*columns+min(selected-n,columns-1))}
        else {desktopFocus=selected<columns ? n:selected-columns}
    default:return false
    }
    dirty();return true
}

func desktopPicker() {
    let n=desktopCount,cols=columns,rows=(n+cols-1)/cols
    let gap=14,pad=14
    let w=min(cols==1 ? 176:140,(width-2*pad-16-(cols-1)*gap)/cols)
    let h=min(w*height/max(1,width),(height-120)/rows,98)
    let span=cols*(w+gap)-gap+2*pad
    let b=Box(max(8,min(width-span-8,menuX-span/2)),menuY,span,pad+(h+gap)*rows+43)
    let palette=menuMaterial(b,14)
    button(b){}
    let blue=colors.accent("blue")
    func item(_ rect:Box,_ index:Int)->Bool {
        let over=button(rect){chooseDesktopItem(index)}
        return desktopFocus.map{$0==index} ?? over
    }
    for i in 0..<n {
        let row=i/cols,count=min(cols,n-row*cols)
        let x=(b.w-count*(w+gap)+gap)/2+(i%cols)*(w+gap)
        let tile=b.child(x,pad+row*(h+gap),w,h)
        let over=item(tile.inset(-4),i),current=i+1==activeDesktop
        if current || over {
            gpu.rect(tile.inset(-4),current ? blue:palette.text,11,current ? 1:0.38)
            gpu.rect(tile.inset(-1),0x20232a,9)
        }
        desktopPreview(i+1,tile)
        if current && over && desktopFocus != nil {gpu.outline(tile,8,0xffffff,1)}
        if moveWindow && canMove && !current {
            gpu.rect(tile,0x11151a,8,over ? 0.19:0.38)
            symbol("move-window",tile.cx,tile.cy,24,0xffffff)
        }
    }
    gpu.rect(Box(b.x+12,b.bottom-43,b.w-24,1),palette.text,0,0.15)
    for (i,tool) in DesktopTool.allCases.enumerated() {
        let key=Box(b.cx-80+i*40,b.bottom-37,40,32)
        let over=tool.enabled && item(key,n+i)
        let selected=tool == .move && moveWindow && canMove
        if over || selected {gpu.rect(key.child(2,0,36,32),selected ? blue:palette.text,8,selected ? 1:0.11)}
        symbol(tool.rawValue,key.cx,key.cy,19,selected ? 0xffffff:tool.enabled ? palette.text:palette.disabled)
    }
}
func desktopShortcut(_ key:Int32)->Bool {
    guard key==0xff51 || key==0xff53,terminal_modifiers()&14==12 else {return false}
    stepDesktop(key==0xff51 ? -1:1,moving:shift_pressed() != 0)
    return true
}
func stepDesktop(_ by:Int,moving:Bool) {
    guard overlay.isEmpty,!pointerDown,!alerting,pending==nil,!asking,activeFileSheet==nil else {return}
    switchDesktop((activeDesktop-1+desktopCount+by)%desktopCount+1,moving:moving)
}

func parkedOutside(_ number:Int)->Int? {outsideDesks[number]}

/// Puts it on another desktop and leaves the person where they are.
func parkWindow(_ id:String,_ desktop:Int) {
    stack.removeAll{$0==id};staged.remove(id)
    stashed.removeAll{$0==id};stashed.append(id);parked[id]=desktop
    if page==id {endRename();clearInput();barApp="";useWindow(stack.last ?? "")}
}
/// Where windows can work without being in the way: an empty desktop, or a new one. With all eight in use, this one.
func quietDesktop()->Int {
    let used=Set(parked.values).union(outsideDesks.values)
    if let free=(1...desktopCount).first(where:{$0 != activeDesktop && !used.contains($0)}) {return free}
    guard canAdd else {return activeDesktop}
    desktopPapers.add();return desktopCount
}

// A drop moves just the chosen window. Keep the overview and its source desktop open.
func moveOverviewWindow(_ id:String,to destination:Int) {
    guard overlay=="overview",canChange,destination != activeDesktop,
          (1...min(DesktopWallpapers.limit,desktopCount+1)).contains(destination) else {return}
    if let w=outsideTile(id) {
        guard !w.minimized,outsideDesks[w.number]==nil else {return}
        outsideDesks[w.number]=destination
        if outsideFront?.number==w.number {outsideLeft()}
        tellOutside("hide",[w.number])
    } else {
        guard stack.contains(id) || staged.contains(id),parked[id]==nil,questions[id]==nil else {return}
        parkWindow(id,destination)
    }
    if destination>desktopCount {desktopPapers.add()}
    if parked[id] != nil {rememberPlacement(id,appID(id))}
    overviewPicked=id
    dirty()
}

private func desktopPreview(_ i:Int,_ b:Box) {
    let radius=min(8,b.h/8)
    gpu.rect(b,0x303039,radius)
    gpu.desktopPicture(desktopPapers[i],b,radius)
    let ids=i==activeDesktop ? stack:stashed.filter{parked[$0]==i}
    let windows=outsideWindows.filter{w in
        guard !w.shot.isEmpty else {return false}
        if let number=outsideDesks[w.number] {return number==i}
        return i==activeDesktop && !w.minimized
    }
    let frame=b.inset(max(2,b.h/18))
    gpu.clipped(frame) {
        for id in ids.suffix(6) {
            guard let box=windowBox(id) else {continue}
            let place=frame.child(box.x*frame.w/width,box.y*frame.h/height,max(1,box.w*frame.w/width),max(1,box.h*frame.h/height))
            gpu.drawMiniature(id,place)
        }
        for (j,w) in windows.suffix(4).enumerated() {
            let place=frame.child((2+j)*frame.w/10,(2+j)*frame.h/10,frame.w/2,frame.h/2)
            _=gpu.windowPicture("/run/front/shots/"+w.shot,place)
        }
    }
    gpu.outline(b,radius,0xffffff,0.32)
}

func overviewDesktops(_ dragging:String?) {
    let strip=desktopStrip
    let target=dragging==nil ? nil:strip.target(pointerX,pointerY,from:activeDesktop)
    if !on("reduceTransparency") {gpu.frost(strip.band,0)}
    gpu.rect(strip.band,0x12141a,0,on("reduceTransparency") ? 1:0.74)
    gpu.rect(strip.band.child(0,strip.band.h-1,width,1),0xffffff,0,0.14)
    button(strip.band){overlay=""}
    for (offset,b) in strip.previews.enumerated() {
        let i=offset+1,active=i==activeDesktop,drop=i==target
        let over=button(strip.cell(offset)){if active {overlay=""} else {switchDesktop(i)}}
        if active || drop || over && dragging==nil {
            gpu.rect(b.inset(-4),drop ? 0x4edc97:active ? 0x238afe:0xffffff,12)
            gpu.rect(b.inset(-1),0x19191d,9)
        }
        desktopPreview(i,b)
        gpu.text(b.w<74 ? String(i):"Desktop \(i)",b.cx,b.bottom+17,13,0xffffff,center:true,alpha:active || over ? 1:0.82,face:active ? .semibold:.medium)
    }
    if let add=strip.add {
        let over=button(add){addDesktop(false)}
        gpu.rect(add,target==desktopCount+1 ? 0x1eaf75:over ? 0x087aff:0x0867d9,12)
        gpu.text("+",add.cx,add.cy-1,29,0xffffff,center:true)
    }
    if let id=dragging {
        let ghost=Box(max(4,min(width-134,pointerX-65)),min(height-86,target==nil ? pointerY+12:strip.band.bottom+8),130,82)
        if isOutsideTile(id) {drawOutside(id,ghost)} else {gpu.drawMiniature(id,ghost)}
    }
}
