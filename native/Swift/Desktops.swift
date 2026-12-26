import PacificNativeKit

private(set) var activeDesktop=1
var desktopCount:Int {min(8,max(1,number("desktopCount",2)))}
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
    guard (1...desktopCount).contains(next),next != activeDesktop,
          !asking,!alerting,pending==nil else {return}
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
    guard desktopCount<8 else {return}
    prefs["desktopCount"]=String(desktopCount+1)
    switchDesktop(desktopCount,moving:moving)
}
private func removeDesktop() {
    let old=activeDesktop
    guard desktopCount>1 else {return}
    let destination=old==1 ? 2:old-1
    for key in stack {parked[key]=destination}
    stashed+=stack;stack=[]
    for w in outsideWindows where !w.minimized {outsideDesks[w.number]=destination}
    switchDesktop(destination)
    prefs["desktopCount"]=String(desktopCount-1)
    if activeDesktop>old {activeDesktop-=1}
    parked=parked.mapValues{$0>old ? $0-1:$0}
    outsideDesks=outsideDesks.mapValues{$0>old ? $0-1:$0}
}
func desktopChoices()->[MenuItem] {
    var rows=(1...desktopCount).map{i in MenuItem("Desktop \(i)",checked:i==activeDesktop){switchDesktop(i)}}
    let places=(1...desktopCount).filter{$0 != activeDesktop}.map{i in MenuItem("Desktop \(i)"){switchDesktop(i,moving:true)}}
    let create=MenuItem("New Desktop",enabled:desktopCount<8){addDesktop(true)}
    rows += [.divider,MenuItem("New Desktop",enabled:desktopCount<8){addDesktop(false)},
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
func overviewDesktops() {
    let pitch=min(104,(width-60)/desktopCount)
    let row=Box((width-pitch*desktopCount-36)/2,Metric.barHeight+10,pitch*desktopCount+36,34)
    gpu.rect(row,0x17171a,10,0.88)
    for i in 1...desktopCount {
        let cell=row.child(4+(i-1)*pitch,4,pitch-2,26)
        if i==activeDesktop {gpu.rect(cell,0x0867d9,7)}
        gpu.text(pitch<82 ? String(i):"Desktop \(i)",cell.cx,cell.cy,13,0xffffff,center:true)
        button(cell){if i==activeDesktop {overlay=""} else {switchDesktop(i)}}
    }
    let add=row.child(row.w-33,2,31,30)
    gpu.text("+",add.cx,add.cy,20,0xffffff,center:true,alpha:desktopCount<8 ? 1:0.4)
    button(add){addDesktop(false)}
}
