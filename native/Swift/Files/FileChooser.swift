import FoundationEssentials
import Glibc
import PacificNativeKit

var activeFileSheet:FinderSheet?
let panelProcess=CommandLine.arguments.dropFirst().first=="--file-panel"

private struct Choice:Codable {
    let label:String,values:[String]
    var selected:Int
}
private struct Settings:Decodable {
    let title:String,mode:FilePanel.Mode,multiple:Bool,button:String,location:String,name:String,locations:[String]
    let recent:Bool,favorites:[String]?,formats:[String],format:Int,choices:[Choice],dark:Bool,accent:String
}
private struct Response:Decodable {
    let config:Settings?,rows:[FilePanel.Item]?,destination:Bool?,note:String?,replace:String?,image:String?,text:String?
    static func read()->Self? {
        guard let data=try? Data(contentsOf:URL(fileURLWithPath:"/run/filepanel/status")) else {return nil}
        return try? JSONDecoder().decode(Self.self,from:data)
    }
}
private struct Answer:Encodable {
    var visit:String?,format:Int?,look:Int?,pick:[Int]?,name:String?,replace:Bool?,choices:[Int]?
}

final class FinderSheet {
    enum Pictures {case background,logo}
    private var pictures:Pictures?,savedMarks=[String:String]()
    private var columns=1
    private var includeBinary=false
    private var model:FilePanel
    private let title:String,actionName:String,locations:[String],places:[String],formats:[String],owner:String
    private let defaultEnding:String,accepts:(String)->Bool
    private var choices:[Choice],format=0,option=0
    private var field="",filename=NameEntry(""),search=NameEntry("")
    private var offset=0,sideOffset=0,sideLimit=0,lines=1,last="",clicked=0.0
    private var waiting=false,note="",confirm="",previous:String?
    private var looking=false,preview=[String](),image="",line=0,previewLimit=0
    private var menu:Int?,menuIndex=0
    private let done:((String,String?)->String?)?
    private let position=SheetPosition(),replacement=SheetPosition()
    private var box:FilePanelLayout {
        let parent=expanded.contains(owner) ? full:frames[owner]
        return FilePanelLayout(in:full,over:parent,save:model.mode == .save,choices:!choices.isEmpty,standalone:panelProcess,position:{position.frame($0)})
    }
    private init(_ s:Settings,ending:String="",accepts:@escaping (String)->Bool={_ in true},done:((String,String?)->String?)?=nil) {
        self.defaultEnding=ending;self.accepts=accepts
        owner=page;self.done=done;title=s.title;actionName=s.button;locations=s.locations
        formats=s.formats;format=s.format;choices=s.choices
        places=(s.favorites ?? Favorites.standard).filter{path in
            if path=="Recents" {return s.recent && s.mode != .save}
            if OtherPlace.has(path) {return s.locations.contains(OtherPlace.name)}
            let first=String(path.split(separator:"/").first ?? "")
            return NativeVolume.roots.contains(first) && first != "Trash"
        }
        model=FilePanel(s.mode,in:s.location,multiple:s.multiple,name:s.name)
        if s.mode == .save {field="name";filename=NameEntry(s.name)}
    }
    static func start() {
        guard let data=Response.read(),let config=data.config else {exit(1)}
        dark=config.dark;prefs["accent"]=config.accent
        activeFileSheet=FinderSheet(config)
        activeFileSheet?.receive(data)
    }
    static func present(in path:String="Documents",name:String?=nil,title:String?=nil,format:String,
                        ending:String="",includeBinary:Bool=false,accountSave:Bool=false,pictures:Pictures?=nil,accepts:@escaping (String)->Bool,done:@escaping (String,String?)->String?) {
        overlay="";pointerDown=false;hits.removeAll(keepingCapacity:true)
        let shared=pictures != .logo && otherShown && (name==nil || (accountSave && otherMode=="write"))
        let start=OtherPlace.has(path) && !shared ? "Documents":path
        var sidebar=favorites.items
        if pictures != nil {
            sidebar=["Screenshots","Pictures"]+sidebar.filter{!["Recents","Screenshots","Pictures"].contains($0)}
        }
        if shared,let projects=projectsFolder,!sidebar.contains(projects) {sidebar.append(projects)}
        let config=Settings(title:title ?? (name==nil ? "Open":"Save As"),mode:name==nil ? .open:.save,multiple:false,
                            button:name==nil ? "Open":"Save",location:pictures == nil ? start:"Gallery",name:name ?? "",locations:["Pacific"]+(shared ? [OtherPlace.name]:[]),
                            recent:!on("hideRecents"),favorites:sidebar,formats:[format],format:0,
                            choices:[],dark:dark,accent:"")
        activeFileSheet=FinderSheet(config,ending:ending,accepts:accepts,done:done)
        activeFileSheet?.includeBinary=includeBinary
        activeFileSheet?.pictures=pictures
        activeFileSheet?.load()
        if name != nil {activeFileSheet?.field="name"}
    }
    static func chooseFolder(title:String,shared:Bool,done:@escaping (String)->String?) {
        let locations=["Pacific"]+(shared && otherShown && otherMode=="write" ? [OtherPlace.name]:[])
        let start=isFinder(page) && writableFolder(folder) && !NativeVolume.inOpt(folder) ? folder:"Desktop"
        let config=Settings(title:title,mode:.folder,multiple:false,button:"Copy Here",location:start,name:"",
                            locations:locations,recent:false,favorites:favorites.items,formats:[],format:0,choices:[],dark:dark,accent:"")
        hits.removeAll(keepingCapacity:true)
        activeFileSheet=FinderSheet(config,done:{path,_ in done(path)})
        activeFileSheet?.load()
        outsideLeft();_=sendSetting("front","native;")
    }
    private func send(_ answer:Answer) {
        guard !waiting,let data=try? JSONEncoder().encode(answer) else {return}
        waiting=true;command(String(decoding:data,as:UTF8.self));dirty()
    }
    private func receive(_ data:Response) {
        hits.removeAll(keepingCapacity:true)
        waiting=false;note=data.note ?? "";confirm=data.replace ?? ""
        if let rows=data.rows {model.show(rows,destination:data.destination==true)}
        if let path=data.image {image="/run/filepanel/"+path}
        if let text=data.text {preview=text.split(separator:"\n",omittingEmptySubsequences:false).map(String.init)}
        dirty()
    }
    private func load() {
        offset=0;field="";last="";note="";search=NameEntry("");model.query="";model.unselect()
        defer {dirty()}
        if panelProcess {send(Answer(visit:model.location,format:format));return}
        let path=model.location
        if pictures != nil && path=="Gallery" {
            loadGallery()
        } else if OtherPlace.has(path) {
            showOther(path)
        } else if path=="Pacific" {
            model.show(NativeVolume.roots.filter{$0 != "Trash"}.map{FilePanel.Item($0,folder:true)},destination:false)
        } else if model.mode == .folder {
            let rows=volume.list(path).filter{$0.directory && !$0.link}.map{FilePanel.Item(path+"/"+$0.name,folder:true)}
            model.show(rows,destination:volume.isFolder(path))
        } else if path=="Recents" {
            model.show(recentKeys.filter{$0.hasPrefix("local:") && accepts($0)}.prefix(500).map{
                FilePanel.Item(String($0.dropFirst(6)),bytes:itemInfo[$0]?.bytes ?? 0)
            },destination:false)
        } else {
            let rows=volume.list(path).map{FilePanel.Item(path+"/"+$0.name,folder:$0.directory,
                    enabled:!$0.link && ($0.directory || (accepts($0.name) && (model.mode == .save || $0.shown || includeBinary))),bytes:$0.bytes)}
            let shared=locations.contains(OtherPlace.name) ? others(homeItems(path)):[]
            let contents=model.mode == .open ? (rows+shared).sorted{$0.name.lowercased()<$1.name.lowercased()}:rows
            model.show(pictures==nil ? contents:contents.filter(\.enabled))
        }
    }
    private func others(_ items:[(String,String)])->[FilePanel.Item] {
        items.filter{$0.0 != otherApplications}.map{key,_ in
            FilePanel.Item(isOtherFile(key) ? String(key.dropFirst(6)):key,folder:!isOtherFile(key),
                           enabled:!isOtherFile(key) || ((canPreview(key) || (includeBinary && isPictureFile(key))) && accepts(key)),bytes:itemInfo[key]?.bytes ?? 0)
        }
    }
    func showOther(_ path:String) {
        guard !panelProcess,locations.contains(OtherPlace.name) else {return}
        if model.mode == .open,OtherPlace.path(model.location)==path {
            let own=model.items.filter{!OtherPlace.has($0.path)}
            model.show((own+others(homeItems(model.location)).filter{pictures==nil || $0.enabled}).sorted{$0.name.lowercased()<$1.name.lowercased()});dirty();return
        }
        guard model.location==path else {return}
        let rows=others(otherItems(path)).filter{pictures==nil || $0.enabled}
        if model.mode == .folder {model.show(rows.filter(\.folder),destination:otherWritable(path))}
        else {model.show(rows,destination:model.mode == .save && otherWritable(path))}
        note=rows.isEmpty && (!pickingFolder || !otherWritable(path)) ? otherNote(path):""
        dirty()
    }
    private func visit(_ path:String) {model.visit(path);load()}
    private func step(_ delta:Int) {model.step(delta);load()}
    private func up() {
        let parent=NativeVolume.parent(model.location)
        if !locations.contains(model.location) && model.location != "Recents" && model.location != "Gallery" {visit(parent.isEmpty ? "Pacific":parent)}
    }
    private func cancel() {
        hits.removeAll(keepingCapacity:true)
        if panelProcess {command("\"cancel\"");leave()}
        else {activeFileSheet=nil;cancelQuit(appID(owner))}
        dirty()
    }
    private func keepOriginal() {
        confirm="";previous=nil
        model.unselect();field="name";filename.selected=true
    }
    private func accept(_ replace:Bool=false) {
        guard !waiting,let action=model.action else {return}
        confirm=""
        switch action {
        case .visit(let dir):visit(dir);return
        case .choose(let keys):
            if panelProcess {
                let indices=model.items.indices.filter{model.selected.contains(model.items[$0].path)}
                send(Answer(pick:indices,name:"",replace:false,choices:choices.map(\.selected)))
            } else {finish(keys[0])}
        case .save(let path):
            if panelProcess {send(Answer(pick:[],name:model.name,replace:replace,choices:choices.map(\.selected)))}
            else {
                let target=accepts(path) ? path:path+defaultEnding
                if OtherPlace.has(target) {
                    if model.items.contains(where:{$0.path==target}) {note="That name is taken. Choose a new name or open the existing file to edit it.";return}
                    finish(target);return
                }
                if NativeVolume.document(target),!replace,let text=volume.load(target) {previous=text;confirm=NativeVolume.name(target)}
                else {finish(target,replace ? previous:nil)}
            }
        }
    }
    private func finish(_ path:String,_ old:String?=nil) {
        activeFileSheet=nil;hits.removeAll(keepingCapacity:true)
        if let problem=done?(savedMarks[path] ?? path,old) {note=problem;activeFileSheet=self}
        dirty()
    }
    private func dismissLook() {looking=false;note=""}
    private func look() {
        guard let i=model.items.firstIndex(where:{$0.path==model.lead && !$0.folder}) else {return}
        looking=true;line=0;image="";preview=[];note=""
        if panelProcess {send(Answer(look:i))}
        else if pictures != nil && (savedMarks[model.lead] != nil || !OtherPlace.has(model.lead)) {note="Preview unavailable"}
        else if OtherPlace.has(model.lead) {
            note="Loading…"
            fetchOther("other:"+model.lead,open:false)
        }
        else if NativeVolume.document(model.lead) {preview=(volume.load(model.lead) ?? "No preview available").split(separator:"\n",omittingEmptySubsequences:false).map(String.init)}
        else {note="No preview available"}
    }
    private func select(_ item:FilePanel.Item,keyboard:Bool=false) {
        field=""
        let held=terminal_modifiers(),more=held&12 != 0,shift=held&1 != 0
        let twice = !keyboard && !more && !shift && last==item.path && frame_time()-clicked<doubleClickTime
        last=keyboard || twice ? "":item.path;clicked=frame_time()
        model.select(item,command:more,shift:shift)
        if !item.folder && model.mode == .save {filename=NameEntry(model.name)}
        if twice {if item.folder {visit(item.path)} else {accept()}}
    }
    func looked(_ key:String,_ text:String?) {
        if looking && key=="other:"+model.lead {
            preview=(text ?? "No preview available").split(separator:"\n",omittingEmptySubsequences:false).map(String.init)
            note="";dirty()
        }
    }
    private func move(_ delta:Int) {
        let rows=model.visible
        var i=rows.firstIndex{$0.path==model.lead}.map{$0+delta} ?? (delta>0 ? 0:rows.count-1)
        while rows.indices.contains(i) && !rows[i].enabled {i+=delta}
        if rows.indices.contains(i) {select(rows[i],keyboard:true);let row=i/columns;offset=max(0,min(row,max(offset,row-lines+1)))}
    }
    private var onIndex:Int? {choices.isEmpty ? nil:OnOffControl.onIndex(choices[option].values)}
    private var options:[String] {menu == -1 ? formats:menu.map{choices[$0].values} ?? []}
    private func pickOption(_ index:Int) {
        guard let n=menu else {return}
        menu=nil
        if n == -1 {format=index;load()} else {choices[n].selected=index}
    }
    private func key(_ k:Int32,_ code:Int32,_ cmd:Bool) {
        let esc=k==0xff1b || cmd && (k==46 || k==119)
        if looking {if esc || k==32 {dismissLook()};return}
        if !confirm.isEmpty {if esc || k==0xff0d {keepOriginal()};return}
        if menu != nil {
            if esc {menu=nil}
            else if k==0xff0d {pickOption(menuIndex)}
            else if k==0xff52 || k==0xff54 {menuIndex=min(options.count-1,max(0,menuIndex+(k==0xff52 ? -1:1)))}
            return
        }
        if esc {cancel();return}
        if cmd && k==102 {field="search";search.selected=true;return}
        if cmd && k==91 {step(-1);return}
        if cmd && k==93 {step(1);return}
        if cmd && k==0xff52 {up();return}
        if k==0xff09 || k==0xfe20 {
            var fields=["","search"]
            if model.mode == .save {fields.append("name")}
            if onIndex != nil {fields.append("choice")}
            let step=k==0xfe20 || shift_pressed() != 0 ? fields.count-1:1
            field=fields[((fields.firstIndex(of:field) ?? 0)+step)%fields.count];return
        }
        if field=="choice",let onIndex {
            if k==0xff51 {choices[option].selected=onIndex}
            if k==0xff53 {choices[option].selected=1-onIndex}
            if k==32 {choices[option].selected=1-choices[option].selected}
            if k != 0xff0d {return}
        }
        if k==0xff0d {
            if field=="search" {field="";move(1)} else {accept()}
            return
        }
        if k==0xff54 || k==0xff52 {move(k==0xff54 ? columns:-columns);return}
        if pictures != nil && field.isEmpty && (k==0xff51 || k==0xff53) {move(k==0xff53 ? 1:-1);return}
        if field=="name" {
            _=filename.press(k,code,command:cmd,shift:shift_pressed() != 0,clipboard:&pasteboard)
            model.unselect();model.name=filename.value;return
        }
        if field.isEmpty {
            if cmd && k==97 {model.selectAll();return}
            if k==32 {look();return}
            if k==0xff53,let item=model.selection.first,item.folder {visit(item.path);return}
            if k==0xff51 {up();return}
            if cmd || code<32 {return}
            field="search"
        }
        _=search.press(k,code,command:cmd,shift:shift_pressed() != 0,clipboard:&pasteboard)
        model.query=search.value;offset=0
    }
    func input(_ type:Int32,_ a:Int32,_ b:Int32)->Bool {
        if panelProcess && type==6 {
            guard let data=Response.read() else {leave();return true}
            receive(data);return true
        }
        if type==9 {cancel();return true}
        guard [1,2,3,4,5,7,8,26,27].contains(type) else {return false}
        defer {dirty()}
        if waiting {
            if type==4 && a==0xff1b {cancel()}
            return true
        }
        switch type {
        case 1:
            pointerX=Int(a);pointerY=Int(b)
            if !panelProcess {_=visitMotion()}
        case 2:
            pointerX=Int(a);pointerY=Int(b)
            if let i=hitIndex() {let run=hits[i].action;hits.removeAll(keepingCapacity:true);run()}
        case 3:
            let delta=a>0 ? 1:-1
            if looking {line=min(previewLimit,max(0,line+delta*3))}
            else if menu != nil {menuIndex=min(options.count-1,max(0,menuIndex+delta))}
            else if box.side.has(pointerX,pointerY) {sideOffset=min(sideLimit,max(0,sideOffset+delta*42))}
            else {offset=min(max(0,rowCount-lines),max(0,offset+delta*(pictures==nil ? 3:1)))}
        case 4,5:hits.removeAll(keepingCapacity:true);key(a,b,type==5)
        default:break
        }
        return true
    }
    private func control(_ r:Box,_ label:String,fill:Int?=nil,enabled:Bool=true,_ run:@escaping ()->Void) {
        if let fill {gpu.rect(r,enabled ? fill:blend(colors.window.rgb,fill,0.5),6)}
        else {keyFace(r,enabled,false)}
        gpu.text(gpu.fitted(label,r.w-12,13),r.cx,r.cy,13,fill != nil ? 0xffffff:ink,center:true,alpha:enabled ? 1:0.55,face:.medium)
        if enabled {button(r,run)}
    }
    private func entry(_ r:Box,_ id:String,_ text:NameEntry) {
        let active=field==id,left=id=="search" ? 29:9
        if active {gpu.outline(r.inset(-2),8,tint,0.65)}
        card(r,6,colors.field.rgb,colors.keyline.rgb)
        button(r){self.field=id}
        if id=="search" {symbol("search",r.x+15,r.cy,15)}
        if text.value.isEmpty && id=="search" {gpu.text("Search",r.x+left,r.cy,13,muted)}
        drawEntry(text,r.child(left-3,2,r.w-left-4,r.h-4),13,active:active)
    }
    private var pickingFolder:Bool {!panelProcess && model.mode == .folder}
    private func placeName(_ path:String)->String {
        if pickingFolder {
            if path=="Pacific" {return "Nautica OS"}
            if path==OtherPlace.name {return "Home"}
        }
        return NativeVolume.name(path)
    }
    private func sidebar(_ b:Box) {
        gpu.paint(b,colors.f_side)
        var y=b.y+3-sideOffset
        gpu.clipped(b) {
            let first=pictures == nil ? places:["Gallery"]+places
            for (header,paths) in [("Favorites",first),("Locations",locations)] {
                gpu.text(header,b.x+16,y+16,11,colors.f_head.rgb,true)
                y+=28
                for path in paths {
                    let row=Box(b.x+9,y,b.w-18,27)
                    if model.location==path {gpu.paint(row,colors.f_on,6)}
                    button(row){self.visit(path)}
                    let icon=path=="Gallery" ? "gallery":header=="Favorites" ? favoriteIcon(path):path.hasPrefix("External/") ? "disk":"computer"
                    symbol(icon,row.x+16,row.cy,17,tint)
                    gpu.text(gpu.fitted(placeName(path),row.w-36,13),row.x+32,row.cy,13,colors.f_ink.rgb)
                    y+=28
                }
                y+=5
            }
        }
        sideLimit=max(0,y+sideOffset-b.bottom+4)
        gpu.rect(Box(b.right-1,b.y,1,b.h),colors.f_edge.rgb)
    }
    private func rows(_ b:Box) {
        gpu.rect(b,dark ? 0x1e1e1e:0xffffff)
        lines=max(1,(b.h-6)/29)
        offset=min(offset,max(0,model.visible.count-lines))
        button(b){self.model.unselect();self.field=""}
        for i in offset..<min(model.visible.count,offset+lines) {
            let item=model.visible[i],r=b.child(6,3+(i-offset)*29,b.w-12,29),selected=model.selected.contains(item.path)
            if selected {gpu.rect(r,tint,5)} else if i%2==1 {gpu.rect(r,ink,5,0.04)}
            if item.enabled {button(r){self.select(item)}}
            let key=(item.folder ? "group:":"local:")+item.path
            itemIcon(key,item.folder ? "folder":"file",r.x+18,r.cy,18)
            let name=model.location=="Recents" ? item.name+"   ·   "+NativeVolume.parent(item.path):item.name
            gpu.text(gpu.fitted(name,r.w-136,13),r.x+35,r.cy,13,selected ? 0xffffff:item.enabled ? ink:muted,alpha:item.enabled ? 1:0.6)
            if !item.folder {
                let bytes=item.bytes,txt=bytes<1024 ? "\(bytes) B":bytes<1048576 ? "\((bytes+512)/1024) KB":"\(bytes/1048576) MB"
                gpu.text(txt,r.right-36-gpu.measure(txt,12),r.cy,12,selected ? 0xffffff:muted)
            }
            if selected || item.folder {symbol(selected ? "check":"forward",r.right-16,r.cy,14,selected ? 0xffffff:muted)}
        }
        if model.visible.isEmpty {
            let empty=pickingFolder ? "No subfolders":"No items"
            gpu.text(waiting ? "Loading…":model.query.isEmpty ? empty:"No matches",b.cx,b.cy,13,muted,center:true)
        }
        if model.visible.count>lines {
            let h=max(20,b.h*lines/model.visible.count),y=(b.h-h)*offset/(model.visible.count-lines)
            gpu.rect(Box(b.right-5,b.y+y,4,h),muted,2,0.5)
        }
    }
    private func popupControl(_ r:Box,_ label:String,_ n:Int,_ index:Int,_ enabled:Bool) {
        keyFace(r,true,false)
        gpu.text(gpu.fitted(label,r.w-36,13),r.x+10,r.cy,13,ink)
        if enabled {
            symbol("down",r.right-15,r.cy,14,ink)
            button(r){self.menu=n;self.menuIndex=index}
        }
    }
    func draw() {
        let layout=box,b=layout.panel,list=layout.list
        hits.removeAll(keepingCapacity:true)
        if panelProcess {gpu.rect(full,panel)} else {sheet(b)}
        if panelProcess {button(b.child(0,0,b.w,39)){move_panel()}}
        else {position.handle(b,39)}
        gpu.text(gpu.fitted(title,b.w-60,14),b.cx,b.y+20,14,ink,true,center:true)
        gpu.rect(b.child(0,39,b.w,1),stroke)
        sidebar(layout.side)
        for (i,s) in ["back","forward","up"].enumerated() {
            let r=Box(list.x+8+i*29,b.y+47,29,28)
            let enabled=i==0 ? !model.history.backward.isEmpty:i==1 ? !model.history.forward.isEmpty:!locations.contains(model.location) && model.location != "Recents" && model.location != "Gallery"
            if enabled && button(r,{i==2 ? self.up():self.step(i==0 ? -1:1)}) {gpu.rect(r,hover,5)}
            symbol(s,r.cx,r.cy,16,enabled ? ink:blend(muted,panel,0.55))
        }
        var path=model.location.split(separator:"/").map(String.init)
        if pickingFolder,!path.isEmpty {path[0]=placeName(path[0])}
        let heading=path.count>1 ? path.suffix(2).joined(separator:"  ›  "):path.first ?? model.location
        gpu.text(gpu.fittedEnd(heading,layout.search.x-list.x-110,14),list.x+102,b.y+61,14,ink,true)
        entry(layout.search,"search",search)
        if model.mode == .save {
            gpu.text("Save As",list.x+18,layout.filename.cy,13,ink)
            entry(layout.filename,"name",filename)
        }
        if pictures != nil {pictureGrid(list)} else {rows(list)}
        gpu.rect(Box(b.x,list.bottom,b.w,1),stroke)
        let count=model.selected.count
        let label=actionName=="Open" && count>1 ? "Open \(count) "+(model.mode == .folder ? "Folders":"Files"):actionName
        control(layout.cancel,"Cancel"){self.cancel()}
        let usePicture=pictures != nil && model.selection.first?.folder != true
        control(layout.accept,usePicture ? (pictures == .logo ? "Use Logo":"Use Picture"):label,fill:colors.accent("blue"),enabled:!waiting && confirm.isEmpty && model.action != nil){self.accept()}
        let r=layout.formats
        if pickingFolder {
            let target=model.selection.first?.path ?? model.location
            let label=model.action==nil ? "Choose a folder":"Copy to “"+placeName(target)+"”"
            gpu.text(gpu.fittedMiddle(label,layout.cancel.x-r.x-16,13),r.x,r.cy,13,muted)
        } else if pictures != nil {
            let text=model.selection.first?.name ?? formats[0]
            gpu.text(gpu.fittedMiddle(text,layout.cancel.x-r.x-16,13),r.x,r.cy,13,muted)
        } else {popupControl(r,formats.isEmpty ? (model.mode == .folder ? "Folders":"All Files"):formats[format],-1,format,formats.count>1)}
        let choiceBox=r.offset(0,-35).child(0,0,b.w-108,26)
        if !choices.isEmpty {
            let current=choices[option]
            if let onIndex {
                onOff(choiceBox,current.label,current.selected==onIndex,key:"file.choice",enabled:!waiting,focused:field=="choice"){
                    self.field="choice";self.choices[self.option].selected=$0 == .on ? onIndex:1-onIndex
                }
            } else {
                popupControl(choiceBox,current.label+"   ·   "+current.values[current.selected],option,current.selected,true)
            }
            if choices.count>1 {
                control(Box(choiceBox.right+8,choiceBox.y,68,26),"Next ›"){self.option=(self.option+1)%self.choices.count;if self.field=="choice" {self.field=""}}
            }
        }
        if !note.isEmpty && !looking {
            let strip=Box(list.x+6,list.bottom-33,list.w-12,29)
            card(strip,6,tile,stroke);gpu.text(gpu.fitted(note,strip.w-12,12),strip.cx,strip.cy,12,ink,center:true)
        }
        if let n=menu {
            button(full){self.menu=nil}
            let anchor=n == -1 ? r:choiceBox,limit=min(options.count,max(1,(anchor.y-b.y-18)/26))
            let start=min(max(0,menuIndex-limit+1),options.count-limit)
            let pop=Box(anchor.x,anchor.y-26*limit-10,anchor.w,26*limit+8)
            shadow(pop);card(pop,8,tile,stroke)
            for i in start..<(start+limit) {
                let row=pop.child(4,4+(i-start)*26,pop.w-8,26)
                if button(row,{self.pickOption(i)}) || i==menuIndex {gpu.rect(row,tint,5)}
                gpu.text(gpu.fitted(options[i],row.w-15,13),row.x+8,row.cy,13,i==menuIndex ? 0xffffff:ink)
            }
        }
        if looking {
            let p=b.inset(32)
            gpu.rect(b,0,12,0.22);button(b,dismissLook)
            titleShadow(p,DiminutiveTitleBar.corner)
            let body=DiminutiveTitleBar.draw(p,NativeVolume.name(model.lead),close:dismissLook,background:colors.pane)
            let inside=body.inset(10)
            if let mark=savedMarks[model.lead] {drawBarIcon(mark,inside,ink,size:min(192,inside.h))}
            else if pictures != nil,let id=localPhotos["local:"+model.lead] {gpu.fullPreview(id,inside,path:model.lead,corner:6)}
            else if !image.isEmpty {_=gpu.photo(image,filling:body,corner:DiminutiveTitleBar.inner)}
            else if !preview.isEmpty {
                let limit=max(1,inside.h/18);previewLimit=max(0,preview.count-limit)
                for (i,text) in preview.dropFirst(line).prefix(limit).enumerated() {
                    gpu.text(gpu.fitted(String(text.prefix(300)),inside.w,13),inside.x,inside.y+10+i*18,13,ink)
                }
            } else {gpu.text(waiting ? "Loading…":note,p.cx,p.cy,13,muted,center:true)}
        }
        if !confirm.isEmpty {
            let p=replacement.frame(Box(b.cx-184,b.cy-70,368,140))
            gpu.rect(b,0,10,0.2);button(full){};sheet(p)
            replacement.handle(p,74)
            gpu.text("Replace “"+gpu.fitted(confirm,232,14)+"”?",p.cx,p.y+33,14,ink,true,center:true)
            gpu.text("The existing file will be replaced.",p.cx,p.y+59,13,ink,center:true)
            control(p.child(138,92,98,28),"Cancel"){self.keepOriginal()}
            control(p.child(246,92,98,28),"Replace",fill:colors.accent("red")){self.accept(true)}
        }
    }
}

private extension FinderSheet {
    var rowCount:Int {(model.visible.count+columns-1)/columns}

    func loadGallery() {
        savedMarks.removeAll()
        var items=[FilePanel.Item]()
        if pictures == .logo {
            for (i,id) in volume.savedLogos().enumerated() {
                let path="Logos/Saved Logo "+String(i+1)
                savedMarks[path]=id
                items.append(.init(path))
            }
        }
        let photos=localPhotos.keys.filter {key in
            key.hasPrefix("local:") && accepts(key) && (key.hasPrefix("local:Pictures/") || key.hasPrefix("local:Screenshots/") ||
                key.hasPrefix("local:Desktop/Screenshot ") || key.hasPrefix("local:Documents/Screenshot "))
        }.sorted {a,b in
            let l=itemInfo[a]?.time ?? 0,r=itemInfo[b]?.time ?? 0
            return l==r ? a<b:l>r
        }
        items+=photos.map{FilePanel.Item(String($0.dropFirst(6)))}
        model.show(items,destination:false)
    }

    func pictureGrid(_ b:Box) {
        gpu.rect(b,dark ? 0x1e1e1e:0xffffff)
        let grid=Flow(b.inset(10),minimum:128,rowHeight:108,gap:8,spacing:7)
        columns=grid.columns
        lines=max(1,(grid.bounds.h+grid.spacing)/grid.pitch)
        offset=min(offset,max(0,rowCount-lines))
        button(b){self.model.unselect();self.field=""}
        if model.visible.isEmpty {
            gpu.text(model.query.isEmpty ? "No pictures here":"No matches",b.cx,b.cy-10,14,ink,center:true,face:.medium)
            gpu.text(model.query.isEmpty ? "Choose a folder in the sidebar.":"Try a different name.",b.cx,b.cy+12,12,muted,center:true)
            return
        }
        for i in offset*columns..<min(model.visible.count,(offset+lines)*columns) {
            let item=model.visible[i],r=grid.cell(i-offset*columns),selected=model.selected.contains(item.path)
            let hover=button(r){self.select(item)}
            gpu.rect(r,selected ? tint:ink,9,selected ? 0.18:hover ? 0.09:0.04)
            if selected {gpu.outline(r,9,tint);gpu.outline(r.inset(1),8,tint)}
            let image=r.child(6,5,r.w-12,78)
            if item.folder {itemIcon("group:"+item.path,"folder",image.cx,image.cy,56)}
            else if let id=savedMarks[item.path] {drawBarIcon(id,image,ink,size:68)}
            else if OtherPlace.has(item.path) {
                if !sharedThumbnail("other:"+item.path,image) {gpu.icon("pictures",image.cx,image.cy,42)}
            } else if let index=localPhotos["local:"+item.path] {
                if !gpu.localThumbnail(index,item.path,image.cx,image.cy,image.w,maxHeight:image.h) {gpu.icon("pictures",image.cx,image.cy,42)}
            } else {gpu.icon("pictures",image.cx,image.cy,42)}
            gpu.text(gpu.fittedMiddle(item.name,r.w-12,12),r.cx,r.bottom-14,12,ink,center:true)
        }
        if rowCount>lines {
            let h=max(20,b.h*lines/rowCount),y=(b.h-h)*offset/(rowCount-lines)
            gpu.rect(Box(b.right-5,b.y+y,4,h),muted,2,0.5)
        }
    }
}
