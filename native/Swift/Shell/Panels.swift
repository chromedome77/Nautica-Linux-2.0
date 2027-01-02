import PacificNativeKit
import Glibc

var monthDelta=0

func calendar() {
    let size=Metric.widgetSize
    let month=Box(width-Metric.widgetEdge-size,Metric.barHeight+Metric.widgetEdge,size,size)
    let day=month.offset(-size-Metric.widgetGap,0)
    let red=dark ? 0xff594d:0xeb4d3d
    let text=dark ? 0xffffff:0x191919
    for box in [day,month] {
        shadow(box,20)
        gpu.paint(box,colors.widget,20)
        gpu.outline(box,20,colors.widget_line.rgb,colors.widget_line.opacity)
        button(box){}
    }
    var t=time(nil)
    let now=localtime(&t).pointee
    let model=WidgetMonth(now:t,delta:monthDelta,monday:on("monday"))
    var first=model.first
    var buf=[CChar](repeating:0,count:64)
    strftime(&buf,64,first.tm_year==now.tm_year ? "%B":"%B %Y",&first)
    gpu.text(String(cString:clock_text("%A")).uppercased(),day.x+16,day.y+21,10,red,true)
    gpu.text(String(now.tm_mday),day.x+15,day.y+45,35,text)
    for (i,entry) in upcoming().prefix(3).enumerated() {
        let y=day.y+78+28*i
        let r=Box(day.x+8,y-12,day.w-16,26)
        if button(r,{editReminder(day:entry.element.day,index:entry.offset)}) {gpu.rect(r,text,6,0.09)}
        gpu.text(gpu.fitted(entry.element.text,day.w-30,11),day.x+15,y,11,text)
    }
    gpu.text(String(cString:buf).uppercased(),month.x+16,month.y+21,10,red,true)
    let start=on("monday") ? 1:0
    func weekend(_ n:Int)->Bool {let day=(n+start)%7;return day==0 || day==6}
    for i in 0..<7 {
        let letter=["S","M","T","W","T","F","S"][(i+start)%7]
        let x=month.x+Int((Metric.widgetColumn+Double(i)*Metric.widgetStep).rounded())
        gpu.text(letter,x,month.y+37,10,text,true,center:true,alpha:weekend(i) ? 0.55:1)
    }
    for n in 1...model.days {
        let index=model.offset+n-1, col=index%7
        let x=month.x+Int((Metric.widgetColumn+Double(col)*Metric.widgetStep).rounded())
        let y=month.y+Int((Metric.widgetWeek+Double(index/7)*Metric.widgetDown-3.5).rounded())
        let today=n==model.today
        if today {gpu.rect(Box(x-9,y-9,18,18),red,9)}
        gpu.text(String(n),x,y,10,today ? 0xffffff:text,true,center:true,alpha:!today && weekend(col) ? 0.55:1)
    }
}

func controlPanel(_ mode:String) {
    if mode=="date" {calendar();if on("date_notifications") {notificationCenter(calendar:true)};return}
    let listeners=audioListeners
    let layout=ControlCenterLayout(width:width,height:height,listeners:listeners.count)
    let b=layout.panel,radius=Metric.controlPanel
    if showModules {controlModules(b);return}
    let contrast=on("contrast"),solid=on("reduceTransparency") || contrast
    shadow(b,radius)
    gpu.acrylic(b,radius,dark ? 0x1b1c23:0xe6e7ee,solid ? 1:dark ? 0.66:0.42,blur:28)
    gpu.outline(b,radius,contrast ? ink:0xffffff,contrast ? 0.65:0.3)
    button(b){}
    func tile(_ r:Box) {
        gpu.rect(r.offset(0,2),0,11,0.08)
        gpu.rect(r,0xffffff,11,solid ? (dark ? 0.13:1):(dark ? 0.11:0.41))
        gpu.outline(r,11,contrast ? ink:0,contrast ? 0.45:0.07)
    }
    for box in [layout.connections,layout.focus,layout.stage,layout.capture,layout.display,layout.sound,layout.media] {tile(box)}
    func label(_ row:Box,_ icon:String,_ name:String,_ state:String,_ active:Bool) {
        let disc=row.child(10,(row.h-28)/2,28,28)
        gpu.rect(disc,active ? 0x087ff6:ink,14,active ? 1:0.13)
        gpu.icon(icon,disc.cx,disc.cy,17,active ? 0xffffff:ink)
        gpu.text(name,row.x+46,row.cy-7,13,ink,face:.semibold)
        gpu.text(gpu.fitted(state,row.w-52,11),row.x+46,row.cy+8,11,ink,alpha:0.82)
    }
    let area=layout.connections,step=(area.h-6)/3
    let wifi=area.child(0,3,area.w,step)
    let bluetooth=wifi.offset(0,step),vpn=bluetooth.offset(0,step)
    label(wifi,wifiOn ? "pk-wifi":"pk-wifi-off","Wi-Fi",wifiWords,wifiOn)
    button(wifi){openWidget(.wifi,b.x)}
    button(wifi.child(0,0,42,step)){switchWifi()}
    label(bluetooth,"pk-bluetooth","Bluetooth",bluetoothSummary,bluetoothOn)
    button(bluetooth){openWidget(.bluetooth,b.x)}
    let tunnel=network?.services.first{$0.tunnel && $0.connected}
    let state=tunnel?.name ?? (network==nil ? (networkFault.isEmpty ? "Checking…":"Unavailable"):"Not Connected")
    label(vpn,"control-vpn","VPN",state,tunnel != nil)
    button(vpn){openWidget(.vpn,b.x)}
    let focus=layout.focus,focused=on("do_not_disturb")
    let disc=focus.child(10,(focus.h-28)/2,28,28)
    gpu.rect(disc,focused ? 0x7057dd:0xffffff,14)
    symbol("moon",disc.cx,disc.cy,17,focused ? 0xffffff:0x6555cf)
    gpu.text(focused ? "Do Not Disturb":"Focus",focus.x+45,focus.cy,focused ? 12:13,ink,limit:focus.w-48,face:.semibold)
    button(focus){openWidget(.focus,focus.x)}
    button(disc.inset(-4)){prefs["focusUntil"]=nil;toggle("do_not_disturb")}
    func tool(_ box:Box,_ icon:String,_ upper:String,_ lower:String,_ active:Bool,_ run:@escaping ()->Void) {
        let over=button(box,run)
        if active || over {gpu.rect(box,active ? 0x087ff6:ink,11,active ? 1:0.09)}
        let fg=active ? 0xffffff:ink
        gpu.icon(icon,box.cx,box.cy-14,20,fg)
        gpu.text(upper,box.cx,box.cy+6,11,fg,center:true,face:.medium)
        gpu.text(lower,box.cx,box.cy+19,11,fg,center:true,face:.medium)
    }
    tool(layout.stage,"pk-stage-windows","Stage","Manager",on("stage")){widgetAction(.stage)}
    tool(layout.capture,"pk-fine-camera","Screen","Capture",false){overlay="";openCaptureBar()}
    func rail(_ box:Box,_ name:String,_ full:Bool)->Box {
        let compact=box.h<60
        gpu.text(name,box.x+11,box.y+(compact ? 11:17),13,ink,face:.semibold)
        return box.child(11,compact ? 22:31,box.w-(full ? 22:54),22)
    }
    let display=layout.display,brightness=rail(display,"Display",true)
    let level=max(15,min(100,number("brightness",100)))
    let lineY=display.y+(display.h<60 ? 11:17)
    symbol("forward",display.right-16,lineY,13,muted)
    button(display){openWidget(.display,b.x)}
    levelBar(brightness,ink,"control-brightness",level){prefs["brightness"]=String(max(15,$0))}
    let sound=layout.sound,volume=rail(sound,"Sound",false)
    if let d=soundDevice() {
        let title=gpu.fitted(d.title,sound.w-88,11)
        gpu.text(title,sound.right-11-gpu.measure(title,11),lineY+sound.y-display.y,11,ink,alpha:0.73)
    }
    button(sound){settingsPage("sound")}
    volumeBar(volume,ink)
    if soundDevice()==nil {gpu.text(gpu.fitted(soundTrouble,volume.w-33,11),volume.x+26,volume.cy,11,ink,alpha:0.72)}
    let output=sound.child(sound.w-33,volume.y-sound.y,22,22)
    let hover=button(output.inset(-4)){openWidget(.sound,b.x)}
    gpu.rect(output,ink,11,hover ? 0.23:0.12)
    symbol("headphones",output.cx,output.cy,15,ink)
    controlCenterPlayer(layout.media)
    if layout.rows>0 {audioActivity(layout.activity,listeners,layout.rows)}
    func link(_ r:Box,_ icon:String,_ label:String,_ run:@escaping ()->Void) {
        if button(r,run) {gpu.rect(r,ink,8,0.09)}
        let x=r.cx-(gpu.measure(label,12,face:.medium)+22)/2
        symbol(icon,x+8,r.cy,16,ink)
        gpu.text(label,x+22,r.cy,12,ink,face:.medium)
    }
    gpu.rect(Box(b.cx,layout.more.cy-7,1,14),ink,0,0.18)
    link(layout.more,"grid","More Controls"){showModules=true}
    link(layout.preferences,"controls","Preferences"){openPreferences()}
}
