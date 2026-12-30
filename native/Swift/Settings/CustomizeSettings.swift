import PacificNativeKit

private var catalogCache:(pages:String,tools:Set<String>,value:SettingsCatalog)?
var settingsCatalog:SettingsCatalog {
    let removed=prefs["hiddenPanes"] ?? ""
    let tools=Set(SettingsModule.all.map(\.hideKey).filter(on))
    if let cache=catalogCache,cache.pages==removed && cache.tools==tools {return cache.value}
    let value=SettingsCatalog(panes,removed:removed,tools:tools)
    catalogCache=(removed,tools,value)
    return value
}
var settingsTitle:String {
    if pane=="customize" {return "Customize Settings"}
    if pane=="systemfont" {return "System Font"}
    if pane=="docktheme" {return "Dock Theme"}
    return panes.first{$0.first==pane}?[1] ?? "Settings"
}
private func showPages(except hidden:Set<String>) {
    prefs["hiddenPanes"]=hidden.sorted().joined(separator:",")
    revealedPane=""
    refreshModuleSearch()
}
func customizeSettings(_ b:Box) {
    let catalog=settingsCatalog,pitch=39
    let height=catalog.choices.reduce(76){$0+52+$1.1.count*pitch}
    settingsScroll(b,height){p in
        smallButton(p.child(0,0,123,27),"Show All Pages",enabled:!catalog.hidden.isEmpty){showPages(except:[])}
        smallButton(p.child(p.w-82,0,82,27),"Done",primary:true){
            if paneHistory.last=="general" {stepSettings(0)} else {settingsPage("general")}
        }
        gpu.text("Choose the pages shown in Settings and Spotlight.",p.x+4,p.y+49,13,ink)
        gpu.text("Hidden pages keep their preferences and still open from direct links.",p.x+4,p.y+68,12,muted,limit:p.w-8)
        var y=80
        for (label,items) in catalog.choices where !items.isEmpty {
            gpu.text(label,p.x+4,p.y+y+20,14,ink,face:.semibold)
            let group=SettingsGroup(p,items.count,pitch:pitch,offset:y+38)
            group.draw()
            for (i,item) in items.enumerated() {
                let r=group.row(i),id=item[0]
                guard r.bottom>b.y,r.y<b.bottom else {continue}
                gpu.rect(Box(r.x+12,r.cy-11,22,22),Int(item[2],radix:16) ?? tint,6)
                gpu.icon(id=="report" ? "info-system":id=="about" ? "pk-ring-info":"pref-"+id,r.x+23,r.cy,15,0xffffff)
                option(r.child(31,0,r.w-31,r.h),item[1],!catalog.hidden.contains(id),
                       control:(ControlID(windowScope("settings"),"show."+id),item[1])){
                    showPages(except:settingsCatalog.hidden.symmetricDifference([id]))
                }
            }
            y+=52+items.count*pitch
        }
    }
}
