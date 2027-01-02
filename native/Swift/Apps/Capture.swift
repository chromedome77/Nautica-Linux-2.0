import Dispatch
import FoundationEssentials
import PacificNativeKit
import Glibc

// Screenshots as on a Mac. In a login session front_service.py takes them from the real screen, with the windows of all apps.
// Elsewhere only Native's own drawing can be read back.
//   ⇧⌘3 the whole screen, ⇧⌘4 an area that you drag (Space: a window instead), ⇧⌘5 or Print Screen the capture bar.
//   With ⌃ held as well, the picture goes to Native's clipboard instead of a folder. Escape cancels.
// A new picture waits in the lower right corner for a few seconds. Drag to copy the saved file, or click for Quick Look.

let captureFolders=["Desktop","Documents","Screenshots","Pictures"]
let captureTimers=[(0,"None"),(5,"5 Seconds"),(10,"10 Seconds")]
var captureFolder:String {prefs["captureFolder"] ?? "Desktop"}
/// The folder that Native's clipboard keeps pictures in.
private let clipFolder="Clipboard"
private let encoder=DispatchQueue(label:"Pacific.capture",qos:.utility)
private let captureLock=DispatchSemaphore(value:1)
private struct Taken {let ok:Bool,name:String,folder:String,thumb:[UInt8],w:Int,h:Int}
private var taken:Taken?
private var target:(box:Box,window:String,folder:String,at:Double)?

/// A picture of the whole screen from the window server, and what lay where in it, front first.
private final class Shot {
    enum Item {case pane(Int),window(Int,Box)}
    let w:Int,h:Int,pixels:UnsafePointer<UInt8>,items:[Item]
    private let map:UnsafeMutableRawPointer,length:Int
    init?(_ rows:[[String]]) {
        guard let head=rows.first,head.count==4,let w=Int(head[2]),let h=Int(head[3]),(1...16384).contains(w),(1...16384).contains(h),
              !head[1].isEmpty,!head[1].contains("/") else {return nil}
        let fd=open("/run/front/shots/"+head[1],O_RDONLY|O_CLOEXEC|O_NOFOLLOW)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        let size=Int(lseek(fd,0,SEEK_END))
        guard size>w*h*3,size<w*h*3+64,let map=mmap(nil,size,PROT_READ,MAP_PRIVATE,fd,0),map != MAP_FAILED else {return nil}
        self.map=map;length=size;self.w=w;self.h=h
        pixels=UnsafePointer((map+(size-w*h*3)).assumingMemoryBound(to:UInt8.self))
        // The window server may count in other points than Native.
        let native=rows.dropFirst().first{$0.count==5 && $0[0]=="native"}?.compactMap{Int($0)} ?? []
        let nw=native.count==4 ? max(1,native[2]):width,nh=native.count==4 ? max(1,native[3]):height
        items=rows.dropFirst().compactMap {r in
            let n=r.dropFirst().compactMap{Int($0)}
            if r[0]=="pane",n.count==1 {return .pane(n[0])}
            guard r[0]=="window",n.count==5 else {return nil}
            return .window(n[0],Box(n[1]*width/nw,n[2]*height/nh,n[3]*width/nw,n[4]*height/nh))
        }
    }
    deinit {munmap(map,length)}
    /// A place on the screen in pixels of this picture.
    func area(_ b:Box)->Box {
        let l=b.x*w/width,t=b.y*h/height
        return Box(l,t,b.right*w/width-l,b.bottom*h/height-t)
    }
}
/// What waits for a picture of the screen: when it is asked for, when it was, and what comes then.
private var waitingShot:(from:Double,asked:Double?,then:(Shot?)->Void)?
/// The screen as it was when choosing began. It stands behind the crosshair, so the windows of other apps stay in sight.
private var frozen:Shot? {didSet {if frozen == nil && oldValue != nil {gpu.dropShot()}}}
var captureCovers:Bool {choosing != nil || (captureBar && frozen != nil && mode == .portion)}
/// While this is true, the app that was in front has to wait for the keyboard.
var capturing:Bool {choosing != nil || captureBar || waitingShot != nil || target != nil}

/// The time that a frame without the capture tools needs to reach the screen: through Native's own window server and the one around it.
private let settling=0.1
private func screenShot(after delay:Double,_ then:@escaping (Shot?)->Void) {
    guard ownsSeat else {then(nil);return}
    waitingShot=(frame_time()+delay,nil,then)
    wake(after:delay+0.005);dirty()
}
private func shotTick() {
    guard let w=waitingShot else {return}
    let now=frame_time()
    if let asked=w.asked {
        if now-asked>3 {waitingShot=nil;w.then(nil)}
    } else if now>=w.from {
        if sendSetting("front","shoot;") {waitingShot!.asked=now;wake(after:3.05)} else {waitingShot=nil;w.then(nil)}
    }
}
func receiveScreen() {
    let shot=Shot(readRows("/run/front/screen"))
    _=sendSetting("front","seen;")
    guard let w=waitingShot,w.asked != nil else {return}
    waitingShot=nil;w.then(shot);dirty()
}
/// Keeps the screen as it is now and goes on. What Native still shows of the last capture disappears first.
private func freeze(_ settle:Bool,_ then:@escaping ()->Void) {
    let shown=settle || captureBar || thumb != nil || overlay.hasPrefix("capture")
    captureBar=false;thumb=nil
    if overlay.hasPrefix("capture") {overlay=""}
    screenShot(after:shown ? settling:0) {shot in
        frozen=shot
        if let s=shot {gpu.loadShot(s.pixels,s.w,s.h)}
        then()
    }
}
private var saving=false

/// What the person is doing with the capture tools right now.
var captureBar=false
private var choosing:CaptureMode?, dragFrom:(Int,Int)?, hovered:String?
private var toClipboard=false
private var portion:Box?, portionGrab:(edges:WindowEdges,start:Box,x:Int,y:Int)?
/// The pointer while choosing: a crosshair for an area. A window is chosen with a camera, drawn by Native itself.
var capturePointer:String {choosing == .portion ? "crosshair":choosing == .window ? "none":""}
private var thumb:(name:String,folder:String,w:Int,h:Int,pixels:[UInt8],since:Double,leaving:Double?)?
private var thumbSerial=0

private var mode:CaptureMode {
    get {CaptureMode(rawValue:prefs["captureMode"] ?? "") ?? .portion}
    set {prefs["captureMode"]=newValue.rawValue}
}
private var showThumb:Bool {!on("captureNoThumb")}
private var remember:Bool {!on("captureForget")}
private var place:String {reviewShot != nil ? "Screenshots":toClipboard ? clipFolder:captureFolder}
private var reviewShot:((String,Box)->Void)?
private var reviewArea=Box(0,0,0,0)
func selectForReview(_ done:@escaping (String,Box)->Void) {
    guard !capturing,!saving,!alerting,pending==nil else {complain("Finish the current capture first.");return}
    closePage("uifix")
    reviewShot=done
    choose(.portion,settle:true)
}
private func finishReviewShot(_ path:String="") {
    guard let done=reviewShot else {return}
    reviewShot=nil
    openPage("uifix")
    if !path.isEmpty {done(path,reviewArea)}
}

private func wake(after seconds:Double) {encoder.asyncAfter(deadline:.now()+seconds){pixels_ready()}}

// MARK: Starting

/// The old entry: the whole desktop, or the front window.
func scheduleCapture(_ front:Bool) {
    guard reviewShot==nil else {return}
    if front {
        guard !page.isEmpty,let b=windowBox(page) else {complain("Open a window to capture.");dirty();return}
        take(b,window:page)
    } else {take(full)}
}
/// ⇧⌘3, ⇧⌘4 and ⇧⌘5. `clipboard` is ⌃ held as well.
func captureKey(_ number:Int,clipboard:Bool) {
    // A new shortcut starts over: the bar and its menu go, so that they aren't in the picture.
    if pending != nil || alerting || reviewShot != nil {return}
    if waitingShot != nil || target != nil {return}
    let bar=captureBar || overlay.hasPrefix("capture")
    captureBar=false
    if overlay.hasPrefix("capture") {overlay=""}
    toClipboard=clipboard
    switch number {
    case 3:endChoosing();take(full,settle:bar ? settling:0)
    case 4:choose(.portion,settle:bar)
    default:openCaptureBar(settle:bar)
    }
}
func openCaptureBar(settle:Bool=false) {
    guard reviewShot==nil else {return}
    endChoosing();toClipboard=false
    if overlay != "" && !overlay.hasPrefix("capture") {overlay=""}
    guard waitingShot == nil else {return}
    freeze(settle) {
        captureBar=true
        if mode == .portion && (portion == nil || !remember) {portion=defaultPortion()}
        dirty()
    }
}
private func defaultPortion()->Box {
    let w=width*2/5,h=height*2/5
    return Box((width-w)/2,(height-h)/2,w,h)
}
private func choose(_ next:CaptureMode,from start:(Int,Int)?=nil,settle:Bool=false) {
    func begin() {choosing=next;dragFrom=start;hovered=nil;settlePointer();dirty()}
    // A drag that begins beside the area of the bar can't wait for a new picture.
    if start != nil {captureBar=false;thumb=nil;begin();return}
    // The last picture is saved already. Its thumbnail goes, as on a Mac, so that it isn't in the next one.
    freeze(settle,begin)
}
private func endChoosing() {
    choosing=nil;dragFrom=nil;hovered=nil;portionGrab=nil;frozen=nil
    settlePointer()
}
func cancelCapture()->Bool {
    guard choosing != nil || captureBar || (waitingShot != nil && target == nil) else {return false}
    waitingShot=nil
    endChoosing();captureBar=false;finishReviewShot()
    if overlay.hasPrefix("capture") {overlay=""}
    dirty();return true
}
private func take(_ box:Box,window:String="",delay:Int=0,settle:Double=0) {
    guard !saving,target==nil else {complain("A capture is already in progress.");return}
    let b=box.intersection(full)
    guard b.w>0,b.h>0 else {return}
    // The thumbnail of the last one leaves first, so that it isn't in the new picture.
    let shown=thumb != nil || delay>0 || settle>0
    thumb=nil
    let at=frame_time()+Double(delay)
    target=(b,window,place,at)
    for s in 0...delay {wake(after:Double(s)+0.02)}
    // One of Native's own windows is read back as it was drawn, also where another one covers it.
    if ownsSeat && (window.isEmpty || isOutside(window)) {
        screenShot(after:Double(delay)+max(settle,shown ? settling:0)) {shot in
            guard let t=target else {return}
            guard mayCapture(t.window) else {refuse();return}
            guard let s=shot else {target=nil;finishReviewShot();complain("Couldn’t take a picture of the screen.");dirty();return}
            save(s,t.box,window:t.window,folder:t.folder)
        }
    }
    dirty()
}
/// A window of another app, by its number in OutsideWindows.swift.
private func isOutside(_ id:String)->Bool {id.hasPrefix("outside-")}
/// A sheet that may hold a password, or a question, is never captured.
private func mayCapture(_ window:String)->Bool {
    (window.isEmpty || isOutside(window) || page==window) && overlay != "networkSheet" && overlay != "firewallSheet" && pending==nil && !alerting
}
private func refuse() {target=nil;finishReviewShot();message="Capture cancelled.";dirty()}
/// Cuts the area out and writes it, away from the drawing.
private func save(_ s:Shot,_ box:Box,window:String,folder:String) {
    store(window,folder,box.w<width,s.area(box)) {capturePart(s.pixels,s.w,s.h,s.area(box))}
}

// MARK: Reading the pixels

func checkCapture(){
    shotTick()
    guard saving else {return}
    captureLock.wait();let done=taken;taken=nil;captureLock.signal()
    guard let done=done else {return}
    target=nil;saving=false
    guard done.ok else {finishReviewShot();complain("Couldn’t save this screenshot.");return}
    refreshNativeFiles()
    if reviewShot != nil {finishReviewShot(done.folder+"/"+done.name)}
    else if done.folder==clipFolder {
        let path=done.folder+"/"+done.name
        copyFiles([path]);message="The screenshot is on the clipboard. Paste it in Finder, on the desktop or in another app."
    } else if showThumb {
        thumbSerial+=1
        thumb=(done.name,done.folder,done.w,done.h,done.thumb,frame_time(),nil)
        wake(after:0.02);wake(after:CaptureThumbLayout.shown+0.05)
    } else if on("captureNotice") {postNotice("Screenshot","Saved in "+done.folder+".","settings:screenshots",quiet:true)}
    dirty()
}
func readCapture(){
    guard !saving,waitingShot == nil,let (box,window,folder,at)=target,frame_time()>=at else {return}
    guard mayCapture(window) else {refuse();return}
    let scale=gpu.scale,w=box.w*scale,h=box.h*scale
    guard (1...8192).contains(w),(1...8192).contains(h),w*h<=11_000_000 else {
        target=nil;finishReviewShot();complain("This capture size isn’t supported.");dirty();return
    }
    var bytes=[UInt8](repeating:0,count:w*h*4)
    glReadPixels(Int32(box.x*scale),Int32((height-box.bottom)*scale),Int32(w),Int32(h),GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),&bytes)
    guard glGetError()==GL_NO_ERROR else {target=nil;finishReviewShot();complain("Capture failed.");dirty();return}
    store(window,folder,!isTiled(window),Box(0,0,w,h)) {[bytes] in bytes}
}
/// `size` is that of the picture, and `pixels` makes it, bottom row first. A window that fills the screen has square corners.
private func store(_ window:String,_ folder:String,_ rounded:Bool,_ size:Box,_ pixels:@escaping ()->[UInt8]) {
    let scale=gpu.scale,w=size.w,h=size.h
    let stamp=String(cString:clock_text(reviewShot==nil ? "Screenshot %Y-%m-%d at %-I.%M.%S %p":"UI Fix %Y-%m-%d at %-I.%M.%S %p"))
    let corner=window.isEmpty || !rounded ? 0:(isSticky(window) ? 0:window=="math" ? Metric.calcRadius:Metric.windowRadius)*scale
    let most=CaptureThumbLayout.most,fit=min(Double(most.0*scale)/Double(w),Double(most.1*scale)/Double(h),1)
    let tw=max(1,Int(Double(w)*fit)),th=max(1,Int(Double(h)*fit))
    saving=true;hear(.shutter)
    encoder.async {
        let bytes=pixels()
        guard bytes.count==w*h*4 else {
            captureLock.wait();taken=Taken(ok:false,name:"",folder:folder,thumb:[],w:0,h:0);captureLock.signal()
            pixels_ready();return
        }
        var pixels=bytes
        if corner>0 {captureCorners(&pixels,w,h,radius:corner)}
        var name="",ok=false
        for n in 1...20 where !ok {
            name=captureName(stamp,n)
            ok=write_png(folder,name,pixels,Int32(w),Int32(h),1) != 0
        }
        let small=ok ? captureThumbnail(bytes,w,h,tw,th):[]
        captureLock.wait();taken=Taken(ok:ok,name:name,folder:folder,thumb:small,w:tw,h:th);captureLock.signal()
        pixels_ready()
    }
}
func finishCapture(){encoder.sync{}}

// MARK: The pointer and the keys while choosing

/// Escape, Space and Return while an area or a window is chosen, or while the bar is open.
func captureKeyPress(_ key:Int32)->Bool {
    guard choosing != nil || captureBar else {return false}
    if overlay=="captureOptions" {return false}
    switch key {
    case 0xff1b:return cancelCapture()
    case 32 where choosing != nil:
        // Space changes between an area and a window, as long as no area is being dragged.
        if reviewShot != nil {return true}
        if dragFrom == nil {choosing = choosing == .window ? .portion:.window;hovered=nil;settlePointer();dirty()}
        return true
    case 0xff0d:
        if captureBar {runBar();return true}
        return choosing != nil
    default:return choosing != nil
    }
}
func captureMotion(_ x:Int,_ y:Int)->Bool {
    if let g=portionGrab {
        if g.edges.isEmpty {
            var b=g.start;b.x+=x-g.x;b.y+=y-g.y
            portion=DesktopLayout.constrained(b,to:full)
        } else {
            portion=resizedPortion(g.start,g.edges,x-g.x,y-g.y)
        }
        dirty();return true
    }
    guard choosing != nil else {return false}
    if choosing == .window {hovered=windowAt(x,y)?.id}
    dirty();return true
}
private func resizedPortion(_ start:Box,_ edges:WindowEdges,_ dx:Int,_ dy:Int)->Box {
    var left=start.x,top=start.y,right=start.right,bottom=start.bottom
    if edges.contains(.left) {left=min(right-8,max(0,start.x+dx))}
    if edges.contains(.right) {right=max(left+8,min(width,start.right+dx))}
    if edges.contains(.top) {top=min(bottom-8,max(0,start.y+dy))}
    if edges.contains(.bottom) {bottom=max(top+8,min(height,start.bottom+dy))}
    return Box(left,top,right-left,bottom-top)
}
func captureRelease(_ x:Int,_ y:Int) {
    if portionGrab != nil {portionGrab=nil;dirty();return}
    guard choosing == .portion,let from=dragFrom else {return}
    let area=captureArea(from:from,to:(x,y),in:full),shot=frozen
    endChoosing()
    if area.w>2 && area.h>2 {
        if reviewShot != nil {reviewArea=area} else if remember {portion=area}
        // What the person saw while choosing is what they get.
        if let s=shot {
            if mayCapture("") && !saving && target == nil {target=(area,"",place,.infinity);save(s,area,window:"",folder:place)} else {refuse()}
        } else {take(area)}
    } else {finishReviewShot()}
    dirty()
}
/// The front window under the pointer, as the camera picks it.
private func windowAt(_ x:Int,_ y:Int)->(id:String,box:Box)? {choices().first{$0.box.has(x,y)}}
/// All windows, front first. Without the window server's list only Native's own.
private func choices()->[(id:String,box:Box)] {
    guard let items=frozen?.items,!items.isEmpty else {
        return stack.reversed().compactMap{id in stashed.contains(id) ? nil:windowBox(id).map{(id,$0)}}
    }
    return items.compactMap {
        switch $0 {
        case .window(let n,let b):return ("outside-\(n)",b)
        case .pane(let n):
            guard let id=paneIDs.window(n),stack.contains(id),!stashed.contains(id),let b=windowBox(id) else {return nil}
            return (id,b)
        }
    }
}

// MARK: Drawing

/// Over everything else: the area, the window under the camera, the bar and the corner picture.
func drawCapture() {
    if let c=choosing {drawChoosing(c);return}
    if captureBar {drawBar()}
    if recording && !captureBar {recordControl(Box(width/2-79,30,158,32))}
    if let t=target,t.at>frame_time(),!saving {
        // The timer counts down where the bar was. The picture is taken in a frame without it.
        let left=Int((t.at-frame_time()).rounded(.up))
        let b=CaptureBarLayout(in:desktopWork).bounds
        let pill=Box(b.cx-28,b.y,56,40)
        gpu.frost(pill,10);gpu.paint(pill,Color(dark ? 0x2a2a2c:0xeaebec,0.92),10)
        gpu.text(String(left),pill.cx,pill.cy,22,dark ? 0xffffff:0x4f5151,center:true,face:.medium)
    }
    drawThumb()
}
private func drawChoosing(_ c:CaptureMode) {
    hits.removeAll(keepingCapacity:true)
    if frozen != nil {gpu.shot(full)}
    button(full) {
        if c == .window {
            guard let (id,b)=windowAt(pointerX,pointerY) else {return}
            endChoosing()
            if isOutside(id) {
                // It comes to the front, as on a Mac, and needs a moment to draw itself as the active one.
                frontChosen();_=sendSetting("front","show \(id.dropFirst(8));");take(b,window:id,settle:0.3)
            } else {focus(id);take(b,window:id)}
        } else {dragFrom=(pointerX,pointerY)}
    }
    if c == .window {
        if let id=hovered,let b=choices().first(where:{$0.id==id})?.box {gpu.rect(b,0x0a7aff,isSticky(id) ? 0:Metric.windowRadius,0.28)}
        // The camera follows the pointer: dark, with a light rim, as on a Mac.
        let x=pointerX,y=pointerY
        if x>=0 {
            for (dx,dy) in [(-1,0),(1,0),(0,-1),(0,1)] {symbol("camera",x+dx,y+dy,22,0xffffff)}
            symbol("camera",x,y,22,0x1c1c1e)
        }
        return
    }
    if reviewShot != nil && dragFrom == nil {
        let prompt=Box(width/2-158,pointerY<100 ? height-64:32,316,32)
        gpu.rect(prompt,0x191c22,10,0.93)
        gpu.controlLabel("Drag to select an area    ·    Esc to cancel",prompt,13,0xffffff)
    }
    let now=(pointerX,pointerY)
    var numbers=(now.0,now.1)
    if let from=dragFrom {
        let area=captureArea(from:from,to:now,in:full)
        gpu.rect(area,0x8c8c94,0,0.28)
        gpu.outline(area,0,0xffffff,0.85)
        numbers=(area.w,area.h)
    }
    guard now.0>=0 else {return}
    for (i,n) in [numbers.0,numbers.1].enumerated() {
        let (tx,ty)=captureLabel(now.0,now.1,line:i)
        gpu.text(String(n),tx+1,ty+1,11,0x000000,alpha:0.7)
        gpu.text(String(n),tx,ty,11,0xffffff)
    }
}
private func drawBar() {
    let work=desktopWork
    let words=gpu.measure("Options",13)
    let l=CaptureBarLayout(in:work,options:words,capture:gpu.measure("Capture",13)),b=l.bounds
    let glyph=dark ? 0xdcdcde:0x4f5151,chosen=Color(dark ? 0xffffff:0x000000,dark ? 0.14:0.1)
    // A portion: the area with its handles, and everything else a little darker.
    if mode == .portion,let p=portion {
        if frozen != nil {gpu.shot(full)}
        for part in [Box(0,0,width,p.y),Box(0,p.bottom,width,height-p.bottom),Box(0,p.y,p.x,p.h),Box(p.right,p.y,width-p.right,p.h)] {gpu.rect(part,0,0,0.32)}
        button(full){portion=nil;mode = .portion;choose(.portion,from:(pointerX,pointerY))}
        button(p){portionGrab=(WindowEdges(),p,pointerX,pointerY)}
        gpu.outline(p,0,0xffffff,0.9)
        for (area,edges) in DesktopLayout.grips(p) {
            var hit=Hit(box:area,window:""){portionGrab=(edges,p,pointerX,pointerY)}
            hit.edges=edges;hits.append(hit)
        }
        for (hx,hy) in [(p.x,p.y),(p.cx,p.y),(p.right,p.y),(p.x,p.cy),(p.right,p.cy),(p.x,p.bottom),(p.cx,p.bottom),(p.right,p.bottom)] {
            gpu.rect(Box(hx-4,hy-4,8,8),0x000000,4,0.35);gpu.rect(Box(hx-3,hy-3,6,6),0xffffff,3)
        }
        let label="\(p.w) × \(p.h)"
        gpu.text(label,p.cx,p.bottom+16,11,0xffffff,center:true)
    }
    shadow(b,CaptureBarLayout.radius)
    gpu.frost(b,CaptureBarLayout.radius)
    gpu.paint(b,Color(dark ? 0x2a2a2c:0xeaebec,dark ? 0.9:0.94),CaptureBarLayout.radius)
    gpu.outline(b,CaptureBarLayout.radius,dark ? 0xffffff:0x000000,dark ? 0.16:0.12)
    button(b){}
    let (cx,cy)=l.closeCenter
    symbol("capture-close",cx,cy,12,dark ? 0x8e8e93:0x6a6c6d)
    button(l.close){_=cancelCapture()}
    for (i,m) in CaptureMode.allCases.enumerated() {
        let t=l.tool(i)
        if m==mode {gpu.paint(t,chosen,6)}
        else if t.has(pointerX,pointerY) {gpu.paint(t,Color(dark ? 0xffffff:0x000000,0.05),6)}
        symbol(m.symbol,t.cx,t.cy,24,glyph)
        button(t){
            mode=m
            if m == .portion && portion == nil {portion=defaultPortion()}
            dirty()
        }
    }
    for s in l.separators {gpu.rect(s,dark ? 0xffffff:0x000000,0,dark ? 0.14:0.09)}
    let o=l.options
    if o.has(pointerX,pointerY) || overlay=="captureOptions" {gpu.paint(o.inset(2),Color(dark ? 0xffffff:0x000000,0.06),6)}
    gpu.text("Options",l.optionsText,o.cy,13,glyph)
    symbol("down",l.optionsText+words+6+CaptureBarLayout.chevron/2,o.cy+1,10,glyph)
    button(o){
        let rows=optionItems(),total=rows.reduce(MenuLayout.padding*2){$0+$1.height}
        popup("captureOptions",o.x,b.y-total-6)
    }
    let c=l.capture
    if c.has(pointerX,pointerY) {gpu.paint(c.inset(2),Color(dark ? 0xffffff:0x000000,0.06),6)}
    gpu.text("Capture",c.cx,c.cy,13,glyph,center:true)
    button(c){runBar()}
    let r=Box(b.right+8,b.y,158,b.h)
    recordControl(r.right<width ? r:Box(b.cx-79,b.y-48,158,b.h))
}
private var recording=false
func recordingChanged(_ state:String) {
    recording=state=="started"
    if state=="saved" {message="Screen recording saved to Desktop."}
    if state=="failed" {complain("Recording failed. Check disk space and wf-recorder.")}
    if state=="window" {complain("Record in a Nautica OS Native login session.")}
    dirty()
}
private func recordControl(_ box:Box) {
    gpu.paint(box,Color(dark ? 0x2a2a2c:0xf6f6f8,0.96),7)
    gpu.rect(Box(box.x+12,box.cy-6,12,12),0xf03740,recording ? 2:6)
    gpu.text(recording ? "Stop Recording":"Record Screen",box.cx+8,box.cy,13,ink,center:true)
    button(box) {
        if captureBar {_=cancelCapture()}
        if !sendSetting("front",recording ? "stoprecord;":"record;") {recordingChanged("failed")}
    }
}
private func runBar() {
    let delay=number("captureDelay",0)
    if mode == .window {choose(.window);return}
    captureBar=false;frozen=nil
    if overlay.hasPrefix("capture") {overlay=""}
    switch mode {
    case .screen:take(full,delay:delay,settle:settling)
    case .portion:take(portion ?? defaultPortion(),delay:delay,settle:settling)
    case .window:break
    }
    dirty()
}
/// Options of the bar: where pictures go, the timer, and the small picture.
func optionItems()->[MenuItem] {
    let places=captureFolders+[clipFolder]
    var rows=[MenuItem("Save to",enabled:false)]
    for folder in places {
        rows.append(MenuItem(folder,checked:folder==clipFolder ? toClipboard:!toClipboard && captureFolder==folder){
            if folder==clipFolder {toClipboard=true} else {toClipboard=false;prefs["captureFolder"]=folder}
            reopenBar()
        })
    }
    rows+=[.divider,MenuItem("Timer",enabled:false)]
    for (seconds,title) in captureTimers {
        rows.append(MenuItem(title,checked:number("captureDelay",0)==seconds){prefs["captureDelay"]=String(seconds);reopenBar()})
    }
    rows+=[.divider,MenuItem("Options",enabled:false),
           MenuItem("Show Floating Thumbnail",checked:showThumb){toggle("captureNoThumb");reopenBar()},
           MenuItem("Remember Last Selection",checked:remember){toggle("captureForget");reopenBar()}]
    return rows
}
/// A choice in Options keeps the bar, as on a Mac.
private func reopenBar() {captureBar=true;dirty()}

// MARK: The picture in the corner

private func drawThumb() {
    guard var t=thumb else {return}
    let now=frame_time()
    // While its menu is open the picture stays. Afterwards it waits its few seconds again.
    let held=fileDrag?.thumbnail==thumbSerial
    if held && fileDrag?.active==true {return}
    if t.since.isNaN && overlay != "captureThumb" && !held {
        thumb!.since=now-0.25;t=thumb!;wake(after:CaptureThumbLayout.shown)
    }
    if t.leaving == nil && now-t.since>=CaptureThumbLayout.shown && !t.since.isNaN {
        thumb!.leaving=now;wake(after:0.02)
    }
    var slide=0.0
    if now-t.since<0.25 {slide=1-(now-t.since)/0.25;dirty()}
    if let gone=t.leaving {
        slide=min(1,(now-gone)/0.25)
        if slide>=1 {thumb=nil;return}
        dirty()
    }
    if on("reduceMotion") {slide=t.leaving == nil ? 0:1}
    let l=CaptureThumbLayout(screen:full,picture:(t.w/gpu.scale,t.h/gpu.scale),slide:slide*slide)
    let b=l.bounds
    shadow(b,CaptureThumbLayout.radius)
    let uv=gpu.made("capture-thumb-\(thumbSerial)",t.w,t.h,t.pixels)
    gpu.rect(b,0xffffff,CaptureThumbLayout.radius,1,1,uv)
    gpu.outline(b,CaptureThumbLayout.radius,0xffffff,0.9)
    let serial=thumbSerial,path=t.folder+"/"+t.name
    button(b){
        guard thumb != nil,serial==thumbSerial else {return}
        thumb!.since = .nan;thumb!.leaving=nil
        fileDrag=FileDrag(paths:[path],lead:"local:"+path,x:pointerX,y:pointerY,thumbnail:serial)
    }
    hits[hits.count-1].pointer="grab"
    thumbArea=b
}

/// Give the outer compositor the actual picture once, before the pointer can enter another client.
/// At most 40 × 24 RGB pixels, so the preview and filename fit in one atomic pipe write.
func screenshotDragIcon(_ serial:Int)->String? {
    guard let t=thumb,serial==thumbSerial else {return nil}
    let fit=min(40.0/Double(t.w),24.0/Double(t.h),1)
    let w=max(1,Int(Double(t.w)*fit)),h=max(1,Int(Double(t.h)*fit))
    var rgb=Data(capacity:w*h*3)
    for y in 0..<h {
        for x in 0..<w {
            let i=4*(((2*y+1)*t.h/(2*h))*t.w+(2*x+1)*t.w/(2*w))
            rgb.append(contentsOf:t.pixels[i..<i+3])
        }
    }
    return ":\(w):\(h):"+rgb.base64EncodedString()
}
func finishThumbnail(_ serial:Int,_ path:String,open:Bool)->Bool {
    guard serial==thumbSerial,thumb != nil else {return false}
    thumb=nil;dirty()
    guard volume.exists(path) else {complain("This screenshot is no longer available.");return false}
    if open {quickLook("local:"+path)}
    return true
}
private var thumbArea=Box(0,0,0,0)
/// A right-click on the corner picture.
func thumbContext(_ x:Int,_ y:Int)->Bool {
    guard let t=thumb,thumbArea.has(x,y) else {return false}
    thumb!.since = .nan
    let key="local:"+t.folder+"/"+t.name
    captureThumbRows=[MenuItem("Open"){quickLook(key)},MenuItem("Show in Finder"){navigate(t.folder)},
                      MenuItem("Copy"){copyFiles([t.folder+"/"+t.name])},.divider,
                      MenuItem("Delete"){trashFiles([t.folder+"/"+t.name])},MenuItem("Close"){}]
    popup("captureThumb",x,y)
    return true
}
var captureThumbRows=[MenuItem]()
/// The menus of the capture tools, drawn by drawOverlay.
func captureOverlay(_ name:String)->Bool {
    switch name {
    case "captureOptions":drawMenu(name,optionItems(),minimum:210);return true
    case "captureThumb":
        drawMenu(name,captureThumbRows.map{item in MenuItem(item.title,enabled:item.enabled){thumb=nil;item.action()}})
        return true
    default:return false
    }
}
