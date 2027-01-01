import PacificNativeKit
import Glibc

var activeWidget=Widget.display,galleryWidget=Widget.weather
var previewDark=true,previewMode=[false,false,true],previewLow=true,previewLevel=373
var showModules=false
let optionalModules=Widget.allCases.filter{$0.group == .optional && $0.works}
let utilityModules=Widget.allCases.filter{$0.group == .bar && $0.works && $0 != .clock && $0 != .search}
var visibleModules=Set<Widget>([.weather])
/// A battery is only offered where there is one.
func offered(_ widget:Widget)->Bool {widget.works && (widget != .battery || powerLevel != nil)}
func displayAdjustments()->(Float,Float,Float) {
    let level=Float(min(100,max(15,Int(prefs["brightness"] ?? "") ?? 100)))/100
    let warmth:Float=on("night") ? Float(Int(prefs["warmth"] ?? "") ?? 75)/75:on("tone") ? (gpu.lightTop ? 0.12:0.28):0
    return (level,level*(1-0.12*warmth),level*(1-0.36*warmth))
}
func showGallery(_ widget:Widget?=nil) {
    openPage("widgets")
    if let widget {inspectWidget(widget)} else if inspectingWidget {allWidgets()}
}
// A full card already shows these controls. Only the compact summaries need the panel.
func openWidgetDetail(_ widget:Widget,_ x:Int,compact:Bool=false) {
    if widget == .weather {cityIndex=0;openPage("weather");return}
    if compact {openWidget(widget,x);return}
    switch widget {
    case .display:settingsPage("displays")
    case .battery:settingsPage("energy")
    case .accessibility:settingsPage("accessibility")
    case .focus:settingsPage("notifications")
    case .stage:settingsPage("dock")
    case .bluetooth,.vpn:widgetAction(widget)
    default:openWidget(widget,x)
    }
}
func openWidget(_ widget:Widget,_ x:Int) {
    switch widget {
    case .search:popup("spotlight")
    case .clock,.calendar:popup("date")
    case .tasks:editReminder(day:agendaToday)
    case .monitor:openPage("activity")
    case .storage:settingsPage("storage")
    case .notes:openStickies()
    case .media:openPage("player")
    default:
        let same=activeWidget==widget
        if overlay=="widget" && !same {overlay=""}
        activeWidget=widget
        if widget == .wifi {prepareWifiMenu()}
        popup("widget",x,Metric.barHeight+2)
    }
}
func menuWidget() {
    if activeWidget == .users {drawMenu("widget",userMenuItems(),minimum:160);return}
    if activeWidget == .sound {soundPanel(menuX,menuY);return}
    if activeWidget == .wifi {wifiPanel(menuX,menuY);return}
    let w=activeWidget.panelSize.0/2
    let x=max(6,min(menuX,width-w-8))
    WidgetSurface(activeWidget,x,menuY).draw()
}
struct WidgetSurface {
    let widget:Widget
    let layout:WidgetLayout
    enum Mode {case panel,inspector,thumbnail,desktop,drag}
    let mode:Mode,night:Bool,sample:Bool,usesInk:Bool
    var passive:Bool {mode == .thumbnail || mode == .drag}
    var radius:Int {size(usesInk ? 46:mode == .panel || mode == .inspector ? (widget == .display ? 26:13):34)}
    var fg:Int {usesInk ? (night ? 0xf3f3f3:0):night ? 0xf6f6f8:0x19191c}
    var dim:Int {usesInk ? (night ? 0xbec0c5:0x19191a):night ? 0xd4d4dd:0x46464c}
    var b:Box {layout.bounds}
    var accent:Int {usesInk ? fg:0x087ff6}
    init(_ widget:Widget,_ x:Int,_ y:Int,scale:Double=1,mode:Mode = .panel){
        self.widget=widget;self.mode=mode
        let example=mode == .inspector || (mode == .thumbnail && widget.illustrative)
        self.sample=example
        let style=mode == .desktop || mode == .drag ? prefs["widgetTheme"]:nil
        let blueSky=widget == .weather && (style=="Color" || mode == .thumbnail)
        self.usesInk=mode != .panel && prefs["widgetTheme"]=="Ink"
        self.night=usesInk ? WidgetInk.isDark(widget):widget == .monitor || (mode == .inspector ? previewDark:dark || style=="Glass" || blueSky)
        layout=WidgetLayout(widget,x:x,y:y,scale:scale)
    }
    func size(_ n:Int)->Int {max(1,layout.length(n))}
    func type(_ text:String,_ x:Int,_ y:Int,_ pt:Int=26,_ weight:Typeface = .regular,_ color:Int?=nil,_ align:Int=0) {
        let font=size(pt)
        let measured=gpu.measure(text,font,face:weight)
        let left=layout.x(x)-(align==1 ? measured/2:align==2 ? measured:0)
        gpu.text(text,left,layout.y(y),font,color ?? fg,limit:max(1,b.right-left-size(12)),face:weight)
    }
    func lineText(_ text:String,_ x:Int,_ y:Int,_ width:Int,_ pt:Int=25,_ weight:Typeface = .regular,_ color:Int?=nil) {
        type(gpu.fitted(text,size(width),size(pt),face:weight),x,y,pt,weight,color)
    }
    func rule(_ y:Int) {
        var line=layout.rule(y,span:widget.panelSize.0-56)
        line.h=max(1,line.h)
        gpu.rect(line,night ? 0xffffff:0,0,night ? 0.13:0.12)
    }
    @discardableResult func control(_ box:Box,_ action:@escaping ()->Void)->Bool {
        !passive && button(box,action)
    }
    func footer(_ name:String,_ y:Int,_ action:@escaping ()->Void) {
        let r=Box(b.x+size(10),layout.y(y-26),b.w-size(20),size(52))
        let over = control(r,action)
        if over {gpu.rect(r,tint,size(9))}
        type(name,29,y-1,25,.regular,over ? 0xffffff:fg)
    }
    func desktopMaterial(_ box:Box,_ corner:Int) {
        if usesInk {inkMaterial(box,corner,compact:true);return}
        switch prefs["widgetTheme"] {
        case "Glass":
            gpu.acrylic(box,corner,0x162141,on("contrast") ? 0.94:0.55,blur:22)
            gpu.rect(box,0xffffff,corner,0.075)
        case "Color":
            let colors=widgetColors
            gpu.gradient(box,corner,Color(colors.0),Color(colors.1),Color(colors.2))
        default:
            gpu.frost(box,corner)
            gpu.rect(box,night ? 0x18191d:0xf3f3f6,corner,night ? 0.68:0.65)
        }
    }
    func widgetShadow(_ box:Box,_ corner:Int) {
        if mode == .panel {shadow(box,corner);return}
        let preview=mode == .thumbnail
        let pad:Float=preview ? 8:18
        gpu.rect(box.inset(-Int(pad)),0,corner,preview ? 0.13:0.25,-5,V(pad,pad,preview ? 2.6:5.5,preview ? 1.5:3))
    }
    func widgetEdge(_ box:Box,_ corner:Int) {
        if usesInk {
            if on("contrast") {gpu.outline(box,corner,0xffffff,0.85)}
            return
        }
        if mode == .panel {gpu.outline(box,corner,night ? 0xffffff:0,0.23);return}
        if on("contrast") {gpu.outline(box,corner,night ? 0xffffff:0,0.48);return}
        let glass=(mode == .desktop || mode == .drag) && prefs["widgetTheme"]=="Glass"
        if glass || night {gpu.hairline(box,corner,0xffffff,glass ? 0.48:0.23,fade:glass ? 0.34:0.55)}
        else {gpu.hairline(box,corner,0,mode == .thumbnail ? 0.08:0.12)}
    }
    func draw() {
        widgetShadow(b,radius)
        if widget == .notes {notePreview();return}
        if mode == .desktop && widget == .weather {
            button(b){widgetPress(widget,from:b,desktop:true){openWidgetDetail(widget,b.x)}}
        } else if !passive && !sample {button(b){}}
        if widget == .monitor && !usesInk {spectrumMonitor(b);return}
        if usesInk {inkMaterial(b,radius)} else if mode == .thumbnail {
            let palette=widgetColors
            gpu.gradient(b,radius,Color(palette.0),Color(palette.1),Color(palette.2))
        } else if mode == .inspector {
            let color=night ? (widget == .weather ? 0x1a3457:0x303139):(widget == .battery ? 0xb9b9ef:0xd6d7da)
            gpu.rect(b,color,radius)
        } else if mode == .desktop || mode == .drag {
            desktopMaterial(b,radius)
        } else {
            gpu.frost(b,radius)
            gpu.rect(b,night ? 0x18191d:0xf3f3f6,radius,night ? 0.68:0.65)
        }
        widgetEdge(b,radius)
        if usesInk {
            switch widget {
            case .weather:inkForecast();return
            case .monitor:inkMonitor();return
            case .clock:inkClock();return
            default:break
            }
        }
        switch widget {
        case .calendar:monthView()
        case .tasks:reminderList()
        case .storage:diskSpace()
        case .media:nowPlaying()
        case .wifi,.vpn,.bluetooth:connection()
        case .sound:audioControls()
        case .search:searchShortcuts()
        case .accessibility:accessibilityControls()
        case .focus:focusControls()
        case .display:displayControls()
        case .battery:batteryControls()
        case .weather:weatherControls()
        default:basic()
        }
    }
    func displayControls() {
        type("Display",29,44,25,.bold)
        type(sample ? "Nautica OS Native (2560 × 1440)":"Nautica OS Native (\(width*gpu.scale) × \(height*gpu.scale))",29,73,22,.regular,dim)
        gpu.icon("pk-forward",layout.x(553),layout.y(53),size(33),dim)
        control(layout.rect(12,8,570,87)){settingsPage("displays")}
        let level=sample ? previewLevel:10*(Int(prefs["brightness"] ?? "") ?? 100)
        let rail=layout.brightness,r=rail.h/2
        gpu.rect(rail,fg,r,0.12)
        let thumb=layout.thumb(perMille:level)
        gpu.rect(Box(rail.x,rail.y,thumb.cx-rail.x+r,rail.h),0xffffff,r)
        gpu.outline(rail,r,0x000000,0.20)
        gpu.icon("control-brightness",rail.x+r,rail.cy,size(22),0xb0b0b5)
        gpu.rect(thumb.inset(-size(2)).offset(0,size(2)),0,r+1,0.09)
        gpu.rect(thumb,0xffffff,thumb.h/2);gpu.outline(thumb,thumb.h/2,0,0.18)
        if !passive {slider(rail){pos in
            let value=layout.brightnessPerMille(pos)
            if sample {previewLevel=value} else {prefs["brightness"]=String(max(15,(value+5)/10))}
        }}
        let enabled=sample ? previewMode:[dark,on("night"),on("tone")]
        for i in 0..<3 {
            let disc=layout.displayMode(i),active=enabled[i]
            let color=active ? 0xffffff:dim
            gpu.rect(disc,active ? accent:fg,disc.w/2,active ? 1:0.13)
            gpu.icon("control-"+["dark","night","tone"][i],disc.cx,disc.cy,size(38),color)
            let x=[110,299,488][i]
            type(["Dark Mode","Night Shift","True Tone"][i],x,269,22,.semibold,fg,1)
            let until=sample && i==1 && !active
            type(active ? "On":until ? "Off Until":"Off",x,297,22,.regular,dim,1)
            if until {type("Tomorrow",x,325,22,.regular,dim,1)}
            control(layout.rect(x-89,163,178,181)) {
                if sample {previewMode[i].toggle()}
                else if i==0 {dark.toggle()}
                else {toggle(i==1 ? "night":"tone")}
            }
        }
        rule(361)
        footer("Display Settings…",394){settingsPage("displays")}
    }
    func batteryControls() {
        let low=sample ? previewLow:on("lowPower")
        let source=sample || powerStatus=="Discharging" ? "Battery":"Power Adapter"
        type("Battery",28,43,26,.bold)
        if mode != .inspector,let level=sample ? 100:powerLevel {
            batteryLabel(layout.rect(437,18,125,50),level,low,!sample && powerStatus=="Charging",fg,layout.scale)
        }
        type("Power Source: "+source,28,90,24,.regular,dim)
        rule(120)
        type("Energy Mode",28,155,24,.semibold,dim)
        let disc=layout.energy
        gpu.rect(disc,low ? accent:fg,disc.w/2,low ? 1:0.13)
        gpu.icon("control-low",disc.cx,disc.cy,size(38),low ? 0xffffff:dim)
        type(low ? "Low Power":"Automatic",96,208,25)
        control(layout.rect(12,177,590,64)){
            if sample {previewLow.toggle()} else {toggle("lowPower")}
        }
        rule(250)
        type(sample ? "No Apps Using Significant Energy":powerLevel==nil ? "No battery detected":"Charge: \(powerLevel ?? 0)%  ·  "+powerStatus,28,284,24,.regular,dim)
        rule(315)
        footer("Battery Settings…",349){settingsPage("energy")}
    }
    func weatherControls() {
        let all=sample ? exampleWeather:liveWeather
        guard !all.isEmpty else {
            type("Weather",28,43,26,.bold)
            gpu.icon("weather",b.cx,layout.y(195),size(144))
            type(weatherStatus,310,310,26,.medium,dim,1)
            type("Preview Forecast",310,395,26,.medium,accent,1)
            control(layout.rect(44,352,532,88)){showGallery(.weather)}
            rule(509)
            footer("Open Weather",542){openPage("weather")}
            return
        }
        let current=all[0]
        let location=locations[current.id]
        type(location,29,38,26,.semibold)
        let x=layout.x(28)+gpu.measure(location,size(26),face:.semibold)+size(13)
        gpu.icon("control-location",x,layout.y(38),size(18),fg)
        type(degrees(current.temperature),28,94,61)
        gpu.icon("control-"+Forecast.icon(current.code),layout.x(570),layout.y(46),size(40),fg)
        type(current.condition,592,77,22,.medium,fg,2)
        type("H:"+degrees(current.high)+" L:"+degrees(current.low),591,108,23,.medium,fg,2)
        rule(136)
        for (i,entry) in current.hourly.enumerated() {
            let x=58+126*i
            type(hourText(entry.0),x,176,26,.semibold,fg,1)
            let symbol=layout.hour(i)
            gpu.icon("control-"+Forecast.icon(entry.2),symbol.cx,symbol.cy,symbol.w,fg)
            type(degrees(entry.1),x,299,26,.semibold,fg,1)
        }
        rule(330)
        let week = !current.week.isEmpty && (sample || !widgetCities)
        if week {
            let wind=weatherCelsius ? "\(Int((Double(current.wind)*1.609).rounded())) km/h":"\(current.wind) mph"
            type("Humidity \(current.humidity)%     Wind "+wind+"     Precip. \(current.chance)%",310,359,22,.medium,fg,1)
            for (i,d) in current.week.enumerated() {
                let x=57+84*i
                type(["M","T","W","T","F","S","S"][d.day],x,400,22,.semibold,fg,1)
                gpu.icon("control-"+Forecast.icon(d.code),layout.x(x),layout.y(439),size(32),fg)
                type(degrees(d.high),x,481,23,.semibold,fg,1)
            }
        }
        for i in 1..<all.count where !week {
            let item=all[i],y=366+54*(i-1)
            let row=layout.city(i-1)
            let over = control(row){cityIndex=i;openPage("weather")}
            if over {gpu.rect(row,tint,size(8))}
            type(locations[item.id],28,y-1,25,.regular,over ? 0xffffff:fg)
            gpu.icon("control-"+Forecast.icon(item.code),layout.x(436),layout.y(y),size(40),fg)
            type(degrees(item.temperature),592,y,26,.semibold,over ? 0xffffff:fg,2)
        }
        rule(509)
        let open=layout.rect(12,514,290,56)
        if control(open,{cityIndex=0;openPage("weather")}) {gpu.rect(open,fg,size(12),0.09)}
        type("Open Weather",28,542,25)
        if !current.week.isEmpty {
            let more=layout.rect(326,514,282,56)
            if !sample && control(more,{widgetCities.toggle()}) {gpu.rect(more,fg,size(12),0.09)}
            type(week ? "Other Cities":"7-Day Highs",590,542,24,.medium,fg,2)
        }
    }
    func basic() {
        let info=widgetDetail(widget)
        if widget == .clock {clockFace()}
        else {
            let chip=layout.rect(28,28,76,76)
            gpu.rect(chip,widgetAccent,chip.h/2)
            gpu.icon(widget.symbol,chip.cx,chip.cy,size(44),0xffffff)
            type(widget.rawValue,128,66,widget == .accessibility ? 25:30,.semibold)
            let name=mode == .thumbnail && widget == .users ? "Current user":info.0
            if widget == .stage {
                let state=on("stage")
                let badge=layout.rect(452,42,114,48)
                gpu.rect(badge,state ? widgetAccent:fg,badge.h/2,state ? 1:0.08)
                type(state ? "On":"Off",509,66,23,.semibold,state ? 0xffffff:dim,1)
            }
            lineText(name,30,151,540,28,.medium)
            lineText(info.1,30,199,540,23,.regular,dim)
        }
        rule(239)
        footer(info.2,272){widgetAction(widget)}
    }
}

private extension WidgetSurface {
    var widgetAccent:Int {
        if usesInk {return night ? 0x39393d:0}
        switch widget {
        case .notes:return 0xebad16
        case .tasks:return 0x7254e8
        case .calendar:return 0xf04846
        case .media:return 0xe55893
        case .storage:return 0x048986
        case .monitor:return 0x12a98e
        case .focus:return 0x7453d6
        case .stage:return 0x368486
        case .sound:return 0xd6576d
        case .bluetooth:return 0x4860ce
        case .vpn:return 0x118a72
        case .users:return 0xaf5e31
        case .accessibility:return 0x2875bc
        case .search:return 0x545969
        default:return accent
        }
    }
    var widgetColors:(Int,Int,Int) {
        if widget == .weather {return (0x25528b,0x3975b1,0x235283)}
        let hue=widget == .battery ? 0x38b67e:widget == .display ? 0x9381cc:widget == .clock ? 0xf18a44:widgetAccent
        let base=night ? 0x25262e:0xffffff
        return (blend(base,hue,night ? 0.29:0.16),blend(base,hue,night ? 0.13:0.04),base)
    }
    func clockFace() {
        var t=time(nil)
        let now=localtime(&t).pointee
        let face=layout.rect(30,28,180,180)
        gpu.rect(face,night ? 0x171820:0xffffff,face.h/2)
        gpu.outline(face,face.h/2,dim,0.24)
        func spoke(_ angle:Float,_ start:Int,_ end:Int,_ width:Int,_ color:Int) {
            gpu.rotated(face.cx,face.cy,angle*2*Float.pi){
                let w=size(width)
                gpu.rect(Box(face.cx-w/2,face.cy-size(end),w,size(end-start)),color,w/2)
            }
        }
        for i in 0..<12 {spoke(Float(i)/12,68,80,4,dim)}
        let minutes=Float(now.tm_min)/60
        spoke((Float(now.tm_hour%12)+minutes)/12,-6,43,10,fg)
        spoke(minutes,-8,63,7,fg)
        gpu.rect(layout.rect(112,110,16,16),0xf27831,size(8))
        type(String(cString:clock_text("%A")),243,64,25,.semibold,night ? 0xff947c:0xc53c29)
        type(String(cString:clock_text(on("clock_24h") ? "%H:%M":"%-I:%M %p")),240,120,49,.semibold)
        type(String(cString:clock_text(on("dayFirst") ? "%-d %B":"%B %-d")),243,177,26,.regular,dim)
    }
}
