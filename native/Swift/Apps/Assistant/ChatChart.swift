import PacificNativeKit
import Glibc

final class ChatChart {
    private let labels:[String],columns:[String],values:[[Double?]]
    private var metric=0,mode=0
    init(_ days:DailyReadings) {
        labels=days.days;columns=DailyReadings.metrics;values=days.values
    }
    init?(_ points:[InsightPoint]) {
        guard (2...10).contains(points.count),points.allSatisfy({$0.value>=0 && $0.value<=1e12}) else {return nil}
        labels=points.map(\.label);columns=["Value"];values=points.map{[$0.value]}
    }
    var rows:Int {max(10,labels.count+4)}
    private func amount(_ v:Double?)->String {
        guard let v else {return "—"}
        return Int(exactly:v).map{String($0)} ?? String(v)
    }
    func draw(_ box:Box) {
        card(box,12,colors.pane.rgb,stroke)
        let b=box.inset(12),daily=columns.count>1
        let switcher=Box(b.right-159,b.y,159,27)
        gpu.rect(switcher,ink,8,0.065)
        for (i,name) in ["Bars","Line","Table"].enumerated() {
            let part=switcher.child(53*i+2,2,49,23)
            let over=button(part){self.mode=i;dirty()}
            if i==mode {gpu.rect(part,tint,6)}
            else if over {gpu.rect(part,ink,6,0.075)}
            gpu.text(name,part.cx,part.cy,12,i==mode ? 0xffffff:ink,center:true,face:.medium)
        }
        let field=b.child(0,0,b.w-switcher.w-8,27)
        let menu=daily && mode != 2
        let title=mode==2 ? (daily ? "Daily measurements":"Values"):daily ? columns[metric]:"Comparison"
        if menu {
            let over=button(field){
                titlePopup(field,self.columns.enumerated().map{i,name in
                    MenuItem(name,checked:i==self.metric){self.metric=i;dirty()}
                })
            }
            if over {gpu.rect(field,tint,6,0.09)}
        }
        gpu.text(gpu.fitted(title,field.w-12,13,face:.semibold),field.x+3,field.cy,13,ink,true)
        if menu {gpu.text("⌄",min(field.right-6,field.x+gpu.measure(title,13,true)+16),field.cy-2,15,tint,true,center:true)}
        if mode==2 {
            let names=daily ? ["Day","Attempts","Packets","Wrong PW","Admin","Crashes","CPU °C"]:["Label","Value"]
            let first=daily ? min(96,b.w/5):b.w*2/3
            let cell=(b.w-first)/(names.count-1),size=daily && cell<68 ? 10:12
            for i in -1..<labels.count {
                let y=b.y+64+i*min(28,(b.h-50)/labels.count)
                if i%2==0 {gpu.rect(Box(b.x,y-10,b.w,20),ink,4,0.04)}
                let color=i<0 ? muted:ink
                gpu.text(gpu.fitted(i<0 ? names[0]:labels[i],first-6,size),b.x+4,y,size,color,i<0)
                for j in columns.indices {
                    let s=i<0 ? names[j+1]:amount(values[i][j])
                    gpu.text(gpu.fitted(s,cell-3,size),b.x+first+j*cell+cell/2,y,size,color,i<0,center:true)
                }
            }
            return
        }
        let series=values.map{$0[metric]},peak=series.compactMap{$0}.max() ?? 0
        let chart=b.child(0,54,b.w,b.h-77),n=series.count,step=chart.w/n
        let highlight=chart.inset(-4).has(pointerX,pointerY) ? min(n-1,max(0,(pointerX-chart.x)*n/chart.w)) : -1
        for i in 0...3 {gpu.rect(chart.child(0,chart.h*i/3,chart.w,1),ink,0,i==3 ? 0.22:0.08)}
        var previous:(Int,Int)?
        for i in series.indices {
            let x=chart.x+chart.w*(2*i+1)/(2*n)
            let day=daily ? labels[i].split(separator:" ").suffix(2).joined(separator:" "):labels[i]
            gpu.text(gpu.fitted(day,step-4,11),x,chart.bottom+16,11,i==highlight ? ink:muted,center:true)
            let value=series[i],h=peak>0 ? Int((value ?? 0)/peak*Double(chart.h-8)):0,y=chart.bottom-h
            if let value {
                if mode==0 {
                    let w=min(66,step*3/5)
                    if value>0 {gpu.rect(Box(x-w/2,chart.bottom-max(1,h),w,max(1,h)),tint,5,i==highlight ? 1:0.77)}
                } else {
                    if let (px,py)=previous {gpu.stroke(Double(px),Double(py),Double(x),Double(y),2.2,tint)}
                    gpu.dot(Double(x),Double(y),i==highlight ? 5:3.5,tint)
                    previous=(x,y)
                }
            } else {previous=nil}
            let s=amount(value)
            if gpu.measure(s,11,true)<step-3 {gpu.text(s,x,y-11,11,ink,true,center:true)}
        }
        if highlight>=0 {
            let label=labels[highlight]+"  ·  "+(series[highlight]==nil ? "Not measured":amount(series[highlight]))
            let width=min(b.w,gpu.measure(label,12,true)+22)
            let x=min(b.right-width,max(b.x,pointerX-width/2))
            let y=pointerY>chart.cy ? chart.y+8:chart.bottom-35
            gpu.rect(Box(x,y,width,27),0x202125,8,0.96)
            gpu.text(gpu.fitted(label,width-10,12),x+width/2,y+13,12,0xffffff,true,center:true)
        }
    }
}
