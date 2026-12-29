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
    let gap=Metric.controlAir, side=Metric.controlSide, small=Metric.controlSmall
    let listeners=audioListeners
    let layout=ControlCenterLayout(width:width,height:height,listeners:listeners.count)
    let b=layout.panel
    if showModules {controlModules(b);return}
    if let theme=titleTheme {titleShadow(b,Metric.controlPanel);gpu.titleMaterial(b,Metric.controlPanel,theme,panel:true)} else {
        shadow(b,Metric.controlPanel)
        gpu.frost(b,Metric.controlPanel)
        gpu.paint(b,colors.center,Metric.controlPanel)
        gpu.outline(b,Metric.controlPanel,colors.center_line.rgb,colors.center_line.opacity)
    }
    button(b){}
    func tile(_ r:Box) {
        gpu.rect(r.offset(0,1),0,10,0.06)
        gpu.paint(r,colors.module,10)
    }
    func module(_ x:Int,_ y:Int,_ w:Int,_ h:Int) -> Box {
        let r=b.child(gap+x,gap+y,w,h)
        tile(r)
        return r
    }
    let pair=module(0,0,side,side)
    let focused=prefs["do_not_disturb"]=="1"
    let focus=module(side+gap,0,side,small)
    func label(_ row:Box,_ icon:String,_ name:String,_ state:String,_ on:Bool) {
        let d=Metric.controlCircle
        gpu.rect(Box(row.x+gap,row.cy-d/2,d,d),on ? tint:muted,d/2,on ? 1:0.34)
        symbol(icon,row.x+gap+d/2,row.cy,16,0xffffff)
        gpu.text(name,row.x+44,row.cy-7,13,ink,true)
        gpu.text(state,row.x+44,row.cy+9,11,ink,alpha:0.8)
    }
    for (i,name) in ["Wi-Fi","Bluetooth"].enumerated() {
        let r=pair.child(0,i*side/2,side,side/2)
        if i==0 {
            label(r,wifiOn ? "wifi":"wifi-off",name,gpu.fitted(wifiWords,r.w-50,11),wifiOn)
            button(r){openWidget(.wifi,b.x)}
            // As on a Mac, the disc switches and the name opens the list.
            button(Box(r.x,r.y,gap+Metric.controlCircle+4,r.h)){switchWifi()}
        } else {
            label(r,"bluetooth",name,gpu.fitted(bluetoothSummary,r.w-50,11),bluetoothOn)
            button(r){settingsPage("bluetooth")}
        }
    }
    label(focus,"moon","Focus",focused ? "On":"Off",focused)
    button(focus){prefs["do_not_disturb"]=focused ? "0":"1"}
    for i in 0...1 {
        let r=module(side+gap+i*(small+gap),small+gap,small,small)
        gpu.icon(i==0 ? "control-brightness":"pk-screen",r.cx,r.y+(i==0 ? 16:23),19,ink)
        if i==0 {
            gpu.text("Display",r.cx,r.y+36,11,ink,center:true)
            gpu.text("Settings",r.cx,r.y+49,11,ink,center:true)
            button(r){openWidget(.display,r.x)}
        } else {
            gpu.text("Screenshot",r.cx,r.y+43,10,ink,center:true)
            button(r){overlay="";openCaptureBar()}
        }
    }
    let sound=module(0,side+gap,Metric.controlWide,small)
    gpu.text("Sound",sound.x+10,sound.y+16,13,ink,true)
    if let d=soundDevice() {
        let level=d.muted ? "Muted":"\(shownLevel(d))%"
        let name=gpu.fitted(d.title,sound.w-79-gpu.measure(level,11),11)
        let label=name+"  ·  "+level
        gpu.text(label,sound.right-10-gpu.measure(label,11),sound.y+16,11,muted)
    }
    button(sound){settingsPage("sound")}
    let rail=sound.child(10,29,sound.w-54,22)
    volumeBar(rail,ink)
    if soundDevice()==nil {gpu.text(gpu.fitted(soundTrouble,rail.w-35,11),sound.x+36,sound.y+40,11,muted)}
    let output=Box(sound.right-34,sound.y+29,22,22)
    if button(output,{openWidget(.sound,b.x)}) {gpu.rect(output,ink,11,0.12)}
    symbol("headphones",output.cx,output.cy,16,soundDevice()==nil ? muted:ink)
    tile(layout.media)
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
