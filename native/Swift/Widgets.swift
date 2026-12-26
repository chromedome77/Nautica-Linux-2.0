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
func on(_ name:String)->Bool {prefs[name]=="1"}
func toggle(_ name:String){prefs[name]=on(name) ? "0":"1"}
func displayAdjustments()->(Float,Float,Float) {
    let level=Float(min(100,max(15,Int(prefs["brightness"] ?? "") ?? 100)))/100
    let warmth:Float=on("night") ? Float(Int(prefs["warmth"] ?? "") ?? 75)/75:on("tone") ? (gpu.lightTop ? 0.12:0.28):0
    return (level,level*(1-0.12*warmth),level*(1-0.36*warmth))
}
func showGallery(_ widget:Widget) {
    choosePreview(widget)
    openPage("widgets")
}
func openWidget(_ widget:Widget,_ x:Int) {
    switch widget {
    case .search:popup("spotlight")
    case .clock:popup("date")
    default:
        let same=activeWidget==widget
        if overlay=="widget" && !same {overlay=""}
        activeWidget=widget
        if widget == .wifi {prepareWifiMenu()}
        popup("widget",x,Metric.barHeight+2)
    }
}
func menuWidget() {
    if activeWidget == .sound {soundPanel(menuX,menuY);return}
    if activeWidget == .wifi {wifiPanel(menuX,menuY);return}
    let w=activeWidget.panelSize.0/2
    let x=max(6,min(menuX,width-w-8))
    WidgetSurface(activeWidget,x,menuY).draw()
}
struct WidgetSurface {
    let widget:Widget
    let layout:WidgetLayout
    let sample:Bool,night:Bool
    var fg:Int {night ? 0xf6f6f8:0x19191c}
    var dim:Int {night ? 0xd4d4dd:0x46464c}
    var b:Box {layout.bounds}
    var accent:Int {0x087ff6}
    init(_ widget:Widget,_ x:Int,_ y:Int,scale:Double=1,sample:Bool=false){
        self.widget=widget;self.sample=sample;self.night=sample ? previewDark:dark
        layout=WidgetLayout(widget,x:x,y:y,scale:scale)
    }
    func size(_ n:Int)->Int {max(1,layout.length(n))}
    func type(_ text:String,_ x:Int,_ y:Int,_ pt:Int=26,_ weight:Typeface = .regular,_ color:Int?=nil,_ align:Int=0) {
        let font=size(pt)
        let measured=gpu.measure(text,font,face:weight)
        let left=layout.x(x)-(align==1 ? measured/2:align==2 ? measured:0)
        gpu.text(text,left,layout.y(y),font,color ?? fg,limit:max(1,b.right-left-size(12)),face:weight)
    }
    func rule(_ y:Int) {gpu.rect(layout.rule(y,span:widget.panelSize.0-56),night ? 0xffffff:0,0,night ? 0.13:0.12)}
    func footer(_ name:String,_ y:Int,_ action:@escaping ()->Void) {
        let r=Box(b.x+size(10),layout.y(y-26),b.w-size(20),size(52))
        let over=button(r,action)
        if over {gpu.rect(r,tint,size(9))}
        type(name,29,y-1,25,.regular,over ? 0xffffff:fg)
    }
    func draw() {
        let radius=size(widget == .display ? 26:13)
        shadow(b,radius)
        if sample {
            let color=night ? (widget == .weather ? 0x1a3457:0x303139):(widget == .battery ? 0xb9b9ef:0xd6d7da)
            gpu.rect(b,color,radius)
        } else {
            gpu.frost(b,radius)
            gpu.rect(b,night ? 0x18191d:0xf3f3f6,radius,night ? 0.68:0.65)
        }
        gpu.outline(b,radius,night ? 0xffffff:0,0.23)
        if !sample {button(b){}}
        switch widget {
        case .display:displayControls()
        case .battery:batteryControls()
        case .weather:weatherControls()
        default:basic()
        }
    }
    func displayControls() {
        type("Display",29,44,25,.bold)
        type(sample ? "Apple XDR Display (P3-1600 nits)":"Nautica OS Native (\(width*gpu.scale) × \(height*gpu.scale))",29,73,22,.regular,dim)
        gpu.icon("pk-forward",layout.x(553),layout.y(53),size(33),dim)
        button(layout.rect(12,8,570,87)){settingsPage("displays")}
        let level=sample ? previewLevel:10*(Int(prefs["brightness"] ?? "") ?? 100)
        let rail=layout.brightness,r=rail.h/2
        gpu.rect(rail,fg,r,0.12)
        let thumb=layout.thumb(perMille:level)
        gpu.rect(Box(rail.x,rail.y,thumb.cx-rail.x+r,rail.h),0xffffff,r)
        gpu.outline(rail,r,0x000000,0.20)
        gpu.icon("control-brightness",rail.x+r,rail.cy,size(22),0xb0b0b5)
        gpu.rect(thumb.inset(-size(2)).offset(0,size(2)),0,r+1,0.09)
        gpu.rect(thumb,0xffffff,thumb.h/2);gpu.outline(thumb,thumb.h/2,0,0.18)
        slider(rail){pos in
            let value=layout.brightnessPerMille(pos)
            if sample {previewLevel=value} else {prefs["brightness"]=String(max(15,(value+5)/10))}
        }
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
            button(layout.rect(x-89,163,178,181)) {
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
        type("Power Source: "+source,28,90,24,.regular,dim)
        rule(120)
        type("Energy Mode",28,155,24,.semibold,dim)
        let disc=layout.energy
        gpu.rect(disc,low ? accent:fg,disc.w/2,low ? 1:0.13)
        gpu.icon("control-low",disc.cx,disc.cy,size(38),low ? 0xffffff:dim)
        type(low ? "Low Power":"Automatic",96,208,25)
        button(layout.rect(12,177,590,64)){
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
            button(layout.rect(44,352,532,88)){showGallery(.weather)}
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
        for i in 1..<all.count {
            let item=all[i],y=366+54*(i-1)
            let row=layout.city(i-1)
            let over=button(row){cityIndex=i;openPage("weather")}
            if over {gpu.rect(row,tint,size(8))}
            type(locations[item.id],28,y-1,25,.regular,over ? 0xffffff:fg)
            gpu.icon("control-"+Forecast.icon(item.code),layout.x(436),layout.y(y),size(40),fg)
            type(degrees(item.temperature),592,y,26,.semibold,over ? 0xffffff:fg,2)
        }
        rule(509)
        footer("Open Weather",542){cityIndex=0;openPage("weather")}
    }
    func basic() {
        let info=widgetDetail(widget)
        type(widget.rawValue,28,43,26,.bold)
        gpu.icon(widget.symbol,layout.x(546),layout.y(44),size(40),fg)
        rule(84)
        type(info.0,28,130,26,.medium)
        type(info.1,28,185,22,.regular,dim)
        rule(239)
        footer(info.2,272){widgetAction(widget)}
    }
}
