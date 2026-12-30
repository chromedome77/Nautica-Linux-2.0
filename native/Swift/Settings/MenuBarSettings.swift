import PacificNativeKit

func barSwitch(_ title:String,_ icon:String,_ enabled:Bool,default initial:Bool,_ change:@escaping ()->Void)->PrefRow {
    let toggle=prefSwitch(title,enabled,default:initial,change)
    return {row in
        gpu.icon(icon,row.x+24,row.cy,18,ink)
        button(row.child(0,0,26,row.h),change)
        toggle(row.child(26,0,row.w-26,row.h))
    }
}

func statusRow(_ id:String)->PrefRow {
    let name=["Search":"Spotlight Search","Network":"Wi-Fi","Focus":onlyWhenActive("Focus") ? "Focus (when active)":"Focus"][id] ?? id
    return barSwitch(name,"pk-"+statusSymbol(id),!hidden.contains(id),default:!nativePrefs.inheritedHidden.contains(id)){
        if hidden.contains(id) {hidden.remove(id)} else {hidden.insert(id)}
    }
}

func menuBarLogoRow(_ r:Box) {
    logoGalleryButton(r,primary:false)
    if r.w>448 {smallButton(Box(r.right-265,r.cy-13,94,27),"Colors…"){scroll=barColorOffset}}
    smallButton(Box(r.right-162,r.cy-13,149,27),"Customize Items…",editBar)
}

func menuBarPreview(_ area:Box,mark:String=logo,caption:String="Click a menu or status icon here to change its artwork.",elapsed:Double=0) {
    let b=area.child(0,0,area.w,94)
    card(b,10,tile,colors.s_line.rgb)
    let scene=b.child(9,9,b.w-18,46)
    drawBarSample(scene,settings:prefs,mark:mark,background:barBackground,items:statusItems(),editable:pane=="menubar",elapsed:elapsed)
    gpu.text(caption,b.x+14,b.y+74,12,ink,limit:b.w-40)
}

func drawBarSample(_ scene:Box,settings:[String:String],mark:String,background:Bool,items:[String],editable:Bool=false,elapsed:Double=0) {
    func edit(_ name:String,_ box:Box) {
        guard editable else {return}
        if button(box,{pickBarIcon(iconKey(name),extensionBarTitle(name) ?? name)}) && overlay.isEmpty {
            gpu.rect(box,ink,6,0.12)
        }
    }
    let style=BarStyle(preview:true,settings:settings,background:background)
    style.paint(scene)
    let color=style.foreground
    drawMark(mark,scene.x+22,scene.cy,color,elapsed:elapsed)
    var left=scene.x+41
    for (i,label) in barLabels(["Finder","File","Edit","View","Go","Window","Help"],settings).prefix(3).enumerated() {
        let w=menuWidth(label,i==0,settings)
        guard left+w<=scene.right-115 else {break}
        let b=Box(left,scene.cy-15,w,30)
        if i>0 {edit(label,b)}
        if i==0 || !drawBarIcon(settings[iconKey(label)],b,color) {
            gpu.text(label,b.cx,b.cy,13,color,center:true,face:i==0 ? .bold:.medium)
        }
        left+=w
    }
    var x=scene.right-6
    for name in items.reversed() {
        if name=="Clock" && !hasBarIcon(settings[iconKey(name)]) {
            let now=timeLabel(settings)
            let w=menuClockWidth(settings)
            if x-w>=left {x-=w;edit(name,Box(x,scene.cy-15,w,30));gpu.text(now,x+w/2,scene.cy,13,color,center:true,face:.medium)}
        } else {
            let pitch=BarSpacing.pitch(settings)
            guard x-pitch>=left else {break}
            x-=pitch
            let box=Box(x,scene.cy-15,pitch,30)
            edit(name,box);statusIcon(name,box,color,settings)
        }
    }
}

func onlyWhenActive(_ name:String,_ settings:[String:String]=prefs)->Bool {
    settings["bar.active."+name].map{$0=="1"} ?? (name=="Focus")
}
func controlIsActive(_ name:String)->Bool {
    switch name {
    case "Focus":return on("do_not_disturb")
    case "Stage Manager":return on("stage")
    case "Now Playing":return playerActive
    case "VPN":return network?.services.contains{$0.tunnel && $0.connected}==true
    default:return true
    }
}

private enum BarVisibility:String {
    case show="Show in Menu Bar",active="Show When Active",hide="Don’t Show in Menu Bar"
}
private var visibilityMenu=[MenuItem]()
func drawVisibilityMenu() {drawMenu("controlVisibility",visibilityMenu,minimum:210)}
private func visibility(_ name:String)->BarVisibility {
    if !statusOn(name) || barItemLayout.hidden.contains(name) {return .hide}
    return onlyWhenActive(name) ? .active:.show
}
private func setVisibility(_ name:String,_ choice:BarVisibility) {
    let enabled=choice != .hide
    if let widget=barWidget(name) {
        if enabled {visibleModules.insert(widget)} else {visibleModules.remove(widget)}
    } else if enabled {hidden.remove(name)} else {hidden.insert(name)}
    if enabled {
        prefs["bar.active."+name]=choice == .active ? "1":"0"
        var layout=barItemLayout
        if layout.hidden.remove(name) != nil {prefs["bar.items"]=layout.saved}
    }
}

func controlCenterSettings(_ area:Box) {
    let entries:[(String,String,String,Int)]=[
        ("Network","Wi-Fi","pk-wifi",0x087ff6),("Bluetooth","Bluetooth","pk-bluetooth",0x087ff6),
        ("VPN","VPN","control-vpn",0x128778),("Focus","Focus","pk-moon",0x7456cd),
        ("Stage Manager","Stage Manager","pk-stage-windows",0x202026),
        ("Screenshot","Screen Capture","pk-fine-camera",0x3a91cc),
        ("Display","Display","control-brightness",0x259eda),("Sound","Sound","pk-speaker-3",0xf2425b),
        ("Now Playing","Now Playing","pk-play-solid",0xff8a18)]
    let pitch=46,top=73
    settingsScroll(area,top+entries.count*pitch+66) {p in
        gpu.text("Control Center Modules",p.x+5,p.y+13,14,ink,face:.semibold)
        gpu.text("These controls stay in Control Center. Choose when their icons",p.x+5,p.y+34,12,muted,limit:p.w-9)
        gpu.text("also appear in the menu bar.",p.x+5,p.y+50,12,muted)
        let group=SettingsGroup(p,entries.count,pitch:pitch,offset:top)
        group.draw()
        for (i,entry) in entries.enumerated() {
            let (name,title,symbolName,color)=entry
            let row=group.row(i)
            guard row.bottom>area.y && row.y<area.bottom else {continue}
            let mode=visibility(name)
            if button(row,{
                let dynamic=["Focus","Stage Manager","VPN","Now Playing"].contains(name)
                let choices:[BarVisibility]=dynamic ? [.show,.active,.hide]:[.show,.hide]
                visibilityMenu=choices.map{item in MenuItem(item.rawValue,checked:mode==item){setVisibility(name,item)}}
                popup("controlVisibility",row.right-224,row.cy-17)
            }) {gpu.rect(row.inset(3),ink,7,0.055)}
            gpu.rect(Box(row.x+12,row.cy-11,22,22),color,6)
            gpu.icon(symbolName,row.x+23,row.cy,16,0xffffff)
            gpu.text(title,row.x+45,row.cy,13,ink,limit:row.w-250)
            let w=gpu.measure(mode.rawValue,13)
            gpu.text(mode.rawValue,row.right-w-40,row.cy,13,ink)
            let step=Box(row.right-31,row.cy-10,18,20)
            gpu.rect(step,ink,5,0.07)
            symbol("up",step.cx,step.cy-4,10,ink)
            symbol("down",step.cx,step.cy+4,10,ink)
        }
        let links=SettingsGroup(p,1,pitch:44,offset:group.box.bottom-p.y+14)
        links.draw()
        paneLink("menubar","Appearance and app access")(links.row(0))
    }
}
