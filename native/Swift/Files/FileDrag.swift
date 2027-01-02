// Dragging files, and choosing them with a frame.
import PacificNativeKit
import FoundationEssentials
import Glibc

struct FileDrag {
    let paths:[String],lead:String,x:Int,y:Int
    var active=false,rest="",since=0.0
    var thumbnail:Int?,systemIcon=false
    /// A place that only exists in Finder, such as Applications. It goes into the sidebar and nowhere else.
    var fixed=false
    /// Chosen text instead of files, its styles, and the window and range it comes from.
    var text="",styles=[UInt8](),from="",range=0..<0
    /// Another program carries it, and draws it too.
    var visitor:Arrival?=nil
    /// Between the variants a drag always copies.
    func crosses(_ place:String)->Bool {OtherPlace.has(place) || paths.contains(where:OtherPlace.has)}
}
struct Marquee {
    let x:Int,y:Int,offset:Int,before:Set<String>,finder:Bool
    var active=false,moved=0.0
}
/// A place that takes what is dragged: a folder, or with `take` anything else. A line shows where it goes in between.
struct DropArea {let box:Box,folder:String,radius:Int,window:String,tab:Int?;var line=false,app="",body=false,take:(()->Void)?=nil}
var dragCopies:Bool {pressedSelection.option || fileDrag?.thumbnail != nil}
var fileDrag:FileDrag?,marquee:Marquee?
var dropAreas=[DropArea]()
/// Where each item of Finder's list lies now, also one that is scrolled out of sight.
var finderSpot:((Int)->Box)?,finderPitch=1,finderOffset=0,finderBody=Box(0,0,0,0)
func dropPlace(_ b:Box,_ folder:String,_ radius:Int=5,window:String?=nil,tab:Int?=nil) {
    if fileDrag?.active==true {dropAreas.append(DropArea(box:b.intersection(gpu.clip),folder:folder,radius:radius,window:window ?? drawing,tab:tab))}
}
private func folderOf(_ key:String)->String? {
    if key.hasPrefix("group:") {return String(key.dropFirst(6))}
    return NativeVolume.roots.contains(key) || OtherPlace.has(key) ? key:nil
}
func startMarquee(finder:Bool) {
    let more=pressedSelection.more || pressedSelection.range
    if !more {selectedItem=""}
    marquee=Marquee(x:pointerX,y:pointerY,offset:finderOffset,before:more ? fileSelection:[],finder:finder)
}
func dropTarget()->DropArea? {
    guard let drag=fileDrag,full.has(pointerX,pointerY) else {return nil}
    if drag.visitor != nil && !acceptsArrival {return nil}
    let x=pointerX,y=pointerY,copy=pressedSelection.option
    func allowed(_ place:String)->Bool {
        if drag.fixed {return false}
        if let v=drag.visitor {
            if OtherPlace.has(place) {return v.addresses && !v.file && canCopyIntoAccount(place)}
            return (v.offersFile || v.text) && writableFolder(place) && !NativeVolume.inOpt(place)
        }
        if !drag.text.isEmpty {return writableFolder(place)}
        if place=="Trash",drag.paths.contains(where:OtherPlace.has) {
            return drag.paths.allSatisfy(OtherPlace.has) && canTrashShared(drag.paths.map(otherKey))
        }
        if drag.crosses(place) {return receives(place,drag.paths) && !drag.paths.allSatisfy{NativeVolume.parent($0)==OtherPlace.path(place)}}
        if place=="Trash" {return drag.paths.contains{!inTrash($0)}}
        guard writableFolder(place),!drag.paths.contains(where:{place==$0 || place.hasPrefix($0+"/")}) else {return false}
        return copy || drag.paths.contains{NativeVolume.parent($0) != place}
    }
    func area(_ window:String,_ items:[(Box,String,String)])->DropArea? {
        dropAreas.last{$0.window==window && $0.box.has(x,y)} ??
            items.last{$0.2==window && $0.0.has(x,y)}.flatMap{item in folderOf(item.1).map{DropArea(box:item.0,folder:$0,radius:7,window:window,tab:nil)}}
    }
    if showDock && dockBox.has(x,y) {
        if drag.visitor==nil,let pin=folderPinDrop(drag.paths) {return pin}
        if let target=area("dock",[]),allowed(target.folder) {return target}
        return dockDrop(drag)
    }
    if let id=shownStack.reversed().first(where:{windowBox($0)?.has(x,y)==true}) {
        guard isFinder(id) else {return windowDrop(id,drag)}
        return asFinder(id) {
        let candidate=area(id,fileAreas)
        let found=candidate.flatMap{allowed($0.folder) ? $0:nil}
        // Never redirect an outside file to the enclosing folder when the highlighted item refuses it.
        if drag.visitor != nil && candidate != nil {return found}
        if let row=sidebarDrop(drag.paths,into:found != nil) {return row}
        if let found=found {return found}
        // Over an item that takes nothing, the whole folder is meant.
        return finderBody.has(x,y) && allowed(folder) ? DropArea(box:finderBody.inset(1),folder:folder,radius:3,window:id,tab:nil,body:true):nil
        }
    }
    if y<Metric.barHeight {return nil}
    if let target=area("",desktopAreas.map{($0.0,$0.1,"")}) {
        if allowed(target.folder) {return target}
        if drag.visitor != nil {return nil}
    }
    return allowed("Desktop") ? DropArea(box:Box(0,0,0,0),folder:"Desktop",radius:0,window:"",tab:nil):nil
}
/// Gives true while the pointer belongs to a drag or to the box.
func fileMotion(_ x:Int,_ y:Int)->Bool {
    if visitMotion() {return true}
    if let drag=fileDrag {
        if !drag.active && max(abs(x-drag.x),abs(y-drag.y))>4 {
            fileDrag?.active=true;collapseTo="";lastClick=0
            if !drag.fixed && !drag.paths.isEmpty && !drag.paths.contains(where:inTrash) {
                let press=String(pointer_press_time()),paths="\t"+drag.paths.joined(separator:"\t")
                if let serial=drag.thumbnail,let icon=screenshotDragIcon(serial),sendSetting("pacific",press+icon+paths) {
                    fileDrag?.systemIcon=true
                } else {_=sendSetting("pacific",press+paths)}
            }
        }
        if fileDrag?.active==true {dirty();return true}
    }
    guard let box=marquee else {return false}
    if !box.active && max(abs(x-box.x),abs(y-box.y))<4 {return true}
    marquee?.active=true;stretchMarquee();dirty();return true
}
private func marqueeBox()->Box? {
    guard let m=marquee,m.active else {return nil}
    let edge=m.finder ? finderBody:Box(0,Metric.barHeight,width,height-Metric.barHeight)
    let top=m.finder ? m.y-(finderOffset-m.offset)*finderPitch:m.y
    let x=max(edge.x,min(edge.right,pointerX)),y=max(edge.y,min(edge.bottom,pointerY))
    return Box(min(x,m.x),min(y,top),max(1,abs(x-m.x)),max(1,abs(y-top)))
}
private func stretchMarquee() {
    guard let m=marquee,let box=marqueeBox() else {return}
    func touched(_ b:Box)->Bool {let c=b.intersection(box);return c.w>0 && c.h>0}
    let keys=m.finder ? shownKeys.indices.filter{i in finderSpot.map{touched($0(i))} ?? false}.map{shownKeys[$0]}
        :desktopAreas.filter{touched($0.0.inset(6))}.map{$0.1}
    let next=m.before.symmetricDifference(keys)
    if next != fileSelection {choose(next)}
}
/// Drawn last, over everything.
func drawFileDrag() {
    if let m=marquee,m.active {
        if m.finder && maxScroll>0 {
            let by=pointerY<finderBody.y+20 ? -1:pointerY>finderBody.bottom-20 ? 1:0
            if by != 0 {
                if frame_time()-m.moved>0.07 {shift(by);marquee?.moved=frame_time()}
                stretchMarquee();dirty()
            }
        }
        guard let box=marqueeBox() else {return}
        let color=dark || !m.finder ? 0xffffff:0x59595e
        gpu.clipped(m.finder ? finderBody:full) {gpu.rect(box,color,0,0.14);gpu.outline(box,0,color,0.5)}
        return
    }
    guard let drag=fileDrag,drag.active else {return}
    guard full.has(pointerX,pointerY) else {fileDrag?.rest="";return}
    let target=dropTarget()
    if let place=target {
        if place.line {gpu.rect(place.box,tint,1)}
        else if place.box.w>0 {if !place.body {gpu.rect(place.box,tint,place.radius,0.16)};gpu.outline(place.box,place.radius,tint,0.9)}
        // Resting on a folder opens it, so that a file can go deeper.
        let springs=place.take==nil && drag.text.isEmpty && place.window != "dock" && place.folder != "Trash" && !place.body && (!isFinder(place.window) || place.window==page) && drag.visitor==nil && (place.folder != folder || !isFinder(page))
        let id=springs ? place.folder:""
        if drag.rest != id {fileDrag?.rest=id;fileDrag?.since=frame_time()}
        else if springs && frame_time()-drag.since>0.75 {
            fileDrag?.rest=""
            if let tab=place.tab {tabs.select(tab);openPage(finderID)} else if place.window != "" || place.box.w>0 {navigate(place.folder)}
        }
        if springs && place.box.w>0 {dirty()}
    } else {fileDrag?.rest=""}
    if let visitor=drag.visitor {
        if visitor.offersFile,target?.window=="",target?.box.w==0 {
            let text="Drop here to copy, or on Finder to choose a folder"
            let w=gpu.measure(text,13)+24
            let hint=Box(min(width-w-8,max(8,pointerX-w/2)),pointerY<75 ? pointerY+34:pointerY-40,w,28)
            card(hint,7,tile,stroke);gpu.text(text,hint.cx,hint.cy,13,ink,center:true)
        }
        return
    }
    // A second image here would also put a Native input pane directly over the browser.
    if drag.systemIcon {return}
    let count=drag.paths.count,x=pointerX,y=pointerY
    for (n,path) in drag.paths.filter({"local:"+$0 != drag.lead && "group:"+$0 != drag.lead && otherKey($0) != drag.lead}).prefix(2).enumerated().reversed() {
        fileIcon(fileKey(path),x+7+n*6,y+7+n*6,44)
    }
    if !drag.text.isEmpty {
        let text=gpu.fitted(String(drag.text.prefix(60).map{$0.isNewline ? " ":$0}),220,13),chip=Box(x+10,y+6,gpu.measure(text,13)+16,24)
        gpu.rect(chip,panel,5,0.85);gpu.outline(chip,5,stroke);gpu.text(text,chip.x+8,chip.cy,13,ink);return
    }
    fileIcon(drag.lead,x,y,48)
    let name=gpu.fitted(itemTitle(drag.lead),150,12),w=gpu.measure(name,12)+12
    gpu.rect(Box(x-w/2,y+31,w,18),tint,5);gpu.text(name,x,y+40,12,0xffffff,center:true)
    func badge(_ bx:Int,_ text:String,_ color:Int) {
        let w=max(18,gpu.measure(text,11,face:.semibold)+10),b=Box(bx-w/2,y-33,w,18)
        gpu.rect(b,color,9);gpu.text(text,b.cx,b.cy,11,0xffffff,center:true,face:.semibold)
    }
    if count>1 {badge(x+26,String(count),0xff3b30)}
    if let place=target,place.take==nil,dragCopies || drag.crosses(place.folder),place.folder != "Trash" {badge(x-26,"+",0x28a745)}
}
/// A window from which something is dragged stays behind the others, or it would cover the place it is meant for. A click brings it forward.
private var behind=""
func holdBack(_ window:String,_ order:[String]) {
    guard fileDrag != nil,order.contains(window),order.last != window,!on("stage") else {return}
    stack=order;behind=window
}
private func settleFront(_ dropped:String?) {
    guard !behind.isEmpty else {return}
    let id=dropped==nil || dropped==behind ? behind:stack.last ?? ""
    behind="";focus(id);dirty()
}
func fileLift() {
    if !behind.isEmpty {let active=fileDrag?.active==true;settleFront(active ? dropTarget()?.window ?? "none":nil)}
    defer {collapseTo="";fileDrag=nil;marquee=nil}
    if let drag=fileDrag,drag.active {
        dirty()
        guard let place=dropTarget() else {return}
        if let serial=drag.thumbnail,!finishThumbnail(serial,drag.paths[0],open:false) {return}
        let copy=dragCopies
        fileDrag=nil
        if let take=place.take {take()}
        else if !drag.text.isEmpty {saveClipping(drag.text,in:place.folder)}
        else if place.folder=="Trash" {trashFiles(drag.paths)} else {transfer(drag.paths,to:place.folder,move:!copy)}
    } else if let drag=fileDrag,let serial=drag.thumbnail {
        _=finishThumbnail(serial,drag.paths[0],open:true)
    } else if let drag=fileDrag,!drag.text.isEmpty {
        // Chosen text was only clicked.
        if let target=editors[drag.from] ?? stickies[drag.from]?.editor {target.buffer.move(target.place(pointerX,pointerY));target.lastDown=frame_time();dirty()}
    } else if !collapseTo.isEmpty {let at=lastClick;selectedItem=collapseTo;lastClick=at;dirty()}
    else if marquee?.active==true {dirty()}
}
func cancelFileDrag()->Bool {
    guard fileDrag != nil || marquee?.active==true else {return false}
    if let m=marquee {choose(m.before)}
    settleFront("none")
    fileDrag=nil;marquee=nil;collapseTo="";dirty();return true
}
