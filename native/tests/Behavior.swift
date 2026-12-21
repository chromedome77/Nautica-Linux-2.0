import PacificNativeKit
import Glibc
import FoundationEssentials
@_silgen_name("prctl") private func disableTestDump(_ option:Int32,_ a:UInt,_ b:UInt,_ c:UInt,_ d:UInt)->Int32
precondition(disableTestDump(4,0,0,0,0)==0)

let root=CommandLine.arguments[1]
let storage=NativeVolume(root)
let path="Documents/Notes.txt"
let text="Héllo, 世界 👋\n"
precondition(storage.available && storage.save(text,at:path))
precondition(storage.load(path)==text)
precondition(!storage.save("replacement",at:path))
precondition(!storage.save("replacement",at:path,previous:"older"))
precondition(storage.save("new",at:path,previous:text))
precondition(!storage.save("conflict",at:path,previous:text))
precondition(storage.load(path)=="new")
precondition(storage.save("",at:"Preferences.txt"))
precondition(storage.load("Preferences.txt")=="")
precondition(storage.save("list\t1\n",at:"Preferences.txt",previous:""))
precondition(storage.createFolder("Documents","Drafts"))
precondition(!storage.createFolder("Documents","../escape"))
precondition(storage.move(path,to:"Documents/Drafts",name:"Memo.txt"))
precondition(storage.list("Documents").map{$0.name}==["Drafts"])
precondition(storage.move("Documents/Drafts",to:"Trash",name:"Drafts"))
precondition(!storage.save("new",at:"Trash/Drafts/File.txt"))
precondition(storage.load("Trash/Drafts/Memo.txt")=="new")
precondition(storage.move("Trash/Drafts/Memo.txt",to:"Desktop",name:"New.txt"))
precondition(storage.save(text,at:path))
precondition(!storage.move("Desktop/New.txt",to:"Documents",name:"Notes.txt"))
precondition(storage.load("Desktop/New.txt")=="new")
precondition(symlink("../Desktop",root+"/Documents/Link")==0)
precondition(symlink("../Desktop/New.txt",root+"/Documents/Link.txt")==0)
precondition(storage.load("Documents/Link/New.txt")==nil)
precondition(storage.load("Documents/Link.txt")==nil)
precondition(!storage.save(text,at:"Documents/Link/New.txt",previous:"new"))
precondition(!storage.save(text,at:"Documents/Link.txt"))
for invalid in ["file.txt","Documents/../x.txt","Desktop/.hidden.txt","Documents/launch.desktop","Desktop/test\n.txt","/Desktop/test.txt"] {
    precondition(!storage.save("test",at:invalid))
}
precondition(!storage.save("a\0b",at:"Documents/Test.txt"))
precondition(!storage.save(String(repeating:"x",count:NativeVolume.limit+1),at:"Desktop/Big.txt"))
let buffer=TextBuffer("the Cat and the cat")
precondition(buffer.hits("caT")==[4..<7,16..<19])
buffer.selectWord(5)
precondition(buffer.selected=="Cat")
buffer.insert("dog")
precondition(buffer.text=="the dog and the cat")
buffer.undo()
precondition(buffer.text=="the Cat and the cat")
buffer.redo()
buffer.move(0)
buffer.delete()
precondition(buffer.text=="the dog and the cat")
buffer.select(0..<buffer.chars.count)
buffer.insert("🧑‍💻")
precondition(buffer.caret==1)
buffer.delete()
for x in "Hello" {buffer.insert(String(x))}
buffer.undo()
precondition(buffer.text.isEmpty)
buffer.redo()
precondition(buffer.text=="Hello")
buffer.move(2)
buffer.insert("!")
precondition(!buffer.canRedo && buffer.text=="He!llo")
precondition(Arithmetic.evaluate("2+3*4")==14)
precondition(Arithmetic.evaluate("(-3 + 4.5) * 4/2 ")==3)
for invalid in ["1/0","2++3","(2*3","4 *","1.2.3+1","1+2 leftover","1 2+3","plain","4"] {
    precondition(Arithmetic.evaluate(invalid)==nil)
}
print("Passed storage, conflict handling, text editing, search and arithmetic checks.")

var tabs=FolderTabs()
tabs.visit("Desktop");tabs.create("Documents")
tabs.visit("Documents/Drafts");tabs.step(-1)
precondition(tabs.current.location=="Documents")
tabs.select(0);tabs.step(-1)
precondition(tabs.current.location=="home")
tabs.move(1,0);tabs.step(1)
precondition(tabs.current.location=="Documents/Drafts")
tabs.close(0);tabs.close(0)
precondition(tabs.tabs.count==1 && tabs.index==0)
var bar=FolderToolbar()
bar.place("Connect",at:1)
bar.place("Space",at:nil)
precondition(bar.items[1]=="Connect" && !bar.items.contains("Space"))
precondition(FolderToolbar(bar.saved).items==bar.items)
precondition(FolderToolbar("Unknown|Unknown").items==FolderToolbar.standard)
precondition(serverAddress("smb://nas.local/Files"))
for bad in ["smb://","file:///usr","smb://user:secret@nas","smb://host/../etc","smb://net\naddress"] {precondition(!serverAddress(bad))}
precondition(Widget.allCases.count==21)
precondition(Widget.allCases.filter{$0.group == .optional}.count==6)
precondition(Set(Widget.allCases.map{$0.symbol}).count==21)
let display=WidgetLayout(.display,x:21,y:20,scale:2)
precondition(display.bounds==Box(21,20,598,428))
precondition(display.brightness==Box(50,121,540,44))
for i in 0...2 {precondition(display.displayMode(i)==Box(95+i*189,193,72,72))}
let battery=WidgetLayout(.battery,x:154,y:78,scale:2)
precondition(battery.energy==Box(182,260,52,52))
let weather=WidgetLayout(.weather,x:52,y:114,scale:2)
precondition(weather.bounds==Box(52,114,620,578))
for i in 0...4 {precondition(weather.hour(i).cx==110+i*126 && weather.hour(i).cy==352)}
for widget in Widget.allCases {
    let actual=WidgetLayout(widget,x:0,y:0).bounds
    precondition(actual.w*2==widget.panelSize.0 && actual.h*2==widget.panelSize.1)
}
print("Passed Finder tabs, toolbar, server address and reference widget checks.")

// The reference sizes are independent of the zoom implementation.
let normalGallery=Box(163,30,954,615)
let retina=GalleryPreview(Box(35,30,954,495),.weather,.fit,density:2)
precondition(retina.panel.bounds.w==310 && retina.panel.bounds.h==289)
let weatherFit=GalleryPreview(normalGallery,.weather,.fit)
precondition(weatherFit.panel.bounds==Box(439,67,620,578))
precondition(GalleryPreview(Box(163,30,954,607),.weather,.fit).panel.bounds==Box(439,59,620,578))
precondition(display.thumb(perMille:373)==Box(236,122,42,42))
for i in 0...100 {
    let thumb=display.thumb(perMille:i*10)
    precondition((display.brightnessPerMille(thumb.cx-display.brightness.x)+5)/10==i)
}
var checks=0
for w in [656,808,809,810,837,838,954,1440] {
    for h in [380,421,492,495,525,578,606,607,614,615,616,708] {
        let window=Box(9,32,w,h)
        for widget in Widget.allCases {
            for zoom in PreviewZoom.allCases {
                let preview=GalleryPreview(window,widget,zoom)
                let box=preview.panel.bounds,view=preview.viewport
                if zoom == .fit {
                    precondition(box.intersection(view)==box)
                    precondition(preview.overflowX==0 && preview.overflowY==0)
                } else {
                    let multiplier=zoom == .two ? 1:2
                    precondition(box.w*multiplier==widget.panelSize.0 && box.h*multiplier==widget.panelSize.1)
                    let last=GalleryPreview(window,widget,zoom,panX:5000,panY:5000)
                    precondition(last.panel.bounds.right<=view.right && last.panel.bounds.bottom<=view.bottom)
                }
                if let chip=preview.chip {
                    precondition(chip.y>=view.y && chip.bottom<box.y && chip.x==box.x)
                    if zoom == .one {precondition(chip.w==80 && chip.h==25 && box.y-chip.y==33)}
                    if zoom == .two {precondition(chip.w==160 && chip.h==50 && box.y-chip.y==66)}
                }
                checks+=1
            }
        }
    }
}
let screen=Box(0,0,1280,720)
let server=ServerLayout(in:screen)
precondition(server.bounds==Box(410,250,460,219))
precondition(server.field==Box(429,296,422,18))
precondition(server.row(3).bottom==server.list.bottom && server.connect==Box(782,431,69,20))
precondition(server.browse.right<server.connect.x && server.list.bottom<server.actions.y)
precondition(ServerLayout(in:screen,feedback:true).bounds.h==237)
let sheet=ToolbarLayout(in:screen,parent:Box(160,47,960,580))
precondition(sheet.bounds==Box(265,101,750,542))
precondition(sheet.tray==Box(294,498,691,70))
precondition(sheet.choice(19).cx-sheet.bounds.x==541)
precondition(sheet.done==Box(911,601,75,22))
for items in [FolderToolbar.standard,FolderToolbar.available] {
    var edge=sheet.tray.x
    for i in items.indices {
        let slot=sheet.slot(i,items:items)
        precondition(slot.x==edge)
        edge=slot.right
    }
    precondition(edge==sheet.tray.right)
}
let stack=DownloadLayout(mode:.grid,items:5,anchorX:753,dockTop:645,screen:screen)
precondition(stack.bounds==Box(502,393,334,237) && stack.tipX==753 && stack.tipY==640)
precondition(stack.cell(0).cx==567 && stack.cell(5).cx==771 && stack.cell(5).y==522)
for size in [(800,500),(1024,600),(1280,720),(1920,1080),(3840,2160)] {
    let output=Box(0,0,size.0,size.1)
    for dock in [32,44,52,96] {
        let work=DesktopLayout.workArea(output,dock:dock,hidden:false)
        for id in ["settings","files","weather","widgets","textedit","pictures","portal"] {
            let initial=DesktopLayout.window(id,in:work)
            let moved=DesktopLayout.constrained(initial.offset(1500,1500),to:work)
            precondition(moved.intersection(work)==moved)
            let resized=DesktopLayout.resize(id,frame:moved,in:work,right:5000,bottom:5000)
            precondition(resized.intersection(work)==resized && resized.right==work.right && resized.bottom==work.bottom)
        }
        for mode in StackStyle.allCases {
            for x in [58,work.cx,work.right-58] {
                for items in [0,1,5,21,500] {
                    let panel=DownloadLayout(mode:mode,items:items,anchorX:x,dockTop:work.bottom,screen:output)
                    precondition(panel.bounds.intersection(work)==panel.bounds)
                    for i in 0..<panel.count {
                        let r=panel.cell(i)
                        precondition(r.intersection(work)==r)
                    }
                }
            }
        }
    }
}
for sidebar in [148,176,258] {
    for width in 710...1200 {
        let window=Box(0,0,width,380)
        let detail=FinderLayout(window,sidebar:sidebar).inspector(360)
        let layout=FinderLayout(Box(0,0,width-detail,380),sidebar:sidebar)
        precondition(detail>=160 && layout.body.w>=280 && layout.nameCell(0,columns:false).w>=114)
    }
}
print("Passed \(checks) gallery zoom checks, server and toolbar bounds, Dock stacks and resize checks.")

var tags=FolderTags("Red|Orange|Red|invalid")
precondition(tags.saved=="Red|Orange" && tags.tint=="Orange")
tags.toggle("Orange")
precondition(tags==FolderTags("Red"))
var codes=["group:Desktop/A":"leaf","local:Desktop/A/Note.txt":"Blue","group:Desktop/AA":"star"]
FolderTags.move(&codes,from:"Desktop/A",to:"Documents/B")
precondition(codes==["group:Documents/B":"leaf","local:Documents/B/Note.txt":"Blue","group:Desktop/AA":"star"])
precondition(FirewallForm.ports(" 22,  80 - 443,  65535 ")=="22,80:443,65535")
for bad in ["0","1,,2","21–0","4:3","65536","*:2","１２","1-2-3","4,","  ","1,2,3,4,5,6,7,8,9,10,11,12,13,14:15,16"] {
    precondition(FirewallForm.ports(bad)==nil)
}
let token="123456789012345678901234"
precondition(FirewallReport([["status",token,"unknown","yes","DROP","yes","1","1","","","unknown"]])?.editable==false)
let networkHeader=["status",token,"on","1",""]
let network=NetworkReport([networkHeader,["service","42","USB-C","Ethernet"],["value","active4","192.0.2.10/24"],["value","method4","auto"],["value","gateway4","192.0.2.1"],["access","p","Guest","Open","2"],["access","q","Guest","Open","10"]])!
precondition(network.nearby.count==1 && network.nearby[0].id=="q")
var config=NetworkDraft(network.services[0])
config.method("4","manual")
precondition(config["mask"]=="255.255.255.0" && config["router4"]=="192.0.2.1" && config.problem==nil)
config["mask"]="255.0.255.0"
precondition(config.problem != nil)
config.method("4","auto")
precondition(config.changed.isEmpty)
for size in [(720,480),(800,450),(1024,600),(1280,720),(1920,1080)] {
    let screen=Box(0,0,size.0,size.1)
    let layout=NetworkLayout(screen)
    precondition(layout.bounds.intersection(screen)==layout.bounds && layout.body.right==layout.bounds.right-20)
    precondition(layout.body.x==layout.sidebar.right+20 && layout.footer.bottom==layout.bounds.bottom)
    for custom in [true,false] {
        let form=FirewallForm.bounds(in:screen,custom:custom)
        precondition(form.intersection(screen)==form && form.w==540 && form.h==(custom ? 385:335))
    }
}
print("Passed folder tint, nested moves, firewall forms, NetworkManager drafts and sheet bounds.")

for work in [Box(0,30,720,390),Box(12,45,850,495),Box(0,30,1280,615),Box(0,30,1440,800)] {
    let panel=ComputerLayout(ComputerLayout.window(in:work))
    precondition(panel.bounds.intersection(work)==panel.bounds && panel.screen.bottom<panel.y(329)-10)
    precondition(panel.more.bottom<panel.report.y && panel.report.bottom<panel.bounds.bottom)
    let report=ReportLayout(DesktopLayout.window("report",in:work))
    precondition(report.header.bottom==report.content.y && report.content.bottom==report.footer.y)
    let settings=SettingsLayout(work)
    let search=settings.categorySearch
    precondition(search.x-work.x==9 && search.w==205 && search.right==settings.list.right-9 && search.bottom<settings.list.y)
    let group=SettingsGroup(settings.content,7,pitch:41)
    for n in 1..<7 {
        precondition(group.row(n-1).bottom==group.row(n).y && group.separator(n).w==group.box.w-26)
    }
}
let reportHead=["status",token,"0",""]
let fixture=[reportHead,["volume","1000","400","550"],["screen","DP-1","Display","27","1","1","normal","0","0"],
             ["mode","1920","1080","60","1"],["mode","1920","1080","75","0"],["mode","1280","720","59.94","0"]]
let info=MachineInfo(fixture)!
precondition(info.outputs[0].resolutions==[1,2] && info.outputs[0].rates==[1,0] && info.outputs[0].active.hertz=="75 Hertz")
precondition(MachineInfo(Array(fixture.prefix(4)))==nil)
precondition(MachineInfo([reportHead,["volume","1000","400","800"]])==nil)
print("Passed the wider search field, grouped rows, compact About, System Report and display modes.")

let gridReference=DownloadLayout(mode:.grid,items:5,anchorX:832,dockTop:702,screen:Box(0,0,1280,720))
precondition(gridReference.bounds.w==334 && gridReference.bounds.h==237)
let fanReference=DownloadLayout(mode:.fan,items:12,anchorX:360,dockTop:890,screen:Box(0,0,900,900))
precondition(fanReference.count==12 && fanReference.cell(11).x-fanReference.cell(0).x==98)
let notice=NotificationLayout(Box(0,0,586,840))
precondition(notice.screen.w==248 && notice.screen.h==155 && notice.row(4).bottom<=notice.group.bottom)
for corner in ["top left","top right","bottom left","bottom right"] {
    precondition(notice.sample(corner,size:"regular").intersection(notice.screen)==notice.sample(corner,size:"regular"))
}
let domain="org.pacific.finder",preferences=try PacificPreferences(root:root)
let sample:PacificPreferences.Values=["Config":.dictionary(["text":.string("Pacific"),"number":.integer(42),"flag":.boolean(true),"ratio":.real(1.25),
    "data":.data(Data([0,1,2])),"when":.date(Date(timeIntervalSince1970:1700000000)),"paths":.array([.string("Documents"),.real(1.0),.integer(1)])])]
for xml in [true,false] {
    let encoded=try PacificPreferences.encode(sample,xml:xml)
    let decoded=try PacificPreferences.decode(encoded)
    precondition(sample==decoded)
}
preferences.defaults=["test":.string("default")]
try preferences.update("org.pacific.global"){$0["test"] = .string("global")}
let globalTest=try preferences.value("test",in:domain)
precondition(globalTest == .string("global"))
var notifications=0
preferences.changed={_,keys in notifications+=keys.count}
try preferences.update(domain){$0["test"] = .boolean(false)}
let other=try PacificPreferences(root:root)
try other.update(domain){$0["second"] = .integer(9)}
try preferences.update(domain){$0["third"] = .string("added")}
let after=try preferences.values(domain)
precondition(after.count==3 && notifications==3)
preferences.overrides["test"] = .boolean(true)
let runtime=try preferences.value("test",in:domain)
precondition(runtime == .boolean(true))
do {try preferences.update("../bad"){$0["x"] = .integer(42)};fatalError()}catch PreferenceError.invalidDomain {}
precondition(symlink("../Preferences.txt",root+"/Preferences/org.pacific.link.plist")==0)
do {try preferences.update("org.pacific.link"){$0["x"] = .integer(42)};fatalError()}catch PreferenceError.unsafeFile {}
do {_=try PacificPreferences.decode(Data(repeating:0,count:262145));fatalError()}catch PreferenceError.invalidValue {}
precondition(symlink("../Desktop/New.txt",root+"/Downloads/link.png")==0)
precondition(storage.openImage("Downloads/link.png")==(-1))
print("Passed fan, grid, notifications, plist formats, preference domains, merge, events and file safety checks.")

let maliciousIcons=IconSelection(["iconTheme":"../../etc","icon.finder":"https://example.org","icon.portal":"Tela-circle"])
precondition(maliciousIcons.preferences.isEmpty)
precondition(IconRole.allCases.count==21 && IconPack.allCases.count==3)
for pack in IconPack.allCases {
    var choice=IconSelection()
    precondition(choice.theme(.finder,system:pack)==pack)
    choice.pack=pack
    choice.overrides[.folder] = .tela
    let restored=IconSelection(choice.preferences)
    precondition(restored==choice && restored.theme(.folder,system:.whiteSur) == .tela)
    let textures=restored.assets(system:.whiteSur)
    precondition(textures["finder"]==pack.asset(.finder) && textures["portal"]==nil && textures["pk-lock"]==nil)
}
for w in [636,708,844,1366] { for h in [425,454,576,790] {
    let layout=IconPreviewLayout(Box(7,11,w,h))
    for i in IconRole.apps.indices {
        let cell=layout.cell(i)
        precondition(cell.intersection(layout.grid)==cell && cell.w>=100 && cell.h>=70)
        precondition(cell.bottom<=layout.inspector.y && layout.inspector.bottom<=layout.footer.y)
    }
}}
print("Passed icon set, per-role override, protected glyph and picker bounds checks.")

// Desktop, Finder, TextEdit and submenus share dimensions, clipping and navigation.
let menuScreen=Box(4,30,1272,686)
let desktopMenuLayout=MenuLayout(screen:menuScreen,x:171,y:201,width:206,
    heights:[22,22,22,11,22,22,11,22,22,22,11,22,11,22,22])
precondition(desktopMenuLayout.frame==Box(171,201,206,296))
precondition(desktopMenuLayout.rows[0]==Box(177,206,194,22))
let finderMenuLayout=MenuLayout(screen:menuScreen,x:1279,y:710,width:201,
    heights:[22,11,22,22,11,22,22,11,22,22,22,11,22])
precondition(finderMenuLayout.frame==Box(1075,464,201,252))
let childMenu=MenuLayout(screen:menuScreen,x:0,y:660,width:170,heights:[22,22,22,22],parent:finderMenuLayout.frame)
precondition(childMenu.frame.right==finderMenuLayout.frame.x+1 && childMenu.frame.bottom==716)
precondition(MenuLayout.next(-1,by:-1,enabled:[false,true,false])==1)
precondition(MenuLayout.next(1,by:1,enabled:[false,true,false,true])==3)
precondition(MenuLayout.next(0,by:1,enabled:[false,false]) == -1)
for dark in [false,true] {
    for name in ["blue","purple","pink","red","orange","yellow","green","slate"] {
        let menu=MenuColors(dark:dark,accent:Palette(dark:dark).accent(name),overWindow:true,opaque:false,contrast:false)
        precondition(menu.background.opacity==1 && !menu.useWallpaper)
        let fg=MenuColors.luminance(menu.selected),bg=MenuColors.luminance(menu.highlight)
        precondition((max(fg,bg)+0.05)/(min(fg,bg)+0.05)>=4.5)
        let surface=MenuColors.luminance(menu.background.rgb),label=MenuColors.luminance(menu.text)
        precondition((max(surface,label)+0.05)/(min(surface,label)+0.05)>=10)
        precondition(!MenuColors(dark:dark,accent:0,overWindow:false,opaque:true,contrast:false).useWallpaper)
    }
}
print("Passed menu geometry, keyboard navigation and contrast in 16 theme/accent combinations.")
let styled=TextBuffer("Hello & <world>\nCafé 👋")
styled.select(0..<5);styled.format(1)
styled.select(3..<8);styled.format(2)
let html=RichText.encode(styled)
let rich=RichText.decode(html)!
precondition(rich.text==styled.text && rich.styles==styled.styles && rich.styles[3]==3)
rich.select(0..<5);rich.format(4);rich.undo()
precondition(rich.styles==styled.styles)
rich.redo();precondition(rich.styles[0]==5)
precondition(RichText.decode("<strong>bad</i>")==nil && RichText.decode("<img src='file:///tmp/a'>")==nil)
precondition(RichText.decode("<script>doSomething()</script>")==nil)
precondition(storage.save(html,at:"Documents/Draft.html") && storage.load("Documents/Draft.html")==html)
precondition(storage.save("let x = 42",at:"Documents/Code.swift"))
let codeTokens=SyntaxToken.scan(Array("let x = 42 // comment"))
precondition(codeTokens[0] == .keyword && codeTokens[8] == .number && codeTokens[11] == .comment)
precondition(SyntaxToken.scan(Array("<b>a</b>"),html:true)[1] == .tag)
print("Passed styled selections, HTML round trip, inert markup, syntax and document checks.")
let correction=TextBuffer("a bad end")
correction.select(6..<9);correction.format(2)
correction.select(0..<9);precondition(correction.replaceSelection("a better end"))
precondition(correction.styles.suffix(3)==[2,2,2])
correction.undo()
precondition(correction.text=="a bad end" && correction.styles.suffix(3)==[2,2,2])
let monitor=ActivitySample([["10","2048","400","0"],["2","service","System","30","1024","4"],["1","App","Me","40","100","1"]])!
precondition(monitor.used==1648 && monitor.processes.count==2)
precondition(monitor.list(search:"APP",column:1,descending:true).first?.pid==1)
precondition(monitor.list(search:"",column:4,descending:true).first?.pid==2)
precondition(monitor.list(search:"",column:2,descending:true).first?.owner=="System")
precondition(ActivitySample([["0","0","42","0"]])==nil)
print("Activity Monitor search, sorting and sample validation passed.")
let musicURL=URL(fileURLWithPath:root+"/Music/Track.wav")
try! Data([0x41,0x42]).write(to:musicURL)
precondition(storage.tracks()==["Track.wav"] && storage.load("Music/Track.wav")==nil)
print("Audio track listing and text isolation passed.")
