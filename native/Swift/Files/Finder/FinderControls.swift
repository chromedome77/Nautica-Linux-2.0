import PacificNativeKit
import Glibc

var tabs=FolderTabs(),toolbar=FolderToolbar()
var folder:String {tabs.current.location}
var inspectorWidth=220,finderWidth=176,lastColumnWidth:Int?
var collapsed=Set<Int>(),favoriteServers=[String]()
var fileInfoKey="",inspectorOpen=Set([5]),serverText="",serverSelected=true,serverNote=""
var toolbarSlots=[Box]()
var draggedTab:Int?,tabBoxes=[Box](),toolbarDrag:String?,toolbarArea=Box(0,0,0,0)
var fileSpacing=2,fileFont=12,showPreview=false
var favorites=Favorites(),expandedFolders=Set<String>(),listDepth=[String:Int]()
var sideOffset=0,maxSideOffset=0
let sortFields=["Name","Kind","Application","Date Created","Date Modified","Date Added","Date Last Opened","Size","Tags"]
var lastOpened=[String:Int]()
func newTab(_ dir:String) {tabs.create(dir);openPage(finderID)}
func closeTab() {
    if tabs.tabs.count==1 {closePage(finderID)}
    else {tabs.close(tabs.index);openPage(finderID)}
}
func folderStep(_ dir:Int) {tabs.step(dir);openPage(finderID)}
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
    showPrompt("Go to Folder","Nautica OS Native","Go",folder){raw in
        if let dir=accountDestination(raw) {navigate(dir);return nil}
        let value=raw.hasPrefix("~/") ? String(raw.dropFirst(2)):raw
        let all=Array(indexByFolder.keys)+["Applications",developerFolder,utilityFolder,outsideFolder,"Computer","Recents","Wallpapers","home"]+otherFolders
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
        button(row){tabs.select(i);draggedTab=i;openPage(finderID)}
        dropPlace(row,item.location,0,tab:i)
        if w>50 {
            gpu.text("×",row.x+12,row.cy,14,muted)
            button(row.child(1,2,23,24)){tabs.close(i);openPage(finderID)}
        }
        gpu.rect(row.child(w-1,0,1,28),stroke)
    }
    // From the last divider on, so also what the division left over. The glyph sits 1 below its line's middle.
    let plus=b.child(w*count,0,b.w-w*count,27)
    gpu.text("+",plus.cx,plus.cy-1,19,muted,center:true)
    button(plus){newTab("home")}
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
func inspect(_ key:String) {
    guard !key.isEmpty else {complain("Select an item in Finder.");return}
    fileInfoKey=key;infoOpener=nil;choosingOpener=false;accessMenu=nil;overlay="info";dirty()
}
/// Where the disk has it. Apps, wallpapers and the places Finder makes up have no file of their own.
private func diskPlace(_ key:String,_ path:String)->String? {
    if isOther(key) {return sharedPermissions(key)==nil ? nil:"~/"+OtherPlace.inner(path)}
    return volume.permissions(path)==nil ? nil:"~/.local/share/pacific-native/"+path
}
/// The row of Sharing & Permissions whose choices are open, as the shift of its bits.
private var accessMenu:UInt32?
private func accessRows(_ key:String,_ path:String,_ directory:Bool,_ b:Box) {
    let other=isOther(key)
    func note(_ text:String,_ y:Int) {gpu.text(gpu.fitted(text,b.w-36,11),b.x+20,y,11,muted)}
    guard let access=other ? sharedPermissions(key):volume.permissions(path) else {
        note("This item has no permissions of its own on the disk.",b.y+13);return
    }
    let fixed:String? =
        !access.mine ? "Another account owns this item. Only it can change this.":
        other && otherMode != "write" ? "Finder may only read here. System Settings › Sharing has the switch.":
        !other && !path.contains("/") ? "This folder of Nautica OS stays private.":nil
    note(fixed ?? "Click an entry to change it on the disk.",b.y+13)
    let bits=access.bits
    let rows:[(String,UInt32,[UInt32])]=[(access.mine ? user+" (Me)":"Owner",6,[6,4]),("Group",3,[6,4,0]),("Everyone",0,[6,4,0])]
    func line(_ n:Int)->Box {Box(b.x+18,b.y+27+24*n,b.w-36,24)}
    gpu.rect(line(0),tile,4)
    gpu.text("Name",line(0).x+10,line(0).cy,12,muted,true)
    gpu.text("Privilege",line(0).x+165,line(0).cy,12,muted,true)
    for (n,row) in rows.enumerated() {
        let r=line(n+1)
        if n==1 {gpu.rect(r,tile,4)}
        if fixed==nil {
            if button(r,{accessMenu=row.1;dirty()}) {gpu.rect(r,ink,4,0.05)}
            symbol("fine-arrow",r.right-12,r.cy,10,ink)
        }
        gpu.text(gpu.fitted(row.0,138,12),r.x+10,r.cy,12,ink)
        gpu.text(NativeVolume.privilege(bits>>row.1),r.x+165,r.cy,12,ink)
    }
    let reach=other ? sharedReach(key):volume.reach(path)
    let shut=(bits & 0o070 != 0 && reach & 0o10==0,bits & 7 != 0 && reach & 1==0)
    if shut.0 || shut.1 {
        note(shut.0 && shut.1 ? "A closed folder above still keeps other accounts out.":"A closed folder above still keeps "+(shut.0 ? "the group":"everyone else")+" out.",b.y+136)
    }
    guard fixed==nil,let who=accessMenu,let n=rows.firstIndex(where:{$0.1==who}) else {return}
    button(full){accessMenu=nil;dirty()}
    let levels=rows[n].2,r=line(n+1),box=DesktopLayout.constrained(Box(r.x+150,r.y-2,r.w-150,levels.count*24+8),to:desktopWork)
    shadow(box,6);card(box,6,colors.pane.rgb,stroke)
    for (i,level) in levels.enumerated() {
        let choice=Box(box.x+4,box.y+4+24*i,box.w-8,24)
        let over=button(choice) {
            accessMenu=nil;dirty()
            let next=NativeVolume.permitted(bits,who,level,folder:directory)
            if next==bits {return}
            if other {permitShared(key,next)}
            else if let problem=volume.permit(path,next) {complain(problem)}
        }
        if over {gpu.rect(choice,tint,4)}
        if (bits>>who) & 6==level {symbol("check",choice.x+10,choice.cy,11,over ? 0xffffff:ink)}
        gpu.text(NativeVolume.privilege(level),choice.x+22,choice.cy,12,over ? 0xffffff:ink)
    }
}
func fileInfo() {
    let key=fileInfoKey
    let name=itemTitle(key)
    let info=itemInfo[key]
    let work=desktopWork
    let hasOpeners=(key.hasPrefix("local:") || isOtherFile(key)) && !key.hasPrefix("local:Trash/") && !isExtension(key)
    let h=hasOpeners ? 494:468
    let position=SheetPosition.named("info")
    let b=position.frame(DesktopLayout.constrained(Box((width-340)/2,(height-h)/2,340,h),to:work))

    if compactFrames {floatingPanel(b,position,name+" Info")} else {
        shadow(b,15);card(b,15,colors.pane.rgb,stroke);button(b){};position.handle(b,35)
        for i in 0...2 {gpu.light(i,"on",b.x+18+i*26,b.y+18,16)}
        button(b.child(6,6,24,24),dismissOverlay)
        fileIcon(key,b.x+103,b.y+17,17)
        gpu.text(gpu.fitted(name+" Info",164,14,face:.semibold),b.x+117,b.y+18,14,ink,true)
        gpu.rect(b.child(0,35,b.w,1),stroke)
    }
    let directory=isFolderItem(key)
    let path=key.hasPrefix("group:") || key.hasPrefix("local:") || isOtherFile(key) ? String(key.dropFirst(6)):key
    let count=sharedItemCount(key) ?? indexByFolder[path]?.count
    let size=directory ? count.map{$0==1 ? "1 item":"\($0) items"}:info?.size
    let kind=fileKind((key,directory ? "folder":"file"))
    fileIcon(key,b.x+37,b.y+70,44)
    gpu.text(gpu.fittedMiddle(name,b.w-86,15,face:.semibold),b.x+70,b.y+59,15,ink,true)
    let summary=kind+(size.map{"  ·  "+$0} ?? "")
    gpu.text(gpu.fitted(summary,b.w-86,12),b.x+70,b.y+81,12,muted)
    let tags=b.child(14,105,b.w-28,28)
    card(tags,6,panel,stroke)
    let editable=canTag(key)
    gpu.text(gpu.fitted(itemTags[key]?.names.joined(separator:", ") ?? (editable ? "Add Tags…":"No Tags"),tags.w-20,12),tags.x+10,tags.cy,12,muted)
    if editable {button(tags){selectedItem=key;popup("tags",tags.x,tags.bottom)}}
    var y=b.y+145
    let titles=["General","More Info","Name & Extension","Comments","Preview","Sharing & Permissions","Open with"]
    for i in (hasOpeners ? [0,1,2,3,6,4,5]:[0,1,2,3,4,5]) {
        let title=titles[i]
        let row=Box(b.x+8,y,b.w-16,27)
        let open=inspectorOpen.contains(i)
        gpu.rect(Box(row.x+4,y,row.w-8,1),stroke)
        symbol(open ? "down":"forward",row.x+12,row.cy,13)
        gpu.text(title,row.x+26,row.cy,13,ink,true)
        button(row){inspectorOpen=open ? []:[i];accessMenu=nil;choosingOpener=false}
        y+=row.h
        if !open {continue}
        func detail(_ line:Int,_ label:String,_ text:String) {
            let cy=y+16+line*24
            gpu.text(label,b.x+26,cy,12,muted)
            gpu.text(gpu.fittedMiddle(text,b.w-126,12),b.x+106,cy,12,ink)
        }
        switch i {
        case 0 where packageMember(key):
            detail(0,"Kind",directory ? "Folder":"Package file")
            detail(1,"Size",size ?? "—")
            detail(2,"Where",NativeVolume.parent(String(key.dropFirst(7))))
            detail(3,"Access","Read only")
        case 0 where key.hasPrefix("app:") && bundleStamp(String(key.dropFirst(4))) != nil:
            detail(0,"Kind","Application")
            detail(1,"Name",name)
            detail(2,"Where",applicationFolder(String(key.dropFirst(4))))
            detail(3,"Access","Managed by App Permissions")
        case 0 where key=="app:uifix":
            detail(0,"Kind","Built-in application")
            detail(1,"Version",uiFix.version)
            detail(2,"Developer",uiFix.developer)
            detail(3,"Where",developerFolder)
        case 0:
            detail(0,"Kind",kind)
            detail(1,directory ? "Contents":"Size",size ?? "Unavailable")
            detail(2,"Where",diskPlace(key,path).map(NativeVolume.parent) ?? "Part of Nautica OS, not a file")
            detail(3,"Modified",info?.date ?? "Unavailable")
        case 1:
            detail(0,"Name",name)
            detail(1,"Path",diskPlace(key,path) ?? "None")
            if let info,!directory {detail(2,"Bytes",String(info.bytes))}
            if !directory,let access=isOther(key) ? sharedPermissions(key):volume.permissions(path) {
                detail(3,"Program",access.bits & 0o111==0 ? "May not run":"May run")
            }
        case 2:
            detail(0,"Name",name)
            if !directory {detail(1,"Extension",ending(key).isEmpty ? "None":ending(key))}
            if key.hasPrefix("local:") || key.hasPrefix("group:") {
                action(Box(b.x+26,y+63,120,28),"Rename…"){overlay="";fileAction("Rename",key)}
            }
        case 3:
            gpu.text(gpu.fitted(comments[key] ?? "No comments",b.w-52,12),b.x+26,y+20,12,muted)
            action(Box(b.x+26,y+46,128,26),"Edit Comment…"){showPrompt("Comments",name,"Save",comments[key] ?? ""){value in
                // Preferences keep no more than this.
                guard value.count<=215 else {return "Use up to 215 characters."}
                comments[key]=value.isEmpty ? nil:value;return nil
            }}
            gpu.text("Comments and tags are kept by Finder, not in the file.",b.x+26,y+94,11,muted)
        case 6:openerPanel(key,Box(b.x+22,y+9,b.w-44,118))
        case 4:
            fileIcon(key,b.cx,y+63,96)
            if canPreview(key){button(Box(b.x,y,b.w,128)){overlay="";quickLook(key)}}
        default:
            accessRows(key,path,directory,Box(b.x,y,b.w,150))
        }
        y+=i==5 ? 150:134
    }
    if choosingOpener {openerList(key)}
}
var comments=[String:String]()
func fileIcon(_ key:String,_ x:Int,_ y:Int,_ size:Int) {
    if let index=imageID(key) {gpu.thumbnail(index,Box(x-size/2,y-size*5/16,size,size*5/8),4)}
    else {itemIcon(key,key.hasPrefix("app:") ? app(String(key.dropFirst(4))).icon:key==OtherPlace.name ? "about":key.hasPrefix("member:") || canPreview(key) || isOtherFile(key) || isForeign(key) ? "file":"folder",x,y,size)}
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
    let position=SheetPosition.named("server")
    let layout=ServerLayout(in:full,feedback:!serverNote.isEmpty,position:{position.frame($0)})
    let b=layout.bounds
    if compactFrames {floatingPanel(b,position,"Connect to Server")} else {
        shadow(b,11);card(b,11,panel,stroke);button(b){}
        position.handle(b,27)
        for i in 0...2 {gpu.light(i,i==2 ? (dark ? "dark":"light"):"on",b.x+13+i*19,b.y+14,12)}
        button(b.child(3,4,20,20)){overlay=""}
        gpu.text("Connect to Server",b.cx,b.y+13,13,ink,true,center:true)
        gpu.rect(b.child(0,27,b.w,1),stroke)
    }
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

private var infoOpener:String?,choosingOpener=false,openerAnchor=Box(0,0,0,0)
private func openerPanel(_ key:String,_ b:Box) {
    let apps=fileChoices(key),ext=ending(key)
    let selected=apps.first{$0.id==infoOpener} ?? apps.first
    let r=b.child(0,0,b.w,28)
    openerAnchor=r
    card(r,6,panel,stroke)
    gpu.text(gpu.fitted(selected?.name ?? (applicationBusy ? "Looking for apps…":"No compatible app"),r.w-42,13),r.x+10,r.cy,13,ink)
    symbol("fine-arrow",r.right-14,r.cy,12,ink)
    if apps.count>1 {button(r){choosingOpener=true;dirty()}}
    gpu.text("Use this application to open all documents",b.x,b.y+47,12,muted)
    gpu.text("like this one.",b.x,b.y+63,12,muted)
    let canChange=apps.count>1 && selected != nil && DefaultApp.fileExtension(ext) != nil && !applicationBusy
    smallButton(b.child(0,80,115,28),"Change All…",enabled:canChange,primary:canChange) {
        guard let selected else {return}
        confirmDefaultViewer(key,selected)
    }
}
private func openerList(_ key:String) {
    let choices=fileChoices(key),r=openerAnchor
    let box=DesktopLayout.constrained(Box(r.x,r.y,r.w,8+24*choices.count),to:desktopWork)
    button(full){choosingOpener=false;dirty()}
    shadow(box,7);card(box,7,colors.pane.rgb,stroke)
    for (i,app) in choices.enumerated() {
        let row=box.child(4,4+i*24,box.w-8,24)
        let over=button(row){infoOpener=app.id;chooseDocumentViewer(key,app.id);choosingOpener=false;dirty()}
        if over {gpu.rect(row,tint,4)}
        let color=over ? 0xffffff:ink
        if infoOpener.map({app.id==$0}) ?? app.usual {symbol("check",row.x+10,row.cy,11,color)}
        gpu.text(gpu.fitted(app.name+(app.usual ? " (default)":""),row.w-28,12),row.x+22,row.cy,12,color)
    }
}
