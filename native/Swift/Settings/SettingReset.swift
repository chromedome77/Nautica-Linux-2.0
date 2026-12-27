import PacificNativeKit

private var hoveredReset:SettingReset?

func resetSpace(_ row:Box,_ changed:Bool,inOverlay:String="",_ restore:@escaping ()->Void)->Box {
    let layout=SettingReset(row),box=layout.button
    let hover=button(box,{if changed {restore()}}) && overlay==inOverlay && !asking && !pointerDown && page=="settings" && outsideFront==nil
    let blue=dark ? 0x56a8ff:0x0867d9
    if hover {
        hoveredReset=layout
        gpu.rect(box.inset(2),blue,12,0.16)
    }
    if changed || row.intersection(gpu.clip).has(pointerX,pointerY) && overlay==inOverlay {
        gpu.icon("pk-reset",box.cx,box.cy,17,hover || changed ? blue:muted,hover || changed ? 1:0.65)
    }
    return layout.content
}

func resettable(_ draw:@escaping PrefRow,_ changed:Bool,_ restore:@escaping ()->Void)->PrefRow {
    {draw(resetSpace($0,changed,restore))}
}

// After the rows, inside Settings, so later controls can't paint over the badge.
func drawResetBadge(_ area:Box) {
    guard let layout=hoveredReset else {return}
    hoveredReset=nil
    let text="reset to defaults"
    settingsBadge(text,layout.badge(in:area,textWidth:gpu.measure(text,12,face:.medium)))
}

func settingsBadge(_ text:String,_ b:Box) {
    gpu.rect(b.offset(0,2).inset(-1),0,8,0.14)
    gpu.rect(b,dark ? 0xf5f5f7:0x25262b,7)
    gpu.text(text,b.cx,b.cy,12,dark ? 0x191a1f:0xffffff,center:true,face:.medium)
}
