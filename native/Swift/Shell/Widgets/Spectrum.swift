import PacificNativeKit

private let spectrum=[0x58bdff,0x49e5bf,0xd39aff,0xffb15c]
private let inkTones=[WidgetInk.sage,WidgetInk.olive,WidgetInk.orchid,WidgetInk.orange]
private let white=0xf7f9ff

extension WidgetSurface {
    func monitorCorner(_ view:MonitorView)->Int {view == .compact ? 8:radius}

    func spectrumMonitor(_ frame:Box,view:MonitorView = .quad) {
        let readings=sample ? MonitorReadings.example:MonitorReadings(recentActivity)
        let corner=monitorCorner(view)
        if usesInk {gpu.rect(frame,0,corner)}
        else {
            gpu.gradient(frame,corner,Color(0x0b1424),Color(0x0d192b),Color(0x101e32))
            gpu.hairline(frame,corner,0xc5dcff,on("contrast") ? 0.85:0.47,fade:0.66)
        }
        if view == .compact {
            digitalReadings(frame,readings)
            return
        }
        let hovered=mode == .desktop && frame.child(0,0,frame.w,size(78)).has(pointerX,pointerY) && overlay.isEmpty && !placingWidget
        gpu.text("System Monitor",layout.x(30),layout.y(43),view == .stacked ? 11:size(29),white,face:view == .stacked ? .regular:.bold)
        if let heat=readings.temperature,!hovered {
            let label="CPU "+heat
            type(label,570,43,23,.medium,white,2)
            let x=layout.x(570)-gpu.measure(label,size(23),face:.medium)-size(22)
            symbol("pax-thermometer",x,layout.y(43),size(30),white)
        }
        for (i,item) in readings.tiles.enumerated() {
            if view == .stacked {stackedReading(item,i)}
            else {quadReading(item,i)}
        }
        let link=usesInk ? WidgetInk.mint:0x61bdff
        gpu.rect(layout.rect(30,374,540,2),white,0,0.22)
        let over=control(layout.monitorLink){openPage("activity")}
        if over {gpu.rect(layout.monitorLink,link,size(15),0.14)}
        type("Open Activity Monitor",30,412,25,.medium,over ? white:link)
        symbol("forward",layout.x(558),layout.y(412),size(29),over ? white:link)
    }

    private func digitalReadings(_ frame:Box,_ readings:MonitorReadings) {
        let names=["CPU","RAM","GPU","NET"]
        for (i,item) in readings.tiles.enumerated() {
            let y=frame.y+28+i*30
            let color=usesInk ? inkTones[i]:spectrum[i]
            gpu.text(names[i],frame.x+14,y,11,color,face:.bold)
            reading(item.value,Box(frame.x+47,y-8,frame.w-61,16),14,.monoBold,white)
            let chart=Box(frame.cx-64,y+9,128,8)
            bars(item.levels,chart,color,digital:true)
        }
    }

    private func stackedReading(_ item:MonitorReadings.Tile,_ i:Int) {
        let r=layout.monitorRow(i),color=spectrum[i]
        let label=usesInk ? 0:color
        gpu.rect(r,usesInk ? inkTones[i]:blend(0x111e31,color,0.075),size(15))
        gpu.text(item.name,r.x+size(18),r.cy,size(22),label,face:.semibold)
        let chart=Box(layout.x(163),r.cy-size(20),size(224),size(40))
        bars(item.levels,chart,label,digital:false)
        let left=chart.right+size(11),room=r.right-size(18)-left
        reading(item.value,Box(left,r.y,room,r.h),size(27),.semibold,usesInk ? 0:white)
    }

    private func reading(_ value:String,_ r:Box,_ maximum:Int,_ face:Typeface,_ color:Int) {
        let font=(10...maximum).reversed().first{gpu.measure(value,$0,face:face)<=r.w} ?? 10
        let text=gpu.fitted(value,r.w,font,face:face)
        gpu.text(text,r.right-gpu.measure(text,font,face:face),r.cy,font,color,face:face)
    }

    private func bars(_ levels:[Double?],_ chart:Box,_ color:Int,digital:Bool) {
        let count=MonitorReadings.historyCount
        for i in 0..<count {
            let x=chart.x+i*chart.w/count
            let w=max(1,chart.w/count-1)
            let slot=i+levels.count-count
            let level=slot>=0 ? levels[slot]:nil
            if digital {
                let lit=level.map{max(1,Int(($0*6).rounded()))} ?? 0
                for j in 0..<3 {
                    let segment=Box(x,chart.bottom-2-j*3,w,2)
                    gpu.rect(segment,color,0,lit>=2*j+2 ? 1:0.13)
                    if lit==2*j+1 {gpu.rect(segment.child(0,1,w,1),color)}
                }
            } else {
                gpu.rect(Box(x,chart.y,w,chart.h),color,1,0.11)
                guard let level else {continue}
                let h=max(2,Int((level*Double(chart.h)).rounded()))
                gpu.rect(Box(x,chart.bottom-h,w,h),color,1)
            }
        }
    }

    private func quadReading(_ item:MonitorReadings.Tile,_ i:Int) {
        let r=layout.monitorTile(i),color=spectrum[i],radius=size(18)
        let base=0x0d1829
        let a=blend(base,color,0.17),b=blend(base,color,0.115),c=blend(base,color,0.08)
        gpu.gradient(r,radius,Color(a),Color(b),Color(c))
        gpu.hairline(r,radius,color,on("contrast") ? 0.7:0.36,fade:0.56)
        let inset=size(21),room=r.w-2*inset,x=r.x+inset
        gpu.text(item.name,x,r.y+size(24),size(21),color,face:.semibold)
        let minFont=size(24)
        let font=(minFont...size(37)).reversed().first{gpu.measure(item.value,$0,face:.bold)<=room} ?? minFont
        gpu.text(gpu.fitted(item.value,room,font,face:.bold),x,r.y+size(59),font,white,face:.bold)
        let chart=Box(x,r.y+size(84),room,size(29))
        sparkline(item.levels,chart,color,max(1,1.45*layout.scale))
    }

    private func sparkline(_ levels:[Double?],_ chart:Box,_ color:Int,_ width:Double) {
        let dx=Double(chart.w)/Double(max(1,levels.count-1))
        var previous:(Double,Double)?
        for (i,level) in levels.enumerated() {
            guard let level else {previous=nil;continue}
            let x=Double(chart.right)-Double(levels.count-1-i)*dx,y=Double(chart.bottom)-level*Double(chart.h)
            if let (px,py)=previous {
                gpu.stroke(px,py+width,x,y+width,width*3,color,0.09)
                gpu.stroke(px,py,x,y,width,color)
            }
            if i+1==levels.count || (previous==nil && levels[i+1]==nil) {gpu.dot(x,y,width*1.45,color)}
            previous=(x,y)
        }
    }
}
