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
    logoGalleryButton(r)
    if r.w>448 {smallButton(Box(r.right-265,r.cy-13,94,27),"Colors…"){scroll=barColorOffset}}
    smallButton(Box(r.right-162,r.cy-13,149,27),"Customize Items…",editBar)
}

func menuBarPreview(_ area:Box,mark:String=logo,caption:String="The bar at the top of your screen shows app menus, status icons and the clock.") {
    let b=area.child(0,0,area.w,94)
    card(b,10,tile,colors.s_line.rgb)
    let scene=b.child(9,9,b.w-18,46)
    gpu.thumbnail(max(0,gpu.wallpaperID),scene,7)
    BarStyle().paint(scene,preview:true)
    let color=barInk
    drawMark(mark,scene.x+23,scene.cy,color)
    gpu.text("Finder",scene.x+44,scene.cy,13,color,face:.bold)
    gpu.text("File     Edit",scene.x+104,scene.cy,13,color,face:.medium)
    var x=scene.right-9
    for name in statusItems().reversed() {
        if name=="Clock" && prefs["bar.icon.Clock"]==nil {
            let now=timeLabel()
            x-=gpu.measure(now,13,face:.medium)+5
            if x>=scene.x+195 {gpu.text(now,x,scene.cy,13,color,face:.medium)}
        } else {
            guard x>=scene.x+218 else {break}
            statusIcon(name,Box(x-29,scene.cy-15,29,30),color);x-=29
        }
    }
    gpu.text(caption,b.x+14,b.y+74,12,ink,limit:b.w-40)
}
