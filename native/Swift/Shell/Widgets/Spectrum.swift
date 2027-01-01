import PacificNativeKit

private let spectrum=[0x51baff,0x45e6be,0xd49bff,0xffb253]

extension WidgetSurface {
    func spectrumMonitor(_ frame:Box,compact:Bool=false) {
        let readings=sample ? MonitorReadings.example:MonitorReadings(recentActivity)
        let corner=compact ? 25:radius
        let white=0xf7f9ff,link=0x61bdff
        gpu.gradient(frame,corner,Color(0x0b1424),Color(0x0d192b),Color(0x101e32))
        gpu.hairline(frame,corner,0xc5dcff,on("contrast") ? 0.85:0.47,fade:0.66)
        let hovered=mode == .desktop && frame.child(0,0,frame.w,compact ? 33:size(78)).has(pointerX,pointerY) && overlay.isEmpty && !placingWidget
        if compact {
            gpu.text("System Monitor",frame.cx,frame.y+21,12,white,center:true,face:.bold)
        } else {
            type("System Monitor",30,43,29,.bold,white)
            if let heat=readings.temperature,!hovered {
                let label="CPU "+heat
                type(label,570,43,23,.medium,white,2)
                let x=layout.x(570)-gpu.measure(label,size(23),face:.medium)-size(22)
                symbol("pax-thermometer",x,layout.y(43),size(30),white)
            }
        }
        for (i,item) in readings.tiles.enumerated() {
            let r=compact ? frame.child(9+(i%2)*70,34+(i/2)*57,66,53):layout.monitorTile(i)
            let color=spectrum[i],radius=compact ? 10:size(16)
            let base=0x0d1829
            let a=blend(base,color,0.17),b=blend(base,color,0.115),c=blend(base,color,0.08)
            gpu.gradient(r,radius,Color(a),Color(b),Color(c))
            gpu.hairline(r,radius,color,on("contrast") ? 0.7:0.36,fade:0.56)
            let inset=compact ? 6:size(21),room=r.w-2*inset
            let x=r.x+inset
            gpu.text(item.name,x,r.y+(compact ? 11:size(24)),compact ? 10:size(21),white,face:.medium)
            let maxFont=compact ? 14:size(37),minFont=compact ? 9:size(24)
            let font=(minFont...maxFont).reversed().first{gpu.measure(item.value,$0,face:.bold)<=room} ?? minFont
            gpu.text(gpu.fitted(item.value,room,font,face:.bold),x,r.y+(compact ? 26:size(59)),font,white,face:.bold)
            let chart=Box(x,r.y+(compact ? 36:size(84)),room,compact ? 10:size(31))
            sparkline(item.levels,chart,color,compact ? 1:max(1,1.45*layout.scale))
        }
        guard !compact else {return}
        gpu.rect(layout.rect(30,374,540,2),white,0,0.22)
        let over=control(layout.monitorLink){openPage("activity")}
        if over {gpu.rect(layout.monitorLink,link,size(15),0.14)}
        type("Open Activity Monitor",30,412,25,.medium,over ? white:link)
        symbol("forward",layout.x(558),layout.y(412),size(29),over ? white:link)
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
            } else if i+1==levels.count || levels[i+1]==nil {
                gpu.dot(x,y,width,color)
            }
            previous=(x,y)
        }
    }
}
