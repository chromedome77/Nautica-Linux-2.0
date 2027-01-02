// The small parts that every page is drawn with.
import PacificNativeKit
import FoundationEssentials
import Glibc

func slider(_ box:Box,_ update:@escaping (Int)->Void) {
    button(box) {
        slide={x in update(max(0,min(box.w,x-box.x)))}
        slide?(pointerX)
    }
}
func card(_ box:Box,_ radius:Int,_ color:Int,_ edge:Int) {
    gpu.rect(box,edge,radius)
    gpu.rect(box.inset(1),color,radius-1)
}
func blend(_ base:Int,_ over:Int,_ part:Double)->Int {
    [16,8,0].reduce(0) { sum,at in
        let a=Double((base>>at)&255),b=Double((over>>at)&255)
        return sum|(Int((a+(b-a)*part).rounded())<<at)
    }
}
/// A button. A disabled one lets half of the window through, with its edge no brighter than its middle.
func keyFace(_ b:Box,_ enabled:Bool,_ primary:Bool) {
    func half(_ c:Int)->Int {enabled ? c:blend(colors.window.rgb,c,0.5)}
    if primary {gpu.rect(b,half(tint),6)} else {card(b,6,half(colors.key.rgb),half(colors.keyline.rgb))}
}
func shadow(_ b:Box,_ r:Int=11) {
    gpu.rect(Box(b.x-32,b.y-27,b.w+64,b.h+64),0,r,dark ? 0.31:0.19,-1)
}
func sheet(_ b:Box,_ radius:Int=17) {
    titleShadow(b,radius)
    gpu.paint(b,colors.alert,radius)
    gpu.outline(b,radius,colors.ring.rgb,colors.ring.opacity)
}
func symbol(_ name:String,_ x:Int,_ y:Int,_ size:Int=16,_ color:Int?=nil) {
    gpu.icon("pk-"+name,x,y,size,color ?? muted)
}
func trim(_ text:String,_ n:Int)->String { text.count<=n ? text : String(text.prefix(max(0,n-1)))+"…" }
enum MenuChevron:String {case down,up}
func smallButton(_ b:Box,_ label:String,menu:MenuChevron?=nil,enabled:Bool=true,primary:Bool=false,id:ControlID?=nil,_ action:@escaping ()->Void) {
    let over=enabled && b.intersection(gpu.clip).has(pointerX,pointerY)
    if primary && enabled {gpu.rect(b,tint,6)}
    else {card(b,6,colors.key.rgb,colors.keyline.rgb)}
    if over {gpu.rect(b,ink,6,0.08)}
    if let id {controlButton(b,id,.button,label,enabled:enabled,action)}
    else if enabled {button(b,action)}
    let color=enabled ? (primary ? 0xffffff:ink):muted
    let gap=menu==nil ? 0:16
    let text=gpu.fitted(label,max(1,b.w-6-gap),13,face:.medium)
    gpu.controlLabel(text,b.child(0,0,b.w-gap,b.h),13,color)
    if let menu {symbol(menu.rawValue,b.cx+gpu.measure(text,13,face:.medium)/2+2,b.cy,14,color)}
}
/// Back and forward through the pages of a list: solid circles, one look everywhere.
func pageButtons(_ r:Box,back:Bool,forward:Bool,_ turn:@escaping (Int)->Void) {
    for (i,enabled) in [back,forward].enumerated() {
        let d=r.h,b=r.child(i==0 ? 0:r.w-d,0,d,d)
        controlButton(b,ControlID(windowScope(drawing),"page"+String(i)),.button,i==0 ? "Previous Page":"Next Page",enabled:enabled){turn(i==0 ? -1:1)}
        gpu.rect(b,enabled ? tint:muted,d/2,enabled ? 1:0.25)
        if enabled && b.intersection(gpu.clip).has(pointerX,pointerY) {gpu.rect(b,0,d/2,0.12)}
        symbol(i==0 ? "back":"forward",b.cx,b.cy,d*5/8,enabled ? 0xffffff:muted)
    }
}
func action(_ r:Box,_ title:String,_ invoke:@escaping ()->Void) {
    let over=button(r,invoke)
    card(r,Metric.buttonRadius,colors.key.rgb,colors.keyline.rgb)
    if over {gpu.rect(r,ink,Metric.buttonRadius,0.04)}
    gpu.controlLabel(gpu.fitted(title,r.w-10,13,face:.medium),r,13,ink)
}
func option(_ r:Box,_ title:String,_ state:Bool,control:(id:ControlID,label:String)?=nil,_ change:@escaping ()->Void) {
    gpu.controlLabel(title,r,13,ink,x:r.x+13,face:.regular)
    let (w,h)=drawing=="settings" ? (32,18):(Metric.switchWidth,Metric.switchHeight)
    let track=r.child(r.w-13-w,(r.h-h)/2,w,h)
    gpu.rect(track,state ? tint:colors.track.rgb,(h+1)/2)
    gpu.rect(Box(state ? track.right-h+1:track.x+1,track.y+1,h-2,h-2),0xffffff,(h-1)/2)
    if let control {
        controlButton(r,control.id,.toggle,control.label,checked:state,change)
    } else {button(r,change)}
}
func scrollIndicator(_ b:Box,_ offset:Int,_ extra:Int,inside:Bool=false,_ change:@escaping (Int)->Void) {
    guard extra>0,b.h>32 else {return}
    let h=max(23,b.h*b.h/(b.h+extra))
    let y=b.y+(b.h-h)*min(offset,extra)/extra,x=b.right+(inside ? -8:6)
    gpu.rect(Box(x,y,6,h),muted,3,0.5)
    button(Box(x-3,b.y,11,b.h)){
        slide={_ in change(min(extra,max(0,(pointerY-b.y-h/2)*extra/max(1,b.h-h))))}
        slide?(pointerX)
    }
}
func trailing(_ value:String,_ edge:Int,_ y:Int,_ maxWidth:Int,_ size:Int=13,_ color:Int?=nil) {
    let fitted=gpu.fitted(value,maxWidth,size)
    gpu.text(fitted,edge-gpu.measure(fitted,size),y,size,color ?? muted)
}
func capacity(_ bytes:Int)->String {
    if bytes<1000 {return "\(bytes) bytes"}
    let (unit,name)=bytes>=1000000000000 ? (1000000000000,"TB"):bytes>=1000000000 ? (1000000000,"GB"):bytes>=1000000 ? (1000000,"MB"):(1000,"KB")
    let n=Int64((Double(bytes)*100/Double(unit)).rounded())
    return "\(n/100)."+(n%100<10 ? "0":"")+String(n%100)+" "+name
}
