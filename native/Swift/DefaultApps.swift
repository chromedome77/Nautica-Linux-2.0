import PacificNativeKit

private var catalogue=[String:DefaultApp](),menu=[MenuItem]()
private var visible=false,failed=false

func defaultAppTick() {
    guard page=="settings" && pane=="defaults" else {visible=false;return}
    guard !visible,!applicationBusy else {return}
    visible=true
    loadDefaults()
}
private func loadDefaults() {
    failed=false
    applicationRequest("defaults")
}
func defaultAppFailure() {failed=true;catalogue=[:]}
func receiveDefaultApps(_ rows:[[String]]) {
    let next=DefaultApp.catalogue(rows)
    guard next.count==9,let result=rows.first else {defaultAppFailure();return}
    catalogue=next
    failed=false
    guard result.count==3,let group=next[result[1]] else {return}
    if result[2]=="reset" {useBuiltIn(group.key,"editor");return}
    guard group.current==result[2],
          let choice=group.choices.first(where:{$0.id==group.current}) else {return}
    if group.key=="folders" {prefs["folderManager"]=choice.id}
    else if !DefaultApp.endings(group.key).isEmpty {
        outsideEndings=outsideEndings.subtracting(DefaultApp.endings(group.key)).union(choice.endings)
    }
    nativePrefs.changed()
}

private func useBuiltIn(_ group:String,_ id:String) {
    if group=="folders" {prefs["folderManager"]=nil}
    else {
        outsideEndings.subtract(DefaultApp.endings(group))
        if group=="text" {prefs["quickText"]=id=="quick" ? "1":"0"}
    }
    nativePrefs.changed()
}
private func picker(_ key:String,_ title:String)->PrefRow {
    let group=catalogue[key]
    let selected=group?.selection(outside:outsideEndings,quick:on("quickText"),manager:prefs["folderManager"]) ?? ""
    let local:[(String,String)]
    switch key {
    case "folders":local=[("finder","Finder")]
    case "text":local=[("editor","TextEdit"),("quick","Quick Look")]
    case "images":local=[("quick","Quick Look")]
    default:local=[]
    }
    let choices=local+(group?.choices.map{($0.id,$0.name)} ?? [])
    let label=choices.first{$0.0==selected}?.1 ?? (selected=="mixed" ? "Varies by type":selected.isEmpty ? "No compatible app":"App unavailable")
    let changed=group?.changed==true || !outsideEndings.isDisjoint(with:DefaultApp.endings(key)) ||
        (key=="folders" && prefs["folderManager"] != nil) || (key=="text" && on("quickText"))
    return {row in
        let r=resetSpace(row,changed && !applicationBusy){
            if group?.changed==true {applicationRequest("default",key+"\treset")}
            else {useBuiltIn(key,"editor")}
        }
        let w=min(254,r.w-174)
        let b=Box(r.right-w-13,r.cy-13,w,26)
        gpu.text(title,r.x+14,r.cy,13,ink)
        guard group != nil,!choices.isEmpty else {
            trailing(group==nil ? (failed ? "Unavailable":"Looking for apps…"):label,b.right,b.cy,w,13)
            return
        }
        card(b,6,colors.key.rgb,colors.keyline.rgb)
        if !applicationBusy && button(r,{
            menu=choices.map {id,name in
                MenuItem(name,checked:id==selected){
                    if id.hasSuffix(".desktop") {applicationRequest("default",key+"\t"+id)}
                    else {useBuiltIn(key,id)}
                }
            }
            if !local.isEmpty && choices.count>local.count {menu.insert(.divider,at:local.count)}
            popup("defaultChoice",b.x,b.bottom+2)
        }) {gpu.rect(b,ink,6,0.05)}
        gpu.text(gpu.fitted(label,w-43,13),b.x+10,b.cy,13,applicationBusy ? muted:ink)
        let badge=b.child(w-23,4,18,18)
        gpu.rect(badge,applicationBusy ? muted:0x007aff,5)
        symbol("down",badge.cx,badge.cy,12,0xffffff)
    }
}
func defaultAppMenu() {drawMenu("defaultChoice",menu,minimum:230)}
func defaultAppSections()->[PrefSection] {
    var sections:[PrefSection]=[
        ("Links and Folders",[picker("browser","Web browser"),picker("mail","Email"),picker("folders","File manager")]),
        ("Files",[picker("text","Text documents"),picker("pdf","PDF documents"),picker("images","Images"),
                  picker("music","Music"),picker("video","Video"),picker("archives","Archives")])]
    if failed {
        sections.append(("",[{r in
            gpu.text("Couldn’t load installed apps",r.x+14,r.cy,13,ink)
            smallButton(r.child(r.w-85,9,72,26),"Retry",enabled:!applicationBusy,primary:true,loadDefaults)
        }]))
    } else if !outsideChoices.isEmpty {
        sections.append(("",[prefAction("Use built-in viewers for "+outsideChoices,"Reset",enabled:!applicationBusy,forgetOutside)]))
    }
    return sections
}
