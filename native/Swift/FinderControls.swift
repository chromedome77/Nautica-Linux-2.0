import PacificNativeKit
import Glibc

var tabs=FolderTabs(),toolbar=FolderToolbar(),stackStyle=StackStyle.grid
var folder:String {tabs.current.location}
var inspectorWidth=220,finderWidth=176
var collapsed=Set<Int>(),favoriteServers=[String]()
var fileInfoKey="",inspectorOpen=Set([5]),serverText="",serverSelected=true,serverNote=""
var toolbarSlots=[Box]()
var draggedTab:Int?,tabBoxes=[Box](),toolbarDrag:String?,toolbarArea=Box(0,0,0,0)
var fileSpacing=2,fileFont=12,showPreview=false
var favoriteFolders=[String](),savedSearches=[String](),expandedFolders=Set<String>(),listDepth=[String:Int]()
var sideOffset=0,maxSideOffset=0
let sortFields=["Name","Kind","Application","Date Created","Date Modified","Date Added","Date Last Opened","Size","Tags"]
var lastOpened=[String:Int]()
func newTab(_ dir:String) {tabs.create(dir);openPage("files")}
func closeTab() {
    if tabs.tabs.count==1 {closePage("files")}
    else {tabs.close(tabs.index);openPage("files")}
}
func folderStep(_ dir:Int) {tabs.step(dir);openPage("files")}
func ancestors()->[String] {
    var list=OtherPlace.has(folder) ? []:["home"]
    if folder != "home" {
        var path=""
        for part in folder.split(separator:"/") {
            path+=(path.isEmpty ? "":"/")+part
            list.append(path)
        }
    }
    return list
}
func folderPrompt() {
    showPrompt("Go to Folder","Pacific-Native","Go",folder){raw in
        let value=raw.hasPrefix("~/") ? String(raw.dropFirst(2)):raw
        let all=Array(indexByFolder.keys)+["Applications",utilityFolder,outsideFolder,"Computer","Recents","Wallpapers","home"]+otherFolders
        let found=all.filter{$0.lowercased().hasPrefix(value.lowercased())}
        guard let dir=found.first(where:{$0.lowercased()==value.lowercased()}) ?? (found.count==1 ? found[0]:nil) else {return "Enter a folder name or a unique prefix."}
        navigate(dir);return nil
    }
}
func tabBar(_ b:Box) {
    let count=tabs.tabs.count
    tabBoxes=[]
    let w=(b.w-32)/count
    for (i,item) in tabs.tabs.enumerated() {
        let row=b.child(i*w,0,w,28)
        tabBoxes.append(row)
        if i != tabs.index {gpu.paint(row,colors.window)}
        let name=item.location=="home" ? user:NativeVolume.name(item.location)
        gpu.text(gpu.fitted(name,w-34,12),row.cx,row.cy,12,ink,center:true)
        button(row){tabs.select(i);draggedTab=i;openPage("files")}
        dropPlace(row,item.location,0,tab:i)
        if w>50 {
            gpu.text("×",row.x+12,row.cy,14,muted)
            button(row.child(1,2,23,24)){tabs.close(i);openPage("files")}
        }
        gpu.rect(row.child(w-1,0,1,28),stroke)
    }
    gpu.text("+",b.right-16,b.cy,19,muted)
    button(b.child(b.w-31,0,31,28)){newTab("home")}
    gpu.rect(b.child(0,27,b.w,1),stroke)
}
func finishFinderDrag(_ x:Int,_ y:Int) {
    if let index=draggedTab,let to=tabBoxes.firstIndex(where:{$0.has(x,y)}) {tabs.move(index,to);dirty()}
    if let item=toolbarDrag {
        if toolbarArea.has(x,y) {
            if item=="Default" {toolbar=FolderToolbar()}
            else {toolbar.place(item,at:toolbarSlots.firstIndex{$0.has(x,y)} ?? toolbar.items.count)}
        } else if overlay=="toolbar" && !toolbarArea.has(pointerX,pointerY) && toolbarFromRow {
            toolbar.place(item,at:nil)
        }
        dirty()
    }
    draggedTab=nil;toolbarDrag=nil;toolbarFromRow=false
}
func pathBar(_ b:Box) {
    let y=b.cy
    let items=ancestors()
    var x=b.x+110
    if OtherPlace.has(folder) {x=b.x+22}
    else {
        symbol("disk",b.x+22,y,14)
        gpu.text("Pacific HD  ›",b.x+33,y,11,muted)
        button(b.child(8,0,90,b.h)){navigate("Computer")}
    }
    for (i,path) in items.enumerated() {
        let name=path=="home" ? user:NativeVolume.name(path)
        let text=gpu.fitted(name,max(28,min(140,(b.w-118)/items.count-31)),11)
        if x+32>=b.right {break}
        let w=gpu.measure(text,11)
        if path==OtherPlace.name {symbol("computer",x,y,14)} else {itemIcon(folderKey(path),"folder",x,y,16)}
        gpu.text(text,x+12,y,11,muted)
        button(Box(x-9,b.y,w+26,b.h)){navigate(path)}
        dropPlace(Box(x-9,b.y+3,w+26,b.h-6),path)
        if i+1<items.count {gpu.text("›",x+17+w,y,13,muted)}
        x+=w+38
    }
}
func finderSide(_ r:Box,_ active:String) {
    let links=[("AirDrop","airdrop"),("Recents","recent"),("Applications","apps"),("Desktop","desktop"),("Documents","documents"),("Screenshots","folder"),("Downloads","downloads"),("Pictures","pictures"),("Music","music"),("Videos","videos")]+favoriteFolders.map{($0,"folder")}+savedSearches.map{("Search "+$0,"search")}
    let locations=[("Shared","shared"),(user,"home"),("Computer","computer")]+(otherShown ? [(OtherPlace.name,"computer")]:[])+[("Network","network"),("Trash","trash")]
    let groups=[links,locations,tagColors.map{($0.0,"")}]
    let rows=groups.indices.reduce(0){$0+(collapsed.contains($1) ? 0:groups[$1].count)}
    maxSideOffset=max(0,52+groups.count*30+rows*28+8-r.h)
    sideOffset=min(sideOffset,maxSideOffset)
    var y=r.y+52-sideOffset
    for (i,rows) in groups.enumerated() {
        let header=Box(r.x+10,y,finderWidth-20,30)
        button(header){if !collapsed.insert(i).inserted {collapsed.remove(i)}}
        gpu.text(["Favorites","Locations","Tags"][i],r.x+14,y+18,11,colors.f_head.rgb,face:.bold)
        if i<2 || collapsed.contains(i) {gpu.text(collapsed.contains(i) ? "›":i==0 ? "+":"…",r.x+finderWidth-27,y+18,13,colors.f_head.rgb,true)}
        if i==0 {
            button(header.child(header.w-25,2,25,26)){
                if folder.hasPrefix("Search ") {savedSearches.removeAll{"Search "+$0==folder};navigate("home")}
                else if let pos=favoriteFolders.firstIndex(of:folder) {favoriteFolders.remove(at:pos)}
                else if folder.contains("/") && indexByFolder[folder] != nil {favoriteFolders.append(folder)}
                else {complain("Open a Native subfolder to add it to Favorites.")}
            }
        }
        y+=30
        if collapsed.contains(i) {continue}
        for (j,entry) in rows.enumerated() {
            let row=Box(r.x,y,finderWidth-1,28),cy=row.cy
            y+=28
            if cy>r.bottom-3 {break}
            let target=i==2 ? "Tag "+entry.0:entry.0==user ? "home":entry.0
            if folder==target {gpu.paint(row.child(10,0,row.w-20,28),colors.f_on,5)}
            button(row){
                if target=="AirDrop" {openWidget(.airdrop,r.x+40)}
                else if target=="Network" || target=="Shared" {serverDialog()}
                else {navigate(target)}
            }
            if i<2 {dropPlace(row.child(10,0,row.w-20,28),target)}
            if i==2 {gpu.rect(Box(r.x+20,cy-6,12,12),tagColors[j].1,6)}
            else if let name=itemTags[folderKey(target)]?.tint,!on("noTagTint"),let color=tagColors.first(where:{$0.0==name}) {symbol(entry.1,r.x+26,cy,18,color.1)}
            else {symbol(entry.1,r.x+26,cy,18,i==0 || j==0 ? (dark && tint==0x0a7aff ? 0x0091ff:tint):muted)}
            gpu.text(gpu.fitted(NativeVolume.name(entry.0),finderWidth-49,13),r.x+42,cy,13,colors.f_ink.rgb)
        }
    }
}
func inspect(_ key:String) {
    guard !key.isEmpty else {complain("Select an item in Finder.");return}
    fileInfoKey=key;overlay="info";dirty()
}
func fileInfo() {
    let key=fileInfoKey
    let name=itemTitle(key)
    let info=itemInfo[key]
    let b=Box((width-304)/2,(height-475)/2,304,475)
    shadow(b,15);card(b,15,colors.pane.rgb,stroke);button(b){}
    for i in 0...2 {gpu.light(i,"on",b.x+18+i*26,b.y+18,16)}
    button(b.child(6,6,24,24)){overlay=""}
    fileIcon(key,b.x+103,b.y+17,17)
    gpu.text(gpu.fitted(name+" Info",164,14,face:.semibold),b.x+117,b.y+18,14,ink,true)
    gpu.rect(b.child(0,35,b.w,1),stroke)
    fileIcon(key,b.x+30,b.y+67,36)
    gpu.text(gpu.fitted(name,155,14,face:.semibold),b.x+56,b.y+56,14,ink,true)
    let size=info?.size ?? "—"
    gpu.text(size,b.right-10-gpu.measure(size,14),b.y+56,14,ink)
    let modified=info.map{"Modified: "+$0.date} ?? (key.hasPrefix("snapshot:") ? "Hybrid copy":isOther(key) ? OtherPlace.name:"Pacific-Native")
    gpu.text(gpu.fitted(modified,228,12),b.x+56,b.y+77,12,muted)
    let tags=b.child(5,95,b.w-10,38)
    gpu.outline(tags,1,stroke)
    gpu.text(gpu.fitted(itemTags[key]?.names.joined(separator:", ") ?? (isOther(key) ? "No Tags":"Add Tags…"),tags.w-6,13),tags.x+2,tags.y+10,13,muted)
    if !isOther(key) {button(tags){selectedItem=key;popup("tags",b.x,b.y+118)}}
    var y=b.y+137
    for (i,title) in ["General","More Info","Name & Extension","Comments","Preview","Sharing & Permissions"].enumerated() {
        let row=Box(b.x+7,y,b.w-14,23)
        let open=inspectorOpen.contains(i)
        gpu.rect(Box(b.x,y,b.w,1),stroke)
        symbol(open ? "down":"forward",row.x+9,row.cy,13)
        gpu.text(title,row.x+19,row.cy,12,ink,true)
        button(row){inspectorOpen=open ? []:[i]}
        y+=23
        if !open {continue}
        switch i {
        case 0:gpu.text("Size    "+(info?.size ?? "Unavailable"),b.x+16,y+18,13,ink)
        case 1:gpu.text("Modified    "+(info?.date ?? "Unavailable"),b.x+16,y+18,13,ink)
        case 2:action(Box(b.x+12,y+5,280,28),key.hasPrefix("local:") || key.hasPrefix("group:") ? "Rename…":name){overlay="";fileAction("Rename…",key)}
        case 3:
            gpu.text(gpu.fitted(comments[key] ?? "No comments",271,12),b.x+16,y+20,12,muted)
            action(Box(b.x+15,y+46,120,26),"Edit Comment"){showPrompt("Comments",name,"Save",comments[key] ?? ""){value in comments[key]=value;return nil}}
        case 4:
            fileIcon(key,b.cx,y+69,115)
            if canPreview(key){button(Box(b.x,y,b.w,144)){quickLook(key)}}
        default:
            // Pictures and texts that come with Native have no permissions of their own.
            let own=key.hasPrefix("local:") || key.hasPrefix("group:") ? volume.permissions(String(key.dropFirst(6))):nil
            let bits=own?.bits ?? 0o444,mine=NativeVolume.privilege(own?.mine==false ? bits:bits>>6)
            gpu.text(["Read & Write":"You can read and write","Read only":"You can only read","Write only":"You can only write"][mine] ?? "You have no access",b.x+15,y+15,13,ink)
            for (j,item) in [("Name","Privilege"),(user+" (Me)",mine),("Group",NativeVolume.privilege(bits>>3)),("Everyone",NativeVolume.privilege(bits))].enumerated() {
                let row=Box(b.x+16,y+31+24*j,b.w-32,24)
                gpu.rect(row,j%2==0 ? tile:panel)
                gpu.text(gpu.fitted(item.0,126,12),row.x+10,row.cy,12,ink)
                gpu.text(item.1,row.x+148,row.cy,12,ink)
                gpu.rect(Box(row.x+134,row.y,1,row.h),stroke)
            }
        }
        y+=153
    }
}
var comments=[String:String]()
func fileIcon(_ key:String,_ x:Int,_ y:Int,_ size:Int) {
    if let index=imageID(key) {gpu.thumbnail(index,Box(x-size/2,y-size*5/16,size,size*5/8),4)}
    else {itemIcon(key,key.hasPrefix("app:") ? app(String(key.dropFirst(4))).icon:key==OtherPlace.name ? "about":canPreview(key) || isOtherFile(key) || isPaper(key) ? "file":"folder",x,y,size)}
}
func imageID(_ key:String)->Int? {
    guard key.hasPrefix("photo:"),let index=Int(key.dropFirst(6)),artwork.indices.contains(index) else {return nil}
    return index
}
func serverDialog() {
    serverText=favoriteServers.first ?? "smb://"
    serverNote="";serverSelected=true;overlay="server";dirty()
}
func serverKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    defer {dirty()}
    if key==0xff1b {overlay="";return}
    if key==0xff0d {connectServer();return}
    if command && key==97 {serverSelected=true;return}
    if key==0xff08 {
        if serverSelected {serverText=""} else if !serverText.isEmpty {serverText.removeLast()}
    } else if (command && key==118) || (!command && code>=32 && code<127) {
        let value=command ? pasteboard:Unicode.Scalar(Int(code)).map(String.init) ?? ""
        if value.utf8.count>179 || value.contains("@") {serverNote="Use an address without credentials.";return}
        if serverSelected {serverText=""}
        if serverText.count+value.count<180 {serverText+=value}
    } else {return}
    serverSelected=false;serverNote=""
}
func connectServer() {
    serverNote=serverAddress(serverText) ? "Remote mounts are unavailable in the isolated session.":"Enter a server address without credentials."
}
func cycleFavorite() {
    guard !favoriteServers.isEmpty else {serverNote="Add an address with + to save it here.";return}
    let current=favoriteServers.firstIndex(of:serverText) ?? -1
    serverText=favoriteServers[(current+1)%favoriteServers.count]
    serverSelected=true;serverNote=""
}
func serverPanel() {
    let layout=ServerLayout(in:full,feedback:!serverNote.isEmpty)
    let b=layout.bounds
    shadow(b,11);card(b,11,panel,stroke);button(b){}
    for i in 0...2 {gpu.light(i,i==2 ? (dark ? "dark":"light"):"on",b.x+13+i*19,b.y+14,12)}
    button(b.child(3,4,20,20)){overlay=""}
    gpu.text("Connect to Server",b.cx,b.y+13,13,ink,true,center:true)
    gpu.rect(b.child(0,27,b.w,1),stroke)
    let field=layout.field
    gpu.rect(field.inset(-3),tint,8,0.42)
    card(field,5,colors.field.rgb,tint)
    let room=field.w-35
    let length=gpu.measure(serverText,13)
    gpu.clipped(field.child(9,1,room,field.h-2)) {
        let x=field.x+9-max(0,length+1-room)
        if serverSelected {gpu.rect(Box(x,field.y+1,length,field.h-2),tint,1,0.32)}
        else {gpu.rect(Box(x+length,field.y+2,1,field.h-4),tint)}
        gpu.text(serverText,x,field.cy,13,ink,limit:length+1)
    }
    button(field){serverSelected=false}
    let picker=field.child(field.w-17,1,16,16)
    gpu.rect(picker,tint,4)
    symbol("down",picker.cx,picker.cy,13,0xffffff)
    button(picker.inset(-2)){cycleFavorite()}
    gpu.text("Favourite Servers:",b.x+19,b.y+82,11,ink)
    for i in 0..<4 {
        let row=layout.row(i)
        gpu.rect(row,i%2==0 ? colors.pane.rgb:tile)
        if i<favoriteServers.count {
            let server=favoriteServers[i]
            if serverSelected && serverText==server {gpu.rect(row,tint,2,0.16)}
            symbol("network",row.x+24,row.cy,15)
            gpu.text(gpu.fitted(server,row.w-42,12),row.x+35,row.cy,12,ink)
            button(row){serverSelected=true;serverText=server;serverNote=""}
        }
    }
    gpu.outline(layout.list,2,stroke)
    if !serverNote.isEmpty {gpu.text(serverNote,b.x+19,b.y+184,11,muted,limit:422)}
    let group=layout.actions
    card(group,6,colors.key.rgb,colors.keyline.rgb)
    let saved=favoriteServers.contains(serverText)
    for i in 0...1 {
        let r=group.child(i*25,0,25,20)
        let color=i==1 && !saved ? muted:ink
        gpu.rect(Box(r.cx-5,r.cy,10,1),color)
        if i==0 {gpu.rect(Box(r.cx,r.cy-5,1,10),ink)}
        gpu.rect(Box(r.right,r.y+4,1,12),stroke)
        button(r) {
            if i==1 {favoriteServers.removeAll{$0==serverText};serverNote=""}
            else if serverAddress(serverText) {
                favoriteServers.removeAll{$0==serverText}
                favoriteServers=Array(([serverText]+favoriteServers).prefix(4));serverSelected=true;serverNote=""
            } else {serverNote="Enter a valid address without credentials."}
        }
    }
    symbol("more-circle",group.x+62,group.cy,15,ink)
    symbol("down",group.x+76,group.cy,11,ink)
    button(group.child(50,0,34,20)){cycleFavorite()}
    card(layout.help,10,colors.key.rgb,colors.keyline.rgb)
    gpu.text("?",layout.help.cx,layout.help.cy,13,ink,true,center:true)
    button(layout.help){serverNote="Save up to four addresses. Supported formats include smb:// and sftp://."}
    let browse=layout.browse
    card(browse,6,colors.key.rgb,colors.keyline.rgb)
    gpu.text("Browse",browse.cx,browse.cy,12,ink,center:true)
    button(browse){navigate("Computer")}
    let go=layout.connect
    gpu.rect(go,tint,5);gpu.text("Connect",go.cx,go.cy,12,0xffffff,center:true,face:.medium)
    button(go){connectServer()}
}
