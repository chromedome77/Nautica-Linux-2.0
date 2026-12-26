import PacificNativeKit
import Glibc

var dockEdge=DockEdge.preferred(nil)
private var fittedSize:Int?
var desktopWork:Box {DesktopLayout.workArea(full,dock:min(fittedSize ?? dockSize,dockSize),hidden:autoHide,edge:dockEdge)}
var folderStrip=Box(0,0,0,0)

func dock() {
    let acrylic=dockLook != .standard,divider=Metric.dockDivider
    let gap=Metric.dockGap,pad=Metric.dockPad,floor=Metric.dockFloor
    let pins=dockPins(pins.filter{id in !isException(id) || apps.contains{$0.id==id}})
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
    let rest=Double((size+gap)*(ids.count-1)+divider)
    let start=Double(top)+(Double(span)-rest)/2
    let now=frame_time()
    let near=(dockBox.has(pointerX,pointerY) || (edge.distance(pointerX,pointerY,in:full)<=3 && abs(axis-top-span/2)<Int(rest/2))) && overlay.isEmpty && pending==nil
    let visibility:Double = !hidesDock || near || overDockChooser(pointerX,pointerY) || ["downloads","dockItem","dockBar"].contains(overlay) ? 1:0
    let target:Double=near && magnify && movedIcon==nil && !on("reduceMotion") && !on("lowPower") ? 1:0
    let dt=lastFrame==0 ? 0.016:min(0.033,now-lastFrame)
    lastFrame=now
    scaleUp=scaleUp<target ? min(target,scaleUp+dt*7):max(target,scaleUp-dt*6)
    dockShown=dockShown<visibility ? min(visibility,dockShown+dt*5):max(visibility,dockShown-dt*4)
    showDock=dockShown>0
    if scaleUp != target || dockShown != visibility {dirty()}
    let inset=floor-Int(pow(1-dockShown,3)*Double(plate+floor+4))
    let base=inset+pad+Metric.dockMarker
    let at=min(start+rest,max(start,Double(axis)))
    var cursor=start,left=at,sizes=[Double]()
    let growth=min(acrylic ? 0.35:Metric.dockGrow-1,max(0,(Double(span-2*pad)-rest)/Double(4*size)))
    for id in ids {
        let cell:Double=id=="divider" ? Double(divider):Double(size)
        let away=min(1,abs(cursor+cell/2-at)/(Metric.dockReach*Double(size+gap)))
        let wave=pow(cos(away*Double.pi/2),2)
        let w=cell*(id=="divider" ? 1:1+growth*wave*scaleUp)
        left-=max(0,min(1,(at-cursor)/(cell+Double(gap))))*(w+Double(gap))
        sizes.append(w)
        cursor+=cell+Double(gap)
    }
    func place(_ u:Int,_ v:Int,_ a:Int,_ d:Int)->Box {edge.box(u,v,a,d,in:full)}
    let total=Int(sizes.reduce(0,+).rounded())+gap*(ids.count-1)
    left=max(Double(top+pad),min(left,Double(top+span-pad-total)))
    let begin=Int(left.rounded()),b=place(begin-pad,inset,total+2*pad,plate)
    let grow=Int(Double(size)*growth*scaleUp)
    dockBox=place(begin-pad,inset-floor,total+2*pad,plate+grow+floor)
    guard showDock else {return}
    let radius=pad+size/4
    dockPlate(b,radius)
    gpu.iconSurface=dockDesign.iconSurface
    defer {gpu.iconSurface=nil}
    var x=left
    for (n,id) in ids.enumerated() {
        let dim=Int(sizes[n].rounded()),u=Int((x+sizes[n]/2).rounded())
        x+=sizes[n]+Double(gap)
        if id=="divider" {
            folderStrip=place(u-5,inset-floor,max(0,begin+total-u+5),plate+grow+floor)
            let grip=place(u-divider/2,inset,divider,plate)
            button(grip){
                let initial=dockSize,depth=edge.distance(pointerX,pointerY,in:full)
                slide={_ in dockSize=max(32,min(96,initial+edge.distance(pointerX,pointerY,in:full)-depth))}
            }
            gpu.rect(place(u,inset+8,1,max(1,plate-16)),dockInk,0,0.38)
            continue
        }
        if id==movedIcon {continue}
        let window=minimizedWindow(id),path=dockFolderPath(id)
        let target=id=="launcher" ? launcher:app(window.map(appID) ?? id)
        let name=path.map(NativeVolume.name) ?? (id=="trash" ? "Trash":window.map(windowTitle) ?? target.name)
        let hit=place(u-dim/2-gap/2,inset-1,dim+gap,dim+plate-size+2)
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
            gpu.drawMinimized(window,icon)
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
            let label=gpu.fittedMiddle(name,240,13),w=gpu.measure(label,13)+24
            let hint=place(u-(vertical ? 13:w/2),base+dim+12,vertical ? 27:w,vertical ? w:27)
            let box=Box(min(width-w-2,max(2,hint.x)),max(Metric.barHeight,hint.y),w,27)
            card(box,7,tile,stroke)
            gpu.text(label,box.cx,box.cy,13,ink,center:true)
        }
    }
    drawMovedIcon(size)
}
