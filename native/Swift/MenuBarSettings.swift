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
    trailing("Change the logo in Appearance",r.right-14,r.cy,r.w-204)
}

func menuBarPreview(_ area:Box,mark:String=logo,caption:String="The bar at the top of your screen shows app menus, status icons and the clock.") {
    let b=area.child(0,0,area.w,94)
    card(b,10,tile,colors.s_line.rgb)
    let scene=b.child(9,9,b.w-18,46)
    gpu.thumbnail(max(0,gpu.wallpaperID),scene,7)
    gpu.rect(scene,dark ? 0:0xffffff,7,barBackground ? 0.74:0.52)
    drawMark(mark,scene.x+23,scene.cy,ink)
    gpu.text("Finder",scene.x+44,scene.cy,13,ink,face:.bold)
    gpu.text("File     Edit",scene.x+104,scene.cy,13,ink,face:.medium)
    let now=timeLabel()
    var x=scene.right-14-gpu.measure(now,13,face:.medium)
    gpu.text(now,x,scene.cy,13,ink,face:.medium)
    let icons=menuBarModules.map(\.symbol)+(barOrder+["Control Center"]).filter(statusVisible).map{"pk-"+statusSymbol($0)}
    for icon in icons.reversed() {
        guard x>=scene.x+207 else {break}
        gpu.icon(icon,x-20,scene.cy,17,ink)
        x-=29
    }
    gpu.text(caption,b.x+14,b.y+74,12,ink,limit:b.w-40)
}
