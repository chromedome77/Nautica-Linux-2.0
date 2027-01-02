import PacificNativeKit
import Glibc

/// Preview: the photo at the left, its controls at the right.
/// The host opens, calculates and saves. This view keeps the recipe, and shows the newest picture that has arrived.
private var state=PreviewState(),recipe=PhotoRecipe(),steps=PhotoHistory()
private var outbox=[String](),waiting=0.0,running=false,answered = -1
enum PhotoTool {case edit,crop,rotate}
private var nextTool:(name:String,tool:PhotoTool,after:Int)?
private var fittedBorderless=false,editing=false,flight:(from:Box,to:Box,since:Double)?,turnSaves=0.0
private var tab="adjust",panelOffset=0,sideLimit=0
private var serial=0,shownFrame="",asked=PhotoRecipe()
private var ratio:Double?,shapeName="free",straightening=false,picking=false,comparing=false,saving:Int?
private var zoomed=1.0,shift=(0.0,0.0),closerAt=0.0,sharpAsked = -1
private var note="",noteEnds=0.0,problem:(title:String,text:String,ends:Bool)?,seenTrouble=("","")
private var lift:(()->Void)?,clicked=(what:"",x:0,y:0,time:0.0)
private var folders=[[String]](),picked:Int?,listOffset=0,listLimit=0,thumbsAsked=("",0.0),pointer=""

// Keep only the placement of the outgoing texture. Its edits and controls have no authority over the next file.
private var heldCanvas:(size:(Double,Double),recipe:PhotoRecipe,cropping:Bool,zoom:Double,shift:(Double,Double))?
private var ready:Bool {state.phase=="ready" && !shownFrame.isEmpty}
private var cropping:Bool {tab=="crop"}
private var size:(Double,Double) {(state.width,state.height)}
private var edited:Bool {ready && recipe != state.saved}
private var controls:Bool {ready && problem?.ends != true}
private var frameless:Bool {borderless && !editing && (ready || heldCanvas != nil)}
private func layout(_ b:Box)->PreviewLayout {
    PreviewLayout(glass:b,viewing:!editing,borderless:frameless,tiled:compactFrames && isTiled("preview"))
}
func previewKind()->String {editing ? "preview.edit":"preview"}
private var canSave:Bool {ready && saving==nil && (edited || !state.inplace)}

// MARK: Requests

/// One request at a time. A wish for a picture replaces an older one that still waits.
private func ask(_ packet:String) {
    for kind in ["show","thumbs"] where packet.hasPrefix(kind) {outbox.removeAll{$0.hasPrefix(kind)}}
    outbox.append(packet)
    send()
}
private func send() {
    guard !outbox.isEmpty,waiting==0 || frame_time()-waiting>3 else {return}
    if sendSetting("preview",outbox[0]) {
        if outbox[0].hasPrefix("save") || outbox[0]=="revert" {saving=answered}
        outbox.removeFirst();waiting=frame_time()
    } else {outbox=[];complain("The Preview service is unavailable.")}
}
func openPreview() {
    if !running {running=true;tab="adjust";editing=false;flight=nil}
}
func closePreview() {
    if lift != nil {previewLift()}
    settle();setAside()
    running=false;nextTool=nil
    ask("close")
    forget();heldCanvas=nil;gpu.dropCanvas()
    state=PreviewState()
    gpu.forgetPhotos()
}
func previewEdited()->Bool {edited}
func previewTitle()->String {state.name.isEmpty ? "Preview":state.name}
private func forget() {
    recipe=PhotoRecipe();steps=PhotoHistory();shownFrame="";asked=PhotoRecipe()
    ratio=nil;shapeName="free";straightening=false;picking=false;comparing=false;saving=nil;lift=nil;turnSaves=0
    zoomed=1;shift=(0,0);closerAt=0;sharpAsked = -1;note="";noteEnds=0;problem=nil;seenTrouble=("","")
    panelOffset=0
    point("")
}
func receivePreview() {
    folders=readRows("/run/preview/folders")
    guard let next=PreviewState(readRows("/run/preview/status")) else {return}
    if next.answered != answered {answered=next.answered;waiting=0}
    guard running else {send();return}
    let before=state
    if next.generation != before.generation {
        if ready {heldCanvas=(size,recipe,cropping,zoomed,shift)}
        forget()
    }
    state=next
    if next.phase=="empty" || next.phase=="failed" {
        heldCanvas=nil;shownFrame="";gpu.dropCanvas()
    }
    if next.phase=="ready" && (before.phase != "ready" || next.generation != before.generation) {
        steps=PhotoHistory(saved:next.saved,loose:next.loose);recipe=steps.current
        wish()
        if recipe != next.saved {say("Your unsaved changes are back")}
        else if next.raw {say("RAW: Save makes a new JPEG",lasting:true)}
        else if !next.inplace {say("Save makes a new file",lasting:true)}
    }
    let awaitingFirstFrame=shownFrame.isEmpty
    if next.phase=="ready",next.frame != shownFrame,!next.frame.isEmpty,!next.sharp || next.serial==serial,
       gpu.loadCanvas("/run/preview/frames/"+next.frame) {
        heldCanvas=nil;shownFrame=next.frame
    }
    if let intent=nextTool,next.generation>intent.after,ready || next.phase=="failed" {
        nextTool=nil
        if ready,next.name==intent.name {
            setTab(intent.tool == .crop ? "crop":"adjust")
            // A Quick Look rotation is an undoable edit, never an automatic write.
            if intent.tool == .rotate {turn(-1)}
        }
    }
    // Include a pending rotation or crop in the first window fit.
    if ready && awaitingFirstFrame {fitWindow();lookCloser()}
    else if ready && (next.width != before.width || next.height != before.height) {lookCloser()}
    if next.offerSerial != before.offerSerial && next.offerSerial==serial {
        if let offer=next.offer {
            var r=offer
            r.quarters=recipe.quarters;r.flip=recipe.flip;r.angle=recipe.angle;r.crop=recipe.crop
            change(r,whole:true);say("")
        } else {say("That place is too dark or too bright")}
    }
    if let began=saving,next.answered>began,!next.busy {
        saving=nil
        say(next.note);setAside()
        if next.trouble==seenTrouble || next.trouble.0.isEmpty {hear(.done)} else {beep()}
        seenTrouble=("","")
    }
    if next.trouble != seenTrouble {
        seenTrouble=next.trouble
        if !next.trouble.0.isEmpty {problem=(next.trouble.0,next.trouble.1,next.phase=="failed")}
    }
    send()
}
/// The panel takes the size of its content, around the same middle.
private func fitWindow() {
    guard state.phase=="ready",let frame=windowBox("preview"),!isTiled("preview") else {return}
    let work=desktopWork,part=PreviewLayout.part(size,recipe,cropping:false)
    fittedBorderless=frameless
    var fit=PreviewLayout.viewer(part.0,part.1,screen:(width,height),density:gpu.scale,borderless:frameless)
    let room=Box(0,0,work.w,work.h)
    if editing {fit=PreviewLayout.editor(fit,screen:(width,height))}
    var b=Box(0,0,min(fit.0,room.w),min(fit.1,room.h))
    if !editing {b=PreviewLayout.shaped(b,part.0,part.1,borderless:frameless)}
    let goal=DesktopLayout.constrained(Box(frame.cx-b.w/2,frame.cy-b.h/2,b.w,b.h),to:work)
    placed.insert("preview")
    if goal==frame {flight=nil;return}
    flight=(frame,goal,frame_time())
    if on("reduceMotion") {flight!.since -= 1}
    dirty()
}
/// From one size to the next in a fifth of a second.
func previewFlight() {
    if ready && fittedBorderless != frameless && !isTiled("preview") {fitWindow()}
    guard let f=flight else {return}
    let t=min(1,max(0,(frame_time()-f.since)/0.2)),e=1-(1-t)*(1-t)*(1-t)
    func mid(_ a:Int,_ b:Int)->Int {a+Int((Double(b-a)*e).rounded())}
    let b=Box(mid(f.from.x,f.to.x),mid(f.from.y,f.to.y),mid(f.from.w,f.to.w),mid(f.from.h,f.to.h))
    frames["preview"]=b;customSize["preview"]=b
    if t>=1 {flight=nil;lookCloser()}
    dirty()
}
func previewShaped(_ b:Box)->Box {
    guard !editing,ready else {return b}
    let part=PreviewLayout.part(size,recipe,cropping:false)
    return PreviewLayout.shaped(b,part.0,part.1,borderless:frameless)
}
private func edit() {
    guard ready,saving==nil else {return}
    if editing {settleView()}
    editing.toggle();tab="adjust";picking=false;straightening=false;zoomed=1;shift=(0,0)
    fitWindow();lookCloser();dirty()
}
private func settleView() {if lift != nil {previewLift()};settle()}
/// Turning in the viewer is written at once, as before. Other changes that wait for Save stay as they are.
private func rotate(_ by:Int) {
    if editing {turn(by);return}
    guard controls,saving==nil else {return}
    let plain = !edited || turnSaves>0
    turn(by);fitWindow()
    if plain && state.inplace && !state.raw {turnSaves=frame_time()+0.9}
    wake()
}
private func say(_ text:String,lasting:Bool=false) {
    note=text
    noteEnds=text.isEmpty || lasting ? 0:frame_time()+8
    wake()
}
/// The next moment at which something changes without an event.
private func wake() {
    wake_at([noteEnds,closerAt,turnSaves].filter{$0>0}.min() ?? 0)
}

// MARK: The recipe

private var wanted:PhotoRecipe {comparing ? recipe.plain:recipe}
private func wish() {
    guard state.phase=="ready" else {return}
    serial+=1;asked=wanted
    ask("show\t\(serial)\t0\t"+wanted.text)
    lookCloser()
}
/// Every pixel follows once the hand rests, if the screen can show them.
private func lookCloser() {
    closerAt=0
    if ready,let frame=windowBox("preview") {
        let at=layout(frame).place(size,recipe,cropping:cropping,zoom:zoomed,shift:&shift)
        let small=min(1,2048/max(size.0,size.1))*size.0
        if at.by*Double(gpu.scale)*size.0>small*1.05 && sharpAsked != serial {closerAt=frame_time()+0.18}
    }
    wake()
}
private func change(_ next:PhotoRecipe,whole:Bool) {
    recipe=next
    if !asked.sameColors(wanted) {wish()}
    if whole {settle()}
    dirty()
}
private func settle() {
    if ready && steps.add(recipe) {setAside()}
    lookCloser()
}
private func setAside() {
    if ready && saving==nil {ask("aside\t"+(edited ? recipe.text:"-"))}
}
private func go(_ by:Int) {
    guard ready else {return}
    settle()
    if let step=steps.go(by) {recipe=step;setAside();wish();dirty()}
}
private func reset() {guard controls else {return};ratio=nil;shapeName="free";change(PhotoRecipe(),whole:true)}
private func auto() {if controls {settle();ask("auto\t\(serial)\t"+recipe.text)}}
private func compare(_ on:Bool) {comparing=on;wish()}
private func pickStart() {
    guard controls else {return}
    picking.toggle()
    say(picking ? "Click something grey or white in the photo":"",lasting:picking)
}
private func save(_ kind:String?=nil) {
    guard ready,saving==nil,kind != nil || canSave else {return}
    settle();problem=nil
    let form=kind ?? (state.inplace ? "place":"jpeg")
    saving=Int.max
    say("Saving…",lasting:true)
    ask("save\t"+form+"\t"+recipe.text)
}
private func revert() {
    guard ready,saving==nil,state.edited else {return}
    steps=PhotoHistory(saved:state.saved,loose:nil);recipe=state.saved
    saving=Int.max
    ask("revert")
}
private func setTab(_ next:String) {
    if !editing {edit()}
    guard next != tab else {return}
    tab=next;picking=false;straightening=false;zoomed=1;shift=(0,0)
    lookCloser();dirty()
}
private func turn(_ by:Int) {
    guard controls else {return}
    var r=recipe;r.turn(by);ratio=ratio.map{1/$0};change(r,whole:true)
}
private func mirror(_ down:Bool) {
    guard controls else {return}
    var r=recipe;r.mirror(down:down);change(r,whole:true)
}
private func setShape(_ name:String) {
    shapeName=name
    let (fw,fh)=recipe.frame(size.0,size.1),number=Double(name) ?? 1
    ratio=name=="free" ? nil:name=="own" ? fw/fh:fw>=fh ? number:1/number
    if let r=ratio {var next=recipe;next.shape(r,size.0,size.1);change(next,whole:true)}
}
private func swapSides() {
    guard controls else {return}
    let (fw,fh)=recipe.frame(size.0,size.1),c=recipe.crop,kept=ratio
    let other=kept.map{1/$0} ?? (c[3]-c[1])*fh/((c[2]-c[0])*fw)
    if kept != nil {ratio=other}
    var next=recipe;next.shape(other,size.0,size.1);change(next,whole:true)
}

// MARK: Zoom

private func zoomTo(_ value:Double,_ about:(Double,Double)?=nil) {
    guard ready,!cropping,let frame=windowBox("preview") else {return}
    let l=layout(frame),at=l.place(size,recipe,cropping:false,zoom:zoomed,shift:&shift)
    let next=max(1,min(value,max(1,8/(at.by/zoomed*Double(gpu.scale)))))
    let (w,h)=PreviewLayout.part(size,recipe,cropping:false),(px,py)=about ?? (Double(l.canvas.w)/2,Double(l.canvas.h)/2),more=next/zoomed
    shift.0+=(px-at.x-w*at.by/2)*(1-more);shift.1+=(py-at.y-h*at.by/2)*(1-more)
    zoomed=next
    _=l.place(size,recipe,cropping:false,zoom:zoomed,shift:&shift)
    lookCloser();dirty()
}
private func actualSize(_ about:(Double,Double)?=nil) {
    guard let frame=windowBox("preview") else {return}
    let at=layout(frame).place(size,recipe,cropping:cropping,zoom:zoomed,shift:&shift)
    zoomTo(zoomed/(at.by*Double(gpu.scale)),about)
}

// MARK: Window

private func soft(_ text:String,_ x:Int,_ y:Int,_ size:Int,_ part:Double,center:Bool=false,face:Typeface = .regular) {
    gpu.text(text,x,y,size,ink,center:center,alpha:Float(part),face:face)
}
private func key(_ b:Box,_ title:String,enabled:Bool=true,primary:Bool=false,_ run:@escaping ()->Void) {
    let over=enabled && button(b,run)
    if enabled {keyFace(b,true,primary)} else {gpu.rect(b,primary ? tint:colors.key.rgb,6,primary ? 0.52:0.47)}
    if over {gpu.rect(b,ink,6,0.05)}
    let arrow=title.hasSuffix(" ▾"),words=arrow ? String(title.dropLast(2)):title,w=gpu.measure(words,12,face:.button)
    let x=b.cx-(w+(arrow ? 9:0))/2,color=primary ? 0xffffff:ink,strength:Float=enabled ? 1:primary ? 0.6:0.5
    gpu.text(words,x,b.y+12,12,color,alpha:strength,face:.button)
    if arrow {symbol("fine-drop",x+w+7,b.y+13,10,color)}
}
private func popupKey(_ b:Box,_ title:String,_ name:String) {
    if controls && button(b,{popup(name,b.x,b.y)}) {gpu.rect(b,ink,6,0.04)}
    gpu.text(title,b.x+12,b.cy,13,ink)
    symbol("fine-arrow",b.right-18,b.cy,10,ink)
}
private func popupFace(_ b:Box) {card(b,6,colors.key.rgb,colors.keyline.rgb)}
private func sign(_ b:Box,_ glyph:String,_ enabled:Bool=true,on:Bool=false,_ run:@escaping ()->Void) {
    let over=enabled && controls && button(b,run)
    if over || on {gpu.paint(b,colors.fill,6)}
    gpu.icon("pk-fine-"+glyph,b.cx,b.cy,16,ink,!enabled || !controls ? 0.4:over ? 0.95:0.8)
}
func previewWindow(_ b:Box) {
    let l=layout(b),now=frame_time()
    if noteEnds>0 && now>=noteEnds {note="";noteEnds=0;wake()}
    if turnSaves>0 && now>=turnSaves {turnSaves=0;if !editing && edited {save()} else {wake()}}
    if closerAt>0 && now>=closerAt && lift==nil {closerAt=0;sharpAsked=serial;ask("show\t\(serial)\t1\t"+wanted.text);wake()}
    let tools=previewTitleTools()
    let title=previewTitle()+(edited && turnSaves==0 && saving==nil ? " — Edited":"")
    func header() {
        DiminutiveTitleBar.draw(b,title,close:{closePage("preview")},zoom:{toggleFull("preview")},tools:tools,
                                action:editing || saving != nil ? nil:("Open…",choosePhoto),
                                background:state.phase=="empty" ? colors.pane:nil,
                                tiled:isTiled("preview"),active:page=="preview" && outsideFront==nil,overlayContent:frameless)
    }
    if frameless {gpu.paint(b,colors.pane,isTiled("preview") ? 0:PreviewLayout.corner)}
    else {header()}
    gpu.clipped(l.canvas) {
        if editing || (state.phase != "empty" && shownFrame.isEmpty && heldCanvas==nil) {gpu.rect(l.canvas.child(0,0,l.canvas.w+(editing ? 20:0),l.canvas.h),ink,isTiled("preview") ? 0:PreviewLayout.inner,0.06)}
        canvas(l)
        if state.copying {
            let tag=Box(l.canvas.cx-48,l.canvas.bottom-42,96,26)
            gpu.rect(tag,0x202125,13,0.85)
            gpu.text("Copying…",tag.cx,tag.cy,12,0xffffff,center:true)
        }
        if !editing,let p=problem {
            // The footer that tells of a problem belongs to the controls, so the viewer says it over the photo.
            let lines=wrapped(p.text,240,11),h=58+14*lines.count,c=l.canvas
            let box=Box(c.cx-140,max(c.y+4,c.bottom-h-12),280,h)
            gpu.rect(box,colors.window.rgb,10,0.96)
            gpu.text(p.title,box.cx,box.y+15,11,ink,center:true,face:.bold)
            for (i,line) in lines.enumerated() {soft(line,box.cx,box.y+33+14*i,11,0.55,center:true)}
            key(Box(box.cx-40,box.bottom-29,80,23),"OK",primary:true,understood)
        }
    }
    if frameless && showViewerControls(b) {header()}
    if page=="preview",outsideFront==nil,!isFull("preview"),!frameless || showViewerControls(b) {
        activeWindowStroke(b,isTiled("preview") ? 0:PreviewLayout.corner)
    }
    if editing {
        gpu.clipped(l.panel) {
            gpu.rect(l.panel.child(0,0,1,l.panel.h),ink,0,0.1)
            panelSide(l)
        }
    }
}
private func canvas(_ l:PreviewLayout) {
    let c=l.canvas
    button(c){press(l)}
    if var old=heldCanvas {
        drawCanvas(l,old.size,old.recipe,old.cropping,old.zoom,&old.shift)
        gpu.opening(c)
        return
    }
    guard !shownFrame.isEmpty else {
        if state.phase != "empty" && state.phase != "failed" {gpu.text("Opening…",c.cx,c.cy,12,muted,center:true)}
        return
    }
    drawCanvas(l,size,recipe,cropping,zoomed,&shift)
    if cropping {cropMarks(cropBox(l))}
}
private func drawCanvas(_ l:PreviewLayout,_ size:(Double,Double),_ recipe:PhotoRecipe,_ cropping:Bool,_ zoom:Double,_ shift:inout (Double,Double)) {
    let c=l.canvas
    let at=l.place(size,recipe,cropping:cropping,zoom:zoom,shift:&shift),part=PreviewLayout.part(size,recipe,cropping:cropping)
    let (fw,fh)=recipe.frame(size.0,size.1)
    let x=Double(c.x)+at.x,y=Double(c.y)+at.y,left=Int(x.rounded()),top=Int(y.rounded())
    let shown=Box(left,top,max(1,Int((x+part.0*at.by).rounded())-left),max(1,Int((y+part.1*at.by).rounded())-top))
    let p=recipe.placement(size.0,size.1),crop=cropping ? [0,0,1,1]:recipe.crop
    // The middle of the photo is always the middle of its frame.
    let cx=x+(0.5-crop[0])*fw*at.by,cy=y+(0.5-crop[1])*fh*at.by
    gpu.clipped(shown) {
        gpu.canvas(cx,cy,size.0*p.scale*at.by,size.1*p.scale*at.by,p.cos,p.sin,mirrored:p.mirrored,
                   corner:editing || isTiled("preview") ? 0:frameless ? PreviewLayout.corner:PreviewLayout.inner)
    }
}
private func cropBox(_ l:PreviewLayout)->(Double,Double,Double,Double) {
    let at=l.place(size,recipe,cropping:true,zoom:1,shift:&shift),(w,h)=PreviewLayout.part(size,recipe,cropping:true),c=recipe.crop
    let x=Double(l.canvas.x)+at.x,y=Double(l.canvas.y)+at.y
    return (x+c[0]*w*at.by,y+c[1]*h*at.by,x+c[2]*w*at.by,y+c[3]*h*at.by)
}
private func cropMarks(_ box:(Double,Double,Double,Double)) {
    guard let frame=windowBox("preview") else {return}
    let l=layout(frame),at=l.place(size,recipe,cropping:true,zoom:1,shift:&shift),(w,h)=PreviewLayout.part(size,recipe,cropping:true)
    let x0=Int((Double(l.canvas.x)+at.x).rounded()),y0=Int((Double(l.canvas.y)+at.y).rounded())
    let x1=Int((Double(l.canvas.x)+at.x+w*at.by).rounded()),y1=Int((Double(l.canvas.y)+at.y+h*at.by).rounded())
    let left=Int(box.0.rounded()),top=Int(box.1.rounded()),right=Int(box.2.rounded()),bottom=Int(box.3.rounded())
    for r in [Box(x0,y0,x1-x0,top-y0),Box(x0,bottom,x1-x0,y1-bottom),Box(x0,top,left-x0,bottom-top),Box(right,top,x1-right,bottom-top)] where r.w>0 && r.h>0 {
        gpu.rect(r,0,0,0.58)
    }
    let many=straightening ? 9:3
    for n in 1..<many {
        gpu.rect(Box(left+(right-left)*n/many,top,1,bottom-top),0xffffff,0,0.38)
        gpu.rect(Box(left,top+(bottom-top)*n/many,right-left,1),0xffffff,0,0.38)
    }
    for r in [Box(left,top,right-left,1),Box(left,bottom-1,right-left,1),Box(left,top+1,1,bottom-top-2),Box(right-1,top+1,1,bottom-top-2)] {
        gpu.rect(r,0xffffff,0,0.95)
    }
    let long=min(18,(right-left)/3,(bottom-top)/3)
    for r in [Box(left-3,top-3,long+3,3),Box(right-long,top-3,long+3,3),Box(left-3,bottom,long+3,3),Box(right-long,bottom,long+3,3),
              Box(left-3,top,3,long),Box(right,top,3,long),Box(left-3,bottom-long,3,long),Box(right,bottom-long,3,long)] {
        gpu.rect(r,0xffffff,0,0.95)
    }
}
private func panelSide(_ l:PreviewLayout) {
    gpu.paint(l.segments,colors.fill,7)
    for (i,item) in [("adjust","Adjust"),("crop","Crop")].enumerated() {
        let cell=l.segment(i)
        if tab==item.0 {gpu.rect(cell.offset(0,1),0,5,0.16);gpu.paint(cell,colors.key,5)}
        gpu.text(item.1,cell.cx,cell.cy,13,ink,center:true,alpha:controls ? 1:0.5)
        if controls {button(cell){setTab(item.0)}}
    }
    if cropping {cropPage(l)} else {adjustPage(l)}
    footer(l)
}
private func control(_ c:Box,_ title:String,_ number:String,_ value:Int,_ low:Int,_ high:Int,_ change:@escaping (Int)->Void,_ end:@escaping ()->Void) {
    soft(title,c.x,c.y+7,11,controls ? 0.82:0.41)
    let w=gpu.measure(number,11)
    soft(number,c.right-w,c.y+7,11,controls ? 0.55:0.28)
    let rail=PreviewLayout.trough(c),knob=PreviewLayout.knob(c,Double(value-low)/Double(high-low))
    gpu.paint(rail,colors.track,1)
    if low>=0 && value>low {gpu.rect(Box(rail.x,rail.y,knob.cx-rail.x,3),tint,1)}
    gpu.rect(knob.offset(0,1).inset(-1),0,7,0.18)
    gpu.rect(knob,0xffffff,6,controls ? 1:0.5)
    guard controls else {return}
    button(c.child(0,0,c.w,12)) {
        // A double-click on the name puts it back.
        if again(title) {change(0);end()}
    }
    button(c.child(-6,11,c.w+12,15)) {
        slide={x in change(PreviewLayout.value(c,x,low:low,high:high))}
        lift=end
        slide?(pointerX)
    }
}
private func again(_ what:String)->Bool {
    let now=frame_time(),twice=clicked.what==what && now-clicked.time<0.4 && abs(clicked.x-pointerX)<5 && abs(clicked.y-pointerY)<5
    clicked=twice ? ("",0,0,0):(what,pointerX,pointerY,now)
    return twice
}
private let titles=["Exposure","Contrast","Highlights","Shadows","Whites","Blacks","Temperature","Tint","Vibrance","Saturation","Clarity","Sharpness","Noise Reduction","Vignette"]
private func adjustPage(_ l:PreviewLayout) {
    sideLimit=max(0,PreviewLayout.content-l.page.h);panelOffset=min(sideLimit,max(0,panelOffset))
    let up = -panelOffset
    gpu.clipped(l.page) {
        curvePanel(l.curve.offset(0,up))
        key(l.auto.offset(0,up),"Auto",enabled:controls,auto)
        let look=PhotoRecipe.looks.first{$0.0==recipe.look}!.1
        let b=l.popup(199,gpu.measure(look,13)+40).offset(0,up)
        popupFace(b);popupKey(b,look,"previewLook")
        for (i,group) in PreviewLayout.groups.enumerated() {
            let h=l.heading(i).offset(0,up)
            soft(group.0,h.x,h.cy,11,controls ? 1:0.5,face:.bold)
            for n in group.2 {
                control(l.control(n).offset(0,up),titles[n],recipe.number(n),recipe.values[n],n==11 || n==12 ? 0:-1000,1000,{v in
                    var r=recipe;r.values[n]=v;change(r,whole:false)
                },settle)
            }
        }
        sign(l.dropper.offset(0,up),"dropper",on:picking,pickStart)
    }
    if sideLimit>0 && l.page.has(pointerX,pointerY) {scrollIndicator(l.page.child(0,0,l.page.w+3,l.page.h),panelOffset,sideLimit,inside:true){panelOffset=$0}}
}
private func cropPage(_ l:PreviewLayout) {
    sideLimit=0
    soft("Shape",l.shape.x,l.shape.cy,11,controls ? 0.82:0.41)
    let shape=PhotoRecipe.shapes.first{$0.0==shapeName}!.1
    let b=l.popup(82,gpu.measure(shape,13)+40)
    popupFace(b);popupKey(b,shape,"previewShape")
    control(l.straighten,"Straighten",recipe.degrees,recipe.angle,-45000,45000,{v in
        straightening=true
        var r=recipe;r.angle=v;change(r,whole:false)
    },{straightening=false;settle()})
    sign(l.sign(0),"turn-left"){turn(-1)}
    sign(l.sign(1),"turn-right"){turn(1)}
    sign(l.sign(2),"mirror"){mirror(false)}
    sign(l.sign(3),"topple"){mirror(true)}
    sign(l.sign(4),"reshape"){swapSides()}
    key(l.resetCrop,"Reset Crop",enabled:controls) {
        var r=recipe;r.crop=[0,0,1,1];r.angle=0;r.quarters=0;r.flip=false;change(r,whole:true)
    }
}
/// What red, green and blue, and each mixture of them, look like in the histogram: colour times opacity, and opacity.
private func mixtures()->[SIMD4<Double>] {
    let hues:[SIMD3<Double>]=dark ? [SIMD3(0.95,0.3,0.28),SIMD3(0.28,0.8,0.36),SIMD3(0.3,0.48,1)]:[SIMD3(1,0.6,0.58),SIMD3(0.6,0.9,0.63),SIMD3(0.62,0.72,1)]
    return (0..<8).map { mask in
        var c=SIMD3<Double>(repeating:0),a=0.0
        for (i,hue) in hues.enumerated() where mask & (1<<i) != 0 {
            // The first one blends with the glass, whose colour is not known here, so this is its usual one.
            let glass=dark ? SIMD3(0.36,0.31,0.36):SIMD3(0.75,0.7,0.75)
            let under=a>0 ? c/a:glass,both=dark ? under+hue-under*hue:under*hue
            if a==0 {c=(dark ? both:hue*0.6+both*0.4)*0.62;a=0.62;continue}
            c=hue*(0.62*(1-a))+c*0.38+both*(0.62*a);a=0.62+a-0.62*a
        }
        return SIMD4(c.x,c.y,c.z,a)
    }
}
private func curvePanel(_ b:Box) {
    let room=b.inset(1),w=room.w,h=room.h
    gpu.rect(room,ink,6,0.07)
    if state.bars.count==3 {
        // Four samples for each column, so that a narrow peak is neither lost nor too wide.
        let hues=mixtures(),bars=state.bars
        gpu.clipped(room) {
            for x in 0..<w {
                let samples=(0..<4).map { k->[Int] in
                    let at=(Double(x)+0.125+0.25*Double(k))/Double(w)*127,n=min(126,Int(at)),f=at-Double(n)
                    return bars.map{Int((Double(h)*0.94*(Double($0[n])*(1-f)+Double($0[n+1])*f)/1000).rounded())}
                }
                var floor=0
                for level in Set(samples.flatMap{$0}).sorted() where level>floor {
                    var c=SIMD4<Double>(repeating:0)
                    for sample in samples {c+=hues[(sample[0]>=level ? 1:0)|(sample[1]>=level ? 2:0)|(sample[2]>=level ? 4:0)]}
                    let k=c/max(c.w,1e-6)*255+0.5
                    if c.w>0 {gpu.rect(Box(room.x+x,room.bottom-level,1,level-floor),Int(k.x)<<16|Int(k.y)<<8|Int(k.z),0,Float(c.w/4))}
                    floor=level
                }
            }
        }
    }
    for n in 1...3 {
        gpu.rect(Box(b.x+Int((1+Double(w*n)/4).rounded(.toNearestOrEven)),room.y,1,h),ink,0,0.1)
        gpu.rect(Box(room.x,b.y+Int((1+Double(h*n)/4).rounded(.toNearestOrEven)),w,1),ink,0,0.1)
    }
    let line=dark ? 0xf0f0f2:0x2c2c2e,steps=recipe.curve(80)
    let x={(v:Double) in Double(room.x)+Double(w)*v},y={(v:Double) in Double(room.bottom)-Double(h)*v}
    gpu.clipped(room) {
        for i in 1..<80 {
            gpu.stroke(x(max(0.007,Double(i-1)/79)),y(steps[i-1]),x(min(0.993,Double(i)/79)),y(steps[i]),1.5,line)
        }
        if recipe.curve != PhotoRecipe.line || b.has(pointerX,pointerY) {
            for p in recipe.curve {gpu.dot(x(p.x),y(p.y),3.2,line)}
        }
    }
    guard controls else {return}
    button(b) {
        func spot()->(Double,Double) {
            (min(1,max(0,Double(pointerX-room.x)/Double(w))),min(1,max(0,1-Double(pointerY-room.y)/Double(h))))
        }
        let (px,py)=spot()
        func far(_ p:PhotoRecipe.Point)->Double {hypot((p.x-px)*Double(w),(p.y-py)*Double(h))}
        var n=recipe.curve.indices.min{far(recipe.curve[$0])<far(recipe.curve[$1])}!
        let close=far(recipe.curve[n])<11
        if again("curve") {
            if close && n>0 && n<recipe.curve.count-1 {var r=recipe;r.curve.remove(at:n);change(r,whole:true)}
            return
        }
        if !close {
            var r=recipe
            guard let new=r.addPoint(px,py) else {return}
            n=new;change(r,whole:false)
        }
        slide={_ in
            let (px,py)=spot()
            var r=recipe
            if r.curve.indices.contains(n) {r.movePoint(n,px,py);change(r,whole:false)}
        }
        lift=settle
    }
}
private func footer(_ l:PreviewLayout) {
    if let p=problem {
        let words=wrapped(p.text,210,11),h=20+14*words.count+34,y=l.more.bottom-h
        gpu.rect(Box(l.more.x-8,y-10,237,h+18),colors.window.rgb,10,0.96)
        gpu.text(p.title,l.note.cx,y+7,11,ink,center:true,face:.bold)
        for (i,line) in words.enumerated() {soft(line,l.note.cx,y+27+14*i,11,0.55,center:true)}
        key(Box(l.more.x,l.more.y,221,23),"OK",primary:true,understood)
        return
    }
    soft(gpu.fitted(note,l.note.w,11),l.note.cx,l.note.cy,11,0.55,center:true)
    let live=ready
    sign(l.tool(0),"undo",live && (steps.now>0 || recipe != steps.current)){go(-1)}
    sign(l.tool(1),"redo",live && steps.redo){go(1)}
    sign(l.tool(2),"compare",live,on:comparing){compare(true);lift={compare(false)}}
    key(l.reset,"Reset",enabled:live && recipe != PhotoRecipe(),reset)
    key(l.more,"More ▾",enabled:live){popup("previewMore",l.more.x,l.more.y-moreItems().reduce(10){$0+$1.height})}
    key(l.save,"Save",enabled:canSave,primary:true){save()}
}
func wrapped(_ text:String,_ width:Int,_ size:Int)->[String] {
    var rows=[""]
    for word in text.split(separator:" ") {
        let longer=rows[rows.count-1].isEmpty ? String(word):rows[rows.count-1]+" "+word
        if gpu.measure(longer,size)>width && !rows[rows.count-1].isEmpty {rows.append(gpu.fitted(String(word),width,size))} else {rows[rows.count-1]=longer}
    }
    return rows
}
private func understood() {
    let ends=problem?.ends==true
    problem=nil
    if ends {closePage("preview")}
    dirty()
}

// MARK: The mouse on the photo

private func press(_ l:PreviewLayout) {
    guard ready else {return}
    let c=l.canvas,x=Double(pointerX-c.x),y=Double(pointerY-c.y)
    let at=l.place(size,recipe,cropping:cropping,zoom:zoomed,shift:&shift),(w,h)=PreviewLayout.part(size,recipe,cropping:cropping)
    if picking {
        let fx=(x-at.x)/at.by,fy=(y-at.y)/at.by
        guard fx>=0,fy>=0,fx<w,fy<h else {return}
        let (fw,fh)=recipe.frame(size.0,size.1),m=recipe.matrix(size.0,size.1)
        let px=fx+(cropping ? 0:recipe.crop[0]*fw),py=fy+(cropping ? 0:recipe.crop[1]*fh)
        let sx=min(1,max(0,(m[0]*px+m[1]*py+m[2])/size.0)),sy=min(1,max(0,(m[3]*px+m[4]*py+m[5])/size.1))
        picking=false;say("")
        ask("balance\t\(serial)\t\(Int(sx*1e6))\t\(Int(sy*1e6))\t"+recipe.text)
        return
    }
    if cropping {
        guard controls else {return}
        let b=cropBox(l)
        guard let (across,down)=PreviewLayout.grip(Double(pointerX),Double(pointerY),b.0,b.1,b.2,b.3) else {return}
        let start=recipe.crop,x0=pointerX,y0=pointerY
        slide={_ in
            var r=recipe
            r.pull(start,across,down,Double(pointerX-x0)/(w*at.by),Double(pointerY-y0)/(h*at.by),ratio:ratio,size.0,size.1)
            change(r,whole:false)
        }
        lift=settle
        return
    }
    if again("canvas") {
        if zoomed>1 {zoomTo(1)} else {actualSize((x,y))}
        return
    }
    if !editing && zoomed<=1 {
        if !isTiled("preview"),let b=windowBox("preview") {drag=("preview",pointerX-b.x,pointerY-b.y)}
        return
    }
    let start=shift,x0=pointerX,y0=pointerY
    slide={_ in shift=(start.0+Double(pointerX-x0),start.1+Double(pointerY-y0));dirty()}
}
func previewLift() {
    let end=lift
    lift=nil
    if let end=end {end();dirty()}
}
private func point(_ name:String) {
    pointer=name;pointerWish=name;settlePointer()
}
/// The pointer says what a drag would do.
func previewPointer() {
    guard running || !pointer.isEmpty,slide==nil else {return}
    var name=""
    if page=="preview",overlay.isEmpty,ready,pending==nil,let frame=windowBox("preview") {
        let l=layout(frame)
        if l.canvas.has(pointerX,pointerY) {
            if picking {name="crosshair"}
            else if cropping {
                let b=cropBox(l)
                if let (x,y)=PreviewLayout.grip(Double(pointerX),Double(pointerY),b.0,b.1,b.2,b.3) {
                    name=x==0 && y==0 ? "move":y==0 ? "ew-resize":x==0 ? "ns-resize":x==y ? "nwse-resize":"nesw-resize"
                }
            } else if zoomed>1 {name="grab"}
        }
    }
    point(name)
}
func previewScroll(_ direction:Int)->Bool {
    if overlay=="previewOpen" {listOffset=min(listLimit,max(0,listOffset+direction*63));dirty();return true}
    guard page=="preview",overlay.isEmpty,pending==nil,let frame=windowBox("preview") else {return false}
    let l=layout(frame)
    if l.canvas.has(pointerX,pointerY) {
        zoomTo(zoomed*exp(Double(-direction)*0.2),(Double(pointerX-l.canvas.x),Double(pointerY-l.canvas.y)))
    } else {panelOffset=min(sideLimit,max(0,panelOffset+direction*54));dirty()}
    return true
}

// MARK: Menus and keys

private var mayCopy:Bool {ready && !state.busy && saving==nil && !state.copying}
private var copyItem:MenuItem {
    MenuItem("Copy","⌘C",enabled:mayCopy) {
        guard mayCopy else {return}
        problem=nil
        ask("copy\t\(state.generation)\t"+wanted.text)
    }
}
private func moreItems()->[MenuItem] {
    let free=ready && saving==nil
    return [MenuItem("Save as New JPEG",enabled:free){save("jpeg")},MenuItem("Save as New PNG",enabled:free){save("png")},
            MenuItem("Save as New 16-bit TIFF",enabled:free){save("tiff")},.divider,
            MenuItem("Revert to Original",enabled:free && state.edited,action:revert),MenuItem("Close"){closePage("preview")}]
}
private func menuRows(_ name:String)->[MenuItem]? {
    let free=ready && saving==nil,view=ready && !cropping
    switch name {
    case "previewLook":return PhotoRecipe.looks.map{look in MenuItem(look.1,checked:recipe.look==look.0){var r=recipe;r.look=look.0;change(r,whole:true)}}
    case "previewShape":return PhotoRecipe.shapes.map{shape in MenuItem(shape.1,checked:shapeName==shape.0){setShape(shape.0)}}
    case "previewMore":return moreItems()
    case "previewShare":
        return [MenuItem("Email…",enabled:free){shareFile("preview:"+String(state.generation),state.name,edited:edited)},.divider,copyItem,.divider,MenuItem("Save as New JPEG",enabled:free){save("jpeg")},MenuItem("Save as New PNG",enabled:free){save("png")}]
    case "File":
        return [MenuItem("Open…","⌘O",enabled:saving==nil,action:choosePhoto),.divider,
                MenuItem("Save","⌘S",enabled:canSave){save()},MenuItem("Save as New JPEG","⇧⌘S",enabled:free){save("jpeg")},
                MenuItem("Save as New PNG",enabled:free){save("png")},MenuItem("Save as New 16-bit TIFF",enabled:free){save("tiff")},.divider,
                MenuItem("Revert to Original",enabled:free && state.edited,action:revert),.divider,
                MenuItem("Close","⌘W"){closePage("preview")}]
    case "Edit":
        return [MenuItem("Undo","⌘Z",enabled:ready && (steps.now>0 || recipe != steps.current)){go(-1)},
                MenuItem("Redo","⇧⌘Z",enabled:ready && steps.redo){go(1)},.divider,
                copyItem,.divider,
                MenuItem("Reset All Changes",enabled:ready && recipe != PhotoRecipe(),action:reset)]
    case "View":
        return [MenuItem("Zoom In","⌘+",enabled:view){zoomTo(zoomed*1.25)},MenuItem("Zoom Out","⌘-",enabled:view){zoomTo(zoomed*0.8)},
                MenuItem("Zoom to Fit","⌘0",enabled:view){zoomTo(1)},MenuItem("Actual Size","⌘1",enabled:view){actualSize()},.divider,fullScreenItem()]
    case "Photo":
        return [MenuItem(editing ? "Done Editing":"Edit","⌘E",enabled:free,action:edit),.divider,
                MenuItem("Adjust",enabled:controls,checked:editing && !cropping){setTab("adjust")},MenuItem("Crop",enabled:controls,checked:editing && cropping){setTab("crop")},.divider,
                MenuItem("Improve Automatically",enabled:controls,action:auto),.divider,
                MenuItem("Rotate Left","⌘L",enabled:controls){rotate(-1)},MenuItem("Rotate Right","⌘R",enabled:controls){rotate(1)},
                MenuItem("Flip Horizontally",enabled:controls){mirror(false)},MenuItem("Flip Vertically",enabled:controls){mirror(true)}]
    default:return nil
    }
}
func previewContextMenu()->[MenuItem] {
    var rows=[copyItem,.divider,MenuItem(editing ? "Done Editing":"Edit","⌘E",enabled:ready && saving==nil,action:edit),.divider]
    rows+=menuRows("View") ?? []
    return rows
}
func previewOverlay(_ name:String)->Bool {
    if name=="previewOpen" {chooser();return true}
    guard page=="preview",let rows=menuRows(name) else {return false}
    drawMenu(name,rows,minimum:name=="previewLook" || name=="previewShape" ? 120:175)
    return true
}
func previewShortcut(_ key:Int32,_ shift:Bool)->Bool {
    guard overlay.isEmpty else {return false}
    switch key {
    case 99 where !shift:if copyItem.enabled {copyItem.action()} else {beep()}
    case 111:if saving==nil {choosePhoto()}
    case 115:save()
    case 83:save("jpeg")
    case 122:go(shift ? 1:-1)
    case 90:go(1)
    case 43,61,0xffab:zoomTo(zoomed*1.25)
    case 45,0xffad:zoomTo(zoomed*0.8)
    case 48:zoomTo(1)
    case 49:actualSize()
    case 101:edit()
    case 108:rotate(-1)
    case 114:rotate(1)
    default:return false
    }
    dirty();return true
}
func previewKey(_ key:Int32)->Bool {
    if overlay=="previewOpen" {
        let photos=folders.filter{$0.count==2 && $0[0]=="photo"}.count,places=folders.filter{$0.count==2 && $0[0]=="folder"}.count,count=photos+places
        switch key {
        case 0xff1b:overlay=""
        case 0xff0d:openPicked()
        case 0xff51,0xff52,0xff53,0xff54:
            let step=key==0xff51 ? -1:key==0xff53 ? 1:key==0xff52 ? -4:4
            if count>0 {picked=picked.map{$0+step<0 || $0+step>=count ? $0:$0+step} ?? 0;reveal()}
        default:break
        }
        dirty();return true
    }
    if overlay.isEmpty && key==32 && !editing {closePage("preview");return true}
    guard overlay.isEmpty,key==0xff1b else {return false}
    if problem != nil {understood()}
    else if picking {pickStart()}
    else if isFull("preview") {toggleFull("preview")}
    else if expanded.contains("preview") {expanded.remove("preview")}
    else if editing {edit()}
    else {closePage("preview")}
    dirty();return true
}

// MARK: Choosing a photo

private func choosePhoto() {
    guard saving==nil else {return}
    picked=nil;listOffset=0
    overlay=""
    popup("previewOpen");ask("browse")
}
/// A picture that was dropped on Preview, from any of Native's folders.
func previewFile(_ path:String,tool:PhotoTool?=nil) {
    openPage("preview")
    guard saving==nil else {return}
    settle();setAside();overlay=""
    nextTool=tool.map{(NativeVolume.name(path),$0,state.generation)}
    ask("file\t"+path.utf8.map{b in (48...57).contains(b) || (65...90).contains(b) || (97...122).contains(b) || b==47 ? String(UnicodeScalar(b)):"%"+(b<16 ? "0":"")+String(b,radix:16)}.joined())
}
private var choices:[[String]] {folders.filter{$0.count==2 && $0[0] != "at"}}
private func openPicked() {
    guard let n=picked,choices.indices.contains(n) else {return}
    let places=choices.filter{$0[0]=="folder"}.count
    if n<places {picked=nil;listOffset=0;ask("browse\t\(n)")}
    else {
        settle();setAside()
        nextTool=nil;overlay="";ask("open\t\(state.listing)\t\(n-places)")
    }
}
private func area(_ b:Box)->Box {b.child(20,54,b.w-40,b.h-114)}
private func reveal() {
    guard let n=picked,let frame=windowBox("preview") else {return}
    let a=area(PreviewLayout.chooser(frame)),cell=PreviewLayout.chooserCell(n,a,scroll:listOffset)
    if cell.y<a.y {listOffset-=a.y+6-cell.y} else if cell.bottom>a.bottom {listOffset+=cell.bottom-a.bottom+6}
}
private func chooser() {
    guard let frame=windowBox("preview") else {overlay="";return}
    let b=PreviewLayout.chooser(frame)
    gpu.rect(frame,0,isTiled("preview") ? 0:PreviewLayout.corner,0.28)
    shadow(b,12);gpu.paint(b,colors.window,12);gpu.outline(b,12,dark ? 0xffffff:0,dark ? 0.16:0.14);button(b){}
    let place=folders.first{$0.count==2 && $0[0]=="at"}?[1] ?? ""
    gpu.text(place.isEmpty ? "Pictures":gpu.fitted(place,b.w-120,15,face:.bold),b.x+(place.isEmpty ? 20:52),b.y+28,15,ink,face:.bold)
    if !place.isEmpty {
        let back=b.child(14,14,30,28)
        if button(back,{picked=nil;listOffset=0;ask("browse\tup")}) {gpu.paint(back,colors.fill,7)}
        symbol("back",back.cx,back.cy,15,ink)
    }
    let a=area(b),rows=choices,places=rows.filter{$0[0]=="folder"}.count
    card(a,8,colors.pane.rgb,colors.line.rgb)
    listLimit=max(0,PreviewLayout.chooserHeight(rows.count,a)-a.h);listOffset=min(listLimit,max(0,listOffset))
    var missing=[Int]()
    gpu.clipped(a.inset(1)) {
        for (i,row) in rows.enumerated() {
            let cell=PreviewLayout.chooserCell(i,a,scroll:listOffset)
            if cell.bottom<a.y {continue}
            if cell.y>a.bottom {break}
            let spot=cell.child(7,6,120,84),on=picked==i
            if on {gpu.paint(cell.child(0,0,cell.w,97),colors.fill,8)}
            if i<places {gpu.icon("folder",spot.cx,spot.cy,72)}
            else {
                let path="/run/preview/thumbs/\(state.listing)-\(i-places)-420.jpg"
                if let (w,h)=gpu.photoSize(path),w>0 {
                    let p=CameraLayout.fit(spot,w,h)
                    gpu.photo(path,p,3,1);gpu.outline(p,3,dark ? 0xffffff:0,dark ? 0.3:0.28)
                } else {
                    gpu.icon("pk-pictures",spot.cx,spot.cy,34,muted)
                    if access(path,R_OK) != 0 {missing.append(i-places)}
                }
            }
            let name=gpu.fitted(row[1],cell.w-10,12),w=gpu.measure(name,12)
            if on {gpu.rect(Box(cell.cx-w/2-5,cell.y+100,w+10,18),tint,5)}
            gpu.text(name,cell.cx,cell.y+109,12,on ? 0xffffff:ink,center:true)
            button(cell) {
                picked=i
                if again("photo\(i)") {openPicked()}
            }
        }
    }
    if rows.isEmpty {gpu.text(folders.isEmpty ? "Reading Pictures…":"There are no photos in here.",a.cx,a.cy,13,muted,center:true)}
    scrollIndicator(a.inset(3),listOffset,listLimit,inside:true){listOffset=$0}
    if !missing.isEmpty {
        let packet="thumbs\t\(state.listing)\t"+missing.prefix(60).map(String.init).joined(separator:","),now=frame_time()
        if thumbsAsked.0 != packet || now-thumbsAsked.1>2 {thumbsAsked=(packet,now);ask(packet)}
    }
    let y=b.bottom-42
    dialogKey(Box(b.right-100,y,80,26),"Open",picked != nil,true,openPicked)
    dialogKey(Box(b.right-188,y,80,26),"Cancel",true,false){overlay=""}
}
private func dialogKey(_ b:Box,_ title:String,_ enabled:Bool,_ primary:Bool,_ run:@escaping ()->Void) {
    let over=enabled && button(b,run),alpha:Float=enabled ? 1:0.5
    keyFace(b,enabled,primary)
    if over {gpu.rect(b,ink,6,0.05)}
    gpu.text(title,b.cx,b.cy,13,primary ? 0xffffff:ink,center:true,alpha:alpha,face:.medium)
}

func previewTitleTools(sample:Bool=false)->[TitleTool] {
    var tools=[TitleTool]()
    if editing && !sample {
        tools.append(TitleTool("pk-fine-look-edit","Markup",enabled:saving==nil,selected:true){_ in edit()})
    } else if ready || sample {
        if compactFrames {tools.append(TitleTool("pk-screen","Borderless",selected:borderless){_ in toggleBorderless()})}
        tools.append(TitleTool("pk-fine-look-share","Share"){k in popup("previewShare",k.x,k.bottom+4)})
        tools.append(TitleTool("pk-fine-look-edit","Markup",enabled:saving==nil){_ in edit()})
        if sample || state.inplace && !state.raw {tools.append(TitleTool("pk-fine-look-turn","Rotate",enabled:saving==nil){_ in rotate(-1)})}
    }
    return tools
}
