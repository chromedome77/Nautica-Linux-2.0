import PacificNativeKit
import Glibc

@discardableResult func drawDesktopWidget(_ widget:Widget,_ box:Box,_ size:DesktopWidgetSize,drag:Bool)->Int {
    let surface=WidgetSurface(widget,box.x,box.y,scale:size.scale,mode:drag ? .drag:.desktop)
    let small=size == .small
    let world=widget == .clock && size == .medium && ["Glass","Color","Ink"].contains(prefs["widgetTheme"])
    if widget == .search && !small && glassSpotlight {
        let field=spotlightStrip(box)
        if overlay != "spotlight" {glassSearchBar(field,widget:box,passive:drag)}
        return field.h/2
    }
    guard small || world || (widget == .weather && size == .medium) else {
        surface.draw()
        return surface.radius
    }
    let radius=surface.usesInk || small ? 25:22
    surface.widgetShadow(box,radius)
    if widget == .monitor && !surface.usesInk {
        surface.spectrumMonitor(box,compact:true)
        if !drag {button(box){widgetPress(widget,from:box,desktop:true){openWidget(widget,box.x)}}}
        return radius
    }
    if widget == .notes {surface.notePaper(box,radius)}
    else {surface.desktopMaterial(box,radius)}
    surface.widgetEdge(box,radius)
    if !drag {
        button(box){widgetPress(widget,from:box,desktop:true){
            openWidgetDetail(widget,box.x,compact:small)
        }}
    }
    gpu.clipped(box){
        switch widget {
        case .calendar:surface.squareCalendar(box)
        case .clock:surface.desktopClocks(box,world)
        case .weather:if surface.usesInk {surface.inkCompactWeather(box,small)} else {surface.desktopForecast(box,small)}
        default:surface.squareSummary(box)
        }
    }
    return radius
}

private extension WidgetSurface {
    func squareCalendar(_ box:Box) {
        let monday=on("monday"),month=WidgetMonth(now:time(nil),delta:0,monday:monday)
        let heading=String(cString:clock_text("%B")).uppercased()
        let marker=usesInk ? 0:prefs["widgetTheme"]=="Glass" ? 0xffffff:night ? 0xff8179:0xcc3232
        gpu.text(heading,box.x+15,box.y+21,11,marker,face:.bold)
        for i in 0..<7 {
            let label=["S","M","T","W","T","F","S"][(i+(monday ? 1:0))%7]
            gpu.text(label,box.cx+(i-3)*20,box.y+38,10,dim,center:true,face:.bold)
        }
        // The last row stays clear of the frame's rounded corners, with six rows too.
        let rows=(month.offset+month.days+6)/7,first=54,pitch=min(20,(box.h-20-first)/(rows-1)),dot=min(18,pitch)
        for n in 1...month.days {
            let k=month.offset+n-1,x=box.cx+(k%7-3)*20,y=box.y+first+k/7*pitch
            let hover=control(Box(x-10,y-pitch/2,20,pitch)){editReminder(day:month.key(n))}
            let today=n==month.today
            if today || hover {gpu.rect(Box(x-dot/2,y-dot/2,dot,dot),today ? marker:tint,dot/2)}
            let color=today && marker==0xffffff ? 0x19203a:today || hover ? 0xffffff:fg
            gpu.text(String(n),x,y,11,color,center:true,face:.medium)
        }
    }

    func desktopForecast(_ box:Box,_ small:Bool) {
        guard let now=liveWeather.first else {
            gpu.icon("control-conditions",box.cx,box.cy-24,43,fg)
            let label=small && weatherStatus=="Live forecasts are off" ? "Forecasts off":weatherStatus
            gpu.text(gpu.fitted(label,box.w-30,12,face:.medium),box.cx,box.cy+16,12,fg,center:true,face:.medium)
            gpu.text("Open Weather",box.cx,box.cy+39,12,dim,center:true)
            return
        }
        let x=box.x+15,y=box.y
        gpu.text(gpu.fitted(locations[now.id],small ? 124:172,14,face:.semibold),x,y+23,14,fg,face:.semibold)
        gpu.text(degrees(now.temperature),x,y+55,36,fg)
        gpu.icon("control-"+Forecast.icon(now.code),box.right-29,y+(small ? 61:20),26,fg)
        let range="H:"+degrees(now.high)+"  L:"+degrees(now.low)
        if small {
            gpu.text(gpu.fitted(now.condition,box.w-30,13,face:.semibold),x,y+115,13,fg,face:.semibold)
            gpu.text(range,x,y+136,12,dim)
            return
        }
        for (i,label) in [now.condition,range].enumerated() {
            gpu.text(label,box.right-15-gpu.measure(label,12,face:.medium),y+44+i*17,12,fg,face:.medium)
        }
        gpu.rect(box.child(15,77,box.w-30,1),fg,0,0.18)
        for (i,hour) in now.hourly.prefix(5).enumerated() {
            let cx=box.cx+(i-2)*57
            gpu.text(hourText(hour.0),cx,y+92,11,dim,center:true,face:.semibold)
            gpu.icon("control-"+Forecast.icon(hour.2),cx,y+113,21,fg)
            gpu.text(degrees(hour.1),cx,y+135,13,fg,center:true,face:.semibold)
        }
    }

    func desktopClocks(_ box:Box,_ world:Bool) {
        let now=time(nil)
        var stamp=now,local=tm()
        localtime_r(&stamp,&local)
        let places=["Cupertino","Tokyo","Sydney","Paris"]
        for i in 0..<(world ? places.count:1) {
            let cx=world ? box.x+42+i*72:box.cx,cy=box.y+(world ? 55:68),r=world ? 32:56
            var date=local
            if world {
                let offset=world_offset(Int32(i),Int64(now))
                gpu.text(places[i],cx,box.y+105,12,fg,center:true,face:.medium)
                if offset==Int32.min {gpu.text("—",cx,cy,18,dim,center:true);continue}
                stamp=now+Int(offset)
                gmtime_r(&stamp,&date)
                let minutes=(Int(offset)-local.tm_gmtoff)/60
                let day=date.tm_yday==local.tm_yday ? "Today":minutes>0 ? "Tomorrow":"Yesterday"
                gpu.text(day,cx,box.y+121,10,dim,center:true)
                let sign=minutes>0 ? "+":minutes<0 ? "−":""
                let part=abs(minutes)%60
                let delta=sign+String(abs(minutes)/60)+(part==0 ? "":":"+String(part))
                gpu.text(delta+" hrs",cx,box.y+135,10,dim,center:true)
            }
            let face=Box(cx-r,cy-r,2*r,2*r)
            gpu.rect(face,usesInk ? 0:fg,r,usesInk ? 1:0.12)
            gpu.outline(face,r,fg,0.22)
            func hand(_ turn:Double,_ start:Int,_ end:Int,_ width:Int,_ color:Int) {
                gpu.rotated(cx,cy,Float(turn*2*Double.pi)){
                    gpu.rect(Box(cx-width/2,cy-end,width,end-start),color,width/2)
                }
            }
            for n in 0..<60 where !world || n%5==0 {
                hand(Double(n)/60,r-(n%5==0 ? 7:4),r-2,n%5==0 ? 2:1,dim)
            }
            let minutes=Double(date.tm_min)/60
            hand((Double(date.tm_hour%12)+minutes)/12,-3,r*5/10,world ? 2:5,usesInk ? WidgetInk.mint:fg)
            hand(minutes,-4,r*3/4,world ? 2:3,usesInk ? WidgetInk.mint:fg)
            gpu.rect(Box(cx-3,cy-3,6,6),0xff9c43,3)
        }
        if !world {gpu.text(String(cString:clock_text(on("clock_24h") ? "%H:%M":"%-I:%M %p")),box.cx,box.y+139,12,fg,center:true,face:.semibold)}
    }

    func squareSummary(_ box:Box) {
        let x=box.x+16,y=box.y
        let color=usesInk ? fg:night ? 0xa3cfff:0x096ac9
        func line(_ text:String,_ top:Int,_ pt:Int,_ ink:Int,_ weight:Typeface = .medium) {
            gpu.text(gpu.fitted(text,box.w-32,pt,face:weight),x,y+top,pt,ink,face:weight)
        }
        if widget == .tasks {
            let rows=widgetReminders
            line("Reminders",21,14,fg,.bold)
            for (i,entry) in rows.prefix(3).enumerated() {
                let (index,task)=entry,cy=y+57+i*34
                gpu.outline(Box(x,cy-8,16,16),8,color)
                gpu.text(gpu.fitted(task.title,box.w-55,12),x+23,cy,12,fg)
                control(Box(x-6,cy-14,28,28)){completion(index)}
                control(Box(x+22,cy-14,box.w-50,28)){editReminder(day:task.day,index:index)}
            }
            if rows.isEmpty {line("No reminders",80,13,dim);line("+  Add Reminder",137,13,color)}
            return
        }
        if widget == .notes {
            line("Notes",22,14,fg,.bold)
            let text=widgetNote
            let lines=wrapped(String(text.prefix(400)),box.w-32,{gpu.measure($0,13)})
            if text.isEmpty {line("Write a note…",81,13,dim)}
            for (i,s) in lines.prefix(5).enumerated() {line(s,52+i*20,13,fg,i==0 ? .semibold:.regular)}
            return
        }
        if widget == .search {
            line("Spotlight",22,14,fg,.bold)
            for (i,name) in ["apps","folder","bolt","documents"].enumerated() {
                let disc=box.child(20+i%2*65,38+i/2*56,49,49)
                let over=control(disc){popup("spotlight");spotlightScope(i+1)}
                gpu.rect(disc,over ? tint:fg,25,over ? 1:0.12)
                symbol(name,disc.cx,disc.cy,23,over ? 0xffffff:fg)
            }
            return
        }
        gpu.icon(widget == .monitor ? "pk-pax-chart":widget.symbol,x+16,y+31,32,fg)
        var title=widget.rawValue,value="",detail=""
        switch widget {
        case .monitor:
            title="System Monitor"
            if let sample=recentActivity.last,sample.interval>0 {
                value=ActivityFormat.percent(100-sample.idle,0)+" CPU"
                detail=ActivityFormat.memory(sample.memory[2])+" RAM"
            } else {value="Measuring…"}
        case .storage:
            if let disk=widgetDisk {value=ActivityFormat.data(Double(disk.available));detail="Available"}
            else {value="Unavailable"}
        case .sound:
            if let d=soundDevice() {value=d.muted ? "Muted":String(shownLevel(d))+"%";detail=d.title}
            else {value="No output"}
        case .display:value=String(prefs["brightness"] ?? "100")+"%";detail="Brightness"
        case .weather,.calendar,.notes,.tasks,.search,.clock:return
        case .battery:value=powerLevel.map{String($0)+"%"} ?? "—";detail=powerStatus
        case .wifi:value=wifiWords;detail=wifiOn ? "Wi-Fi on":"Wi-Fi off"
        case .bluetooth:value=bluetoothSummary;detail=connectedAccessories.first?.name ?? ""
        case .vpn:value=controlIsActive("VPN") ? "Connected":"Disconnected"
        case .media:value=widgetTrack;detail="Open Player"
        case .focus:value=on("do_not_disturb") ? "On":"Off";detail="Do Not Disturb"
        case .users:title="User";value=user
        case .stage:value=on("stage") ? "On":"Off";detail="\(stack.count) open"
        case .accessibility:title="Accessibility";value="Shortcuts"
        default:break
        }
        if usesInk {
            line(title,63,13,fg)
            let pt=(16...38).reversed().first{gpu.measure(value,$0)<=box.w-32} ?? 14
            line(value,99,pt,fg,.regular)
            line(detail,130,12,dim,.regular)
            return
        }
        line(title,72,14,fg,.bold)
        line(value,106,gpu.measure(value,22,face:.semibold)>box.w-32 ? 14:22,fg,.semibold)
        line(detail,136,12,dim)
    }
}
