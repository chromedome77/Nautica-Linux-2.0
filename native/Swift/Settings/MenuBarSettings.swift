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
    let name=["Search":"Spotlight Search","Network":"Wi-Fi","Focus":"Focus (when active)"][id] ?? id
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
            let w=gpu.measure(now,13,face:.medium)+17
            if x-w>=left {x-=w;edit(name,Box(x,scene.cy-15,w,30));gpu.text(now,x+8,scene.cy,13,color,face:.medium)}
        } else {
            let pitch=BarSpacing.pitch(settings)
            guard x-pitch>=left else {break}
            x-=pitch
            let box=Box(x,scene.cy-15,pitch,30)
            edit(name,box);statusIcon(name,box,color,settings)
        }
    }
}
