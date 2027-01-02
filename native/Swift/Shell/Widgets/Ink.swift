import Glibc
import PacificNativeKit

/// Opaque cards keep their own foreground in both desktop appearances.
enum WidgetInk {
    static let sky=0xa6c2ce, sage=0xd9e5d6, orchid=0xa297b6, olive=0xb2a225
    static let orange=0xff542d, coal=0x1e1e20, mint=0x30ee98, amber=0xff981c
    static func paper(_ widget:Widget)->Int {
        switch widget {
        case .weather,.wifi,.bluetooth,.display:return sky
        case .calendar,.accessibility,.stage:return orange
        case .notes,.users:return olive
        case .focus,.tasks,.sound:return orchid
        case .clock,.search,.media:return coal
        default:return sage
        }
    }
    static func isDark(_ widget:Widget)->Bool {paper(widget)==coal}
}

private var laterDays=false

extension WidgetSurface {
    func inkMaterial(_ box:Box,_ corner:Int,compact:Bool=false) {
        let gap=size(10)
        gpu.rect(box,0,corner)
        // These two draw individual cards inside the shared frame.
        if widget == .weather || (widget == .monitor && !compact) {return}
        gpu.rect(box.inset(gap),WidgetInk.paper(widget),max(1,corner-gap))
    }

    private func dial(_ x:Int,_ y:Int,_ r:Int) {
        var stamp=time(nil),date=tm()
        localtime_r(&stamp,&date)
        gpu.rect(Box(x-r,y-r,2*r,2*r),0,r)
        gpu.outline(Box(x-r,y-r,2*r,2*r),r,0x414145)
        func stroke(_ turn:Double,_ start:Int,_ end:Int,_ width:Int,_ color:Int) {
            gpu.rotated(x,y,Float(turn*2*Double.pi)){
                gpu.rect(Box(x-width/2,y-end,width,end-start),color,width/2)
            }
        }
        for n in 0..<60 {
            let hour=n%5==0
            stroke(Double(n)/60,r-(hour ? r/5:r/9),r-2,1,hour ? 0xf5f5f5:0x6d6d70)
        }
        let minutes=Double(date.tm_min)/60
        stroke((Double(date.tm_hour%12)+minutes)/12,-2,r/2,max(2,r/13),WidgetInk.mint)
        stroke(minutes,-3,r*3/4,max(2,r/20),WidgetInk.mint)
        gpu.rect(Box(x-2,y-2,4,4),0xfafafa,2)
    }
    private var localTime:String {
        String(cString:clock_text(on("clock_24h") ? "%H:%M":"%-I:%M %p"))
    }
    func inkClock() {
        dial(layout.x(137),layout.y(130),size(99))
        type(String(cString:clock_text("%A")),263,64,26,.medium,WidgetInk.amber)
        lineText(localTime,260,129,310,57,.regular)
        type(String(cString:clock_text(on("dayFirst") ? "%-d %B":"%B %-d")),263,192,26,.regular,dim)
        rule(239)
        footer("Show Calendar",272){widgetAction(.clock)}
    }

    /// Sun and cloud silhouettes use the same condition groups as Weather.
    private func weatherMark(_ code:Int,_ x:Int,_ y:Int,_ width:Int,_ color:Int) {
        let name=Forecast.icon(code)
        guard name=="brightness" || name=="conditions" || name=="cloud" else {
            gpu.icon("control-"+name,x,y,width,color)
            return
        }
        let part=name=="conditions"
        func dot(_ cx:Int,_ cy:Int,_ r:Int) {
            gpu.rect(Box(cx-r,cy-r,2*r,2*r),color,r)
        }
        if name != "cloud" {
            let cx=part ? x-width/5:x,cy=part ? y-width/6:y
            let r=part ? width/6:width/4
            dot(cx,cy,r)
            for i in 0..<8 {
                let angle=Double(i)*Double.pi/4
                let distance=Double(width)*(part ? 0.30:0.44)
                dot(cx+Int((distance*cos(angle)).rounded()),cy+Int((distance*sin(angle)).rounded()),max(1,width/18))
            }
        }
        if name != "brightness" {
            let w=part ? width*4/5:width,h=max(2,w*2/5)
            let cx=part ? x+width/10:x,cy=part ? y+width/8:y
            gpu.rect(Box(cx-w/2,cy-h/6,w,h),color,h/2)
            dot(cx+w/16,cy-w/14,w/4)
            dot(cx-w/5,cy,w/6)
        }
    }
    private func skyCard(_ r:Box,_ current:Forecast?,_ expanded:Bool) {
        gpu.rect(r,WidgetInk.sky,expanded ? size(32):19)
        guard let now=current else {
            let label = !expanded && weatherStatus=="Live forecasts are off" ? "Forecasts off":weatherStatus
            weatherMark(2,r.cx,r.cy-26,min(45,r.w/4),0)
            let pt=expanded ? size(27):13
            gpu.text(gpu.fitted(label,r.w-20,pt),r.cx,r.cy+14,pt,0,center:true)
            if !expanded {gpu.text("Open Weather",r.cx,r.cy+39,12,0,center:true,face:.medium)}
            return
        }
        let temp=degrees(now.temperature)
        if !expanded {
            let x=r.x+13
            weatherMark(now.code,x+10,r.y+24,21,0)
            gpu.text(gpu.fitted(now.condition,r.w-52,12),x+27,r.y+24,12,0)
            let font=(32...54).reversed().first{gpu.measure(temp,$0)<=r.w-24} ?? 30
            gpu.text(temp,x-2,r.cy-1,font,0)
            gpu.text(gpu.fitted(locations[now.id],r.w-26,15,face:.medium),x,r.bottom-22,15,0,face:.medium)
            return
        }
        let pt=(52...90).reversed().first{gpu.measure(temp,size($0))<=size(163)} ?? 50
        type(temp,36,77,pt)
        weatherMark(now.code,layout.x(49)+gpu.measure(temp,size(pt))+size(29),layout.y(79),size(60),0)
        lineText(locations[now.id],285,58,295,29,.medium)
        let range="H "+degrees(now.high)+"  L "+degrees(now.low)
        lineText(range,285,96,295,25)
        if !now.week.isEmpty {
            lineText("Wind "+windSpeed(now)+"    Humidity \(now.humidity)%    Precip. \(now.chance)%",40,158,544,21)
        }
        let hours=now.hourly.prefix(5)
        for (i,h) in hours.enumerated() {
            let x=26+(2*i+1)*284/hours.count
            type(on("clock_24h") ? String(h.0):hourText(h.0),x,215,24,.medium,0,1)
            weatherMark(h.2,layout.x(x),layout.y(259),size(45),0)
            type(degrees(h.1),x,304,26,.regular,0,1)
        }
    }
    private func windSpeed(_ now:Forecast)->String {
        weatherCelsius ? "\(Int((Double(now.wind)*1.609).rounded())) km/h":"\(now.wind) mph"
    }

    func inkCompactWeather(_ box:Box,_ small:Bool) {
        let card=box.inset(7)
        let sky=card.child(0,0,small ? card.w:158,card.h)
        skyCard(sky,liveWeather.first,false)
        guard !small else {return}
        let x=sky.right+8,w=card.right-x
        dial(x+33,card.y+33,33)
        let wind=Box(x+74,card.y,w-74,66)
        gpu.outline(wind,18,0x424244)
        let now=liveWeather.first
        let hasWind=now?.week.isEmpty==false
        let heading=now==nil ? String(cString:clock_text("%a")):hasWind ? "Wind":"High"
        gpu.text(heading,wind.cx,wind.y+20,13,WidgetInk.amber,center:true,face:.medium)
        let reading=now.map{hasWind ? windSpeed($0):degrees($0.high)} ?? String(cString:clock_text("%-d %b"))
        gpu.text(reading,wind.cx,wind.y+44,gpu.measure(reading,14)>wind.w-6 ? 11:14,0xf0f0f0,center:true)
        let time=Box(x,card.y+74,w,card.h-74)
        gpu.outline(time,18,0x424244)
        gpu.text(localTime,time.cx,time.cy-7,on("clock_24h") ? 37:26,0xe7e7e9,center:true)
        gpu.text("Local time",time.cx,time.bottom-13,11,0xbec0c5,center:true)
    }

    func inkForecast() {
        let all=sample ? exampleWeather:liveWeather
        let sky=layout.rect(14,14,592,322)
        skyCard(sky,all.first,true)
        let base=layout.rect(14,350,592,214)
        gpu.rect(base,WidgetInk.coal,size(32))
        let light=0xeeeeef,low=0xbec0c5
        if !sample {control(sky){cityIndex=0;openPage("weather")}}
        guard let now=all.first else {
            type("Preview Forecast",310,422,28,.medium,light,1)
            control(layout.rect(20,362,580,94)){showGallery(.weather)}
            type("Open Weather",310,506,28,.medium,WidgetInk.sky,1)
            control(layout.rect(20,459,580,91)){openPage("weather")}
            return
        }
        let cities=now.week.isEmpty || (!sample && widgetCities)
        let later = !sample && laterDays
        if cities {
            for (i,city) in all.enumerated() {
                let y=378+39*i
                if control(layout.rect(26,y-19,568,39),{cityIndex=i;openPage("weather")}) {
                    gpu.rect(layout.rect(26,y-19,568,39),light,size(12),0.10)
                }
                lineText(locations[city.id],46,y,336,25,.regular,light)
                weatherMark(city.code,layout.x(423),layout.y(y),size(33),WidgetInk.sky)
                type(degrees(city.temperature),568,y,25,.regular,light,2)
            }
        } else {
            let days=["Monday","Tuesday","Wednesday","Thursday","Friday","Saturday","Sunday"]
            for (i,d) in now.week.dropFirst(later ? 4:0).prefix(4).enumerated() {
                let y=378+(later ? 58:39)*i
                type(days[d.day],46,y,25,.regular,light)
                weatherMark(d.code,layout.x(300),layout.y(y),size(34),d.code==0 ? WidgetInk.amber:WidgetInk.sky)
                type(degrees(d.low),445,y,25,.regular,low,2)
                type(degrees(d.high),568,y,25,.regular,light,2)
            }
        }
        func link(_ text:String,_ x:Int,_ action:@escaping ()->Void) {
            let r=layout.rect(x-91,515,182,44)
            if !sample && control(r,action) {gpu.rect(r,light,size(18),0.13)}
            type(text,x,536,22,.medium,WidgetInk.sky,1)
        }
        link("Open",117){cityIndex=0;openPage("weather")}
        if !now.week.isEmpty {
            if !cities {link(later ? "First 4 days":"Next 3 days",310){laterDays.toggle()}}
            link(cities ? "Forecast":"Cities",503){widgetCities.toggle()}
        }
    }
}

extension WidgetSurface {
    func inkMonitor() {
        let readings=sample ? []:recentActivity
        let current=readings.last
        let head=layout.rect(12,12,576,147)
        gpu.rect(head,WidgetInk.sage,size(29))
        let cpu=sample ? "32%":current.map{$0.interval>0 ? ActivityFormat.percent(100-$0.idle,0):"…"} ?? "—"
        gpu.outline(layout.rect(32,30,105,39),size(20),0)
        type("CPU",85,49,23,.medium,0,1)
        let heat=sample ? 46:current?.heat ?? -1
        if heat>0 {type(ActivityFormat.count(heat)+"°C",154,49,23)}
        type(cpu,562,86,82,.regular,0,2)
        func bars(_ frame:Box,_ values:[Double],_ row:Int,_ limit:Double=100) {
            let count=24
            let data=sample ? (0..<count).map{n in
                Double([18,49,12,26][row]+(n*n*13+7*n+row*31)%39)
            }:Array(values.suffix(count))
            gpu.rect(Box(frame.x,frame.bottom-1,frame.w,1),0,0,0.4)
            for (i,v) in data.enumerated() where v>=0 && v.isFinite {
                let h=max(1,Int(Double(frame.h)*min(1,v/limit)))
                let x=frame.x+(count-data.count+i)*frame.w/count
                gpu.rect(Box(x,frame.bottom-h,max(1,frame.w/(count*2)),h),0)
            }
        }
        bars(layout.rect(36,82,268,54),readings.map{$0.interval>0 ? 100-$0.idle:-1},0)
        let ram=sample ? "9.40 GB":current.map{ActivityFormat.memory($0.memory[2])} ?? "—"
        let gpuLoad=sample ? "18%":ActivityFormat.percent(current?.graphic(0) ?? -1,0)
        let net=readings.map{$0.network.bytesInRate+$0.network.bytesOutRate}
        let rate=sample ? "2.6 MB/s":(current?.interval ?? 0)>0 ? ActivityFormat.data(net.last ?? 0)+"/s":"—"
        func card(_ n:Int,_ label:String,_ value:String,_ color:Int,_ values:[Double],_ limit:Double=100) {
            let x=12+n*195
            gpu.rect(layout.rect(x,170,186,219),color,size(25))
            gpu.outline(layout.rect(x+13,185,142,38),size(19),0)
            type(label,x+84,204,22,.medium,0,1)
            let font=(18...36).reversed().first{gpu.measure(value,size($0))<=size(159)} ?? 17
            lineText(value,x+14,261,160,font)
            bars(layout.rect(x+15,303,156,68),values,n+1,limit)
        }
        card(0,"Memory",ram,WidgetInk.olive,readings.map{$0.memory[0]>0 ? 100*$0.memory[2]/$0.memory[0]:-1})
        card(1,"GPU",gpuLoad,WidgetInk.orchid,readings.map{$0.graphic(0)})
        card(2,"Network",rate,WidgetInk.orange,net,sample ? 100:max(1,net.max() ?? 1))
        let over=control(layout.rect(14,392,572,60)){openPage("activity")}
        type("Open Activity Monitor",34,418,24,.regular,over ? WidgetInk.mint:0xf3f3f3)
        gpu.icon("pk-forward",layout.x(550),layout.y(418),size(27),0xffffff)
    }
}
