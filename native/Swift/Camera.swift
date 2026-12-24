import PacificNativeKit
import Glibc

/// Image Capture. The host's camera service reads the card and copies the photos.
/// This view sends row numbers only, and keeps the choice of the person until the import.
private var list=CameraList(),state=CameraState(),folders=[[String]]()
private var mode="review",kind="all",showEarlier=false
private var marks=[String:Bool](),lastMark:Int?,cursorShot:Int?
private var picked=Set<Int>(),anchor:Int?
private var offset=0,sheetOffset=0,sheetLimit=0
private var shown=[Int](),cells=[(Box,Int)]()
private var outbox=[String](),waiting=0.0,running=false,asked=[String:Double]()
private var peeked=0,pickedFolder:Int?,clicked=(index:-1,time:0.0)
private var answered = -1

private var formats:String {
    get {let v=prefs["camera_formats"] ?? "both";return ["both","raw","jpeg"].contains(v) ? v:"both"}
    set {prefs["camera_formats"]=newValue}
}
private var dated:Bool {prefs["camera_destination"] != "flat"}
private var photoSize:Int {min(210,max(92,Int(prefs["camera_size"] ?? "") ?? 140))}
private let formatNames=[("both","RAW + JPEG"),("raw","RAW Only"),("jpeg","JPEG Only")]
private let kindNames=[("all","All Items"),("new","New Items"),("raw","RAW"),("jpeg","JPEG"),("movies","Movies")]
private var hasSource:Bool {state.sources.contains{$0.selected}}
private var reviewing:Bool {mode=="review"}

// MARK: Requests

/// One request at a time. The next one waits for the answer, so two never arrive as one.
private func ask(_ packet:String) {
    if packet.hasPrefix("look") {outbox.removeAll{$0.hasPrefix("look")}}
    outbox.append(packet)
    send()
}
private func send() {
    guard !outbox.isEmpty,waiting==0 || frame_time()-waiting>3 else {return}
    if sendSetting("camera",outbox[0]) {outbox.removeFirst();waiting=frame_time()}
    else {outbox=[];complain("The camera service is unavailable.")}
}
func openCamera() {
    if !running {
        running=true;mode="review";kind="all"
        ask("open")
    }
}
/// A copy has to end first. Otherwise a half import would look finished.
func closeCamera()->Bool {
    if state.busy {
        complain("Click Cancel to stop the import before closing.")
        openPage("imagecapture");complain("Click Cancel to stop the import before closing.")
        return false
    }
    running=false;outbox=[];waiting=0
    ask("close")
    list=CameraList();state=CameraState();folders=[];asked=[:]
    startList()
    gpu.forgetPhotos()
    return true
}
func cameraBusy()->Bool {running && state.busy}
private func startList() {
    marks=[:];lastMark=nil;cursorShot=nil;picked=[];anchor=nil;offset=0
}
func receiveCamera() {
    folders=readRows("/run/camera/folders")
    guard let next=CameraState(readRows("/run/camera/status")) else {return}
    // The answer to “close” counts too, or a window that opens again would wait for it.
    if next.answered != answered {answered=next.answered;waiting=0}
    guard running else {send();return}
    let before=state
    state=next
    if next.generation != list.generation || next.revision != list.revision,
       let rows=CameraList(readRows("/run/camera/list")) {
        if rows.generation != list.generation {startList();gpu.forgetPhotos();asked=[:]}
        list=rows
        refill()
    }
    if before.busy && !next.busy {picked=[];cursorShot=nil;lastMark=nil;offset=0}
    if before.busy && !next.busy {
        if !next.fault.isEmpty {beep()} else if !next.summary.hasPrefix("Stopped") {hear(.done)}
    }
    send()
}
private func refill() {
    shown=reviewing ? list.offered(formats,earlier:showEarlier):list.filtered(kind)
    if let c=cursorShot,!shown.contains(c) {cursorShot=nil}
    if !reviewing {picked.formIntersection(shown)}
}
private func path(_ file:Int,_ edge:Int=420)->String {"/run/camera/thumbs/\(list.generation)-\(file)-\(edge).jpg"}

// MARK: Choice

private func key(_ shot:Int)->String {list.shots[shot].name+"/\(shot)"}
private func skipped(_ shot:Int)->Bool {marks[key(shot)] ?? list.shots[shot].earlier}
private func mark(_ shots:[Int],_ skip:Bool) {
    for shot in shots {marks[key(shot)]=skip}
    dirty()
}
private func toggle(_ shot:Int,stretch:Bool=false) {
    guard !state.busy else {return}
    if stretch,let last=lastMark,let a=shown.firstIndex(of:last),let b=shown.firstIndex(of:shot) {
        mark(Array(shown[min(a,b)...max(a,b)]),skipped(last))
    } else {mark([shot],!skipped(shot))}
    lastMark=shot
}
private func setMode(_ next:String) {
    guard next != mode else {return}
    let browse=mode != "review" && next != "review"
    mode=next;offset=0
    if !browse {picked=[];anchor=nil;cursorShot=nil}
    refill();dirty()
}
private func choose(_ file:Int) {
    let modifiers=terminal_modifiers()
    if modifiers & 1 != 0,let from=anchor.flatMap({shown.firstIndex(of:$0)}),let to=shown.firstIndex(of:file) {
        picked=Set(shown[min(from,to)...max(from,to)])
    } else if modifiers & 12 != 0 {
        if picked.remove(file)==nil {picked.insert(file)}
        anchor=file
    } else {picked=[file];anchor=file}
}
private func downloadFiles(_ files:Set<Int>) {
    guard !files.isEmpty,!state.busy,!state.scanning else {return}
    ask("import\t\(list.generation)\t"+(dated ? "dated":"flat")+"\tboth\t0\t"+CameraList.mask(files,list.files.count))
}
private func importReview() {
    let kept=shown.filter{!skipped($0)}
    guard reviewing,!kept.isEmpty,!state.busy,!state.scanning else {return}
    ask("import\t\(list.generation)\treview\t"+formats+"\t"+(showEarlier ? "1":"0")+"\t"+CameraList.mask(Set(kept),list.shots.count))
}
private var current:Int? {
    if reviewing {return cursorShot.map(list.face)}
    return shown.first{picked.contains($0)}
}
private func peek() {
    guard let file=current else {return}
    peeked=file;overlay="cameraPeek"
    ask("look\t\(list.generation)\t2048\t\(file)");dirty()
}
private func showPictures() {
    message="Your photos are in Pictures. Native’s Finder can’t open that folder yet."
}
private func chooseFolder() {
    guard !state.busy else {return}
    pickedFolder=nil;sheetOffset=0;folders=[]
    popup("cameraFolders");ask("browse")
}

// MARK: Window

private func popupButton(_ b:Box,_ title:String,_ enabled:Bool=true,_ open:@escaping ()->Void) {
    let over=enabled && button(b,open)
    card(b,6,colors.key.rgb,colors.keyline.rgb)
    if over {gpu.rect(b,ink,6,0.04)}
    gpu.text(title,b.x+10,b.cy,13,enabled ? ink:muted,limit:b.w-28)
    symbol("fine-arrow",b.right-16,b.cy,10,enabled ? ink:muted)
}
private func key(_ b:Box,_ title:String,enabled:Bool=true,primary:Bool=false,_ run:@escaping ()->Void) {
    let over=enabled && button(b,run)
    keyFace(b,enabled,primary)
    if over {gpu.rect(b,ink,6,0.05)}
    gpu.text(title,b.cx,b.cy,13,primary ? 0xffffff:ink,center:true,alpha:enabled ? 1:0.5,face:.medium)
}
private func tool(_ b:Box,_ glyph:String,_ enabled:Bool,_ run:@escaping ()->Void) {
    if enabled && button(b,run) {gpu.paint(Box(b.x,b.cy-13,b.w,26),colors.fill,7)}
    symbol(glyph,b.cx,b.cy,16,enabled ? ink:colors.track.rgb)
}
func cameraWindow(_ b:Box) {
    let l=CameraLayout(b),free = !state.busy
    // Sidebar
    gpu.text("Devices",b.x+20,b.y+69,11,muted,face:.bold)
    if state.sources.isEmpty {gpu.text("No devices",b.x+20,b.y+91,12,muted)}
    gpu.clipped(l.devices) {
        for (i,source) in state.sources.enumerated() {
            let row=l.device(i)
            if source.selected {gpu.paint(row,colors.chosen,6)}
            symbol(source.folder ? "folder":"fine-camera",b.x+28,row.cy,source.folder ? 18:20,dark && (prefs["accent"] ?? "blue")=="blue" ? 0x0091ff:tint)
            let face:Typeface=source.selected ? .bold:.medium
            gpu.text(gpu.fitted(source.name,row.right-b.x-52,13,face:face),b.x+46,row.cy,13,free ? ink:muted,face:face)
            if free && !source.selected {button(row){ask("source\t\(i)")}}
        }
    }
    key(l.chooseFolder,"Choose Folder…",enabled:free,chooseFolder)
    // Toolbar
    let name=state.sources.first{$0.selected}?.name ?? "Image Capture"
    let segments=l.segments(review:reviewing)
    gpu.text(gpu.fitted(name,segments.x-b.x-222,15,face:.bold),b.x+206,b.y+26,15,ink,face:.bold)
    gpu.paint(segments,colors.fill,7)
    for (i,item) in [("review","fine-check"),("list","fine-list"),("grid","fine-grid")].enumerated() {
        let cell=l.segment(i,review:reviewing)
        if mode==item.0 {
            gpu.rect(cell.offset(0,1),0,5,0.16)
            gpu.paint(cell,colors.key,5)
        }
        symbol(item.1,cell.cx,cell.cy,16,ink)
        button(cell){setMode(item.0)}
    }
    if !reviewing {
        popupButton(l.filter,kindNames.first{$0.0==kind}!.1,free){popup("cameraFilter",l.filter.x,l.filter.y)}
    }
    tool(l.refresh,"fine-refresh",free){ask("refresh")}
    tool(l.options,"fine-more",free){popup("cameraOptions",l.options.cx-246,l.options.cy)}
    gpu.paint(Box(l.pane.x,b.y+51,l.pane.w,1),colors.line)
    // Photos
    gpu.paint(l.pane,colors.pane)
    let limit=max(0,(mode=="list" ? shown.count*CameraLayout.row:l.height(shown.count,photoSize,review:reviewing))
                  - (mode=="list" ? l.table.h:l.pane.h))
    offset=min(limit,max(0,offset))
    cells.removeAll(keepingCapacity:true)
    button(l.pane) {
        focusField=""
        if reviewing {cursorShot=nil} else {picked=[];anchor=nil}
    }
    if shown.isEmpty {emptyPane(l)}
    else if mode=="list" {table(l)}
    else {grid(l)}
    wantPreviews()
    scrollIndicator(mode=="list" ? l.table:l.pane,offset,limit,inside:true){offset=$0}
    footer(l)
}
/// The previews on the screen, most important first. The service drops what has scrolled away.
private func wantPreviews() {
    guard !state.busy,overlay != "cameraPeek" else {return}
    let now=frame_time()
    let missing=cells.map{reviewing ? list.face($0.1):$0.1}.filter { file in
        gpu.photoSize(path(file))==nil && access(path(file),R_OK) != 0
    }
    guard !missing.isEmpty else {return}
    let packet="look\t\(list.generation)\t420\t"+missing.prefix(200).map(String.init).joined(separator:",")
    if now-(asked[packet] ?? -9)>2 {asked=[packet:now];ask(packet)}
}
private func picture(_ file:Int,_ cell:Box,_ alpha:Float=1,selected:Bool=false)->Box {
    if let (w,h)=gpu.photoSize(path(file)),w>0 {
        let b=CameraLayout.fit(cell,w,h),r=CameraLayout.corner(b)
        if selected {gpu.rect(b.inset(-2),tint,r+2)}
        if alpha<1 {gpu.paint(b,colors.pane,r)}
        gpu.photo(path(file),b,r,alpha)
        gpu.outline(b,r,dark ? 0xffffff:0,dark ? 0.3:0.28)
        return b
    }
    let edge=min(36,cell.h-2),b=Box(cell.cx-edge/2,cell.cy-edge/2,edge,edge)
    if selected {gpu.outline(b.inset(-6),6,tint)}
    gpu.icon("pk-"+(list.files[file].sort=="movie" ? "videos":"pictures"),b.cx,b.cy,edge,muted,alpha)
    return b
}
private func badge(_ x:Int,_ y:Int,_ radius:Int,_ color:Int,_ glyph:String) {
    gpu.rect(Box(x-radius-1,y-radius-1,2*radius+2,2*radius+2),0xffffff,radius+1)
    gpu.rect(Box(x-radius,y-radius,2*radius,2*radius),color,radius)
    symbol(glyph,x,y,16,0xffffff)
}
/// Long names keep their start and their end.
private func middle(_ text:String,_ width:Int,_ size:Int)->String {
    guard gpu.measure(text,size)>width else {return text}
    let c=Array(text)
    var keep=c.count-1
    while keep>2 {
        let short=String(c[..<((keep+1)/2)])+"…"+String(c[(c.count-keep/2)...])
        if gpu.measure(short,size)<=width {return short}
        keep-=1
    }
    return "…"
}
private func grid(_ l:CameraLayout) {
    let size=photoSize
    gpu.clipped(l.pane) {
        for (i,n) in shown.enumerated() {
            let cell=l.cell(i,size,review:reviewing,scroll:offset)
            if cell.bottom+24<l.pane.y {continue}
            if cell.y>l.pane.bottom {break}
            cells.append((Box(cell.x-6,cell.y-6,cell.w+12,cell.h+32),n))
            let caption:String
            if reviewing {
                let skip=skipped(n),b=picture(list.face(n),cell,skip ? 0.22:1,selected:cursorShot==n && page=="imagecapture")
                if skip {badge(b.right-15,b.y+15,10,0xdb3630,"fine-cross")}
                caption=list.shots[n].name+"  "+list.shots[n].time
            } else {
                if picked.contains(n) {for k in 0..<3 {gpu.outline(cell.inset(k),7-k,tint)}}
                _=picture(n,cell)
                if list.files[n].saved {badge(cell.right-14,cell.bottom-14,9,0x26ad57,"fine-tick")}
                caption=list.files[n].name
            }
            gpu.text(middle(caption,size,12),cell.cx,cell.bottom+12,12,ink,center:true)
            button(cells.last!.0){press(n)}
        }
    }
}
private func table(_ l:CameraLayout) {
    let xs=l.columnText,head=l.pane.child(0,0,l.pane.w,CameraLayout.header)
    gpu.paint(head,colors.window)
    gpu.paint(head.child(0,head.h-1,head.w,1),colors.line)
    for (i,title) in ["Name","Kind","Date","Size","Status"].enumerated() {gpu.text(title,xs[i],head.y+15,12,muted,face:.bold)}
    gpu.clipped(l.table) {
        for i in (offset/CameraLayout.row)..<max(offset/CameraLayout.row,min(shown.count,(offset+l.table.h)/CameraLayout.row+1)) {
            let row=l.listRow(i,scroll:offset),n=shown[i],file=list.files[n],on=picked.contains(n)
            cells.append((row,n))
            if on {gpu.rect(row,tint)}
            _=picture(n,l.listPhoto(row))
            let color=on ? 0xffffff:ink
            gpu.text(middle(file.name,xs[1]-row.x-76,13),row.x+60,row.cy,13,color)
            for (x,value) in zip(xs.dropFirst(),[file.kind,file.date,CameraList.amount(file.bytes),file.saved ? "Imported":""]) {
                gpu.text(value,x,row.cy,13,color,limit:180)
            }
            button(row){press(n)}
        }
    }
}
private func press(_ n:Int) {
    let now=frame_time(),double=clicked.index==n && now-clicked.time<0.4
    clicked=double ? (-1,0):(n,now)
    focusField=""
    guard !state.busy else {return}
    if reviewing {
        cursorShot=n
        // The second click takes back what the first one changed.
        toggle(n,stretch:shift_pressed() != 0)
        if double {peek()}
    } else {
        choose(n)
        if double {peek()}
    }
}
private func emptyPane(_ l:CameraLayout) {
    var title="",detail=[String](),offer=false
    if state.scanning || (!hasSource && state.phase.isEmpty) {title="Reading camera…"}
    else if hasSource && reviewing && !list.files.isEmpty {
        title=state.result.isEmpty ? "No new photos":"Import finished"
        detail=[state.result.isEmpty ? "Everything on this camera was imported or left out before.":state.result]
        let left=list.shots.filter{$0.earlier}.count
        if left>0 && !showEarlier {
            detail.append("\(CameraList.grouped(left)) left out. To see "+(left==1 ? "it":"them")+" again, use the menu at the top right.")
        }
        if formats != "both" {detail.append("Only "+(formats=="raw" ? "RAW":"JPEG")+" files are shown.")}
    } else if hasSource {
        title=kind=="new" ? "No new items":"No items"
        detail=["Choose another folder or change the filter."];offer=true
    } else {
        title="No camera connected"
        detail=["Connect a camera by USB or insert a memory card.","On a Sony camera, choose Mass Storage (MSC)."];offer=true
    }
    let c=l.pane.cx,height=121+(detail.isEmpty ? 0:11+15*detail.count)+(offer ? 43:0)
    var y=l.pane.cy-height/2
    gpu.icon("imagecapture",c,y+43,86);y+=97
    gpu.text(title,c,y+12,20,ink,center:true,face:.bold);y+=24
    if !detail.isEmpty {y+=11}
    for line in detail {gpu.text(line,c,y+7,12,muted,center:true);y+=15}
    if offer {key(Box(c-65,y+17,130,26),"Choose Folder…",enabled:!state.busy,chooseFolder)}
}
private func noteText()->String {
    if !state.note.isEmpty {return state.note}
    if !state.fault.isEmpty {return state.fault}
    if !hasSource {return "Originals stay on the camera."}
    let dot="   ·   "
    if reviewing {
        if shown.isEmpty {return state.scanning ? "Reading camera…":state.summary.isEmpty ? "Originals stay on the camera.":state.summary}
        let kept=shown.filter{!skipped($0)}
        let size=list.bytes(kept.flatMap{list.chosen($0,formats)}.filter{!list.files[$0].saved})
        var parts=[kept.count<shown.count ? CameraList.grouped(kept.count)+" of "+CameraList.grouped(shown.count)+" will be imported":"Click the photos you don’t want",
                   CameraList.amount(size)]
        if let speed=state.sources.first(where:{$0.selected})?.speed,(1...480).contains(speed),size>0 {
            parts.append("USB 2 connection, about "+CameraList.duration(Double(size)/35e6))
        }
        return (state.scanning ? "Reading camera…"+dot:"")+parts.joined(separator:dot)
    }
    var text=CameraList.grouped(shown.count)+(shown.count==1 ? " item":" items")
    if !picked.isEmpty {text=CameraList.grouped(picked.count)+" of "+text+" selected"}
    if state.scanning {return "Reading camera…"+dot+text}
    if !shown.isEmpty {
        text+=dot+CameraList.amount(list.bytes(picked.isEmpty ? shown:Array(picked)))
        let saved=list.files.filter{$0.saved}.count
        if picked.isEmpty && saved>0 && kind=="all" {text+=dot+CameraList.grouped(saved)+" imported"}
    }
    return text
}
private func footer(_ l:CameraLayout) {
    let f=l.foot
    gpu.paint(f.child(0,0,f.w-10,f.h),colors.bar)
    gpu.paint(f.child(f.w-10,0,10,f.h-10),colors.bar)
    gpu.paint(f.child(f.w-20,f.h-20,20,20),colors.bar,10)
    gpu.paint(f.child(0,0,f.w,1),colors.line)
    gpu.text(gpu.fitted(noteText(),l.note.w,12),l.note.x,l.note.cy,12,muted)
    let sizing=mode != "list" && !shown.isEmpty
    symbol("fine-small",l.smallGlyph.cx,l.smallGlyph.cy,12,ink)
    symbol("fine-dots",l.largeGlyph.cx,l.largeGlyph.cy,16,ink)
    let z=l.zoom.offset(0,-1),knob=z.x+CameraLayout.zoomPosition(photoSize,z.w)-1
    gpu.paint(Box(z.x,z.cy-2,z.w,5),colors.track,2)
    gpu.rect(Box(z.x,z.cy-2,knob-z.x,5),tint,2,sizing ? 1:0.5)
    gpu.rect(Box(knob-10,z.cy-9,20,21),0,10,0.16)
    gpu.rect(Box(knob-9,z.cy-9,18,18),0xffffff,9)
    if sizing {slider(z){prefs["camera_size"]=String(CameraLayout.zoomValue($0,z.w))}}
    if state.busy {
        let (bar,cancel)=l.progress(cancel:gpu.measure("Cancel",13,face:.medium))
        gpu.paint(bar,colors.track,3)
        gpu.rect(Box(bar.x,bar.y,max(5,bar.w*state.progress/1000),5),tint,3)
        key(cancel,"Cancel"){ask("stop")}
        return
    }
    let row=l.buttons,caption=reviewing ? "Import":"Import To"
    gpu.text(caption,row.x,row.cy,13,ink)
    let choice=reviewing ? formatNames.first{$0.0==formats}!.1:dated ? "Pictures by Date":"Pictures"
    let menu=Box(row.x+gpu.measure(caption,13)+8,row.y+1,reviewing ? 115:137,24)
    popupButton(menu,choice){popup(reviewing ? "cameraFormats":"cameraDestination",menu.x,menu.y)}
    tool(Box(menu.right+8,row.y,32,26),"fine-folder",true,showPictures)
    func width(_ s:String)->Int {gpu.measure(s,13,face:.medium)}
    let ready = !state.scanning
    if reviewing {
        let kept=shown.filter{!skipped($0)}
        let movie=kept.contains{list.files[list.shots[$0].files[0]].sort=="movie"}
        let title=kept.isEmpty ? "Import":"Import "+CameraList.grouped(kept.count)+(movie ? " Item":" Photo")+(kept.count==1 ? "":"s")
        let none=shown.isEmpty || !kept.isEmpty ? "Import None":"Import All"
        let b=l.trailing([title,none,"By Date…"].map(width))
        key(b[0],title,enabled:!kept.isEmpty && ready,primary:true,importReview)
        key(b[1],none,enabled:!shown.isEmpty){mark(shown,!kept.isEmpty)}
        key(b[2],"By Date…",enabled:!shown.isEmpty && ready){sheetOffset=0;popup("cameraDates",b[2].x,b[2].y)}
        dateKey=b[2]
    } else {
        let b=l.trailing(["Download All","Download"].map(width))
        key(b[0],"Download All",enabled:!shown.isEmpty && ready,primary:true){downloadFiles(Set(shown))}
        key(b[1],"Download",enabled:!picked.isEmpty && ready){downloadFiles(picked)}
    }
}
private var dateKey=Box(0,0,0,0)

// MARK: Menus and panels

private func itemMenu()->[MenuItem] {
    let free = !state.busy
    if reviewing {
        guard let shot=cursorShot,let at=shown.firstIndex(of:shot) else {return []}
        return [MenuItem("Quick Look","Space",action:peek),
                MenuItem(skipped(shot) ? "Import This Photo":"Don’t Import This Photo","X",enabled:free){toggle(shot)},.divider,
                MenuItem("Don’t Import Photos Before This",enabled:free && at>0){mark(Array(shown[..<at]),true)},
                MenuItem("Don’t Import Photos After This",enabled:free && at+1<shown.count){mark(Array(shown[(at+1)...]),true)}]
    }
    var rows=[MenuItem("Quick Look","Space",enabled:!picked.isEmpty,action:peek),
              MenuItem("Download",enabled:free && !picked.isEmpty){downloadFiles(picked)}]
    if picked.count==1,let one=picked.first {
        let pair=list.shots[list.files[one].shot].files
        if pair.count>1 && pair.contains(where:{list.files[$0].sort=="raw"}) {
            rows.append(MenuItem("Download RAW + JPEG",enabled:free){downloadFiles(Set(pair))})
        }
        rows += [.divider,MenuItem("Copy Name"){pasteboard=list.files[one].name}]
    }
    return rows
}
private func choices(_ rows:[(String,String)],_ now:String,_ set:@escaping (String)->Void)->[MenuItem] {
    rows.map{row in MenuItem(row.1,checked:row.0==now){set(row.0);refill();dirty()}}
}
private func menuRows(_ name:String)->[MenuItem]? {
    let free = !state.busy
    switch name {
    case "cameraFilter":return choices(kindNames,kind){kind=$0;offset=0}
    case "cameraFormats":return choices(formatNames,formats){formats=$0;offset=0}
    case "cameraDestination":return choices([("dated","Pictures by Date"),("flat","Pictures")],dated ? "dated":"flat"){prefs["camera_destination"]=$0}
    case "cameraItem":return itemMenu()
    case "cameraOptions":
        return [MenuItem("Show photos you left out before",checked:showEarlier){showEarlier.toggle();refill()},
                MenuItem("Keep originals on camera",enabled:false,checked:true),.divider,
                MenuItem("Choose Folder…",enabled:free,action:chooseFolder)]
    case "File":
        return [MenuItem("Choose Folder…","⌘O",enabled:free,action:chooseFolder),.divider,
                MenuItem("Import Photos","⌘↩",enabled:free && reviewing && !shown.isEmpty,action:importReview),
                MenuItem("Download","⌘D",enabled:free && !picked.isEmpty){downloadFiles(picked)},
                MenuItem("Download All","⇧⌘D",enabled:free && !reviewing && !shown.isEmpty){downloadFiles(Set(shown))},.divider,
                MenuItem("Close","⌘W",enabled:free){closePage("imagecapture")}]
    case "Edit":
        return [MenuItem("Select All","⌘A",enabled:!reviewing && !shown.isEmpty){picked=Set(shown)},
                MenuItem("Deselect All","⇧⌘A",enabled:!picked.isEmpty){picked=[]}]
    case "View":
        return [MenuItem("Review New Photos","⌘1",checked:mode=="review"){setMode("review")},
                MenuItem("as List","⌘2",checked:mode=="list"){setMode("list")},
                MenuItem("as Icons","⌘3",checked:mode=="grid"){setMode("grid")},.divider,
                MenuItem("Quick Look","⌘Y",enabled:current != nil,action:peek),
                MenuItem("Refresh","⌘R",enabled:free){ask("refresh")}]
    default:return nil
    }
}
func cameraOverlay(_ name:String)->Bool {
    switch name {
    case "cameraDates":datesPanel()
    case "cameraFolders":folderSheet()
    case "cameraPeek":peekPanel()
    default:
        guard page=="imagecapture",let rows=menuRows(name) else {return false}
        drawMenu(name,rows)
    }
    return true
}
private func panelBox(_ b:Box,_ radius:Int) {
    shadow(b,radius)
    gpu.paint(b,colors.window,radius)
    gpu.outline(b,radius,dark ? 0xffffff:0,dark ? 0.16:0.14)
    button(b){}
}
private func check(_ b:Box,_ on:Bool,_ mixed:Bool) {
    if on || mixed {
        gpu.rect(b,tint,4)
        if mixed {gpu.rect(Box(b.x+4,b.cy-1,b.w-8,2),0xffffff,1)} else {symbol("fine-tick",b.cx,b.cy,16,0xffffff)}
    } else {card(b,4,colors.field.rgb,colors.keyline.rgb)}
}
/// Days, and the hours in them, each with a check mark for all of its photos.
private func datesPanel() {
    guard let frame=windowBox("imagecapture"),!shown.isEmpty else {overlay="";return}
    var days=[String:[Int:[Int]]]()
    for n in shown {days[list.shots[n].day,default:[:]][list.shots[n].hour,default:[]].append(n)}
    var rows=[(String,[Int],Int)]()
    for day in days.keys.sorted(by:>) {
        let hours=days[day]!,all=hours.keys.sorted().flatMap{hours[$0]!}
        rows.append((list.shots[all[0]].dayName,all,0))
        if hours.count>1 {rows+=hours.keys.sorted().map{(CameraList.span($0),hours[$0]!,22)}}
    }
    let b=CameraLayout(frame).dates(rows.count,over:dateKey)
    panelBox(b,9)
    for i in 0..<8 {gpu.paint(Box(dateKey.cx-8+i,b.bottom-1+i,16-2*i,1),colors.window)}
    let body=b.child(0,11,b.w,b.h-22)
    sheetLimit=max(0,rows.count*23-body.h);sheetOffset=min(sheetLimit,max(0,sheetOffset))
    gpu.clipped(body) {
        for (i,row) in rows.enumerated() {
            let r=body.child(0,i*23-sheetOffset+1,body.w,22)
            if r.bottom<body.y || r.y>body.bottom {continue}
            let kept=row.1.filter{!skipped($0)}.count
            check(Box(b.x+18+row.2,r.cy-8,16,16),kept==row.1.count,kept>0 && kept<row.1.count)
            gpu.text(row.0,b.x+38+row.2,r.cy,13,ink)
            trailing(CameraList.grouped(row.1.count),b.right-14,r.cy,60,12)
            // A mixed group is filled first, and emptied with the next click.
            button(r){mark(row.1,kept==row.1.count)}
        }
    }
    scrollIndicator(body,sheetOffset,sheetLimit,inside:true){sheetOffset=$0}
}
private func folderSheet() {
    guard let frame=windowBox("imagecapture") else {overlay="";return}
    let b=Box(frame.cx-210,frame.y+max(20,(frame.h-380)/2),420,min(380,frame.h-40))
    gpu.rect(frame,0,Metric.windowRadius,0.28)
    panelBox(b,12)
    let place=folders.first{$0.count==2 && $0[0]=="at"}?[1] ?? "",names=folders.filter{$0.count==2 && $0[0]=="folder"}.map{$0[1]}
    gpu.text(place.isEmpty ? "Choose Camera Folder":gpu.fitted(place,300,15,face:.bold),b.x+(place.isEmpty ? 20:52),b.y+28,15,ink,face:.bold)
    if !place.isEmpty {
        let back=b.child(14,14,30,28)
        if button(back,{pickedFolder=nil;sheetOffset=0;ask("browse\tup")}) {gpu.paint(back,colors.fill,7)}
        symbol("back",back.cx,back.cy,15,ink)
    }
    let area=b.child(20,54,b.w-40,b.h-114)
    card(area,8,colors.pane.rgb,colors.line.rgb)
    sheetLimit=max(0,names.count*28+8-area.h);sheetOffset=min(sheetLimit,max(0,sheetOffset))
    gpu.clipped(area.inset(1)) {
        for (i,name) in names.enumerated() {
            let r=area.child(5,4+28*i-sheetOffset,area.w-10,28)
            if r.bottom<area.y || r.y>area.bottom {continue}
            let on=pickedFolder==i
            if on {gpu.rect(r,tint,6)}
            symbol(place.isEmpty ? "disk":"folder",r.x+17,r.cy,17,on ? 0xffffff:tint)
            gpu.text(gpu.fitted(name,r.w-70,13),r.x+34,r.cy,13,on ? 0xffffff:ink)
            symbol("forward",r.right-14,r.cy,11,on ? 0xffffff:muted)
            button(r) {
                if clicked.index==i && frame_time()-clicked.time<0.4 {pickedFolder=nil;sheetOffset=0;clicked=(-1,0);ask("browse\t\(i)")}
                else {pickedFolder=i;clicked=(i,frame_time())}
            }
        }
    }
    if names.isEmpty {
        gpu.text(place.isEmpty ? "No camera, card or USB disk is connected.":"There are no folders in here.",area.cx,area.cy,13,muted,center:true)
    }
    scrollIndicator(area.inset(3),sheetOffset,sheetLimit,inside:true){sheetOffset=$0}
    let y=b.bottom-42
    key(Box(b.right-100,y,80,26),"Choose",enabled:!place.isEmpty || pickedFolder != nil,primary:true) {
        if let i=pickedFolder {ask("browse\t\(i)")}
        ask("choose");overlay=""
    }
    key(Box(b.right-188,y,80,26),"Cancel"){overlay=""}
}
private func peekPanel() {
    guard list.files.indices.contains(peeked) else {overlay="";return}
    let w=min(width-62,920),h=min(height-78,656),b=Box((width-w)/2,(height-h)/2,w,h),file=path(peeked,2048)
    shadow(b,19);gpu.frost(b,19);gpu.paint(b,colors.menu,19);button(b){}
    gpu.rect(b.child(14,13,16,16),muted,8)
    gpu.text("×",b.x+22,b.y+21,14,panel,center:true)
    button(b.child(8,7,29,29)){overlay=""}
    gpu.text(gpu.fitted(list.files[peeked].name,w-120,14),b.x+54,b.y+21,14,ink,true)
    let area=b.child(6,42,b.w-12,b.h-48)
    if !gpu.photo(file,filling:area) {
        // The small preview holds the place until the sharp one is there.
        if let (pw,ph)=gpu.photoSize(path(peeked)),pw>0 {
            let r=min(Double(area.w)/Double(pw),Double(area.h)/Double(ph)),a=Int(Double(pw)*r),c=Int(Double(ph)*r)
            gpu.photo(path(peeked),Box(area.cx-a/2,area.cy-c/2,a,c),14,1)
        } else {gpu.text("Reading photo…",area.cx,area.cy,13,muted,center:true)}
    } else if access(file,R_OK)==0,gpu.photoSize(path(peeked)).map({$0.0==0}) ?? false {
        gpu.text("No preview for this file.",area.cx,area.cy,13,muted,center:true)
    }
}

// MARK: Keys, wheel and right click

func cameraKey(_ key:Int32)->Bool {
    if overlay=="cameraPeek" {
        switch key {
        case 32,0xff1b:overlay=""
        case 0xff51...0xff54:step(key==0xff51 || key==0xff52 ? -1:1);peek()
        default:break
        }
        dirty();return true
    }
    guard overlay.isEmpty,focusField.isEmpty else {return false}
    switch key {
    case 32:peek()
    case 0x78,0x58,0xffff,0xff08:if reviewing,let shot=cursorShot {toggle(shot)}
    case 0xff51:step(-1)
    case 0xff53:step(1)
    case 0xff52,0xff54:
        let across=mode=="list" ? 1:windowBox("imagecapture").map{CameraLayout.columns(CameraLayout($0).pane.w,photoSize)} ?? 1
        step(key==0xff52 ? -across:across)
    default:return false
    }
    dirty();return true
}
private func step(_ by:Int) {
    guard !shown.isEmpty,let frame=windowBox("imagecapture") else {return}
    let now=(reviewing ? cursorShot:anchor ?? shown.first{picked.contains($0)}).flatMap{shown.firstIndex(of:$0)}
    let next=now.map{$0+by<0 || $0+by>=shown.count ? $0:$0+by} ?? 0
    if reviewing {cursorShot=shown[next]} else {picked=[shown[next]];anchor=shown[next]}
    let l=CameraLayout(frame),view=mode=="list" ? l.table:l.pane
    let cell=mode=="list" ? l.listRow(next,scroll:offset):l.cell(next,photoSize,review:reviewing,scroll:offset)
    let top=mode=="list" ? cell.y:cell.y-20,bottom=mode=="list" ? cell.bottom:cell.bottom+34
    if top<view.y {offset-=view.y-top} else if bottom>view.bottom {offset+=bottom-view.bottom}
}
func cameraScroll(_ direction:Int)->Bool {
    if overlay=="cameraDates" || overlay=="cameraFolders" {sheetOffset=min(sheetLimit,max(0,sheetOffset+direction*46));dirty();return true}
    guard page=="imagecapture",overlay.isEmpty,pending==nil else {return false}
    offset+=direction*(mode=="list" ? 90:74)
    dirty();return true
}
func cameraContext(_ x:Int,_ y:Int)->Bool {
    guard !state.busy,let hit=cells.last(where:{$0.0.has(x,y)}) else {return false}
    if reviewing {cursorShot=hit.1;lastMark=hit.1}
    else if !picked.contains(hit.1) {picked=[hit.1];anchor=hit.1}
    return true
}
func cameraShortcut(_ key:Int32,_ shift:Bool)->Bool {
    guard overlay.isEmpty || overlay=="cameraPeek" else {return false}
    switch key {
    case 111:chooseFolder()
    case 0xff0d:importReview()
    case 100,68:if !reviewing {downloadFiles(shift ? Set(shown):picked)}
    case 97,65:if !reviewing {picked=shift ? []:Set(shown)}
    case 49:setMode("review")
    case 50:setMode("list")
    case 51:setMode("grid")
    case 121:peek()
    case 114:if !state.busy {ask("refresh")}
    default:return false
    }
    dirty();return true
}
