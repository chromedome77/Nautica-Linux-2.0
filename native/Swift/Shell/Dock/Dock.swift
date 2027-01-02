import PacificNativeKit
import Glibc

var dockEdge=DockEdge.preferred(nil)
private var fittedSize:Int?,zoom=DockZoom(),lastFrame=0.0
var desktopWork:Box {DesktopLayout.workArea(full,dock:min(fittedSize ?? dockSize,dockSize),hidden:autoHide,edge:dockEdge)}
var folderStrip=Box(0,0,0,0)

func cataloguedPin(_ id:String)->Bool {
    func key(_ part:Substring)->Bool {part.utf8.count==16 && part.allSatisfy{$0.isHexDigit && !$0.isUppercase}}
    if isShared(id) {return key(id.dropFirst(7))}
    guard isWindowsApp(id) else {return false}
    let parts=id.split(separator:"-",omittingEmptySubsequences:false)
    return parts.count==3 && key(parts[1]) && (1...2).contains(parts[2].count) && parts[2].allSatisfy{$0.isASCII && $0.isNumber}
}

/// Beside a full-screen window of another app: the running apps alone, along the whole edge, so that the corners stay Native's too.
private func slimDock(_ front:OutsideWindow) {
    let edge=dockEdge,vertical=edge != .bottom,top=vertical ? Metric.barHeight:0,deep=Metric.dockSlim
    var seen=Set<String>()
    let running=((stack+stashed).map(appID)+lingering+runningOutside).filter{seen.insert($0).inserted}
    let ids=pins.filter(seen.contains)+running.filter{!pins.contains($0)}
    let span=edge.axis(width,height)-top,step=min(deep+8,max(8,span/max(1,ids.count))),size=min(deep-8,step-2)
    dockHeight=deep-Metric.dockFloor;dockShown=1;showDock=true;zoom=DockZoom()
    dockBox=edge.box(top,0,span,deep,in:full)
    dockPlate(dockBox,0)
    gpu.iconSurface=dockDesign.iconSurface
    defer {gpu.iconSurface=nil}
    var u=top+(span-step*ids.count)/2
    for id in ids {
        let target=app(id),hit=edge.box(u,0,step,deep,in:full)
        dockItems.append((hit,id))
        let over=button(hit){bringForward(target)}
        if id==front.owner {gpu.rect(hit.inset(2),dockInk,6,0.16)}
        gpu.icon(target.icon,hit.cx,hit.cy,size)
        if over && overlay.isEmpty {
            let label=gpu.fittedMiddle(target.name,240,13),w=gpu.measure(label,13)+24
            let hint=edge.box(u+step/2-(vertical ? 13:w/2),deep+6,vertical ? 27:w,vertical ? w:27,in:full)
            let b=Box(min(width-w-2,max(2,hint.x)),hint.y,w,27)
            card(b,7,tile,stroke);gpu.text(label,b.cx,b.cy,13,ink,center:true)
        }
        u+=step
    }
}
func dock() {
    if let front=outsideFull {slimDock(front);return}
    let acrylic=dockLook != .standard,divider=Metric.dockDivider
    let gap=Metric.dockGap,pad=Metric.dockPad,floor=Metric.dockFloor
    let pins=dockPins(pins.filter{id in !opensOutside(id) || apps.contains{$0.id==id}})
    var seen=Set(pins)
    let activeIDs=(stack+stashed).map(appID)+lingering+runningOutside
    let running=activeIDs.filter{seen.insert($0).inserted && $0 != movedIcon}
    let folders=dockPins(dockFolders.map{dockFolderID($0.path)},folders:true)
    let ids=pins+running+["divider"]+folders+stashed.filter(isMinimized).map{"min:"+$0}+["trash"]
    let edge=dockEdge,vertical=edge != .bottom,top=vertical ? Metric.barHeight:0
    let span=edge.axis(width,height)-top,axis=edge.axis(pointerX,pointerY)
    let size=min(dockSize,max(8,(span-2*pad-divider-8)/(ids.count-1)-gap))
    if size != fittedSize {fittedSize=size;dirty()}
    let plate=Metric.dockDepth(size)
    dockHeight=plate
    let rest=(size+gap)*(ids.count-1)+divider
    let start=top+(span-rest)/2
    let now=frame_time()
    let depth=edge.distance(pointerX,pointerY,in:full)
    let near=full.has(pointerX,pointerY) && (dockBox.has(pointerX,pointerY) || (depth<=3 && abs(axis-top-span/2)<rest/2)) && overlay.isEmpty && pending==nil
    let visibility:Double = !hidesDock || movedIcon != nil || near || overDockChooser(pointerX,pointerY) || ["downloads","dockItem","dockBar"].contains(overlay) ? 1:0
    let enabled=magnify && movedIcon==nil && !on("reduceMotion") && !on("lowPower")
    let dt=lastFrame==0 || now-lastFrame>0.1 ? 1.0/60:min(0.033,now-lastFrame)
    lastFrame=now
    dockShown=dockShown<visibility ? min(visibility,dockShown+dt*5):max(visibility,dockShown-dt*4)
    showDock=dockShown>0
    if dockShown != visibility {dirty()}
    let inset=floor-Int(pow(1-dockShown,3)*Double(plate+floor+4))
    let base=inset+pad+Metric.dockMarker
    func place(_ u:Int,_ v:Int,_ a:Int,_ d:Int)->Box {edge.box(u,v,a,d,in:full)}
    let limit=Int((Double(size)*(acrylic ? 0.35:Metric.dockGrow-1)).rounded())
    if !enabled {zoom=DockZoom()}
    else if zoom.update(axis:axis-start,depth:near ? depth:-1,plate:inset+plate,size:size,
                        divider:pins.count+running.count,count:ids.count,limit:limit,dt:dt,room:max(0,(span-rest)/2-pad)) {dirty()}
    let grow=zoom.extra,begin=start+zoom.offset(0)
    let total=start+rest+zoom.offset(ids.count)-begin
    let b=place(begin-pad,inset,total+2*pad,plate)
    dockBox=place(begin-pad,inset-floor,total+2*pad,plate+grow+floor)
    guard showDock else {return}
    let radius=pad+size/4
    dockPlate(b,radius)
    gpu.iconSurface=dockDesign.iconSurface
    defer {gpu.iconSurface=nil}
    var x=begin
    for (n,id) in ids.enumerated() {
        let dim=id=="divider" ? divider:size+zoom.growth(n)
        let length=(id=="divider" ? divider:size+gap)+zoom.offset(n+1)-zoom.offset(n),u=x+length/2
        x+=length
        if id=="divider" {
            folderStrip=place(u-5,inset-floor,max(0,begin+total-u+5),plate+grow+floor)
            let grip=place(u-divider/2,inset,divider,plate)
            button(grip){
                let initial=dockSize,depth=edge.distance(pointerX,pointerY,in:full)
                slide={_ in dockSize=max(dockSizes.lowerBound,min(dockSizes.upperBound,initial+edge.distance(pointerX,pointerY,in:full)-depth))}
            }
            gpu.rect(place(u,inset+8,1,max(1,plate-16)),dockInk,0,0.38)
            continue
        }
        if id==movedIcon {
            gpu.rect(place(u-dim/2,base,dim,dim),tint,max(5,dim/5),0.23)
            gpu.outline(place(u-dim/2,base,dim,dim),max(5,dim/5),tint,0.8)
            continue
        }
        let window=minimizedWindow(id),path=dockFolderPath(id)
        let target=id=="launcher" ? launcher:app(window.map(appID) ?? id)
        let name=path.map(NativeVolume.name) ?? (id=="trash" ? "Trash":window.map(windowTitle) ?? target.name)
        let hit=place(x-length,inset-1,length,dim+plate-size+2)
        let icon=place(u-dim/2,base,dim,dim)
        dockItems.append((hit,id))
        if let path {dropPlace(hit,path,9,window:"dock")}
        if id=="trash" {dropPlace(hit,"Trash",9,window:"dock")}
        let isOver=button(hit){
            if let path {dockPress(id){openStack(path)}}
            else if id=="trash" {navigate("Trash")}
            else if let window {openPage(window)}
            else {dockPress(id){if !activeIDs.contains(id) && id != "launcher" {startBounce(id)};bringForward(target)}}
        }
        var hopping=false
        if let path {
            drawDockFolder(path,icon)
            if overlay=="downloads" && stackPath==path {
                stackAnchor=icon
                gpu.outline(icon,7,dockInk,0.6)
            }
        } else if id=="trash" {trashIcon(icon.cx,icon.cy,dim)}
        else if let window {
            gpu.drawMiniature(window,icon)
            gpu.icon(target.icon,icon.right-dim/6,icon.bottom-dim/5,max(12,dim*2/5))
        } else {
            let up=bounceHeight(id,dim,open:activeIDs.contains(id))
            let raised=place(u-dim/2,base+up,dim,dim)
            gpu.icon(target.icon,raised.cx,raised.cy,dim)
            hopping=up>0
        }
        if !on("noIndicators") && activeIDs.contains(id) {
            let front=id==frontID && outsideFront==nil && !page.isEmpty && acrylic
            gpu.rect(place(u-(front ? 5:2),inset+2,front ? 10:4,Metric.dockMarker),front ? (dark ? 0x85c9ff:0x0561d7):dockInk,2,0.92)
        }
        if isOver && near && movedIcon==nil && !hopping {
            let hintName=id=="files" && fileDrag?.visitor?.offersFile==true ? "Choose Folder…":name
            let label=gpu.fittedMiddle(hintName,240,13),w=gpu.measure(label,13)+24
            let hint=place(u-(vertical ? 13:w/2),base+dim+12,vertical ? 27:w,vertical ? w:27)
            let box=Box(min(width-w-2,max(2,hint.x)),max(Metric.barHeight,hint.y),w,27)
            card(box,7,tile,stroke)
            gpu.text(label,box.cx,box.cy,13,ink,center:true)
        }
    }
    drawMovedIcon(size)
}
