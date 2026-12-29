import PacificNativeKit
import Glibc

func widgetDetail(_ w:Widget)->(String,String,String) {
    switch w {
    case .stage:return ("Window layout","Show one window at a time when turned on.",on("stage") ? "Show All Windows":"Turn On Stage Manager")
    case .focus:return ("Do Not Disturb",on("do_not_disturb") ? "Notifications are silenced.":"Notifications are allowed.",on("do_not_disturb") ? "Turn Off":"Turn On")
    case .clock:return (timeLabel(),"Date and calendar","Show Calendar")
    case .search:return ("Search apps, documents and calculations","Press Ctrl + Space from any window.","Open Spotlight")
    case .accessibility:return ("Reduce Motion","Turns off Dock magnification.",on("reduceMotion") ? "Turn Off":"Turn On")
    case .assistant:return ("Voice assistant unavailable","No Siri service is connected.","Open Search")
    case .users:return (user,"Switch users at the login screen.","Log Out…")
    case .backup:return ("Time Machine unavailable","This session has no backup service.","Open Documents")
    case .media:return ("Nothing Playing","No media session is connected.","Sound Settings…")
    case .airdrop:return ("Nearby sharing unavailable","This session has no access to nearby devices.","Open Downloads")
    case .mirror:return ("No external displays available","Mirroring is managed by the host.","Display Settings…")
    case .vpn:return ("Connections","Review VPN connections and filters.","VPN Settings…")
    case .wifi:return ("Known Networks","View connections and network details.","Wi-Fi Settings…")
    case .sound:return ("Audio output","Volume and sound effects","Sound Settings…")
    case .bluetooth:return ("Devices",bluetoothSummary,"Bluetooth Settings…")
    case .recognition:return ("Music recognition unavailable","No Shazam service is connected.","Sound Settings…")
    default:return ("Unavailable in this session","Hardware controls are managed by the host.",w == .keyboard ? "Keyboard Settings…":w == .bluetooth ? "Bluetooth Settings…":w == .wifi ? "Wi-Fi Settings…":"Sound Settings…")
    }
}
func widgetAction(_ widget:Widget) {
    overlay=""
    switch widget {
    case .focus:toggle("do_not_disturb")
    case .stage:
        toggle("stage")
        if on("stage") {
            let aside=stack.filter{$0 != page}
            staged=Set(aside);stashed+=aside
            stack.removeAll{$0 != page}
        } else {
            let restore=stashed.filter(staged.contains)
            stack=restore+stack;stashed.removeAll{restore.contains($0)};staged=[]
        }
    case .accessibility:toggle("reduceMotion")
    case .clock:popup("date")
    case .assistant,.search:popup("spotlight")
    case .users:select(exitItem)
    case .backup:navigate("Documents")
    case .airdrop:navigate("Downloads")
    case .mirror:settingsPage("displays")
    case .keyboard:settingsPage("keyboard")
    case .vpn:settingsPage("vpn")
    case .wifi:settingsPage("wifi")
    case .bluetooth:settingsPage("bluetooth")
    default:settingsPage("sound")
    }
}
/// Membership only. The order of parked windows lives in stashed.
var staged=Set<String>()
var previewZoom=PreviewZoom.fit,panX=0,panY=0
func choosePreview(_ widget:Widget) {
    galleryWidget=widget;previewDark=widget == .weather
    panX=0;panY=0
}
func widgetInspector(_ b:Box) {
    let side=GalleryPreview.sidebar
    let layout=GalleryPreview(b,galleryWidget,previewZoom,density:gpu.scale,panX:panX,panY:panY)
    let frame=layout.panel.bounds,viewport=layout.viewport
    let compact=b.w<810
    let bar=b.child(side,0,b.w-side,viewport.y-b.y)
    gpu.frost(b,11)
    gpu.paint(b,colors.side,11)
    gpu.clipped(b.child(side,0,b.w-side,b.h)){gpu.paint(b,colors.pane,11)}
    let back=b.child(compactFrames ? 12:82,11,120,30)
    if windowTool(back,"allWidgets","All Widgets",pressable:true,allWidgets) {gpu.rect(back,ink,7,0.08)}
    symbol("back",back.x+13,back.cy,16,tint)
    gpu.text("All Widgets",back.x+28,back.cy,14,ink,face:.semibold)
    let sample=[Widget.weather,.battery,.display].contains(galleryWidget)
    let label=galleryWidget.rawValue+(sample ? " sample":"")
    let title=gpu.fitted(label,bar.w-(compact ? 138:448),13,face:.semibold)
    gpu.text(title,bar.x+15,compact ? bar.y+18:bar.cy,13,ink,true)
    let dims=(layout.overflowX>0 || layout.overflowY>0) ? "Drag to pan":"Drag to place"
    let labelX=compact ? bar.right-105:bar.right-418
    gpu.text(dims,labelX,compact ? bar.y+18:bar.cy,12,muted)
    let options=bar.child(compact ? max(4,min(15,bar.w-311)):bar.w-310,compact ? 33:(bar.h-25)/2,118,25)
    card(options,7,colors.key.rgb,colors.keyline.rgb)
    for (i,zoom) in PreviewZoom.allCases.enumerated() {
        let r=options.child(2+38*i,2,38,21)
        let active=previewZoom==zoom
        if active {gpu.rect(r,tint,5)}
        gpu.text(zoom.rawValue,r.cx,r.cy,12,active ? 0xffffff:ink,center:true,face:.medium)
        button(r){previewZoom=zoom;panX=0;panY=0}
    }
    action(Box(b.right-184,options.y,60,25),previewDark ? "Dark":"Light"){previewDark.toggle()}
    let pinned=desktopWidgets.contains(galleryWidget)
    smallButton(Box(b.right-117,options.y,104,25),pinned ? "Remove":"Add Widget",primary:!pinned){toggleWidget(galleryWidget)}
    let list=b.child(0,52,side,b.h-54)
    let shown=Widget.allCases.filter{$0.works}
    let total=shown.count*27+WidgetGroup.allCases.count*32
    maxScroll=max(0,(total+26-list.h)/27)
    var y=list.y-min(maxScroll,scroll)*27
    gpu.clipped(list) {
        for group in WidgetGroup.allCases {
            gpu.text(group.rawValue,b.x+18,y+17,11,muted,face:.bold)
            y+=32
            for entry in shown where entry.group==group {
                let row=Box(b.x+10,y,side-20,27)
                let picked=entry==galleryWidget
                if picked {gpu.rect(row,tint,6)}
                gpu.icon(entry.symbol,row.x+17,row.cy,16,picked ? 0xffffff:ink)
                gpu.text(entry.rawValue,row.x+35,row.cy,13,picked ? 0xffffff:ink)
                button(row){widgetPress(entry){choosePreview(entry)}}
                y+=27
            }
        }
    }
    let preview=WidgetSurface(galleryWidget,frame.x,frame.y,scale:layout.panel.scale,mode:.inspector)
    gpu.clipped(viewport) {
        if layout.overflowX>0 || layout.overflowY>0 {
            button(viewport) {
                let startX=pointerX+layout.panX,startY=pointerY+layout.panY
                slide={x in
                    panX=min(layout.overflowX,max(0,startX-x))
                    panY=min(layout.overflowY,max(0,startY-pointerY))
                }
            }
        }
        preview.draw()
        if layout.overflowX==0 && layout.overflowY==0 {
            button(frame){widgetPress(galleryWidget,from:frame){openWidget(galleryWidget,width-326)}}
        }
        if let chip=layout.chip {
            gpu.rect(chip,0xa0abc2,preview.size(8))
            batteryLabel(chip,100,previewLow,false,0xf5f5f7,layout.panel.scale)
        }
        if layout.overflowY>0 {
            let length=viewport.h*viewport.h/(viewport.h+layout.overflowY)
            gpu.rect(Box(viewport.right-7,viewport.y+layout.panY*(viewport.h-length)/layout.overflowY,5,length),muted,2,0.7)
        }
        if layout.overflowX>0 {
            let length=viewport.w*viewport.w/(viewport.w+layout.overflowX)
            gpu.rect(Box(viewport.x+layout.panX*(viewport.w-length)/layout.overflowX,viewport.bottom-7,length,5),muted,2,0.7)
        }
    }
}

func batteryLabel(_ b:Box,_ level:Int,_ low:Bool,_ charging:Bool,_ color:Int,_ scale:Double=1) {
    func length(_ n:Int)->Int {max(1,Int((Double(n)*scale).rounded()))}
    let text=level<0 ? "AC":"\(level)%"
    let px=length(11)
    let x=b.cx+length(4)
    gpu.text(text,x-length(5)-gpu.measure(text,px,face:.semibold),b.cy,px,color,face:.semibold)
    let cell=Box(x,b.cy-length(6),length(23),length(12))
    gpu.outline(cell,length(3),color,0.68)
    if scale>=1.5 {gpu.outline(cell.inset(1),length(3)-1,color,0.55)}
    gpu.rect(Box(cell.right+length(1),b.cy-length(2),length(1),length(4)),color,1,0.7)
    let fill=cell.inset(length(2))
    if level>0 {
        let amount=max(length(1),fill.w*level/100)
        gpu.rect(Box(fill.x,fill.y,amount,fill.h),low ? 0xf5cd54:level<15 ? 0xff453a:color,length(2))
    }
    if charging || level<0 {gpu.icon("control-power",cell.cx,cell.cy,length(14),level<0 ? color:panel)}
}
private var weatherBarText:String {liveWeather.first.map{degrees($0.temperature)+(weatherCelsius ? "C":"F")} ?? "—"}
/// As wide as what stands there, so that no gap is left beside it.
var weatherBarWidth:Int {32+gpu.measure(weatherBarText,13,face:.medium)+8}
func utilityBar(_ title:String,_ b:Box)->Bool {
    guard let widget=Widget(rawValue:title),visibleModules.contains(widget) else {return false}
    let selected=overlay=="widget" && activeWidget==widget
    if selected {gpu.rect(Box(b.x,b.cy-12,b.w,25),barInk,5,barInk==0xffffff ? 0.26:0.14)}
    if barPicture(title,b) {button(b){openWidget(widget,b.x)};return true}
    if widget == .battery {
        batteryLabel(b,powerLevel ?? -1,on("lowPower"),powerStatus=="Charging",barInk)
    } else if widget == .weather {
        let f=liveWeather.first
        let temp=weatherBarText
        gpu.icon("control-"+Forecast.icon(f?.code ?? 3),b.x+19,b.cy,16,barInk)
        gpu.text(temp,b.x+32,b.cy,13,barInk,face:.medium)
    } else {gpu.icon(widget.symbol,b.cx,b.cy,18,barInk)}
    button(b){openWidget(widget,b.x)}
    return true
}

func controlModules(_ origin:Box) {
    let widgets=Widget.allCases.filter{offered($0) && ($0.group == .core || ($0.group == .optional && visibleModules.contains($0)))}
    let b=Box(origin.x,origin.y,origin.w,min(height-origin.y-8,68+((widgets.count+1)/2)*52))
    shadow(b,16);gpu.frost(b,16);gpu.paint(b,colors.center,16);rim(b,16);button(b){}
    gpu.text("Control Center",b.x+15,b.y+21,14,ink,true)
    action(b.child(b.w-84,8,72,28),"Back"){showModules=false}
    for (i,w) in widgets.enumerated() {
        let r=b.child(10+(i%2)*(b.w-12)/2,50+(i/2)*52,(b.w-28)/2,46)
        if r.bottom>b.bottom {break}
        gpu.paint(r,colors.module,10)
        gpu.icon(w.symbol,r.x+18,r.cy,19,ink)
        gpu.text(gpu.fitted(w.rawValue,r.w-37,12),r.x+35,r.cy,12,ink)
        button(r){openWidget(w,r.x)}
    }
}
