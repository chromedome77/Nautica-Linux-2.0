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
    activeDesktop=next;endRename();outsideLeft();leaveDesktop();frontChosen()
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
    if activeDesktop>old {activeDesktop-=1}
    parked=parked.mapValues{$0>old ? $0-1:$0}
    outsideDesks=outsideDesks.mapValues{$0>old ? $0-1:$0}
}
func desktopChoices()->[MenuItem] {
    func entry(_ i:Int,moving:Bool)->MenuItem {
        var item=MenuItem("Desktop \(i)",checked:i==activeDesktop){switchDesktop(i,moving:moving)}
        item.preview={desktopPreview(i,$0)}
        return item
    }
    var rows=(1...desktopCount).map{entry($0,moving:false)}
    let places=(1...desktopCount).filter{$0 != activeDesktop}.map{entry($0,moving:true)}
    let create=MenuItem("New Desktop",enabled:canAdd){addDesktop(true)}
    rows += [.divider,MenuItem("New Desktop",enabled:canAdd){addDesktop(false)},
             MenuItem("Move Window to",enabled:!page.isEmpty || outsideFront != nil,children:places+[create]),
             MenuItem("Merge Desktop \(activeDesktop)",enabled:desktopCount>1){removeDesktop()},.divider,
             MenuItem("Show All Windows","F3"){showOverview("overview")},
             MenuItem("Switch desktops","⌃⌘←  ⌃⌘→",enabled:false)]
    return rows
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
        stack.removeAll{$0==id};staged.remove(id)
        stashed.removeAll{$0==id};stashed.append(id);parked[id]=destination
        if page==id {endRename();clearInput();barApp="";useWindow(stack.last ?? "")}
    }
    if destination>desktopCount {desktopPapers.add()}
    overviewPicked=id
    dirty()
}

private func desktopPreview(_ i:Int,_ b:Box) {
    let radius=min(8,b.h/8)
    gpu.rect(b,0x303039,radius)
    gpu.desktopPicture(desktopPapers[i],b,radius)
    let ids=i==activeDesktop ? stack:stashed.filter{parked[$0]==i}
    let windows=outsideWindows.filter{w in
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
            if !w.shot.isEmpty && gpu.windowPicture("/run/front/shots/"+w.shot,place) {continue}
            gpu.rect(place,panel,3)
            gpu.icon(app(w.owner).icon,place.cx,place.cy,min(place.h,place.w))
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
