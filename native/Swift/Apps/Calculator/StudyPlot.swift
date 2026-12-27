import PacificNativeKit

func studyPlot(_ box:Box,_ work:MathLesson.Work,_ lesson:MathLesson,_ select:@escaping (Double)->Void) {
    card(box,10,colors.pane.rgb,stroke)
    let data=work.curves.flatMap{$0}+work.bars.flatMap{$0}+work.points+work.highlights
    let xs=data.map{$0.0},ys=data.map{$0.1}
    guard let xmin=xs.min(),let xmax=xs.max(),let ymin=ys.min(),let ymax=ys.max() else {return}
    let plot=box.child(49,33,box.w-69,box.h-65)
    guard plot.w>2,plot.h>2 else {return}
    let width=Double(plot.w),height=Double(plot.h)
    let blue=dark ? 0x56adff:0x146fd2,orange=dark ? 0xffb356:0xd65d08
    var left=xmin,right=xmax,low=ymin,high=ymax
    if lesson == .quadratic || lesson == .integral || lesson == .newton {low=min(low,0);high=max(high,0)}
    if lesson == .flight {
        // Independent axis scaling would make every launch trace the same arc.
        let metres=max(right/width,high/height)
        low=0;high=height*metres;right=width*metres
    }
    if lesson == .matrix {
        let unit=max(max(abs(left),abs(right))/width,max(abs(low),abs(high))/height,0.01)
        left = -unit*width;right = -left;low = -unit*height;high = -low
    }
    if left==right {let d=max(1,abs(left)*0.01);left-=d;right+=d}
    if low==high {let d=max(1,abs(low)*0.01);low-=d;high+=d}
    func x(_ v:Double)->Double {Double(plot.x)+width*((v-left)/(right-left))}
    func y(_ v:Double)->Double {Double(plot.bottom)-height*((v-low)/(high-low))}
    gpu.text(work.axes.1,box.x+13,box.y+15,12,muted,true)
    gpu.text(work.axes.0,box.right-gpu.measure(work.axes.0,12)-15,box.y+15,12,muted,true)
    for i in 0...4 {
        let a=Double(i)/4,py=plot.bottom-i*plot.h/4
        let indexed=lesson == .scores || lesson == .paired
        let v=left+a*(right-left),label=indexed ? v.rounded():v
        let px=Int(x(label))
        let showIndex = !indexed || i==0 || i==4 || (i==2 && right-left>=2) || (right-left>=4 && plot.w>310)
        if showIndex {gpu.rect(Box(px,plot.y,1,plot.h),muted,0,0.16)}
        gpu.rect(Box(plot.x,py,plot.w,1),muted,0,0.16)
        if showIndex && (i%2==0 || plot.w>310) {
            let text=Formula.text(label,digits:3)
            gpu.text(text,min(px,box.right-5-gpu.measure(text,11)/2),plot.bottom+17,11,muted,center:true)
        }
        if i%2==0 || plot.h>125 {
            let text=Formula.text(low+a*(high-low),digits:3)
            gpu.text(text,max(box.x+3,plot.x-gpu.measure(text,11)-8),py,11,muted,limit:45)
        }
    }
    if left<0 && right>0 {gpu.rect(Box(Int(x(0)),plot.y,1,plot.h),muted)}
    if low<=0 && high>=0 {gpu.rect(Box(plot.x,Int(y(0)),plot.w,1),muted)}
    func path(_ points:[MathLesson.Work.Point],_ rgb:Int,_ thickness:Double,_ opacity:Float) {
        for (a,b) in zip(points,points.dropFirst()) {gpu.stroke(x(a.0),y(a.1),x(b.0),y(b.1),thickness,rgb,opacity)}
    }
    for bar in work.bars {path(bar,blue,bar.count==2 ? 3:1.4,0.48)}
    for (i,curve) in work.curves.enumerated() {path(curve,i==1 || lesson == .paired ? orange:blue,2.1,1)}
    for (a,b) in work.points {gpu.dot(x(a),y(b),4,blue)}
    for (a,b) in work.highlights {
        gpu.dot(x(a),y(b),7,colors.pane.rgb)
        gpu.dot(x(a),y(b),5,orange)
    }
    if lesson == .scores || lesson == .tangent {
        button(plot.inset(-6)){
            let v=left+min(1,max(0,Double(pointerX-plot.x)/width))*(right-left)
            select(lesson == .scores ? v.rounded():(100*v).rounded()/100)
        }
    }
}
