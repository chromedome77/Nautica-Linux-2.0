import PacificNativeKit

private var catalogue=[String:DefaultApp](),menu=[MenuItem]()
private var visible=false,failed=false
private var associations=[String:String](),extensionRows=[PrefRow]()
private var anchor=Box(0,0,0,0),reveal=""

func hasAssociation(_ ext:String)->Bool {associations[ext] != nil}
func receiveAssociations(_ rows:[[String]]) {
    associations=[:]
    extensionRows=[]
    for row in rows where row.count==4 && row[0]=="association" {
        let ext=row[1]
        associations[ext]=row[2]
        extensionRows.append {rowBox in
            let r=resetSpace(rowBox,!applicationBusy){applicationRequest("default","."+ext+"\treset")}
            appPopup(r,"."+ext,row[3]) {choose(ext,$0)}
        }
    }
}
private func choose(_ ext:String,_ box:Box) {
    anchor=box
    applicationRequest("default","."+ext+"\tchoose")
}
func receiveCandidates(_ rows:[[String]]) {
    guard page=="settings",pane=="defaults",!asking,overlay.isEmpty,
          let result=rows.first,result.count==2,let ext=DefaultApp.fileExtension(result[1]) else {return}
    menu=rows.compactMap {row in
        guard row.count==4,row[0]=="candidate",row[1]==ext else {return nil}
        return MenuItem(row[3],checked:row[2]==associations[ext]){
            applicationRequest("default","."+ext+"\t"+row[2])
        }
    }
    guard !menu.isEmpty else {complain("No compatible app is available for ."+ext+" files.");return}
    menu.insert(contentsOf:[MenuItem("Open ."+ext+" with",enabled:false),.divider],at:0)
    popup("defaultChoice",anchor.x,anchor.bottom+2)
}
func defaultAppTools(_ b:Box,_ bottom:Int,_ pitch:Int,_ height:Int) {
    if !reveal.isEmpty {
        if let index=associations.keys.sorted().firstIndex(of:reveal) {
            let y=bottom-(associations.count-index)*pitch
            scroll=max(0,(y-height/2)/24)
        }
        reveal=""
    }
    let ready = !applicationBusy && !failed && !catalogue.isEmpty
    let add=b.child(b.w-149,3,149,28)
    gpu.text(gpu.fitted("File extensions take priority.",b.w-276,13),b.x+4,add.cy,13,muted)
    smallButton(b.child(b.w-254,3,96,28),"Reset All…",enabled:ready){
        ask("Reset all default apps?","Restore the default apps for files, folders and links and remove all custom file associations.",over:"settings",["Reset All","Cancel"],destroys:true){answer,_ in
            if answer==0 {applicationRequest("default","all\treset")}
        }
    }
    smallButton(add,"Add Association…",enabled:ready,primary:true){
        showPrompt("Add File Association","Enter a file extension, such as .csv or .log.","Choose App","",over:"settings",label:"Extension"){value in
            guard let ext=DefaultApp.fileExtension(value) else {return "Enter one extension of up to 32 characters."}
            choose(ext,add)
            return nil
        }
    }
}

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
    if result.count==3,result[1].hasPrefix("."),result[2] != "reset" {
        let ext=String(result[1].dropFirst())
        if !hasAssociation(ext) {reveal=ext}
    }
    receiveAssociations(rows)
    guard result.count==3 else {return}
    if result[1]=="all" && result[2]=="reset" {
        prefs["folderManager"]=nil
        prefs["quickText"]="0"
        documentOpeners=[:]
        outsideEndings=DefaultApp.endings("browser")
        nativePrefs.changed()
        return
    }
    guard let group=next[result[1]] else {return}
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
    case "pdf":local=[("quick","Document Viewer")]
    case "images":local=[("quick","Preview")]
    case "music","video":local=[("player","Player (Native)")]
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
        appPopup(r,title,group==nil ? (failed ? "Unavailable":"Looking for apps…"):label,enabled:group != nil && !choices.isEmpty) {b in
            menu=choices.map {id,name in
                MenuItem(name,checked:id==selected){
                    if id.hasSuffix(".desktop") {applicationRequest("default",key+"\t"+id)}
                    else {useBuiltIn(key,id)}
                }
            }
            if !local.isEmpty && choices.count>local.count {menu.insert(.divider,at:local.count)}
            popup("defaultChoice",b.x,b.bottom+2)
        }
    }
}
private func appPopup(_ r:Box,_ title:String,_ label:String,enabled:Bool=true,_ open:@escaping (Box)->Void) {
    let w=min(254,r.w-174)
    let b=Box(r.right-w-13,r.cy-13,w,26)
    gpu.text(gpu.fitted(title,b.x-r.x-22,13),r.x+14,r.cy,13,ink)
    guard enabled else {trailing(label,b.right,b.cy,w);return}
    card(b,6,colors.key.rgb,colors.keyline.rgb)
    if !applicationBusy && button(r,{open(b)}) {gpu.rect(b,ink,6,0.05)}
    gpu.text(gpu.fitted(label,w-43,13),b.x+10,b.cy,13,applicationBusy ? muted:ink)
    let badge=b.child(w-23,4,18,18)
    gpu.rect(badge,applicationBusy ? muted:0x007aff,5)
    symbol("down",badge.cx,badge.cy,12,0xffffff)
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
            smallButton(r.child(r.w-85,4,72,26),"Retry",enabled:!applicationBusy,primary:true,loadDefaults)
        }]))
    } else if !extensionRows.isEmpty {
        sections.append(("File Extensions",extensionRows))
    }
    return sections
}
