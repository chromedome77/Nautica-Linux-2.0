import PacificNativeKit
import Glibc

// Small helpers made by other people (.pax files). None of their code runs in here: each one has a process of its own
// in a sandbox, and a service outside of this process looks after it (pax_service.py). The desktop only draws what the
// service writes, and sends back what the user wants.

private var report:ExtensionReport?
private var lastSaid=0,lastNotice=0,started=false
/// The service measures how much the extensions use only while somebody looks. At first it doesn't know about this desktop.
private var watching=true
/// The question in front of the user, and since when. A question that was answered isn't shown again.
private var shown="",answered="",shownAt=0.0,questionScroll=0,questionLimit=0
/// Whose details the page shows. Empty for the list.
private var chosen=""
private var barItem="",choice=(id:"",key:"")
/// A slider that is being moved. The value is sent when the button is let go.
private var moved:(id:String,key:String,value:Int,sent:Bool)?

private func tell(_ fields:String...) {
    if !sendSetting("extensions",fields.joined(separator:"\t")+"\n") {complain("The extensions don’t answer. They work again after the next login.")}
}
func receiveExtensions() {
    guard let next=ExtensionReport(readRows("/run/extensions/status")) else {
        if report != nil {report=nil;dirty()}
        return
    }
    if !started {
        started=true
        // After a crash of the desktop, its notifications were already shown.
        if getenv("PACIFIC_RESTARTED") != nil {lastSaid=next.serial;lastNotice=next.notices.last?.serial ?? 0}
    }
    for note in next.notices where note.serial>lastNotice {
        lastNotice=note.serial
        postNotice(note.title,note.text,"settings:extensions")
    }
    if next.serial>lastSaid {
        lastSaid=next.serial
        if !next.said.isEmpty {complain(next.said);dirty()}
    }
    if moved?.sent==true {moved=nil;dirty()}
    if next != report {report=next;dirty()}
}
/// Before each picture of the desktop.
func extensionTick() {
    let visible=stack.contains("settings") && pane=="extensions"
    if visible != watching && started {
        watching=visible
        tell("watch",visible ? "on":"off")
        if visible {tell("list")} else {chosen=""}
    }
    if let asked=report?.question {
        if overlay=="extensionAsk" {
            if asked.nonce != shown {shown=asked.nonce;shownAt=frame_time();questionScroll=0}
        } else if asked.nonce==shown {
            // It was closed with Escape.
            answered=shown;shown="";tell("cancel")
        } else if asked.nonce != answered && overlay.isEmpty && !asking && pending==nil {
            overlay="extensionAsk";shown=asked.nonce;shownAt=frame_time();questionScroll=0
        }
    } else if overlay=="extensionAsk" {overlay="";shown=""}
}
func extensionLift() {
    guard let slide=moved,!slide.sent else {return}
    moved?.sent=true
    tell("set",slide.id,slide.key,String(slide.value))
}
/// From Finder: a .pax file or folder of Nautica OS Native.
func openExtension(_ path:String) {tell("open",path)}
func isExtension(_ key:String)->Bool {
    (key.hasPrefix("local:") || key.hasPrefix("group:")) && key.lowercased().hasSuffix(".pax")
}

// MARK: The menu bar

private var barExtensions:[ExtensionReport.Item] {(report?.items ?? []).filter{$0.menu?.isEmpty==false}}
var extensionBarNames:[String] {barExtensions.map{"extension:"+$0.id}}
func manageExtensions() {
    chosen="";settingsPage("extensions");scroll=0
}
func extensionVisibilityItems()->[MenuItem] {
    let hidden=barItemLayout.hidden
    return barExtensions.map{item in
        let name="extension:"+item.id
        return MenuItem("Show "+item.name,"Extension",checked:!hidden.contains(name)){toggleBarVisibility(name)}
    }
}
func extensionBarTitle(_ name:String)->String? {
    guard name.hasPrefix("extension:") else {return nil}
    return report?.items.first(where:{"extension:"+$0.id==name})?.menu
}
func extensionBar(_ name:String,_ label:String,_ b:Box) {
    let id=String(name.dropFirst(10))
    button(b){barItem=id;popup("extensionMenu",b.x)}
    if overlay=="extensionMenu" && barItem==id {gpu.rect(b,barInk,5,gpu.lightTop ? 0.1:0.2)}
    if !barPicture(name,b) {gpu.text(label,b.x+8,15,13,barInk,face:.medium)}
}
/// The name of the extension always stands at the top, so that no extension can pass for a part of Pacific.
func extensionMenu() {
    guard let item=report?.items.first(where:{$0.id==barItem}),item.menu != nil else {overlay="";return}
    var rows=[MenuItem(item.name,"Extension",enabled:false)]
    if !item.lines.isEmpty {rows.append(.divider)}
    rows+=item.lines.map{MenuItem($0,enabled:false)}
    if !item.buttons.isEmpty {rows.append(.divider)}
    rows+=item.buttons.enumerated().map{n,title in MenuItem(title){tell("button",item.id,String(n))}}
    drawMenu("extensionMenu",rows+[.divider,MenuItem("Extension Settings…"){settingsPage("extensions");chosen=item.id}],minimum:190)
}

// MARK: System Settings > Extensions

private var alarm:Int {dark ? 0xfc6e67:0xc72b26}
/// The shape and the style that were chosen for extensions in Icon Studio, in the colour of this one.
private func emblem(_ face:ExtensionReport.Face,_ x:Int,_ y:Int,_ size:Int) {
    let worn=desktopIconsStyle["extension"] ?? IconFace(asset:"extension",finish:IconFinish())
    guard let place=ExtensionReport.Face.place(on:worn.asset) else {gpu.face(worn,x,y,size,dark:dark);return}
    gpu.face(IconFace(asset:worn.asset+"-"+face.color,finish:worn.finish),x,y,size,dark:dark)
    let style=worn.finish.style(dark:dark),side=size*style.size/100,sign=side*place.size/128
    guard !face.sign.isEmpty && sign>=9 else {return}
    gpu.picture(face.sign,x+side*(place.x-64)/128,y+side*(place.y-64)/128,sign,["white","silver"].contains(style.tint) ? 0x3a3b42:0xffffff)
}
func extensionIcon(_ key:String,_ x:Int,_ y:Int,_ size:Int) {
    emblem(report?.files[String(key.dropFirst(6))] ?? ExtensionReport.Face(),x,y,size)
}
private var filesAsked=[String]()
/// Finder has looked through its folders. The service is asked only when an extension has come, gone or changed.
func extensionFiles(_ found:[(path:String,mark:String)]) {
    let marks=found.map{$0.path+"\t"+$0.mark}
    guard marks != filesAsked else {return}
    var text="files"
    for file in found where text.utf8.count+file.path.utf8.count<3900 {text+="\t"+file.path}
    if sendSetting("extensions",text+"\n") {filesAsked=marks}
}
private func twoLines(_ r:Box,_ title:String,_ detail:String,_ room:Int,_ color:Int?=nil,face:ExtensionReport.Face?=nil) {
    if let face=face {emblem(face,r.x+28,r.cy,32)}
    let x=r.x+(face==nil ? 13:52)
    gpu.text(gpu.fitted(title,room-(x-r.x-13),13),x,r.cy-8,13,ink)
    gpu.text(gpu.fitted(detail,room-(x-r.x-13),11),x,r.cy+10,11,color ?? muted)
}
func extensionSections()->[PrefSection] {
    guard let report=report else {return [("Installed",[readout("Extensions","Starting…")])]}
    if report.state=="error" {return [("Installed",[{twoLines($0,"The extensions can’t run now",report.trouble,$0.w-26,alarm)}])]}
    let installed:[PrefRow]=report.items.map{item in {r in
        if button(r,{chosen=item.id;scroll=0}) {gpu.rect(r.inset(2),ink,6,0.045)}
        twoLines(r,item.name,item.summary,r.w-120,item.note.isEmpty ? nil:alarm,face:item.face)
        option(Box(r.right-88,r.y,56,r.h),"",item.on){tell(item.on ? "off":"on",item.id)}
        symbol("forward",r.right-18,r.cy,15)
    }}
    let offers:[PrefRow]=report.offers.map{offer in {r in
        let place=offer.place+(offer.version.isEmpty ? "":"  ·  Version "+offer.version)
        twoLines(r,offer.name,offer.usable ? place:offer.detail,r.w-(offer.usable ? 132:26),offer.usable ? nil:alarm,face:offer.face)
        if offer.usable {smallButton(Box(r.right-109,r.cy-13,96,26),offer.label){tell("ask",offer.key)}}
    }}
    return [("Installed",installed.isEmpty ? [readout("No extensions yet","")]:installed),
            ("Ready to Install",offers+[prefAction("Looks in Downloads, Desktop and Documents","Look Again"){tell("list")}]),
            ("Icons",[prefAction("Shape and style for all extensions","Icon Studio…"){openIcons(for:.extensionFile)}])]
}

/// Rows of different heights, because reasons and warnings are shown in full.
private typealias TallRow=(height:Int,draw:PrefRow)
private func extensionValue(_ item:ExtensionReport.Item,_ setting:ExtensionReport.Setting,_ room:Int)->TallRow {
    func send(_ value:String) {tell("set",item.id,setting.key,value)}
    /// How much space the title has beside the control. A longer one gets a line of its own.
    let space:Int
    let control:(String)->PrefRow
    switch setting.kind {
    case "Switch":
        space=room-80
        control={title in prefSwitch(title,setting.value=="1"){send(setting.value=="1" ? "0":"1")}}
    case "Number":
        let current=moved.flatMap{$0.id==item.id && $0.key==setting.key ? $0.value:nil} ?? Int(setting.value) ?? setting.low
        let unit=setting.unit.isEmpty || ["%","°"].contains(setting.unit) ? setting.unit:" "+setting.unit
        space=room-min(220,room-254)-150
        control={title in prefScale(title,current,setting.low,setting.high,unit){
            if $0 != current || moved != nil {moved=(item.id,setting.key,$0,false)}
        }}
    case "Choice":
        if setting.choices.count<4 && setting.choices.allSatisfy({gpu.measure($0,12)<=79}) {
            space=room-91*setting.choices.count-40
            control={title in segmented(title,setting.choices,setting.choices.firstIndex(of:setting.value) ?? 0){send(setting.choices[$0])}}
        } else {
            space=room-240
            control={title in {r in
                gpu.text(title,r.x+13,r.cy,13,ink)
                let b=Box(r.right-13-200,r.cy-13,200,26)
                card(b,6,colors.key.rgb,colors.keyline.rgb)
                if button(b,{choice=(item.id,setting.key);popup("extensionChoice",b.x,b.y)}) {gpu.rect(b,ink,6,0.04)}
                gpu.text(gpu.fitted(setting.value,160,13),b.x+12,b.cy,13,ink)
                symbol("fine-arrow",b.right-18,b.cy,10,ink)
            }}
        }
    default:
        space=room-240
        control={title in prefAction(title,setting.value.isEmpty ? "Set…":gpu.fitted(setting.value,180,13,face:.medium)){
            showPrompt(gpu.fitted(setting.title,386,15,face:.semibold),"For the extension “"+item.name+"”. Up to 200 characters.","Save",setting.value){text in
                guard text.count<=200 else {return "This text is too long."}
                send(text);return nil
            }
        }}
    }
    if gpu.measure(setting.title,13)<=space {return (45,control(setting.title))}
    let draw=control("")
    return (66,{r in
        gpu.text(gpu.fitted(setting.title,r.w-26,13),r.x+13,r.y+17,13,ink)
        draw(Box(r.x,r.y+23,r.w,43))
    })
}
/// Choices of a setting, or folders that can be shared.
func extensionChoices() {
    guard let item=report?.items.first(where:{$0.id==choice.id}) else {overlay="";return}
    if choice.key.isEmpty {
        drawMenu("extensionChoice",item.folders.filter{!$0.shared}.map{folder in
            MenuItem(folder.label){tell("folder",item.id,"add",folder.key)}
        },minimum:200)
    } else if let setting=item.settings.first(where:{$0.key==choice.key}) {
        drawMenu("extensionChoice",setting.choices.map{name in
            MenuItem(name,checked:name==setting.value){tell("set",item.id,setting.key,name)}
        },minimum:200)
    } else {overlay=""}
}
func extensionDetails(_ b:Box)->Bool {
    guard !chosen.isEmpty else {return false}
    guard let item=report?.items.first(where:{$0.id==chosen}) else {chosen="";return false}
    let room=b.w-26
    func flat(_ rows:[PrefRow])->[TallRow] {rows.map{(45,$0)}}
    func words(_ text:String,_ size:Int,_ face:Typeface = .regular)->[String] {wrapped(text,room,{gpu.measure($0,size,face:face)})}
    var groups=[(String,[TallRow])]()
    var state=flat([prefSwitch("Use this extension",item.on){tell(item.on ? "off":"on",item.id)}])
    if item.on {state+=flat([readout("Now",item.memory.isEmpty ? item.paused ? "Paused":"Starting…":item.load+"% of a processor core  ·  "+item.memory+" MB")])}
    state+=flat([readout("Starts when you log in",item.atLogin ? "Yes":"No")])
    if !item.note.isEmpty {
        let lines=words(item.note,12)
        state.append((lines.count*17+20,{r in for (i,text) in lines.enumerated() {gpu.text(text,r.x+13,r.y+18+i*17,12,alarm)}}))
    }
    groups.append(("",state))
    if !item.settings.isEmpty {groups.append(("Settings",item.settings.map{extensionValue(item,$0,b.w)}))}
    if !item.folders.isEmpty {
        var rows=item.folders.filter{$0.shared}.map{folder in prefAction(folder.label,"Don’t Share"){tell("folder",item.id,"remove",folder.key)}}
        if rows.isEmpty {rows=[readout("It can’t open any folder yet","")]}
        if rows.count<4 {
            rows.append {r in
                gpu.text("Up to four folders",r.x+13,r.cy,13,muted)
                let add=Box(r.right-13-116,r.cy-13,116,26)
                smallButton(add,"Add Folder…"){choice=(item.id,"");popup("extensionChoice",add.x,add.bottom)}
            }
        }
        groups.append(("Folders It May Open",flat(rows)))
    }
    let allowed:[TallRow]=item.permissions.map{permission in
        let title=words(permission.title,13),reason=words("Its reason: "+permission.reason,11)
        return (title.count*17+reason.count*15+17,{r in
            for (i,text) in title.enumerated() {gpu.text(text,r.x+13,r.y+17+i*17,13,ink)}
            for (i,text) in reason.enumerated() {gpu.text(text,r.x+13,r.y+17+title.count*17+i*15,11,muted)}
        })
    }
    groups.append(("What It May Do",allowed.isEmpty ? flat([readout("Only show itself and calculate","")]):allowed))
    var last=[PrefRow]()
    if !item.previous.isEmpty {
        last.append(prefAction("Previous version: "+item.previous,"Restore Previous Version…"){
            ask("Go back to version "+item.previous+" of “"+item.name+"”?","Version "+item.version+" is kept, so you can change back again.",["Restore","Cancel"]){n,_ in
                if n==0 {tell("restore",item.id)}
            }
        })
    }
    last.append(prefAction("Remove this extension and its settings","Remove…"){
        ask("Remove “"+item.name+"”?","Its settings are deleted too. The file that it came from isn’t touched.",["Remove","Cancel"],destroys:true){n,_ in
            if n==0 {tell("remove",item.id)}
        }
    })
    groups.append(("",flat(last)))
    let about=words(item.description,13)
    let head=37+74+about.count*18+(about.isEmpty ? 0:12)
    let total=groups.reduce(head){$0+($1.0.isEmpty ? 0:32)+$1.1.reduce(0){$0+$1.height}+14}
    settingsScroll(b,total){p in
        let back=p.child(0,4,gpu.measure("All Extensions",13)+32,26)
        if button(back,{chosen="";scroll=0}) {gpu.rect(back,ink,6,0.06)}
        symbol("back",back.x+12,back.cy,14,tint)
        gpu.text("All Extensions",back.x+24,back.cy,13,tint)
        emblem(item.face,p.x+36,p.y+72,56)
        gpu.text(gpu.fitted(item.name,p.w-86,17,face:.semibold),p.x+72,p.y+63,17,ink,face:.semibold)
        gpu.text(gpu.fitted("Version "+item.version+(item.author.isEmpty ? "":"  ·  Author: "+item.author),p.w-86,12),p.x+72,p.y+84,12,muted)
        for (i,text) in about.enumerated() {gpu.text(text,p.x+13,p.y+118+i*18,13,ink)}
        var y=head
        for (heading,rows) in groups {
            if !heading.isEmpty {gpu.text(heading,p.x+13,p.y+y+12,14,ink,true);y+=32}
            let box=p.child(0,y,p.w,rows.reduce(0){$0+$1.height})
            card(box,8,tile,colors.s_line.rgb)
            for (i,row) in rows.enumerated() {
                let r=p.child(0,y,p.w,row.height)
                if i>0 {gpu.rect(Box(r.x+13,r.y,r.w-26,1),colors.s_line.rgb)}
                if r.bottom>b.y && r.y<b.bottom {row.draw(r)}
                y+=row.height
            }
            y+=14
        }
    }
    return true
}

// MARK: The question before something is installed

func scrollExtensionQuestion(_ step:Int) {questionScroll=max(0,min(questionLimit,questionScroll+step*42));dirty()}
/// Everything that the user agrees to is shown in full. If it doesn't fit, it has to be scrolled to the end first.
func extensionQuestion() {
    guard let asked=report?.question,asked.nonce==shown else {return}
    let w=min(540,width-40),room=w-60
    struct Line {let text:String,size:Int,color:Int,face:Typeface,step:Int,mark:Bool}
    var lines=[Line]()
    func add(_ text:String,_ size:Int,_ color:Int,_ face:Typeface = .regular,step:Int,after:Int=0,mark:Bool=false) {
        let parts=wrapped(text,room,{gpu.measure($0,size,face:face)})
        for (i,part) in parts.enumerated() {
            lines.append(Line(text:part,size:size,color:color,face:face,step:step+(i==parts.count-1 ? after:0),mark:mark && i==0))
        }
    }
    if !asked.description.isEmpty {add(asked.description,13,ink,step:18,after:12)}
    add(asked.wants,13,ink,.semibold,step:18,after:8)
    for grant in asked.ordered {
        add((grant.new ? "New: ":"")+grant.title,13,grant.new ? alarm:ink,.medium,step:18,mark:true)
        if !grant.more.isEmpty {add(grant.more,12,ink,step:16)}
        add("Its reason: “"+grant.reason+"”",12,muted,step:16,after:10)
    }
    if asked.atLogin {add("It starts by itself when you log in.",12,muted,step:16)}
    let title=wrapped(asked.title,w-100,{gpu.measure($0,16,face:.semibold)})
    let head=max(78,34+title.count*21+22),foot=94
    let content=lines.reduce(0){$0+$1.step}
    let view=min(content,max(60,height-Metric.barHeight-24-head-foot))
    questionLimit=max(0,content-view)
    questionScroll=min(questionScroll,questionLimit)
    let b=Box((width-w)/2,max(Metric.barHeight+8,(height-head-view-foot)/2),w,head+view+foot)
    // It stays until it is answered. A click beside it, such as the second one of a double-click, changes nothing.
    button(full){}
    sheet(b);button(b){}
    emblem(asked.face,b.x+44,b.y+42,56)
    for (i,text) in title.enumerated() {gpu.text(text,b.x+78,b.y+33+i*21,16,ink,face:.semibold)}
    gpu.text(gpu.fitted("Version "+asked.version+(asked.author.isEmpty ? "":"  ·  Author: "+asked.author),w-100,12),b.x+78,b.y+34+title.count*21,12,muted)
    let area=Box(b.x+20,b.y+head,w-40,view)
    gpu.clipped(area) {
        var y=area.y-questionScroll
        for line in lines {
            if line.mark {gpu.rect(Box(area.x+1,y+7,4,4),line.color,2)}
            gpu.text(line.text,area.x+12,y+9,line.size,line.color,face:line.face)
            y+=line.step
        }
    }
    scrollIndicator(area,questionScroll,questionLimit,inside:true){questionScroll=$0}
    let complete=questionScroll>=questionLimit
    gpu.text(complete ? "Pacific can’t check who made it. Install only what you trust.":"Scroll down to see everything.",b.x+32,b.bottom-68,12,muted)
    let yes=asked.old.isEmpty ? "Install":asked.old==asked.version ? "Replace":"Change"
    smallButton(b.child(w-226,b.h-46,96,28),"Cancel"){answered=asked.nonce;shown="";overlay="";tell("cancel")}
    smallButton(b.child(w-122,b.h-46,102,28),yes,enabled:complete,primary:true){
        // The second click of a double-click on “Install…” is not an answer.
        guard frame_time()-shownAt>0.7 else {return}
        answered=asked.nonce;shown="";overlay=""
        tell("confirm",asked.nonce)
        if page != "settings" || pane != "extensions" {settingsPage("extensions")}
    }
}

func extensionMenuRows()->[PrefRow] {
    let entries=barExtensions
    guard !entries.isEmpty else {return [paneLink("extensions","Manage extensions")]}
    return entries.map{item in {row in
        let name="extension:"+item.id
        emblem(item.face,row.x+25,row.cy,23)
        let enabled = !barItemLayout.hidden.contains(name)
        option(row.child(30,0,row.w-30,row.h),gpu.fitted(item.name,row.w-113,13),enabled) {
            toggleBarVisibility(name)
        }
    }}
}
