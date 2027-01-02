import PacificNativeKit
import Glibc

// The plane shader and pointer share the same perspective divide, in logical pixels.
struct WindowPlane {
    let id:String,box:Box,projection:V,tilt:V,distance:Float
    func contains(_ x:Int,_ y:Int)->Bool {
        let p=projection,q=tilt,dx=Float(x)-p.x,dy=Float(y)-p.y
        let a=p.z-dx*p.w,b = -dx*q.z,c=q.x-dy*p.w,d=q.y-dy*q.z
        let det=a*d-b*c
        guard det>0 else {return false}
        let u=(dx*d-b*dy)/det,v=(a*dy-dx*c)/det
        return u >= -p.x+Float(box.x) && u < Float(box.right)-p.x &&
               v >= -p.y+Float(box.y) && v < Float(box.bottom)-p.y
    }
}

struct WindowStack {
    private(set) var selection:String?
    private(set) var planes=[WindowPlane]()
    private var offset:Float=0
    private var began:Double=0
    private var ids=[String]()
    enum Tool:String,CaseIterable {case browse="Browse",rotate="Rotate",move="Move"}
    var tool=Tool.browse
    private var pose=V.zero
    private var grab:(id:String,front:String,x:Int,y:Int,dragged:Bool,tool:Tool,start:V)?
    mutating func reset() {pose = .zero;offset=0;tool = .browse;dirty()}
    var held:Bool {grab != nil}
    mutating func press(_ id:String) {
        let modifiers=terminal_modifiers()
        let mode:Tool=modifiers&1 != 0 ? .move:modifiers&2 != 0 ? .rotate:tool
        if let selection {grab=(id,selection,pointerX,pointerY,false,mode,pose)}
    }
    mutating func adjust(_ mode:Tool,_ dx:Float,_ dy:Float,from start:V?=nil) {
        let area=desktopWork,base=start ?? pose
        let x=dx/Float(max(1,area.w)),y=dy/Float(max(1,area.h))
        func limit(_ value:Float,_ bound:Float)->Float {max(-bound,min(bound,value))}
        if mode == .rotate {
            pose.z=limit(base.z+x*3.2,1.08)
            pose.w=limit(base.w-y*2.5,0.76)
        } else {
            pose.x=limit(base.x+x,0.29)
            pose.y=limit(base.y+y,0.26)
        }
        dirty()
    }
    mutating func move(_ x:Int,_ y:Int)->Bool {
        guard let g=grab,let from=ids.firstIndex(of:g.front) else {return false}
        guard g.dragged || max(abs(x-g.x),abs(y-g.y))>5 else {return true}
        grab?.dragged=true
        let dx=Float(x-g.x),dy=Float(y-g.y)
        if g.tool != .browse {adjust(g.tool,dx,dy,from:g.start);return true}
        let delta=dx/Float(max(120,min(290,desktopWork.w/5)))
        let n=Int(delta.rounded())
        selection=ids[((from-n)%ids.count+ids.count)%ids.count]
        offset=delta-Float(n)
        dirty();return true
    }
    mutating func release(_ x:Int,_ y:Int)->String? {
        _=move(x,y)
        guard let g=grab else {return nil}
        grab=nil;began=frame_time()
        if !g.dragged || g.tool != .browse {offset=0}
        dirty()
        guard !g.dragged,ids.contains(g.id) else {return nil}
        if g.id==selection {return g.id}
        focus(g.id);return nil
    }
    var active:Bool {selection != nil}
    mutating func focus(_ id:String) {
        guard let to=ids.firstIndex(of:id),let from=ids.firstIndex(where:{$0==selection}) else {
            selection=id;return
        }
        let now=frame_time()
        var delta=to-from
        if abs(delta)>ids.count/2 {delta+=delta>0 ? -ids.count:ids.count}
        offset=remaining(now)+Float(delta)
        began=now;selection=id
    }
    mutating func step(_ by:Int) {
        guard !held,let i=ids.firstIndex(where:{$0==selection}) else {return}
        focus(ids[(i+by+ids.count)%ids.count])
        dirty()
    }
    private func remaining(_ now:Double)->Float {
        if grab?.dragged==true {return offset}
        let t=max(0,1-Float(now-began)/0.28)
        return offset*t*t*(3-2*t)
    }
    mutating func layout(_ windows:[String],_ boxes:[Box],_ area:Box,_ now:Double,_ animate:Bool) {
        planes.removeAll(keepingCapacity:true)
        guard active,!windows.isEmpty else {self=WindowStack();return}
        if windows != ids {ids=windows;offset=0;grab=nil}
        let selected=ids.firstIndex{$0==selection} ?? ids.count-1
        selection=ids[selected]
        if !animate {offset=0}
        let slide=remaining(now)
        if slide != 0 && !held {dirty()}
        let count=Float(ids.count)
        let span=Float(area.w),height=Float(max(1,area.h-118))
        let cx=Float(area.cx)+span*pose.x,cy=Float(area.cy-8)+Float(area.h)*pose.y
        let pitch=pose.w,lens=max(1,max(span*0.91,height*1.24))
        for i in ids.indices {
            var d=Float(i-selected)+slide
            d-=count*floorf(d/count+0.5)
            if count==2 {d=abs(d)}
            let depth=abs(d)
            guard depth<4.5 else {continue}
            let turn=min(1,depth)
            // The farthest pair passes behind the centre on wraparound.
            var side:Float=d<0 ? -1:1
            if count>2 {side*=min(1,(count*0.5-depth)*2)}
            let back=max(0,depth-1)
            let size=(1-0.39*turn)/(1+0.19*back)
            let b=boxes[i]
            let zoom=min(span*(count==1 ? 0.78:0.545)/Float(max(1,b.w)),height/Float(max(1,b.h)))*size
            let w=max(1,Int((Float(b.w)*zoom).rounded())),h=max(1,Int((Float(b.h)*zoom).rounded()))
            let shift=0.31*turn+0.17*(1-expf(-0.78*back))
            let x=cx+span*side*shift
            let y=cy-height*(0.036*depth+0.16*sinf(pitch)*turn)
            let box=Box(Int(x.rounded())-w/2,Int(y.rounded())-h/2,w,h)
            let angle=side*turn*0.94+pose.z*(1-0.8*turn)
            let projection=V(Float(box.cx),Float(box.cy),cosf(angle),-sinf(angle)*cosf(pitch)/lens)
            let tilt=V(sinf(angle)*sinf(pitch),cosf(pitch),sinf(pitch)/lens,0)
            planes.append(WindowPlane(id:ids[i],box:box,projection:projection,tilt:tilt,distance:depth))
        }
        planes.sort{$0.distance>$1.distance}
    }
}
var windowStack=WindowStack()
var inWindowStack:Bool {overlay=="overview" && windowStack.active}

func stackControls(_ select:@escaping (String)->Void) {
    guard let current=windowStack.selection,let i=overviewPlaces.firstIndex(where:{$0.0==current}) else {return}
    let area=desktopWork
    for (index,plane) in windowStack.planes.enumerated() {
        var hit=Hit(box:plane.box,window:""){
            windowStack.press(plane.id)
        }
        hit.plane=index;hit.pointer="grab"
        hits.append(hit)
    }
    let count=overviewPlaces.count
    let title=isOutsideTile(current) ? outsideTitle(current):windowTitle(current)
    let name=gpu.fitted(title,max(40,min(440,area.w-174)),17)
    let hint=area.w>=700 ? "Shift-drag or Shift + arrows to move    ·    Option + arrows to rotate    ·    Return to open":"Shift-drag to move    ·    Return to open"
    let w=min(area.w-12,max(gpu.measure(hint,12)+120,gpu.measure(name,17)+190))
    let panel=Box(area.cx-w/2,area.bottom-65,w,57)
    gpu.rect(panel,0x0b101d,18,on("reduceTransparency") ? 1:0.84)
    gpu.outline(panel,18,0xffffff,0.24)
    gpu.text(name+"   ·   \(i+1) of \(count)",panel.cx,panel.cy-10,17,0xffffff,center:true,face:.semibold)
    gpu.text(hint,panel.cx,panel.cy+12,12,0xd1d8e6,center:true)
    button(panel){select(current)}
    if count>1 {
        for side in [-1,1] {
            let b=Box(panel.cx+side*(panel.w/2-30)-18,panel.cy-18,36,36)
            let over=button(b){windowStack.step(side)}
            gpu.rect(b,0xffffff,18,over ? 0.23:0.09)
            gpu.text(side<0 ? "‹":"›",b.cx,b.cy-2,25,0xffffff,center:true)
        }
    }
}

func stackTools() {
    let area=desktopWork
    let captions=["Grid","Browse","Rotate","Move","Reset"],keys=["S","B","R","M","0"]
    let cell=min(96,max(1,(area.w-12)/captions.count))
    let bar=Box(area.cx-cell*captions.count/2-3,area.y+7,cell*captions.count+6,38)
    gpu.rect(bar,0x0b101d,14,on("reduceTransparency") ? 1:0.89)
    gpu.outline(bar,14,0xffffff,0.24)
    button(bar){}
    for (i,label) in captions.enumerated() {
        let b=bar.child(3+i*cell,3,cell,32)
        let over=button(b){_=overviewKey(Int32(keys[i].lowercased().utf8.first!))}
        let active=label==windowStack.tool.rawValue
        if active || over {gpu.rect(b,active ? 0x086ce4:0x303949,11)}
        let hint=cell>=87
        gpu.text(label,b.cx-(hint ? 11:0),b.cy,13,0xffffff,center:true,face:.semibold)
        if hint {
            gpu.rect(b.child(b.w-26,6,19,20),0xffffff,5,0.16)
            gpu.text(keys[i],b.right-16,b.cy,12,0xffffff,center:true)
        }
    }
}
