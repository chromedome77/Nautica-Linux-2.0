import PacificNativeKit
import Glibc
import FoundationEssentials
@_silgen_name("prctl") private func disableTestDump(_ option:Int32,_ a:UInt,_ b:UInt,_ c:UInt,_ d:UInt)->Int32
precondition(disableTestDump(4,0,0,0,0)==0)

let root=CommandLine.arguments[1]
do {
    func release(_ version:String,_ build:String)->NativeRelease? {
        let info=["CFBundleIdentifier":"org.pacific.desktop","CFBundleShortVersionString":version,
                  "CFBundleVersion":build,"CFBundleDeveloperName":"Studio"]
        return NativeRelease(try! PropertyListEncoder().encode(info))
    }
    let first=release("2.5.8","99.2")!,next=release("2.5.8","100.1")!
    precondition(next.package=="2.5.8-100.1" && next.details.contains("Version 2.5.8 (Build 100.1)\nStudio"))
    precondition(next.newer(than:first) && !first.newer(than:next) && !next.newer(than:next))
    precondition(release("2.5.8","100.2")!.newer(than:next) && release("2.6.0","1")!.newer(than:next))
    precondition(release("2.5","1")==nil && release("2.5.8","10..2")==nil && release("2.5.8","10x")==nil)
    precondition(NativeRelease(Data())==nil && NativeRelease.read(root+"/missing.plist")==nil)
}
let storage=NativeVolume(root)
do {
    let face=root+"/.art-profile",first=[UInt8](repeating:43,count:65536),second=[UInt8](repeating:91,count:65536)
    precondition(storage.profilePicture()==nil && !storage.setProfilePicture([0]))
    precondition(storage.setProfilePicture(first) && NativeVolume(root).profilePicture()==first)
    precondition(NativeVolume.profilePreview(at:face)==first)
    var mode=stat()
    precondition(lstat(face,&mode)==0 && mode.st_mode & 0o777==0o600)
    precondition(!storage.setProfilePicture(first+[0]) && storage.profilePicture()==first)
    precondition(storage.setProfilePicture(second) && storage.profilePicture()==second)
    precondition(chmod(face,0o700)==0 && storage.profilePicture()==nil)
    precondition(chmod(face,0o600)==0 && link(face,face+".copy")==0 && storage.profilePicture()==nil)
    precondition(storage.setProfilePicture(nil) && storage.profilePicture()==nil)
    precondition(symlink(face+".copy",face)==0 && storage.profilePicture()==nil)
    precondition(NativeVolume.profilePreview(at:face)==nil)
    precondition(storage.setProfilePicture(first) && storage.profilePicture()==first)
    precondition((try! Data(contentsOf:URL(fileURLWithPath:face+".copy")))==Data(second))
    precondition(unlink(face+".copy")==0 && storage.setProfilePicture(nil))
    precondition(mkfifo(face,0o600)==0 && storage.profilePicture()==nil && storage.setProfilePicture(nil))
    precondition(storage.setProfilePicture(nil))
}
// Paste reads the clipboard's pictures; the folder itself is no place that is listed, and nothing below it counts.
mkdir(root+"/Clipboard",0o700);mkdir(root+"/Clipboard/x",0o700);mkdir(root+"/Other",0o700)
fclose(fopen(root+"/Clipboard/a.png","w"));fclose(fopen(root+"/Clipboard/x/a.png","w"));fclose(fopen(root+"/Other/a.png","w"))
precondition(storage.exists("Clipboard/a.png") && !storage.exists("Clipboard/x/a.png") && !storage.exists("Other/a.png") && !NativeVolume.roots.contains("Clipboard"))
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
do {
    let words=TextBuffer("cafe\u{301},  two_3\nlast")
    precondition(words.wordEdge(backward:true)==0 && words.wordEdge(backward:false)==4)
    words.move(4)
    words.move(words.wordEdge(backward:false),extend:true)
    precondition(words.selected==",  two_3")
    words.delete(to:words.wordEdge(backward:true))
    precondition(words.text=="café\nlast")
    words.undo()
    words.delete(to:words.wordEdge(backward:true))
    precondition(words.text=="café,  \nlast")
    words.undo()
    words.move(words.chars.count)
    words.delete(to:words.wordEdge(backward:true))
    precondition(words.text=="café,  two_3\n")
    words.undo()
    precondition(words.wordEdge(backward:false)==words.chars.count)
}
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
precondition(Widget.allCases.count==26)
precondition(Widget.allCases.filter{$0.group == .optional}.count==6)
precondition(Set(Widget.allCases.map{$0.symbol}).count==26)
precondition(Set(Widget.allCases.filter{$0.works}.map{$0.rawValue})==["Wi-Fi","Bluetooth","Focus","Stage Manager","Display","Sound","Accessibility Shortcuts","Battery","Fast User Switching","Clock","Spotlight","VPN","Weather","Calendar","Reminders","System Monitor","Storage","Now Playing","Notes"])
let display=WidgetLayout(.display,x:21,y:20,scale:2)
precondition(display.bounds==Box(21,20,598,428))
precondition(display.brightness==Box(50,121,540,44))
for i in 0...2 {precondition(display.displayMode(i)==Box(95+i*189,193,72,72))}
let battery=WidgetLayout(.battery,x:154,y:78,scale:2)
precondition(battery.energy==Box(182,260,52,52))
for (bytes,text) in [(0,"0 bytes"),(1,"1 byte"),(999,"999 bytes"),(1000,"1 KB"),(12_345,"12 KB"),(999_499,"999 KB"),(999_500,"1 MB"),(10_000_000,"10 MB"),(9_760_000,"9.8 MB"),
                     (999_960_000,"1 GB"),(3_450_000_000,"3.45 GB"),(5_000_000_000_000,"5 TB"),(Int.max,"9223372.04 TB")] {precondition(FileSize.text(bytes)==text,"\(bytes) \(FileSize.text(bytes))")}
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
precondition(stack.bounds==Box(442,342,394,288) && stack.tipX==753 && stack.tipY==640)
precondition(stack.cell(0).cx==517 && stack.cell(4).cx==639 && stack.cell(4).y==493)
// A new document, another app and a return from Stage Manager share the same placement.
do {
    for work in [Box(66,30,1214,770),Box(0,30,1920,984),Box(66,30,894,610)] {
        for ids in [["textedit","textedit","files"],["math","files"],["files","files"],["terminal","terminal"]] {
            var open=[Box]()
            for id in ids {
                let usual=DesktopLayout.window(id,in:work)
                let minimum=id=="terminal" || id=="math" ? (usual.w,usual.h):DesktopLayout.least(id)
                let b=DesktopLayout.opening(usual,in:work,among:open,minimum:minimum)
                if open.isEmpty {
                    precondition(b.cx==usual.cx && b.cy==usual.cy)
                    if usual.w<work.w {precondition(b==usual)}
                }
                precondition(!open.contains(b) && b.intersection(work)==b)
                precondition(b.w>=min(usual.w,minimum.0) && b.h>=min(usual.h,minimum.1))
                open.append(b)
            }
            for b in open {
                // Any one can be clicked, regardless of the order of the windows.
                precondition((b.x+32..<b.right-32).contains{x in
                    !open.contains{$0 != b && $0.inset(-DesktopLayout.gripOutside).has(x,b.y+16)}
                })
            }
        }
    }
    let tiny=Box(8,30,300,180)
    precondition(DesktopLayout.opening(tiny,in:tiny,among:[tiny],minimum:(454,320))==tiny)
}
// Every border resizes. Left and top move the frame. Nothing gets smaller than the app allows or leaves the work area.
do {
    let work=Box(0,30,1440,800),start=Box(300,200,800,500)
    precondition(DesktopLayout.resize("files",from:start,edges:.left,dx:-100,dy:0,in:work)==Box(200,200,900,500))
    precondition(DesktopLayout.resize("files",from:start,edges:[.left,.top],dx:500,dy:400,in:work)==Box(390,340,710,360))
    precondition(DesktopLayout.resize("files",from:start,edges:[.right,.bottom],dx:5000,dy:5000,in:work)==Box(300,200,1140,630))
    precondition(DesktopLayout.resize("files",from:start,edges:.top,dx:0,dy:-5000,in:work)==Box(300,30,800,670))
    // Corners win over sides, the controls near the corners keep their clicks, and the border reaches past the frame.
    func edges(_ x:Int,_ y:Int)->WindowEdges? {DesktopLayout.grips(start).last{$0.0.has(x,y)}?.1}
    precondition(edges(296,400) == .left && edges(1103,400) == .right && edges(600,196) == .top && edges(600,702) == .bottom)
    precondition(edges(296,197) == [.left,.top] && edges(1102,701) == [.right,.bottom] && edges(310,201) == [.left,.top])
    precondition(edges(320,220)==nil && edges(305,205)==nil)
    precondition(WindowEdges([.left,.bottom]).pointer=="nesw-resize" && WindowEdges.top.pointer=="ns-resize")
}
for size in [(800,500),(1024,600),(1280,720),(1920,1080),(3840,2160)] {
    let output=Box(0,0,size.0,size.1)
    for dock in [32,44,52,96] {
        let work=DesktopLayout.workArea(output,dock:dock,hidden:false)
        for id in ["settings","files","weather","widgets","textedit","pictures"] {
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
                    if mode == .grid {
                        precondition(panel.count<=20 && panel.columns<=5 && panel.cell(0).y>=panel.bounds.y+44)
                        precondition(panel.cell(panel.count-1).bottom<=panel.bounds.bottom-32)
                    }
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
        // The divider of the column view follows the pointer and never squeezes a column away.
        let usual=FinderLayout(window,sidebar:sidebar),body=usual.body,least=min(160,body.w/3)
        precondition(usual.detail.w==min(260,body.w/3))
        for wish in [-50,0,200,300,500,5000] {
            let l=FinderLayout(window,sidebar:sidebar,lastColumn:wish)
            precondition(l.detail.right==body.right && l.detail.w>=least && l.detail.x-l.parents.right>=least)
            precondition(l.nameCell(0,columns:true).right+2==l.detail.x && l.detailWidth(l.detail.w)==l.detail.w)
            if (least...(body.w-l.parents.w-least)).contains(wish) {precondition(l.detail.w==wish)}
        }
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
let sharedFolder=OtherPlace.path("Projects/Field Notes")
var marks=[sharedFolder:"Red",sharedFolder+"/Logs":"star",sharedFolder+" 2":"Blue","group:Documents/Field Notes":"leaf"]
let originalMarks=marks
FolderTags.move(&marks,from:sharedFolder,to:sharedFolder+" A")
precondition(marks[sharedFolder]==nil && marks[sharedFolder+" A/Logs"]=="star" && marks[sharedFolder+" 2"]=="Blue")
FolderTags.move(&marks,from:sharedFolder+" A",to:"Trash/Field Notes 2")
precondition(marks["group:Trash/Field Notes 2"]=="Red" && marks["group:Trash/Field Notes 2/Logs"]=="star")
FolderTags.move(&marks,from:"Trash/Field Notes 2",to:sharedFolder)
precondition(marks==originalMarks)
var openers=["other:Pacific-Hybrid/Projects/Cook/Entry.swift":"local.pacific.Swift.desktop",
             "other:Pacific-Hybrid/Projects/Cooker/Entry.swift":"builtin"]
FolderTags.move(&openers,from:"Pacific-Hybrid/Projects/Cook",to:"Pacific-Hybrid/Projects/App Cook")
FolderTags.move(&openers,from:"Pacific-Hybrid/Projects/App Cook/Entry.swift",to:"Pacific-Hybrid/Projects/App Cook/Cook.swift")
precondition(openers==["other:Pacific-Hybrid/Projects/App Cook/Cook.swift":"local.pacific.Swift.desktop",
                       "other:Pacific-Hybrid/Projects/Cooker/Entry.swift":"builtin"])
precondition(FirewallForm.ports(" 22,  80 - 443,  65535 ")=="22,80:443,65535")
for bad in ["0","1,,2","21–0","4:3","65536","*:2","１２","1-2-3","4,","  ","1,2,3,4,5,6,7,8,9,10,11,12,13,14:15,16"] {
    precondition(FirewallForm.ports(bad)==nil)
}
for (text,value,bits) in [("203.0.113.5","203.0.113.5",0),("203.0.113.77/24","203.0.113.0/24",8),("10.1.2.3/32","10.1.2.3",0),("10.9.9.9/9","10.0.0.0/9",23),("2001:DB8:0::1/64","2001:db8::/64",64),("fe80::1","fe80::1",0)] {
    let one=FirewallAddress.read(text);precondition(one?.value==value && one?.bits==bits,text)
}
for bad in ["","1.2.3","1.2.3.4/0","1.2.3.4/33","1.2.3.4/","1.2.3.4/+8","01.2.3.4","256.1.1.1","::ffff:1.2.3.4","::1/129","a b","1.2.3.4;id","/24"] {precondition(FirewallAddress.read(bad)==nil,bad)}
precondition(FirewallAddress.list("1.1.1.1, 1.1.1.1,10.0.0.0/8")?.map{$0.value}==["1.1.1.1","10.0.0.0/8"] && FirewallAddress.list("1.1.1.1,")==nil)
precondition(FirewallAddress.size(8)=="256 addresses" && FirewallAddress.size(16)=="65,536 addresses" && FirewallAddress.size(0)=="one address")
var wall=FirewallDraft(who:2);wall.action=1
precondition(wall.problem(networks:"",ipv6:true) != nil);wall.address="203.0.113.9/24"
precondition(wall.problem(networks:"",ipv6:true)==nil && wall.fields==["rule","deny","in","203.0.113.0/24","first","Block 203.0.113.0/24","any"])
precondition(wall.sentence=="Block incoming connections from 203.0.113.0/24 on every port.")
wall.way=1;wall.ports="53, 8000-8010";wall.kind=2;wall.first=false
precondition(wall.fields==["rule","deny","out","203.0.113.0/24","last","Block 203.0.113.0/24","tcp:53,8000:8010","udp:53,8000:8010"])
wall.action=3;precondition(wall.problem(networks:"",ipv6:true) != nil);wall.way=0;precondition(wall.problem(networks:"",ipv6:true)==nil)
wall.address="2001:db8::1";precondition(wall.problem(networks:"",ipv6:false) != nil && FirewallForm.validName(wall.title))
precondition(FirewallDraft(who:1).problem(networks:"",ipv6:true) != nil && !FirewallDraft(who:0).before)
let token="123456789012345678901234"
precondition(FirewallReport([["status",token,"unknown","yes","DROP","yes","1","1","","","unknown"]])?.editable==false)
let networkHeader=["status",token,"on","1",""]
let network=NetworkReport([networkHeader,["service","42","USB-C","Ethernet"],["value","active4","192.0.2.10/24"],["value","method4","auto"],["value","gateway4","192.0.2.1"],["access","p","Guest","Open","2"],["access","q","Guest","Open","10"]])!
precondition(network.nearby.count==1 && network.nearby[0].id=="q")
let radios=NetworkReport([networkHeader]+["Zoo","attic","Far"].enumerated().flatMap{i,name in [["service","\(i)",name,"Wi-Fi"],["value","ssid",name],["value","state",i==0 ? "Connected":"Disconnected"]]}+[["access","a","attic","WPA3","70"],["access","b","Studio","WPA3","40"],["access","c","bakery","Open","20"]])!
precondition(radios.saved.map{$0.name}==["attic","Far","Zoo"] && radios.known.map{$0.name}==["Zoo","attic"] && radios.wifi?.name=="Zoo")
precondition(radios.nearby.map{$0.name}==["bakery","Studio"] && radios.nearby.map{$0.arcs}==[1,2] && radios.signal(radios.known[1])?.arcs==3)
let wireless=NetworkReport([networkHeader,
    ["service","a","Cafe","Wi-Fi"],["value","ssid","Cafe"],
    ["service","b","Home","Wi-Fi"],["value","ssid","Home"],["value","state","Connected"],
    ["value","activeAP","weak"],["value","active4","192.0.2.24/24"],["value","linkSpeed","866.7 Mb/s"],
    ["value","channel","36"],["value","band","5 GHz"],["value","security","WPA3"],
    ["service","c","Away","Wi-Fi"],["value","ssid","Away"],
    ["access","weak","Home","WPA3","21"],["access","strong","Home","WPA3","99"],
    ["access","other","Cafe","Open","45"],["access","new","Park","Open","82"]])!
precondition(wireless.known.map{$0.id}==["b","a"] && wireless.saved.count==3)
precondition(wireless.nearby.map{$0.id}==["new"] && wireless.signal(wireless.wifi!)?.arcs==1)
precondition(wireless.wifi!.wifiDetails.map{$0.1}==["192.0.2.24","36","5 GHz","WPA3","866.7 Mb/s"])
precondition(wireless.known[1].wifiDetails.isEmpty)
let radioLabel=WifiLabel("🌊 (5 GHz)")
precondition(radioLabel.name=="🌊" && radioLabel.suffix=="5 GHz")
precondition(radioLabel.status(wireless.wifi!)=="Connected  ·  WPA3")
precondition(WifiLabel("Studio (2.4 GHz)").status(wireless.wifi!).contains("5 GHz"))
for raw in [" (5 GHz)","Studio (Guest)","5 GHz","Home (6 GHz) 2"] {precondition(WifiLabel(raw).name==raw)}
var ipv6Only=NetworkService("v6","IPv6","Wi-Fi")
ipv6Only.values=["active6":"2001:db8::1/64","state":"Connected","speed":"0"]
precondition(ipv6Only.wifiDetails.map{$0.1}==["2001:db8::1"])
precondition(wireless.services[1].linkSpeed.isEmpty)
print("Passed Wi-Fi ordering, connected signal, link details and missing readings.")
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
        let form=FirewallForm.bounds(in:screen,rule:custom)
        precondition(form.intersection(screen)==form && form.w==540 && form.h==(custom ? 438:250))
    }
}
print("Passed folder tint, nested moves, firewall forms, NetworkManager drafts and sheet bounds.")

for work in [Box(0,30,720,337),Box(0,30,720,390),Box(12,45,850,495),Box(0,30,1280,615),Box(0,30,1440,800)] {
    let panel=ComputerLayout(ComputerLayout.window(in:work))
    precondition(panel.bounds.intersection(work)==panel.bounds && panel.bounds.h==min(400,work.h))
    precondition(panel.screen.y-panel.bounds.y<=36 && panel.screen.bottom<=panel.modelY-24)
    precondition(panel.modelY<panel.typeY && panel.typeY+10<panel.row(0).y)
    for i in 1..<5 {precondition(panel.row(i-1).bottom==panel.row(i).y)}
    precondition(panel.row(4).bottom<panel.more.y && panel.more.cy==panel.report.cy)
    precondition(panel.more.right<panel.report.x && panel.report.right<panel.bounds.right)
    precondition(panel.report.bottom+10<panel.footerY && panel.footerY+8<panel.bounds.bottom)
    let frame=DesktopLayout.window("report",in:work)
    for compact in [true,false] {
        let panel=compact ? DiminutiveTitleBar.content(frame):frame
        let report=ReportLayout(panel,compact:compact)
        let first=report.node(0,offset:0)
        if compact {precondition(first.cy==report.header.cy && first.y>panel.y)}
        else {precondition(first.y>DesktopLayout.lightTarget(DesktopLayout.light(frame,"report",0)).bottom)}
        precondition(report.tree.bottom==panel.bottom-9 && report.tree.right<report.header.x)
        precondition(report.node(1,offset:ReportLayout.rowHeight)==first)
        precondition(report.header.bottom==report.content.y && report.content.bottom==report.footer.y)
    }
    let settings=SettingsLayout(work)
    let search=settings.categorySearch
    precondition(search.x-work.x==9 && search.w==205 && search.right==settings.list.right-9 && search.bottom<settings.list.y)
    for compact in [true,false] {
        let layout=SettingsLayout(work,compact:compact)
        let field=layout.categorySearch,results=layout.results
        precondition(field.y>=work.y+(compact ? 52:0)+8 && field.bottom+8==layout.account.y)
        precondition(layout.account.bottom<layout.row(0).y && field.x==results.bounds.x && field.w==results.bounds.w)
        precondition(results.bounds.y>layout.list.y && results.bounds.bottom<work.bottom)
        let end=layout.revealResult(33,offset:0)
        precondition(end==results.overflow(34) && layout.revealResult(0,offset:end)==0)
        precondition(results.cell(33,scroll:end).bottom==results.bounds.bottom)
    }
    let group=SettingsGroup(settings.content,7,pitch:41)
    for n in 1..<7 {
        precondition(group.row(n-1).bottom==group.row(n).y && group.separator(n).w==group.box.w-26)
    }
}
for scale in [1,2] {
    for height in [19,24,25,26,27] {
        let box=Box(7,31,90,height)
        for (top,bottom) in [(-9,0),(-10,3),(-12,2),(-5,0)] {
            let y=InterfaceFont.controlBaseline(box,scale:scale,top:top*scale,bottom:bottom*scale)
            let above=y+top*scale-box.y*scale,below=box.bottom*scale-y-bottom*scale
            precondition(above>=0 && abs(above-below)<=1)
        }
    }
}
let standard=InterfaceFont(),serif=InterfaceFont(["systemFont":"Noto Serif","systemFontSize":"15","systemFontWeight":"Bold"])
precondition(InterfaceFont(["systemFont":"other","systemFontSize":"100","systemFontWeight":"999"])==standard)
precondition(standard.family==0 && standard.points(13,.regular)==13 && standard.resolve(.button) == .button)
precondition(serif.family==2 && serif.points(13,.regular)==15 && serif.resolve(.regular) == .bold && serif.resolve(.italic) == .boldItalic)
for face in [Typeface.mono,.monoBold] {precondition(serif.points(14,face)==14 && serif.resolve(face)==face)}
let sans=InterfaceFont(["systemFont":"Noto Sans","systemFontSize":"11","systemFontWeight":"Medium"])
precondition(sans.family==1 && sans.points(13,.regular)==11 && sans.resolve(.regular) == .medium && sans.resolve(.bold) == .bold)
let reportHead=["status",token,"0",""]
let fixture=[reportHead,["volume","1000","400","550"],["screen","DP-1","Display","27","1","1","normal","0","0"],
             ["mode","1920","1080","60","1"],["mode","1920","1080","75","0"],["mode","1280","720","59.94","0"]]
let info=MachineInfo(fixture)!
precondition(info.outputs[0].resolutions==[1,2] && info.outputs[0].rates==[1,0] && info.outputs[0].active.hertz=="75 Hertz")
precondition(DisplayOutput.scales.map{info.outputs[0].workspace(at:$0)}==["960 × 540","1097 × 617","1280 × 720","1536 × 864","1920 × 1080"])
for rotation in ["90","270","flipped-90","flipped-270"] {
    var portrait=fixture
    portrait[2][6]=rotation
    precondition(MachineInfo(portrait)!.outputs[0].workspace(at:1.25)=="864 × 1536")
}
precondition(MachineInfo(Array(fixture.prefix(4)))==nil)
precondition(MachineInfo([reportHead,["volume","1000","400","800"]])==nil)
print("Passed the wider search field, grouped rows, compact About, System Report and display modes.")

let gridReference=DownloadLayout(mode:.grid,items:5,anchorX:832,dockTop:702,screen:Box(0,0,1280,720))
precondition(gridReference.bounds.w==394 && gridReference.bounds.h==288)
let fanReference=DownloadLayout(mode:.fan,items:12,anchorX:360,dockTop:890,screen:Box(0,0,900,900))
precondition(fanReference.count==12 && fanReference.cell(11).x-fanReference.cell(0).x==98)
let notice=NotificationLayout(Box(0,0,586,840),showsHeader:false)
precondition(notice.group.y==0 && notice.header.h==0)
precondition(notice.screen.w==248 && notice.screen.h==155 && notice.row(4).bottom<=notice.group.bottom)
for corner in ["top left","top right","bottom left","bottom right"] {
    precondition(notice.sample(corner,size:"regular").intersection(notice.screen)==notice.sample(corner,size:"regular"))
}
do {
    let first=TextDrafts(root)!
    precondition(TextDrafts(root)==nil,"one session at a time has the unsaved texts")
    let draft=TextDraft(title:"Notes.txt",path:"Documents/Notes.txt",location:"Documents",source:"local:Documents/Notes.txt",html:false,saved:"old\n",text:"new\tand\nmore 👋")
    precondition(first.write(draft,1) && first.read(1)!.draft==draft && first.read(1)!.tries==0)
    precondition(first.write(draft,1,tries:1) && first.read(1)!.tries==1 && first.read(2)==nil)
    let empty=TextDraft(title:"Untitled",path:"",location:"Documents",source:"",html:true,saved:"",text:"")
    precondition(first.write(empty,16) && first.read(16)!.draft==empty)
    precondition(!first.write(draft,0) && !first.write(draft,TextDrafts.slots+1) && first.read(TextDrafts.slots+1)==nil)
    var positioned=draft
    positioned.caret=7
    precondition(first.write(positioned,1) && first.read(1)?.draft==positioned)
    positioned.caret=Int.max
    precondition(first.write(positioned,1) && first.read(1)?.draft==draft)
    positioned.caret = -1
    precondition(first.write(positioned,1) && first.read(1)?.draft==draft)
    var bad=draft;bad.title="a\tb"
    precondition(!first.write(bad,2) && first.read(2)==nil)
    bad.title="a";bad.text=String(repeating:"x",count:4*NativeVolume.limit)
    precondition(!first.write(bad,2) && first.read(2)==nil)
    for damage in ["","1\t0\ttext\t9999\t1\ta\t\t\t\nx","2\t0\ttext\t0\t1\ta\t\t\t\nx","1\t0\ttext\t-1\t2\ta\t\t\t\nx","no line"] {
        let fd=open(root+"/Unsaved/3",O_WRONLY|O_CREAT|O_TRUNC,0o600)
        _=damage.withCString{Glibc.write(fd,$0,strlen($0))};close(fd)
        precondition(first.read(3)==nil)
    }
    var parked=empty
    parked.rich=true;parked.closed=true;parked.text="<strong>New</strong>"
    precondition(first.write(parked,17) && first.read(17)?.draft==parked)
    precondition(Set(first.occupied().keys)==[1,3,16,17])
    precondition(first.clear(17) && first.read(17)==nil && !first.clear(0))
    let old="1\t0\ttext\t1\t2\tNote\t\tDocuments\t\naab"
    let legacy=open(root+"/Unsaved/4",O_WRONLY|O_CREAT|O_TRUNC,0o600)
    _=old.withCString{Glibc.write(legacy,$0,strlen($0))};close(legacy)
    precondition(first.read(4)?.draft.text=="ab" && first.read(4)?.draft.closed==false && first.clear(4))
    first.clear(1);first.clear(3)
    precondition(first.read(1)==nil && first.read(16) != nil)
    first.clear(16)
}
precondition(TextDrafts(root) != nil,"the lock ends with its owner")
print("Unsaved texts come back, for one session at a time.")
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

var every=IconSelection()
every.finishes[.finder]=IconFinish(IconStyle(shape:.square,size:80,tint:"red"))
every.restyle([],everyApp:true){$0.light.shape = .circle}
precondition(every.base.light.shape == .circle && every.finish(.finder).light==IconStyle(shape:.circle,size:80,tint:"red") && every.finish(.folder)==IconFinish())
every.restyle([.folder,.terminal]){$0.light.tint="teal"}
precondition(every.finish(.folder).light.tint=="teal" && every.finish(.terminal).light==IconStyle(shape:.circle,tint:"teal") && every.base.light.tint=="none" && every.finish(.pictures).light.tint=="none")
every.restyle([.terminal]){$0.light.tint="none"}
precondition(every.finishes[.terminal]==nil && Set(FolderTags.icons).count==FolderTags.icons.count)
do {
    let tile=LetterSet.deep.mark(.finder),shown=tile.colors(IconStyle(shape:.original,tint:"teal"),dark:true,accent:0xffffff)
    precondition(shown.bg==IconStyle.rgb("teal",accent:0) && shown.bg != tile.bg && shown.fg != shown.bg)
    var plain=IconSelection();plain.letters = .deep
    precondition(plain.face(.finder,system:.whiteSur).mark==nil)
    plain.base.light.shape = .square
    precondition(plain.face(.finder,system:.whiteSur).mark != nil)
}
let maliciousIcons=IconSelection(["iconTheme":"../../etc","icon.finder":"https://example.org","icon.portal":"Tela-circle","icon.terminal":"../finder",
    "icon.folder":"pk-lock","icon.stickies":"Tela-circle","icon.all.style":"circle,900,white,none,none","icon.style.finder":"circle,90,#ffffff,none,none",
    "icon.style.trash":"circle,90,white,none","icon.style.math":"rounded,90,white,none,none|","icon.style.portal":"circle,90,white,none,none"])
precondition(maliciousIcons.preferences.isEmpty && maliciousIcons==IconSelection())
precondition(IconRole.apps.count+IconRole.files.count==IconRole.allCases.count && IconRole.files.count==10 && IconRole.inSets.count==21)
precondition(Set(IconRole.library).count==IconRole.library.count && IconRole.library.count==21*3+2+21+18+7+5+LetterSet.allCases.count)
precondition(IconCollection.finder.pictures().count==18 && IconCollection.cube.pictures().count==5)
precondition(IconCollection.files.pictures().count==45 && IconCollection.apps.pictures().count==72)
let metalFolders=["folder-metal-graphite","folder-metal-silver","folder-metal-midnight","folder-metal-pearl",
                  "folder-metal-weave","folder-metal-violet","folder-metal-copper"]
precondition(IconCollection.files.pictures(matching:"metal")==metalFolders && IconCollection.apps.pictures(matching:"metal").isEmpty)
precondition(IconCollection.all.pictures(matching:"folder midnight blue")==["folder-metal-midnight"])
precondition(IconCollection.files.pictures(matching:"silver brushed")==["folder-metal-silver"])
for pack in IconPack.allCases {
    let usual=IconSelection().asset(.folder,system:pack)
    precondition(usual==pack.asset(.folder) && IconRole.folder.thumbnails(current:usual).contains(usual))
    for name in metalFolders {
        let choice=IconSelection(["icon.folder":name])
        precondition(choice.asset(.folder,system:pack)==name && IconRole.folder.thumbnails(current:name).contains(name))
    }
}
let shapes=IconRole.extensionShapes.map{$0.name}
precondition(IconSelection().asset(.extensionFile,system:.tela)=="extension" && IconRole.extensionFile.thumbnails(current:"extension")==shapes)
precondition(shapes.allSatisfy{ExtensionReport.Face.place(on:$0) != nil} && ExtensionReport.Face.place(on:"finder")==nil)
precondition(IconCollection.files.pictures(matching:"extension circle")==["extension-circle"])
precondition(IconSelection(["icon.extension":"extension-square","iconTheme":"Tela-circle"]).asset(.extensionFile,system:.whiteSur)=="extension-square")
precondition(IconSelection(["icon.extension":"extension-Red"]).overrides.isEmpty)
precondition(IconCollection.all.pictures(matching:"diagonal").count==8)
precondition(IconCollection.finder.pictures(matching:" BLUE  glow ")==["finder-glow"])
precondition(IconCollection.cube.pictures(matching:"finder").isEmpty)
precondition(IconCollection.favorites.pictures(favorites:["cube-sunset","../file","pk-lock"])==["cube-sunset"])
precondition(IconCollection.all.pictures(matching:"outline")==["finder-outline","cube-outline"])
for name in IconRole.library {
    precondition(!name.hasPrefix("pk-") && !name.hasPrefix("control-") && !name.hasPrefix("pref-") && !name.hasPrefix("light-") && !IconRole.title(ofArtwork:name).isEmpty)
    let selection=IconSelection(["icon.finder":name,"icon.folder":name])
    precondition(selection.overrides[.finder]==name && selection.overrides[.folder]==name)
    precondition(IconLook(IconLook("Test",selection).text)?.selection==selection)
    let choices=IconRole.finder.thumbnails(current:name)
    precondition(choices.count==5 && choices.contains(name))
}
for pack in IconPack.allCases {
    var choice=IconSelection()
    precondition(choice.asset(.pictures,system:pack)==pack.asset(.pictures) && choice.asset(.stickies,system:pack)=="stickies")
    choice.pack=pack
    choice.overrides[.folder]=IconPack.tela.asset(.folder)
    choice.overrides[.player]="mpv"
    choice.overrides[.finder]="finder-smile"
    choice.base=IconSelection.styles[2].finish
    choice.finishes[.folder]=IconFinish(IconStyle(shape:.circle,size:60,background:"blue",tint:"white",shadow:.strong))
    let restored=IconSelection(choice.preferences)
    precondition(restored==choice && choice.preferences.count==6)
    let faces=restored.faces(system:.whiteSur)
    precondition(faces.count==IconRole.allCases.count && faces["folder"]?.asset==IconPack.tela.asset(.folder) && faces["pictures"]?.asset==pack.asset(.pictures))
    precondition(faces["finder"]?.asset=="finder-smile" && faces["player"]?.asset=="mpv" && faces["care"]?.asset=="care")
    // A style for all apps leaves folders alone, and one of an icon wins.
    precondition(faces["care"]?.finish==choice.base && faces["file"]?.finish==IconFinish() && faces["folder"]?.finish.light.size==60)
    precondition(faces["portal"]==nil && faces["pk-lock"]==nil)
    // The name of a set is what earlier versions stored.
    precondition(IconSelection(["icon.finder":pack.rawValue]).asset(.finder,system:.whiteSur)==pack.asset(.finder))
    choice.reset(.finder)
    precondition(choice.asset(.finder,system:.whiteSur)=="finder" && !choice.isChanged(.finder) && choice.isChanged(.player))
    let look=IconLook("  Night;=  look\n ",choice)
    precondition(look.name=="Night look" && IconLook(look.text)==look)
    precondition(IconLook.read(IconLook.preferences([look,IconLook("B",IconSelection())])).map{$0.name}==["Night look","B"])
}
precondition(IconLook("")==nil && IconLook(";icon.finder=mpv")==nil && IconLook("a\u{202e}b")==nil && IconLook("A;junk;icon.finder=../x")?.selection==IconSelection())
precondition(IconLook(String(repeating:"x",count:9000))==nil && IconLook(String(repeating:"x",count:90),IconSelection()).name.count==32)
for entry in IconSelection.styles {precondition(IconFinish(entry.finish.text)==entry.finish)}
do {
    let tern=IconRole(launcher:"shared-1234567890abcdef",name:"Tern")!
    let web=IconRole(launcher:"shared-0123456789abcdef",name:"Tern WebKit")!
    let list=[tern,web]
    precondition(IconRole.matching("tern",files:false,installed:list)==list)
    precondition(IconRole.matching("WEB tern",files:false,installed:list)==[web])
    precondition(IconRole.matching("tern",files:true,installed:list).isEmpty)
    var choices=IconSelection.desktop()
    choices.overrides[web]="finder-smile"
    choices.finishes[web]=IconFinish(IconStyle(shape:.circle))
    let saved=IconSelection.desktop(choices.desktopPreferences)
    precondition(saved==choices && saved.face(web,system:.tela).asset=="finder-smile")
    precondition(!saved.isChanged(tern) && saved.face(tern,system:.tela).asset==tern.rawValue)
    precondition(IconLook(IconLook("Tern",choices).text)?.selection==choices)
    for bad in ["shared-../../icons/test","shared-0","shared-1234567890abcde/","win-0123456789abcdef-1/","win-0123456789abcdef-123"] {
        precondition(IconRole(rawValue:bad)==nil && IconSelection(["icon."+bad:"finder-smile","icon.math":bad]).preferences.isEmpty)
    }
}
precondition(IconRole.matching("FiNd",files:false)==[.finder])
precondition(IconRole.matching("monitor ACT",files:false)==[.activity])
precondition(IconRole.matching("calculator",files:false)==[.math,.calculatorApp])
precondition(IconRole.matching("finder",files:true).isEmpty && IconRole.matching("dOwN",files:true)==[.downloads])
precondition(IconRole.matching("",files:false)==IconRole.apps && IconRole.matching("xyzzy",files:false).isEmpty)
let fillCircle=IconStyle.circleScale(156){x,y in (10..<146).contains(x) && (9..<147).contains(y) ? 255:0}
precondition(fillCircle>156.0/136 && fillCircle<1.18)
precondition(IconStyle.circleScale(96){x,y in x<33 ? 0:255}==1)
let twoSided=IconFinish(IconStyle(shape:.square),dark:IconStyle(shape:.circle))
precondition(twoSided.style(dark:true).shape == .circle && twoSided.style(dark:false).shape == .square && IconFinish(twoSided.text)==twoSided)
let insetIcons=IconSelection(["icon.letters":"Light Pastels","icon.all.style":"original,100,none,none,inner",
                              "icon.finder":"mark:F","icon.style.finder":"circle,100,yellow,black,inner|circle,100,yellow,black,soft"])
precondition(insetIcons.face(.launcher,system:.whiteSur).finish.light.shadow == .inner && insetIcons.finish(.folder).light.shadow == .none)
precondition(insetIcons.finish(.finder).light.shadow == .inner && insetIcons.finish(.finder).style(dark:true).shadow == .soft)
precondition(IconLook(IconLook("Inset",insetIcons).text)?.selection==insetIcons)
precondition(IconStyle("circle,100,yellow,black,unknown")==nil && IconStyle().shadow == .none)
for w in stride(from:IconStudioLayout.least.0,through:1500,by:7) { for h in [540,576,690,900] {
    let l=IconStudioLayout(Box(7,11,w,h))
    precondition(l.sidebar.right==l.grid.x && l.grid.right==l.inspector.x && l.inspector.right==7+w && l.grid.bottom==l.dock.y && l.dock.bottom==l.footer.y && l.footer.bottom==11+h)
    precondition(l.list.h>=290 && l.columns>=3)
    precondition(l.search.w>=176 && l.search.right<l.tabs.x && l.tabs.right<=l.inspector.x && l.search.bottom<l.grid.y)
    let last=l.cell(IconRole.apps.count-1,scroll:l.overflow(IconRole.apps.count))
    precondition(last.bottom<=l.grid.bottom && l.cell(0).x>=l.grid.x+14 && l.cell(l.columns-1).right<=l.grid.right-14)
    let shelfEnd=l.picture(IconRole.library.count-1,scroll:l.libraryOverflow(IconRole.library.count))
    precondition(l.libraryColumns==6 && l.picture(17).bottom<=l.shelf.bottom-8)
    precondition(l.window.intersection(l.library)==l.library && shelfEnd.bottom<=l.shelf.bottom && l.picture(l.libraryColumns-1).right<l.shelf.right-10)
}}
for i in IconStyle.colors.indices {precondition(IconStudioLayout.swatch(i,14,0).right<=14+218)}
print("Passed icon choices, styles, looks, damaged values, protected signs and studio layout.")

// Desktop, Finder, TextEdit and submenus share dimensions, clipping and navigation.
let menuScreen=Box(4,30,1272,686)
let desktopMenuLayout=MenuLayout(screen:menuScreen,x:171,y:201,width:206,
    heights:[22,22,22,11,22,22,11,22,22,22,11,22,11,22,22])
precondition(desktopMenuLayout.frame==Box(171,201,206,296))
precondition(desktopMenuLayout.rows[0]==Box(177,206,194,22))
let moreMenu=MenuLayout(screen:menuScreen,x:620,y:77,width:226,heights:[22,22,11,22],trailing:true)
precondition(moreMenu.frame==Box(394,77,226,87) && moreMenu.rows[0].right==614)
precondition(MenuLayout(screen:menuScreen,x:106,y:77,width:226,heights:[22],trailing:true).frame.x==menuScreen.x)
precondition(MenuLayout(screen:menuScreen,x:620,y:77,width:200,heights:[22],parent:moreMenu.frame,trailing:true).frame.x==619)
let paletteMenu=MenuLayout(screen:menuScreen,x:100,y:100,width:253,heights:[38,38,38,38,38,38,11,22],swatches:6)
precondition(paletteMenu.frame.h==81 && paletteMenu.rows[6].y==143 && paletteMenu.rows[7].y==154)
precondition(paletteMenu.rows[0].x==106 && paletteMenu.rows[5].right==347)
for i in 1...5 {
    let cell=paletteMenu.rows[i],before=paletteMenu.rows[i-1]
    precondition(cell.y==105 && before.right==cell.x && !before.has(cell.x,cell.cy) && cell.has(cell.x,cell.cy))
}
let finderMenuLayout=MenuLayout(screen:menuScreen,x:1279,y:710,width:201,
    heights:[22,11,22,22,11,22,22,11,22,22,22,11,22])
precondition(finderMenuLayout.frame==Box(1075,464,201,252))
let childMenu=MenuLayout(screen:menuScreen,x:0,y:660,width:170,heights:[22,22,22,22],parent:finderMenuLayout.frame)
precondition(childMenu.frame.right==finderMenuLayout.frame.x+1 && childMenu.frame.bottom==716)
let shifted=TextBuffer("one two three",styles:[0,0,0,0,1,1,1,1,0,0,0,0,0])
shifted.shift(4..<8,to:0);precondition(shifted.text=="two one three" && shifted.selected=="two " && shifted.styles[0..<4].allSatisfy{$0==1} && shifted.styles[4]==0)
shifted.undo();precondition(shifted.text=="one two three" && !shifted.canUndo && shifted.styles[4]==1)
shifted.shift(0..<4,to:8);precondition(shifted.text=="two one three" && shifted.selected=="one ")
shifted.shift(4..<8,to:6);shifted.shift(4..<8,to:99);precondition(shifted.text=="two one three")
var sideList=Favorites(nil,older:["Documents/Work","Search bill"])
precondition(sideList.items==Favorites.standard+["Documents/Work","Search bill"] && sideList.folders==["Documents/Work"] && sideList.searches==["bill"])
precondition(Favorites("").items.isEmpty && Favorites("").missing==Favorites.standard && Favorites("Music|Gone|Music",keep:{$0 != "Gone"}).items==["Music"])
sideList=Favorites("a|b|c|d")
sideList.place(["a"],at:3);precondition(sideList.items==["b","c","a","d"])
sideList.place(["d"],at:0);precondition(sideList.items==["d","b","c","a"])
sideList.place(["c"],at:2);precondition(sideList.items==["d","b","c","a"])
sideList.place(["x","b","x"],at:4);precondition(sideList.items==["d","c","a","x","b"])
sideList.place(["bad|name",""]);sideList.remove("c");precondition(sideList.saved=="d|a|x|b" && Favorites(sideList.saved)==sideList)
sideList=Favorites("Documents|Documents/Work|Search Documents/Work|Documents/Old")
sideList.follow{$0=="Documents/Old" ? nil:"Desktop/Work"};precondition(sideList.items==["Documents","Desktop/Work","Search Documents/Work"] && sideList.folders==["Desktop/Work"])
sideList.reset();precondition(sideList.items==Favorites.standard+["Desktop/Work","Search Documents/Work"] && sideList.missing.isEmpty)
let sideRows=(0..<3).map{Box(0,100+28*$0,175,28)}
precondition(Favorites.slot(y:114,rows:sideRows,into:true)==nil && Favorites.slot(y:126,rows:sideRows,into:true)==1 && Favorites.slot(y:131,rows:sideRows,into:true)==1)
precondition(Favorites.slot(y:110,rows:sideRows,into:false)==0 && Favorites.slot(y:182,rows:sideRows,into:true)==3 && Favorites.slot(y:50,rows:[],into:false)==0)
precondition(DockIcons.slot(x:5,centers:[20,80,140],fixed:1)==1 && DockIcons.slot(x:90,centers:[20,80,140])==2 && DockIcons.slot(x:900,centers:[20,80])==2)
precondition(DockIcons.placed(["a","b","c"],"c",at:1)==["a","c","b"] && DockIcons.placed(["a","b"],"b",at:nil)==["a"] && DockIcons.placed(["a"],"z",at:9)==["a","z"])
precondition(DockIcons.bounce(0.31,open:true)==1 && DockIcons.bounce(0.7,open:true)==nil && DockIcons.bounce(0.7,open:false) != nil && DockIcons.bounce(12,open:false)==nil)
do {
    var zoom=DockZoom()
    func hover(_ along:Int,_ depth:Int=30,_ dt:Double=0.2) {
        zoom.update(axis:along,depth:depth,plate:67,size:52,divider:7,count:10,limit:32,dt:dt)
    }
    let text=5*54+27,browser=text+54
    hover(browser)
    precondition(zoom.item==6 && zoom.extra==32)
    hover(browser,84)
    precondition(zoom.item==6 && zoom.extra==32)
    hover(text,84,0.02)
    precondition(zoom.item==6 && zoom.extra>0 && zoom.extra<32)
    hover(text,84)
    precondition(zoom.item==nil && zoom.extra==0)
    hover(text)
    precondition(zoom.item==5 && zoom.extra==32)
    precondition(zoom.growth(4)==zoom.growth(6) && zoom.growth(4)>0 && zoom.growth(4)<zoom.extra)
    hover(6*54)
    precondition(zoom.growth(5)==zoom.growth(6) && zoom.extra>=28 && zoom.offset(6)==0)
    hover(7*54+6)
    precondition(zoom.item==nil && zoom.extra>=28 && zoom.growth(7)==0 && zoom.offset(7)==zoom.offset(8))
    for axis in [-1,9*54+12] {
        hover(axis)
        precondition(zoom.extra==0)
    }
    hover(7*54+12+27)
    precondition(zoom.item==8 && zoom.extra==32)
    hover(text,-1)
    precondition(zoom.item==nil && zoom.extra==0)
}
// Sweep the resting slots in both directions. The pointer must never have to chase a moving hit area.
do {
    for (size,limit,room) in [(32,11,80),(52,32,80),(96,60,12),(33,20,4)] {
        let step=size+Metric.dockGap,divider=5,count=9,span=(count-1)*step+Metric.dockDivider
        func edge(_ i:Int)->Int {min(divider,i)*step+(i>divider ? Metric.dockDivider+(i-divider-1)*step:0)}
        var zoom=DockZoom(),previous=[Int]()
        for x in Array(0..<span)+Array((0..<span).reversed()) {
            let more=zoom.update(axis:x,depth:15,plate:70,size:size,divider:divider,count:count,limit:limit,dt:0.2,room:room)
            precondition(!more && zoom.extra>0 && zoom.extra<=limit)
            precondition(zoom.offset(0) >= -room && zoom.offset(count)<=room)
            let sizes=(0..<count).map{zoom.growth($0)}
            for i in 0..<count {
                if !previous.isEmpty {precondition(abs(sizes[i]-previous[i])<=1)}
                let left=edge(i)+zoom.offset(i),right=edge(i+1)+zoom.offset(i+1)
                precondition(i==divider ? right-left==Metric.dockDivider:right-left>=size+sizes[i]+1)
                if x>=edge(i) && x<edge(i+1) {precondition(x>=left && x<right)}
            }
            previous=sizes
        }
    }
    for hz in [60,120] {
        var zoom=DockZoom()
        func frame(_ inside:Bool)->Bool {
            zoom.update(axis:135,depth:inside ? 30:-1,plate:67,size:52,divider:5,count:9,limit:32,dt:1/Double(hz))
        }
        var previous=0
        for inside in [true,false] {
            for _ in 0..<hz/4 {
                _=frame(inside)
                let change=zoom.extra-previous
                precondition(abs(change)<=6 && (inside ? change>=0:change<=0))
                previous=zoom.extra
            }
            precondition(!frame(inside) && zoom.extra==(inside ? 32:0))
        }
    }
}
let overDock=MenuLayout.overDock(center:640,top:640,width:200,heights:[22,11,22])
let dockMenuFrame=MenuLayout(screen:menuScreen,x:overDock.x,y:overDock.y,width:200,heights:[22,11,22]).frame
precondition(dockMenuFrame.cx==640 && dockMenuFrame.bottom==634)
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
for rgb in [0xd8dbde,0x35393e,0x7596bd,0x9777a6,0x537c70,0xff0000,0x00ff00,0x0000ff,0x777777] {
    let look=MenuColors(on:Color(rgb,0.4),accent:0x8c8c8c,contrast:false)
    let edge=Double(abs(look.backdropLimit))
    func contrast(_ ink:Int)->Double {
        let value=MenuColors.luminance(ink)
        return (max(value,edge)+0.05)/(min(value,edge)+0.05)
    }
    precondition((look.backdropLimit>0)==(look.text==0xffffff))
    precondition(contrast(look.text)>=4.5 && contrast(look.highlight)>=1.5)
    precondition(MenuColors.ratio(look.selected,look.highlight)>=4.5)
}
for theme in TitleBarTheme.variants+["#FF0000","#0A7AFF","#777777","#FFFFFF","#000000"].map({TitleBarTheme.resolve("GrayAcrylic",acrylicColor:$0)!}) {
    for dark in [false,true] {
        for (shade,acrylic) in [("0","18"),("60","100"),("-60","50")] {
            let prefix=FrameAppearance.prefix(theme)
            let m=FrameAppearance(theme:theme,dark:dark,settings:[prefix+"shade":shade,prefix+"acrylic":acrylic]).material
            for accent in [0x0a7aff,0xffcc00,0xff3b30] {
                let look=MenuColors(on:m,accent:accent,contrast:false),surface=look.background
                precondition(surface.rgb==m.tint.rgb && look.text==m.text,"a menu has the color of the frame")
                for behind in [0,0xffffff] {
                    precondition(surface.opacity==1 || MenuColors.ratio(look.text,MenuColors.mix(behind,surface.rgb,Double(surface.opacity)))>=4.4,"\(theme.name) \(dark) \(shade)")
                }
                precondition(MenuColors.ratio(look.text,surface.rgb)>=4.4 && MenuColors.ratio(look.secondary,surface.rgb)>=2.9,"\(theme.name) \(dark) \(shade)")
                precondition(MenuColors.ratio(look.selected,look.highlight)>=4 && MenuColors.ratio(look.highlight,surface.rgb)>=1.5)
            }
        }
    }
}
print("Passed menu geometry, keyboard navigation and contrast in 16 theme/accent combinations.")
let styled=TextBuffer("Hello & <world>\nCafé 👋")
styled.select(0..<5);styled.format(1)
styled.select(3..<8);styled.format(2)
let html=RichText.encode(styled)
precondition(TextMarks.runs("a👩‍👧é b",[0,1,1,1,8])=="1:0 5:1 1:8" && TextMarks.styles("a👩‍👧é b","1:0 5:1 1:8")==[0,1,1,1,8])
precondition(TextMarks.runs("ab",[0,0])=="" && TextMarks.runs("ab",[1])=="" && TextMarks.styles("ab","1:1")==[] && TextMarks.styles("ab","2:16")==[] && TextMarks.styles("ab","")==[])
precondition(RichText.encode(RichText.decode("<s>a</s>b")!)=="<s>a</s>b")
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
func activityRow(_ pid:Int,_ parent:Int,_ group:Int,_ name:String,_ app:String,_ kind:String,cpu:Double,memory:Int,state:String="S")->[String] {
    ["p",String(pid),"70",String(parent),String(group),name,app,kind=="mine" ? "me":"root",kind,state,kind=="mine" ? "1":"0","0","0",
     "2",String(cpu),"3725.5","4",String(memory),"9","1","0.5","-1","100","0","0","5","6","7","8","0","0","-1"]
}
let activityHead=[["sample","1000","2.0","0","1","1"],["cpu","10","5","0.5","0.6","0.7","9000","41"],["core","10","5","1"],
    ["mem","4000","1000","2500","700","0","0","1500","900","100","0","0","0","0","0","0","0"],
    ["disk","1","2","3","4","5","6","7","8"],["net","1","2","3","4","5","6","7","8"]]
let activityRows=[activityRow(1,0,0,"init","-","system",cpu:0,memory:10),activityRow(20,1,20,"Web","Web","mine",cpu:3,memory:300),
    activityRow(21,20,20,"Web Helper","Web","mine",cpu:9,memory:200),activityRow(30,1,0,"shell","-","mine",cpu:4,memory:50,state:"T"),
    activityRow(0,0,0,"kernel_task","-","system",cpu:1,memory:-1)]
let monitor=ActivitySample(activityHead+activityRows)!
func graphicsSample(_ used:String,_ total:String,_ level:String)->ActivitySample {
    let card=["gpu","Card","20",used,total,"43","45","65","700","0","0","0"]
    return ActivitySample(activityHead+[card,["vram",level]])!
}
do {
    precondition(DesktopWidgetSize.allCases.map(MonitorView.init)==[.compact,.quad,.stacked])
    var desktop=DesktopWidgets("System Monitor,70,60|Notes,400,70,S")
    for size in DesktopWidgetSize.allCases {
        desktop.place(.monitor,70,60,size:size)
        let restored=DesktopWidgets(desktop.saved)
        precondition(restored.size(of:.monitor)==size && restored.size(of:.notes) == .small)
    }
    let empty=MonitorReadings([])
    precondition(empty.temperature==nil && empty.tiles.allSatisfy{$0.value=="—" && $0.levels.isEmpty})
    var start=activityHead;start[0][2]="0"
    let data=MonitorReadings([ActivitySample(start)!,graphicsSample("900","1000","1"),monitor])
    precondition(data.temperature=="41°C" && data.tiles.map(\.value)==["15%","2 KB","—","15 B/s"])
    precondition(data.tiles[0].levels==[nil,0.15,0.15] && data.tiles[1].levels.last! == 0.625)
    precondition(data.tiles[2].levels==[nil,0.2,nil] && data.tiles[3].levels==[nil,1,1])
    for scale in [0.75,1,1.25,2] {
        let frame=WidgetLayout(.monitor,x:13,y:8,scale:scale)
        let cards=(0..<4).map{frame.monitorTile($0)}
        precondition(cards[0].right<cards[1].x && cards[0].bottom<cards[2].y && cards[3].bottom<frame.monitorLink.y)
        let rows=(0..<4).map{frame.monitorRow($0)}
        precondition(zip(rows,rows.dropFirst()).allSatisfy{$0.bottom<$1.y} && rows[3].bottom<frame.monitorLink.y)
        for b in cards+rows+[frame.monitorLink] {precondition(frame.bounds.intersection(b)==b)}
    }
}
precondition(monitor.freeVRAM==nil && monitor.vramPressure==nil)
precondition(graphicsSample("900","1000","1").freeVRAM==100)
precondition(graphicsSample("1000","1000","2").vramPressure==2)
precondition(graphicsSample("-1","1000","0").freeVRAM==nil)
precondition(graphicsSample("nan","1000","8").vramPressure==nil)
precondition(graphicsSample("2000","1000","1").freeVRAM==nil)
precondition(monitor.processes.count==5 && monitor.idle==85 && monitor.pressure==0.75 && monitor.cores.count==1 && monitor.disk.bytesOutRate==8)
let cpuColumns=ActivityColumn.all(.cpu),cpuColumn=cpuColumns[1],nameColumn=cpuColumns[0],memoryColumn=ActivityColumn.all(.memory)[1]
func order(_ f:ActivityFilter,_ s:String="",_ c:ActivityColumn,_ up:Bool=false,_ t:Set<Int>=[])->[Int] {
    monitor.rows(f,search:s,column:c,ascending:up,chosen:[30],toggled:t).map{$0.process.pid}
}
precondition(order(.all,"",cpuColumn)==[21,30,20,0,1])
precondition(order(.all,"",nameColumn,true)==[1,0,30,20,21])
precondition(order(.all,"WEB",cpuColumn)==[21,20] && order(.tree,"3",cpuColumn)==[30])
precondition(order(.tree,"",cpuColumn)==[0,1,30,20,21] && order(.tree,"",cpuColumn,false,[20])==[0,1,30,20] && order(.tree,"",cpuColumn,false,[0])==[0])
precondition(order(.mine,"",memoryColumn)==[20,21,30] && order(.system,"",cpuColumn)==[0,1] && order(.selected,"",cpuColumn)==[30])
let grouped=monitor.rows(.apps,search:"",column:memoryColumn,ascending:false,toggled:[-20])
precondition(grouped.map{$0.process.pid}==[-20,20,21,30,1,0] && grouped[0].process[.memory]==500 && grouped[0].process[.cpu]==12)
precondition(grouped[0].process[.read] == -1 && grouped[1].depth==1 && cpuColumns.first{$0.id=="pid"}!.text(grouped[0].process).isEmpty)
precondition(order(.apps,"",memoryColumn)==[-20,30,1,0])
precondition(memoryColumn.text(monitor.processes[4])=="–" && monitor.processes[3].paused)
typealias AF=ActivityFormat
precondition(AF.time(3725.5)=="1:02:05.50" && AF.time(65)=="1:05.00" && AF.time(6.5)=="6.50" && AF.count(1234567)=="1,234,567")
precondition(AF.memory(1536*1024)=="1.5 MB" && AF.data(1)=="1 byte" && AF.data(2_500_000_000)=="2.50 GB" && AF.percent(-1)=="–" && AF.memory(1048575)=="1.0 MB")
for width in [700,960,2000] {
    let plan=ActivityColumn.layout(cpuColumns,["pid":120],width)
    precondition(plan[0].x==0 && plan[0].width>=150 && plan.last!.x+plan.last!.width<=width && zip(plan,plan.dropFirst()).allSatisfy{$0.x+$0.width==$1.x})
}
precondition(ActivitySample(activityHead.dropLast(3)+activityRows)==nil && ActivitySample([["error"]])==nil && ActivitySample([])==nil)
precondition(ActivitySample(activityHead+[["p","1"]]+activityRows)!.processes.count==5)
let inspected=ActivitySample(activityHead+[["detail","20","70","20","20","990","/usr/bin/web","/home"]+(1...9).map(String.init),["open","3","socket:[5]"],
    ["act","4","quit","0","No."],["drive","Disk","NVMe","1000","5","100","40","1","1","50","3","2","0","-1","0"]])!
precondition(inspected.detail?.open.count==1 && inspected.act?.trouble=="No." && inspected.drives[0].verdict == .watch)
precondition(ActivityDetail.kind("socket:[5]")=="Socket" && ActivityDetail.kind("/etc/hosts")=="File")
print("Activity Monitor columns, filters, tree, app groups, formats and sample validation passed.")
let musicURL=URL(fileURLWithPath:root+"/Music/Track.wav")
try! Data([0x41,0x42]).write(to:musicURL)
precondition(storage.tracks()==["Track.wav"] && storage.load("Music/Track.wav")==nil)
for (key,ext) in [("music","mp3"),("video","mp4")] {
    let group=DefaultApp.catalogue([["category",key,"a.desktop","single","0"],["choice",key,"a.desktop","External",ext]])[key]!
    precondition(group.selection(outside:[],quick:false,manager:nil)=="player")
    precondition(group.selection(outside:[ext],quick:false,manager:nil)=="a.desktop")
    for suffix in DefaultApp.endings(key) {precondition(NativeVolume.media("Clip."+suffix.uppercased()))}
}
precondition(!NativeVolume.media("Clip.mp3.") && !NativeVolume.media("Clip.txt"))
print("Audio track listing, Player defaults and text isolation passed.")

var note=StickyNote(id:"1a",now:1000)
precondition(note.translucent)
note.translucent=false
note.text="Héllo 👩‍💻\n-\tMilk";note.styles=Array(repeating:0,count:note.text.count)
for i in 0..<5 {note.styles[i]=9}
note.color = .pink;note.frame=Box(-40,50,300,120);note.floating=true;note.size=16
precondition(StickyNote(key:note.key,note.property,now:5)==note)
precondition(note.title=="Héllo 👩‍💻" && NativeVolume.valid(note.filename))
note.text="  \n../.x/y";precondition(NativeVolume.valid(note.filename))
for (key,value) in [("other",note.property),("note.",note.property),("note.../a",note.property),("note.1a",.string("x")),
                    ("note.1a",.dictionary(["text":.integer(4)])),("note.1a",.dictionary(["text":.string("a\0")]))] as [(String,PropertyValue)] {
    precondition(StickyNote(key:key,value,now:0)==nil)
}
let odd=StickyNote(key:"note.2",.dictionary(["text":.string("abc"),"styles":.string("1:9999999999:3;-1:2:1;0:1:99;x;2:9223372036854775807:4"),
    "width":.integer(1),"height":.integer(Int.max),"color":.string("../x"),"size":.integer(13000)]),now:7)!
precondition(odd.styles==[0,3,4] && odd.frame.w==110 && odd.frame.h==8000 && odd.color == .yellow && odd.size==36 && odd.made==7)
let noteStore=try! PacificPreferences(root:root),otherSession=try! PacificPreferences(root:root)
try! noteStore.update(StickyNote.domain){$0[note.key]=note.property;$0["order"] = .array([.string("2"),.string("1a")])}
try! otherSession.update(StickyNote.domain){$0[odd.key]=odd.property}
try! noteStore.update(StickyNote.domain){$0["note.zz"] = .string("newer format")}
let kept=try! PacificPreferences(root:root).values(StickyNote.domain)
precondition(StickyNote.restore(kept,now:0).map{$0.id}==["2","1a"] && kept["note.zz"] != nil)
precondition(!PacificPreferences.domains.contains(StickyNote.domain))
precondition(StickyNote.list(Array("a\n-"),caret:3,space:true)! == (2..<3,"-\t"))
precondition(StickyNote.list(Array("a -"),caret:3,space:true)==nil)
precondition(StickyNote.list(Array("-\tMilk"),caret:6,space:false)! == (6..<6,"\n-\t"))
precondition(StickyNote.list(Array("-\t"),caret:2,space:false)! == (0..<2,""))
var fullest=note;fullest.text=String(repeating:"é",count:StickyNote.capacity/2);fullest.styles=Array(repeating:1,count:StickyNote.capacity/2)
precondition(StickyNote.weight(fullest.text)==StickyNote.capacity)
try! noteStore.update(StickyNote.domain){$0[fullest.key]=fullest.property}
print("Passed sticky notes: styles, damaged values, two sessions, lists and capacity.")

let camera=CameraList([["list","3","7"],["shot","DSC1","9:21 AM","20261220","Sunday, December 20, 2026","9","0"],
    ["shot","DSC2","1:14 PM","20261220","Sunday, December 20, 2026","13","1"],["shot","C7","11:59 PM","20261221","Monday, December 21, 2026","23","0"],
    ["file","0","DSC1.ARW","Sony RAW","raw","x","458266","0"],["file","0","DSC1.JPG","JPG","jpeg","x","56489","0"],
    ["file","1","DSC2.JPG","JPG","jpeg","x","1000","0"],["file","2","C7.MP4","Movie","movie","x","900000","0"]])!
precondition(camera.offered("both",earlier:false)==[0,2] && camera.offered("both",earlier:true)==[0,1,2])
precondition(camera.offered("raw",earlier:true)==[0,2] && camera.chosen(0,"jpeg")==[1] && camera.face(0)==0)
precondition(camera.filtered("jpeg")==[1,2] && camera.filtered("movies")==[3] && camera.bytes([0,1])==514755)
precondition(CameraList([["list","1","1"],["file","0","a","b","raw","x","1","0"]])==nil && CameraList([["error"]])==nil && CameraList([])==nil)
precondition(CameraList.mask([0,5,6,12],13)=="hBB" && CameraList.mask([],0)=="" && CameraList.mask([99],6)=="A")
precondition([1,999,1000,458266,10_400_000,2_500_000_000].map(CameraList.amount)==["1 byte","999 bytes","1.0 kB","458.3 kB","10.4 MB","2.5 GB"])
precondition([0,11,12,23].map(CameraList.span)==["12 AM – 1 AM","11 AM – 12 PM","12 PM – 1 PM","11 PM – 12 AM"])
precondition([5,999,1000,1234567].map(CameraList.grouped)==["5","999","1,000","1,234,567"])
let cameraState=CameraState([["state","3","copying","7","2","9"],["source","Sony","camera","1","480"],["progress","4000"],["note","n"],["fault",""]])!
precondition(cameraState.busy && cameraState.progress==1000 && cameraState.sources[0].speed==480 && CameraState([["state","1","other","1","1","1"]])==nil)
for w in stride(from:880,through:2560,by:7) {
    let l=CameraLayout(Box(0,0,w,700))
    for size in stride(from:92,through:210,by:4) {
        let n=CameraLayout.columns(l.pane.w,size)
        precondition(l.cell(n-1,size,review:true).right<=l.pane.right && l.cell(n,size,review:false).x==l.pane.x+20)
        precondition(CameraLayout.zoomValue(CameraLayout.zoomPosition(size,l.zoom.w),l.zoom.w)-size<=4)
    }
    precondition(l.columnText[1]-l.columnText[0]>=200 && l.zoom.right<l.largeGlyph.x)
}
precondition(CameraLayout.fit(Box(0,0,140,106),1616,1080)==Box(2,7,136,91) && CameraLayout.zoomValue(-5,97)==92 && CameraLayout.zoomValue(999,97)==210)
print("Passed the camera list, choices, damaged replies, sizes and grid at 241 widths.")

var photo=PhotoRecipe()
precondition(photo.text=="0,0,0,0,0,0,0,0,0,0,0,0,0,0;none;0:0,1000:1000;0;0;0;0,0,1000000,1000000" && PhotoRecipe(photo.text)==photo)
photo.values[0]=100;photo.look="noir";photo.quarters=1;photo.flip=true;photo.angle=7500;photo.crop=[0.1,0.2,0.900001,0.8]
photo.curve=[PhotoRecipe.Point(0,0.1),PhotoRecipe.Point(0.3,0.2),PhotoRecipe.Point(0.5,0.7),PhotoRecipe.Point(1,0.9)]
precondition(PhotoRecipe(photo.text)==photo)
for bad in ["","0;none;0:0,1000:1000;0;0;0;0,0,1,1",photo.text+";1",PhotoRecipe().text.replacing("none",with:"evil"),PhotoRecipe().text.replacing("0:0,",with:"1000:0,")] {precondition(PhotoRecipe(bad)==nil,bad)}
// The numbers of the host's engine, which makes the pixels.
func near(_ a:[Double],_ b:[Double]) {precondition(a.count==b.count && zip(a,b).allSatisfy{abs($0-$1)<2e-6},"\(a) \(b)")}
near(photo.matrix(3000,2000),[-0.109941,0.835088,357.309571,0.835088,0.109941,0])
near(photo.curve(9),[0.1,0.133922,0.174483,0.363314,0.7,0.770366,0.818103,0.856789,0.9])
near(PhotoRecipe().curve(5),[0,0.25,0.5,0.75,1])
// Where a pixel of the photo is drawn, against the engine's matrix, for every way to lie.
for q in 0..<4 {for flip in [false,true] {for angle in [-45000,-3000,0,20000] {
    var r=PhotoRecipe();r.quarters=q;r.flip=flip;r.angle=angle
    let (w,h)=(3000.0,2000.0),(fw,fh)=r.frame(w,h),m=r.matrix(w,h),p=r.placement(w,h)
    let fx=fw*0.3,fy=fh*0.8,sx=m[0]*fx+m[1]*fy+m[2]-w/2,sy=m[3]*fx+m[4]*fy+m[5]-h/2,x=(p.mirrored ? -sx:sx)*p.scale,y=sy*p.scale
    near([fw/2+x*p.cos-y*p.sin,fh/2+x*p.sin+y*p.cos].map{$0/1000},[fx/1000,fy/1000])
}}}
var round=photo
for _ in 0..<4 {round.turn(1)}
precondition(round==photo)
round.mirror(down:true);round.mirror(down:true);round.turn(1);round.turn(-1);precondition(round==photo)
var cut=PhotoRecipe();cut.shape(1,3000,2000);near(cut.crop,[1.0/6,0,5.0/6,1].map{($0*1e6).rounded()/1e6})
cut.pull(cut.crop,1,1,0.9,0.9,ratio:1,3000,2000);precondition(cut.crop[2]<=1 && cut.crop[3]<=1 && abs((cut.crop[2]-cut.crop[0])*3000-(cut.crop[3]-cut.crop[1])*2000)<0.01)
cut.pull([0.2,0.2,0.6,0.6],-1,0,0.9,0,ratio:nil,3000,2000);near(cut.crop,[0.56,0.2,0.6,0.6])
cut.pull([0.2,0.2,0.6,0.6],0,0,-1,1,ratio:nil,3000,2000);near(cut.crop,[0,0.6,0.4,1])
var bend=PhotoRecipe();precondition(bend.addPoint(0.5,0.7)==1 && bend.addPoint(0.51,0.1)==nil)
bend.movePoint(1,2,-1);precondition(bend.curve[1]==PhotoRecipe.Point(0.97,0) && PhotoRecipe(bend.text)==bend)
precondition(!bend.sameColors(PhotoRecipe()));var tilted=PhotoRecipe();tilted.angle=100;precondition(tilted.sameColors(PhotoRecipe()));tilted.values[13]=5;precondition(!tilted.sameColors(PhotoRecipe()))
var tone=PhotoRecipe();tone.values[0]=100;tone.values[1]=250;tone.values[11]=300;tone.values[2] = -40;tone.angle = -1250
precondition([0,1,2,3,11].map(tone.number)==["+0.25","+25","-4","0","30"] && tone.degrees=="-1.2°" && PhotoRecipe().degrees=="0°")
var undo=PhotoHistory(saved:PhotoRecipe(),loose:tone);precondition(undo.current==tone && !undo.add(tone) && undo.go(-1)==PhotoRecipe() && undo.go(-1)==nil && undo.redo && undo.add(bend) && !undo.redo)
for i in 1...300 {var r=PhotoRecipe();r.values[1]=i;_=undo.add(r)};precondition(undo.steps.count==200 && undo.current.values[1]==300)
let tall=[String](repeating:"5000",count:128).joined(separator:",")
let opened=PreviewState([["state","9","ready","2","4","1"],["photo","a.jpg","300","200","0","1","1"],["saved",tone.text],["loose",""],["frame","2/7s","7","1"],["bars",tall],["bars",tall],["bars",tall],["offer","3",""],["trouble","a","b"]])!
precondition(opened.busy && opened.width==300 && opened.inplace && opened.saved==tone && opened.loose==nil && opened.frame=="2/7s" && opened.sharp && opened.bars[2][127]==1000 && opened.offerSerial==3 && opened.offer==nil && opened.trouble.1=="b")
precondition(PreviewState([["error"]])==nil && PreviewState([])==nil && PreviewState([["state","1","ready","1","1","0"],["photo","a","0","9","0","0","0"]])==nil)
// Check the public layout at nonzero origins, including the narrow viewer and an oversized action.
for w in [200,330,680,920,1512] {
    let b=Box(-27,42,w,420)
    for zoom in [false,true] {
        for count in 0...3 {
            for label in [nil,40,112,1024] {
                let bar=DiminutiveTitleBar(b,zoom:zoom,tools:count,actionWidth:label)
                precondition(bar.content==PreviewLayout(glass:b,viewing:true).canvas && bar.content==b.child(5,31,w-10,384))
                precondition(bar.tools.count==count && (bar.zoom != nil)==zoom && (bar.action != nil)==(label != nil))
                let row=[bar.close,bar.zoom,bar.title].compactMap{$0}+bar.tools.reversed()+[bar.actionHit].compactMap{$0}
                for r in row {precondition(r.intersection(b)==r && r.bottom<=bar.content.y && r.cy==bar.title.cy)}
                for (a,z) in zip(row,row.dropFirst()) {precondition(a.right<=z.x && !a.has(z.x,z.cy))}
                if let pill=bar.action {precondition(pill.right==b.right-8 && bar.actionHit!.has(pill.cx,pill.cy))}
            }
        }
    }
}
for (w,h) in [(6000.0,4000.0),(4000,6000),(90,60),(9000,300)] {
    let v=PreviewLayout.viewer(w,h,screen:(1600,1000),density:1),b=PreviewLayout.shaped(Box(5,5,900,700),w,h),e=PreviewLayout.editor(v,screen:(1600,1000))
    precondition(v.0>=330 && v.0<=1280 && v.1>=150 && v.1<=815 && b.w<=901 && b.h<=701 && e.0>=770 && e.1>=556)
    var none=(0.0,0.0);let at=PreviewLayout(glass:Box(0,0,v.0,v.1),viewing:true).place((w,h),PhotoRecipe(),cropping:false,zoom:1,shift:&none)
    precondition(at.x > -1 && at.y > -1)
}
for density in [1,2] {
    for (w,h) in [(379.0,487.0),(1600,900),(600,1400),(520,520)] {
        let v=PreviewLayout.viewer(w,h,screen:(1200,800),density:density,borderless:true)
        for bounds in [Box(7,9,v.0,v.1),Box(7,9,920,656),Box(7,9,512,580)] {
            let frame=PreviewLayout.shaped(bounds,w,h,borderless:true)
            precondition(frame.intersection(bounds)==frame && frame.x==7 && frame.y==9)
            precondition(abs(Double(frame.w)*h-Double(frame.h)*w)<=max(w,h)/2)
            precondition(PreviewLayout(glass:frame,viewing:true,borderless:true).canvas==frame)
        }
    }
}
precondition(PreviewLayout.viewer(379,487,screen:(1200,800),density:1,borderless:true)==(379,487))
precondition(PreviewLayout.viewer(379,487,screen:(1200,800),density:1)==(389,523))
for w in stride(from:PreviewLayout.leastEditing.0,through:2560,by:9) {
    let l=PreviewLayout(Box(10,40,w,PreviewLayout.leastEditing.1+w/3)),area=Box(0,0,w-100,400)
    precondition(l.save.right==l.window.right-14 && l.page.bottom<=l.note.y && l.canvas.right==l.panel.x)
    for v in stride(from:-1000,through:1000,by:50) {
        let c=l.control(3),x=PreviewLayout.knob(c,Double(v+1000)/2000).cx
        precondition(abs(PreviewLayout.value(c,x,low:-1000,high:1000)-v)<=12)
    }
    let columns=(area.w-12)/142
    precondition(PreviewLayout.chooserCell(columns-1,area,scroll:0).right<=area.right && PreviewLayout.chooserCell(columns,area,scroll:0).y>PreviewLayout.chooserCell(0,area,scroll:0).bottom)
    var shift=(1e6,-1e6)
    let at=l.place((3000,2000),PhotoRecipe(),cropping:false,zoom:3,shift:&shift)
    precondition(abs(at.x-14)<1e-6 && abs(at.y+2000*at.by-Double(l.canvas.h-14))<1e-6)
}
precondition(PreviewLayout.grip(100,100,100,100,300,300)! == (-1,-1) && PreviewLayout.grip(200,295,100,100,300,300)! == (0,1) && PreviewLayout.grip(200,200,100,100,300,300)! == (0,0) && PreviewLayout.grip(80,200,100,100,300,300)==nil)
print("Passed Preview: recipes, damaged replies, shape and curve against the engine, crop, undo and layout at 201 widths.")

var quiet=SoundSettings(["alertVolume":"900","alertSound":"../x","soundEffects":"yes"])
precondition(quiet==SoundSettings() && SoundSettings(quiet.preferences)==quiet && PacificPreferences.domains.contains("org.pacific.sound"))
precondition(quiet.request(.trash,focus:true)=="trash\t75;" && quiet.request(.notice,focus:true)==nil && quiet.request(.notice,focus:false) != nil)
precondition(quiet.request(.volume,focus:false)==nil && quiet.alertRequest=="pebble\t75;")
quiet.effects=false;quiet.alert = .harbor
precondition(quiet.request(.trash,focus:false)==nil && quiet.request(.shutter,focus:false)==nil && quiet.alertRequest=="harbor\t75;")
quiet.level=0;quiet.effects=true;quiet.feedback=true
precondition(InterfaceSound.allCases.allSatisfy{quiet.request($0,focus:false)==nil} && quiet.alertRequest==nil && SoundSettings(quiet.preferences)==quiet)
print("Passed sound effects: choices, damaged values, Focus and silence.")
for text in ["😀","☺️","👍🏽","👨‍👩‍👧","🇩🇪","1️⃣","❤️","🏴󠁧󠁢󠁷󠁬󠁳󠁿","👁️‍🗨️","☝🏻"] {precondition(text.count==1 && TextCluster.isEmoji(Character(text)),text)}
for text in "123 #*Aé€©™☺❤→⌘\n" {precondition(!TextCluster.isEmoji(text),String(text))}
precondition(!TextCluster.isEmoji("❤\u{fe0e}"))
let wave=SpecialCharacter(["People","e","1F44B T","waving hand","hello bye"])!,point=SpecialCharacter(["People","e","261D T","index pointing up",""])!
precondition(wave.text()=="👋" && wave.text(tone:5)=="👋🏿" && point.text()=="☝️" && point.text(tone:1)=="☝🏻" && wave.toned)
let scissors=SpecialCharacter(["Objects","e","2702","scissors","cut"])!,cent=SpecialCharacter(["Currency","s","A2","cent sign",""])!
precondition(scissors.text()=="✂️" && cent.text()=="¢" && SpecialCharacter(["x","e","T","a",""])==nil && SpecialCharacter(["x","e","ZZ","a",""])==nil)
precondition(SpecialCharacter.search([scissors,cent,wave],"cent")==[1] && SpecialCharacter.search([scissors,cent,wave],"hel wav")==[2] && SpecialCharacter.search([scissors,cent],"  ")==[])
var option=OptionKeys()
precondition(option.typed("e",option:true)=="" && option.typed("e",option:false)=="é" && option.typed("e",option:false)==nil)
precondition(option.typed("n",option:true)=="" && option.typed("x",option:false)=="˜x" && option.typed("2",option:true)=="™" && option.typed("@",option:true)=="€")
precondition(option.typed("u",option:true)=="" && option.typed(" ",option:false)=="¨" && option.typed("-",option:true)=="–" && option.typed("_",option:true)=="—")
let mixed=TextBuffer("a👨‍👩‍👧b🇩🇪")
precondition(mixed.chars.count==4);mixed.move(2);mixed.delete();precondition(mixed.text=="ab🇩🇪");mixed.undo();precondition(mixed.text=="a👨‍👩‍👧b🇩🇪")
print("Emoji presentation, skin tones, character search and Option keys passed.")

// Files: copies, names, the Trash and what ⌘Z takes back.
func write(_ path:String,_ bytes:[UInt8]) {
    let fd=open(root+"/"+path,O_WRONLY|O_CREAT|O_TRUNC,0o600)
    precondition(fd>=0 && bytes.withUnsafeBytes{Glibc.write(fd,$0.baseAddress,$0.count)}==bytes.count);close(fd)
}
func bytes(_ path:String)->[UInt8]? {
    let fd=open(root+"/"+path,O_RDONLY)
    guard fd>=0 else {return nil}
    defer {close(fd)}
    var all=[UInt8](),part=[UInt8](repeating:0,count:65536)
    while true {
        let n=part.withUnsafeMutableBytes{Glibc.read(fd,$0.baseAddress,$0.count)}
        if n<=0 {return all}
        all+=part.prefix(n)
    }
}
@discardableResult func copyAll(_ path:String,_ folder:String,_ name:String)->FileProblem? {
    do throws(FileProblem) {
        let job=try FileCopy(storage,path,into:folder)
        while try !job.step() {}
        precondition(job.done==job.total)
        try job.finish(as:name);precondition(job.synced);return nil
    } catch {return error}
}
func raw(_ folder:String)->[String] {
    guard let d=opendir(root+"/"+folder) else {return []}
    defer {closedir(d)}
    var names=[String]()
    while let e=readdir(d) {names.append(withUnsafePointer(to:&e.pointee.d_name){$0.withMemoryRebound(to:CChar.self,capacity:256){String(cString:$0)}})}
    return names.filter{$0 != "." && $0 != ".."}.sorted()
}
precondition(storage.emptyTrash()==0 && storage.trashCount==0)
precondition(storage.createFolder("Pictures","Trip") && storage.createFolder("Pictures/Trip","Raw") && storage.createFolder("Pictures/Trip","Empty"))
let shot=(0..<(3<<20)+17).map{UInt8(truncatingIfNeeded:$0 &* 31)}
write("Pictures/Trip/Raw/A.dng",shot);write("Pictures/Trip/.hidden",[1]);write("Pictures/Trip/a.png",[2,3])
precondition(storage.list("Pictures/Trip/Raw").map{$0.shown}==[false] && storage.listing("Pictures/Trip/Raw").others==0,"A file without a view of its own is listed")
write("Videos/big.txt",[UInt8](repeating:65,count:NativeVolume.limit+1));write("Videos/ odd",[1])
precondition(symlink("/etc/passwd",root+"/Videos/Link.txt")==0)
precondition(storage.listing("Videos").others==1 && storage.list("Videos").map{$0.shown}==[false,false] && storage.list("Videos").map{$0.link}==[false,true])
precondition(storage.load("Videos/big.txt")==nil && storage.load("Videos/Link.txt")==nil)
precondition(storage.move("Videos/Link.txt",to:"Trash",name:"Link.txt") && storage.emptyTrash()==0 && access("/etc/passwd",F_OK)==0)
precondition(storage.move("Videos/big.txt",to:"Trash",name:"big.txt") && storage.erase("Trash/big.txt") && unlink(root+"/Videos/ odd")==0)
precondition(storage.listing("Pictures/Trip").others==0 && storage.listing("Pictures/Trip").items.map{$0.name}==["a.png","Empty","Raw"],"a hidden file is hidden on purpose")
precondition(storage.listing("Pictures/Missing").items.isEmpty && storage.listing("../etc").others==0)
precondition(chmod(root+"/Pictures/Trip/a.png",0o640)==0 && storage.permissions("Pictures/Trip/a.png")! == (true,0o640))
precondition(storage.permissions("Pictures")!.mine && storage.permissions("Pictures/../a.png")==nil && storage.permissions("Pictures/none")==nil)
precondition([0o6,0o4,0o2,0o1].map{NativeVolume.privilege($0)}==["Read & Write","Read only","Write only","No access"] && NativeVolume.privilege(0o640>>3)=="Read only")
// Get Info: a change is on the disk or it is refused, and what was asked for is never taken for what is there.
precondition(storage.permit("Pictures/Trip/a.png",0o604)==nil && storage.permissions("Pictures/Trip/a.png")!.bits==0o604)
precondition(chmod(root+"/Pictures/Trip",0o755)==0 && storage.reach("Pictures/Trip/a.png")==0,"Pictures itself is closed")
precondition(chmod(root+"/Pictures",0o711)==0 && storage.reach("Pictures/Trip/a.png")==storage.reach("Pictures"))
precondition(storage.permit("Pictures/Trip",0o700)==nil && storage.reach("Pictures/Trip/a.png")==0 && chmod(root+"/Pictures",0o700)==0)
precondition(storage.permit("Pictures/Trip/a.png",0o066) != nil && storage.permit("Pictures",0o777) != nil && storage.permit("Pictures/../a",0o600) != nil)
precondition(symlink("a.png",root+"/Pictures/Trip/way.png")==0 && storage.permit("Pictures/Trip/way.png",0o666) != nil && storage.permissions("Pictures/Trip/a.png")!.bits==0o604)
precondition(unlink(root+"/Pictures/Trip/way.png")==0 && storage.permit("Pictures/Trip/a.png",0o640)==nil)
precondition([(0o700,3,4,true,0o750),(0o755,0,0,true,0o750),(0o755,0,4,false,0o755),(0o644,6,4,false,0o444),(0o600,0,6,false,0o606),(0o755,3,0,false,0o705)]
    .allSatisfy{NativeVolume.permitted($0.0,$0.1,$0.2,folder:$0.3)==$0.4})
precondition(storage.save("one",at:"Documents/Shared.txt") && storage.permit("Documents/Shared.txt",0o644)==nil)
precondition(storage.save("two",at:"Documents/Shared.txt",previous:"one") && storage.permissions("Documents/Shared.txt")!.bits==0o644,"saving keeps the permissions")
precondition(storage.permit("Documents/Shared.txt",0o444)==nil && !storage.save("three",at:"Documents/Shared.txt",previous:"two") && storage.load("Documents/Shared.txt")=="two")
precondition(unlink(root+"/Documents/Shared.txt")==0)
let trip=storage.survey("Pictures/Trip")!
precondition(trip.bytes==shot.count+3 && trip.items==6 && trip.depth==1)
precondition(copyAll("Pictures/Trip","Documents","Trip")==nil)
precondition(raw("Documents/Trip")==[".hidden","Empty","Raw","a.png"] && bytes("Documents/Trip/Raw/A.dng")==shot && bytes("Pictures/Trip/Raw/A.dng")==shot)
precondition(copyAll("Pictures/Trip","Documents","Trip") == .taken && !raw("Documents").contains{$0.hasPrefix(".copy-")})
precondition(copyAll("Pictures/Trip","Pictures/Trip/Raw","Trip") == .inside && copyAll("Pictures/Trip","Pictures/Trip","Trip") == .inside)
precondition(copyAll("Pictures/None","Documents","None") == .missing && copyAll("Pictures/Trip","Trash","Trip") == .refused)
precondition(copyAll("Documents/Link.txt","Desktop","Link.txt") == .unsupported)
precondition(symlink("../../Desktop/New.txt",root+"/Pictures/Trip/Link.txt")==0)
precondition(copyAll("Pictures/Trip","Documents","Other") == .unsupported && !raw("Documents").contains("Other"))
do {
    let job=try FileCopy(storage,"Documents/Trip",into:"Desktop")
    for _ in 0..<5 {_=try job.step()}
    precondition(raw("Desktop").contains{$0.hasPrefix(".copy-")});job.discard()
    precondition(!raw("Desktop").contains{$0.hasPrefix(".copy-")},"Nothing half done stays")
}
do {
    let source="Downloads/Large",target="Desktop/Result"
    func rejected(_ operation:() throws(FileProblem)->Void,_ reason:FileProblem = .changed) {
        do {try operation();preconditionFailure("Unexpected success")}
        catch {precondition(error==reason,error.rawValue)}
    }
    for test in ["truncate","grow","rewrite","replace","late","discard"] {
        write(source,shot)
        let copy=try FileCopy(storage,source,into:"Desktop")
        while copy.done==0 {_=try copy.step()}
        switch test {
        case "truncate":write(source,[])
        case "grow":write(source,shot+[1])
        case "rewrite":
            write(source,shot.reversed())
            var old=[timespec(tv_sec:1,tv_nsec:0),timespec(tv_sec:1,tv_nsec:0)]
            precondition(utimensat(AT_FDCWD,root+"/"+source,&old,0)==0)
        case "replace":
            write("Downloads/Another",shot)
            precondition(Glibc.rename(root+"/Downloads/Another",root+"/"+source)==0)
        case "late":
            while try !copy.step() {}
            write(source,[1])
        default:copy.discard()
        }
        rejected({ () throws(FileProblem) in
            while try !copy.step() {}
            try copy.finish(as:"Result")
        },test=="discard" ? .failed:.changed)
        copy.discard()
        precondition(copy.done<=copy.total && !storage.exists(target) && !raw("Desktop").contains{$0.hasPrefix(".copy-")})
    }
    let altered=try FileCopy(storage,source,into:"Desktop")
    while try !altered.step() {}
    write("Desktop/"+raw("Desktop").first{$0.hasPrefix(".copy-")}!,[99,98,97])
    rejected { () throws(FileProblem) in try altered.finish(as:"Result") }
    altered.discard()
    let nested=try FileCopy(storage,"Documents/Trip",into:"Desktop")
    while nested.done<1<<20 {_=try nested.step()}
    write("Documents/Trip/.hidden",[9,8])
    rejected { () throws(FileProblem) in while try !nested.step() {} }
    nested.discard()
    write("Documents/Trip/.hidden",[1])
    write(source,shot)
    let stopped=FilePreparation(storage,source,into:"Desktop")
    stopped.cancel()
    let worker=FilePreparation(storage,source,into:"Desktop")
    var prepared:FileCopy?
    for _ in 0..<5000 {
        if let copy=try worker.take() {prepared=copy;break}
        usleep(1000)
    }
    let abandoned=try stopped.take()
    precondition(abandoned==nil && worker.progress==shot.count && prepared != nil)
    try prepared!.finish(as:"Result")
    precondition(bytes(target)==shot && !raw("Desktop").contains{$0.hasPrefix(".copy-")})
    let expected=storage.revision(target)!
    var saved:String?
    rejected({ () throws(FileProblem) in
        try storage.replacing(target,expected:expected,kept:{saved=$0},install:{ () throws(FileProblem) in throw .space })
    },.space)
    precondition(bytes(target)==shot && saved==nil && storage.trashCount==0)
    rejected { () throws(FileProblem) in
        write(target,[12])
        try storage.replacing(target,expected:expected,kept:{saved=$0},install:{preconditionFailure()})
    }
    precondition(bytes(target)==[12] && saved==nil && storage.trashCount==0)
    rejected({ () throws(FileProblem) in
        try storage.replacing(target,expected:storage.revision(target)!,kept:{saved=$0},install:{ () throws(FileProblem) in
            write(target,[13]);throw .taken
        })
    },.recovery)
    precondition(bytes(target)==[13] && bytes(saved!)==[12] && storage.erase(saved!))
    precondition(unlink(root+"/"+target)==0 && unlink(root+"/"+source)==0)
}
print("Copy revision checks, cancellation, delayed publication and replacement rollback passed.")
func next(_ name:String,_ there:Set<String>,copy:Bool=false,directory:Bool=false)->String {NativeVolume.unused(name,copy:copy,directory:directory){there.contains($0)}}
precondition(next("a.txt",[])=="a.txt" && next("a.txt",["a.txt"])=="a 2.txt" && next("a 2.txt",["a 2.txt"])=="a 3.txt")
precondition(next("a.txt",["a.txt"],copy:true)=="a copy.txt" && next("a.txt",["a.txt","a copy.txt"],copy:true)=="a copy 2.txt")
precondition(next("a copy.txt",["a copy.txt"],copy:true)=="a copy 2.txt" && next("a copy 2.txt",["a copy 2.txt"],copy:true)=="a copy 3.txt")
precondition(next("v1.2",["v1.2"],directory:true)=="v1.2 2" && next("Trip 2",["Trip 2"],copy:true,directory:true)=="Trip 2 copy")
let long=String(repeating:"é",count:108)+".txt"
precondition(next("copy",["copy"],copy:true,directory:true)=="copy copy" && next("copy.txt",["copy.txt"],copy:true)=="copy copy.txt")
precondition(next("copy 2",["copy 2"],copy:true,directory:true)=="copy 2 copy" && next("copy",["copy"])=="copy 2")
for odd in ["a."+String(repeating:"x",count:215)," b",String(repeating:"é",count:108)+".txt"] {
    for copy in [false,true] {let name=next(odd,[odd],copy:copy);precondition(NativeVolume.valid(name) && name != odd,name)}
}
for copy in [false,true] {let name=next(long,[long],copy:copy);precondition(NativeVolume.valid(name) && name != long && name.hasSuffix(copy ? " copy.txt":" 2.txt"))}
var deepPath="Music"
for i in 1..<NativeVolume.levels {precondition(storage.createFolder(deepPath,"d\(i)"));deepPath+="/d\(i)"}
precondition(!storage.createFolder(deepPath,"more") && storage.obstacle("Documents/Trip",into:deepPath) == .deep)
precondition(!storage.move("Documents/Trip",to:deepPath,name:"Trip") && storage.obstacle("Desktop/New.txt",into:deepPath)==nil)
precondition(!storage.erase("Documents/Trip") && !storage.erase("Trash") && !storage.erase("Trash/") && !storage.erase("Trash/../Documents/Trip") && raw("Documents").contains("Trip"))
precondition(storage.move("Pictures/Trip",to:"Trash",name:"Trip") && storage.trashCount==1)
write("Trash/unseen.bin",[9]);precondition(storage.trashCount==2 && storage.erase("Trash/unseen.bin"))
precondition(storage.emptyTrash()==0 && raw("Trash").isEmpty && storage.load("Desktop/New.txt")=="new","A link in the Trash never leads out of it")
write("Documents/B.dng",[1,2]);precondition(storage.move("Documents/B.dng",to:"Trash",name:"B.dng") && !storage.move("Trash/B.dng",to:"Documents",name:"B.txt"))
precondition(storage.move("Trash/B.dng",to:"Documents",name:"B.dng"))
var steps=FileHistory()
precondition(steps.undo==nil && steps.redo==nil && steps.moves(back:true).isEmpty)
steps.note(FileStep("Copy",[.move("Desktop/a","Trash/a"),.made("Desktop/b",nil)]))
steps.note(FileStep("Move",[.move("Desktop/c","Documents/c")]))
precondition(steps.undo=="Move" && steps.moves(back:true).map{$0.from}==["Documents/c"] && steps.moves(back:true)[0].to=="Desktop/c")
steps.turned(back:true,trashed:[nil])
let undone=steps.moves(back:true)
precondition(steps.redo=="Move" && undone.map{$0.from}==["Desktop/b","Trash/a"] && undone[0].to==nil && undone[1].to=="Desktop/a")
steps.turned(back:true,trashed:["Trash/b 2",nil])
let again=steps.moves(back:false)
precondition(again.map{$0.from}==["Desktop/a","Trash/b 2"] && again[1].to=="Desktop/b" && steps.undo==nil)
steps.turned(back:false,trashed:[]);steps.forget("Desktop/c")
precondition(steps.undo=="Copy" && steps.redo==nil && steps.steps.count==1)
steps.forget("Trash");precondition(steps.steps.isEmpty && steps.at==0)
for i in 0..<50 {steps.note(FileStep(String(i),[.made("Desktop/"+String(i),nil)]))}
precondition(steps.steps.count==FileHistory.limit && steps.undo=="49");steps.drop(back:true);precondition(steps.undo=="48" && steps.redo==nil)
precondition(fileRange(["a","b","c","d"],"c","a")==["a","b","c"] && fileRange(["a","b"],"gone","b")==["b"] && fileRange(["a"],"a","gone").isEmpty)
precondition(outermost(["A/b","A","B/c","Ab/x"])==["A","B/c","Ab/x"])
print("Copies, names, the Trash and Undo passed.")

var hot=HotCorners()
precondition(hot.move(500,400,1280,720,busy:false)==nil && hot.move(0,719,1280,720,busy:false)==2)
precondition(hot.move(1,718,1280,720,busy:false)==nil && hot.move(10,705,1280,720,busy:false)==nil && hot.move(0,719,1280,720,busy:false)==nil)
precondition(hot.move(60,600,1280,720,busy:false)==nil && hot.move(0,719,1280,720,busy:false)==2)
precondition(hot.move(1279,719,1280,720,busy:true)==nil && hot.move(1279,718,1280,720,busy:false)==nil)
precondition(hot.move(640,0,1280,720,busy:false)==nil && hot.move(1279,0,1280,720,busy:false)==1 && hot.move(0,0,1280,720,busy:false)==0)
precondition(HotCorners.usual.count==4 && HotCorners.keys.count==4 && CornerAction.allCases.allSatisfy{!$0.title.isEmpty})
for area in [Box(34,64,1212,540),Box(34,64,650,250),Box(34,64,3772,1960)] {
    precondition(OverviewLayout([],in:area).places.isEmpty)
    for count in [1,2,3,5,9,24] {
        let windows=(0..<count).map{Box(40+$0*37%500,40+$0*91%300,300+$0*131%700,220+$0*77%500)}
        let layout=OverviewLayout(windows,in:area)
        precondition(layout.scale<=0.92 && layout.places.count==count)
        for (i,p) in layout.places.enumerated() {
            precondition(p.intersection(area)==p,"window outside")
            for q in layout.places[(i+1)...] {let both=p.intersection(q);precondition(both.w<=0 || both.h<=0,"windows overlap")}
        }
    }
}
print("Hot corners and the window overview passed.")
do {
    let keys=["coast","light","dark","sky","stars","moon","dunes","sun"]
    var papers=DesktopWallpapers(keys:keys,count:2,inherited:1,saved:["paper":"dark"])
    precondition(papers[1]==2 && papers[2]==0)
    let before=papers.saved
    papers.choose(3,on:2)
    precondition(papers.saved==before && papers.nextLoad(on:2,displaying:0)==3)
    papers.choose(4,on:2)
    papers.decoded(3,success:true)
    precondition(papers[2]==4 && papers.nextLoad(on:1,displaying:0)==2)
    precondition(papers.nextLoad(on:1,displaying:2)==4)
    papers.decoded(4,success:true)
    precondition(papers[1]==2 && papers[2]==4 && papers.saved["paper"]=="dark")
    papers.choose(1,on:1);papers.decoded(1,success:false)
    precondition(papers[1]==2 && papers.nextLoad(on:1,displaying:2)==nil)
    let reordered=DesktopWallpapers(keys:keys.reversed(),saved:papers.saved)
    precondition(reordered[1]==5 && reordered[2]==3)
    let missing=DesktopWallpapers(keys:["coast","dark"],saved:papers.saved)
    precondition(missing[1]==1 && missing[2]==0)
    papers.add()
    precondition(papers[3]==0)
    papers.choose(6,on:3);papers.remove(1);papers.decoded(6,success:true)
    precondition(papers.count==2 && papers[1]==4 && papers[2]==6)
    papers.remove(2);papers.remove(1);precondition(papers.count==1)
    papers.add();precondition(papers[2]==0)
    var all=DesktopWallpapers(keys:keys,count:1)
    for _ in 1...10 {all.add()}
    precondition(all.count==8 && Set((1...8).map{all[$0]}).count==8)
    let empty=DesktopWallpapers(keys:[],count:0)
    precondition(empty.count==1 && empty.saved.isEmpty && empty.nextLoad(on:1,displaying:-1)==nil)
    for screen in [Box(0,0,640,480),Box(0,0,1120,800),Box(0,0,3840,2160),Box(0,0,720,1280)] {
        for n in 1...8 {
            let strip=DesktopStrip(screen,count:n)
            precondition(strip.previews.count==n && (strip.add==nil)==(n==8))
            let area=strip.windowArea(screen.inset(34))
            precondition(area.y>strip.band.bottom && area.bottom<=screen.bottom)
            for (i,p) in strip.previews.enumerated() {
                precondition(p.w>0 && p.h>0 && p.intersection(strip.band)==p)
                precondition(strip.target(p.cx,p.cy,from:1)==(i==0 ? nil:i+1))
                precondition(strip.target(p.right+4,p.cy,from:1)==nil)
            }
            if let add=strip.add {
                precondition(strip.target(add.cx,add.cy,from:1)==n+1)
                precondition(add.x>strip.previews.last!.right+4)
            }
        }
    }
}
print("Desktop wallpapers, loading order and preview targets passed.")

do {
    for rgb in [0,1,0x012345,0x80abff,0xffffff] {
        let color=SolidWallpaper(rgb:rgb)
        precondition(SolidWallpaper(id:color.id)==color && SolidWallpaper(key:color.key)==color)
    }
    for invalid in ["","#12345","#1234567","123456","#FFFFFF00","#-00001","#GGGGGG"] {
        precondition(SolidWallpaper(key:invalid)==nil)
    }
    for invalid in [-1,0,119,120,0xffffff,0x2000000] {precondition(SolidWallpaper(id:invalid)==nil)}
    let color=SolidWallpaper(key:"#0a4b6c")!
    var desktops=DesktopWallpapers(keys:["sea","land","cloud"],inherited:1)
    desktops.choose(2,on:1)
    desktops.choose(color.id,on:1)
    desktops.decoded(2,success:true)
    precondition(desktops[1]==color.id && desktops.saved["paper"]=="#0A4B6C")
    precondition(desktops.nextLoad(on:1,displaying:color.id)==nil)
    desktops.choose(1,on:1);desktops.decoded(1,success:false)
    precondition(desktops[1]==color.id)
    var restored=DesktopWallpapers(keys:["cloud","sea"],saved:desktops.saved)
    precondition(restored[1]==color.id && restored[2]==1)
    restored.choose(0,on:1);restored.decoded(0,success:true)
    precondition(restored.saved["paper"]=="cloud")
    restored.choose(color.id,on:2);restored.remove(1)
    precondition(restored[1]==color.id)
}
print("Solid wallpaper identity, persistence, replacement and late decodes passed.")

do {
    let head=[["state","ready",""],["say","3","Hello"]]
    let item=["extension","org.example.a","A","1.1","running","","2","6","1.0","1","What it does.","Somebody","","Clock","Red"]
    let slider=["setting","Limit","Number","Limit","90","50","105","°C"],pick=["setting","Unit","Choice","Unit","°C","0","0","","°C","°F"]
    let full=ExtensionReport(head+[item,["permission","Show notifications","Says something."],slider,pick,["setting","Town","Text","Town","","0","0",""],
        ["folder","home:Documents","Documents","1"],["menu","42 °C"],["line","One"],["button","Again"],
        ["found","k","B","","Downloads","problem","Info.plist is missing.","None","Gray"],["found","m","A","1.2","Downloads","update","","Sun","Teal"],
        ["ask","n","A","1.2","1.1","1","Somebody","","Sun","Teal"],["file","Downloads/A.pax","Star","Pink"],["grant","Show notifications","","Says something.","0"],["grant","Load pages from a.example","It could send.","Loads.","1"],
        ["notice","4","A","Text"]])!
    precondition(full.serial==3 && full.said=="Hello" && full.items.count==1 && full.notices[0].serial==4)
    let a=full.items[0]
    precondition(a.on && a.atLogin && a.previous=="1.0" && a.menu=="42 °C" && a.lines==["One"] && a.buttons==["Again"] && a.folders[0].shared)
    precondition(a.settings.map{$0.kind}==["Number","Choice","Text"] && a.settings[1].choices==["°C","°F"])
    precondition(a.summary=="Version 1.1  ·  2% of a processor core  ·  6 MB")
    precondition(!full.offers[0].usable && full.offers[1].label=="Update…")
    // What is new comes first, and the title says that this is a change.
    precondition(full.question!.ordered.map{$0.new}==[true,false] && full.question!.title=="Change “A” from 1.1 to 1.2?" && full.question!.wants.contains("more"))
    precondition(full != ExtensionReport(head)! && ExtensionReport(head)==ExtensionReport(head))
    // Nothing is used of a list that isn't what the service writes.
    var short=item;short.removeLast()
    var state=item;state[4]="maybe"
    let damaged:[[[String]]]=[[],[["say","1",""]],[["state","fine",""]],head+[short],head+[state],head+[slider],head+[["menu","x"]],head+[["grant","a","b","c","1"]],
        head+[["unknown"]],head+[["say","-1",""]],head+[item,["setting","L","Number","L","200","50","105",""]],head+[item,["setting","L","Number","L","5","5","5",""]],
        head+[item,["setting","U","Choice","U","K","0","0","","°C"]],head+[item,["setting","S","Switch","S","yes","0","0",""]],head+[item,["setting","S","Other","S","1","0","0",""]],
        head+[["ask","","A","1","","0","","","",""]],head+[["ask","n","A","1","","0","","","",""],["ask","m","A","1","","0","","","",""]]]
    for rows in damaged {precondition(ExtensionReport(rows)==nil,"\(rows)")}
    precondition(a.face.color=="Red" && a.face.sign=="control-clock" && full.files["Downloads/A.pax"]!.sign=="pk-star")
    // A name that isn't in the list never becomes the name of a file.
    let odd=ExtensionReport.Face("../../secret","../Blue")
    precondition(odd.color=="Blue" && odd.sign.isEmpty)
    let long="Load pages from "+String(repeating:"a",count:60)+".example.com"
    for width in 8...90 {
        let lines=wrapped(long+" and more",width){$0.count}
        precondition(lines.allSatisfy{$0.count<=width && !$0.isEmpty})
        precondition(lines.joined().filter{$0 != " "}==(long+" and more").filter{$0 != " "},"nothing is cut off")
    }
    precondition(wrapped("",10){$0.count}.isEmpty)
    print("Passed extensions: the list, damaged rows, new permissions first and text that is never cut off.")
}
// The logo breathes between full strength and a third, once in five seconds.
precondition(abs(pulse(0)-1)<1e-9 && abs(pulse(2.5)-0.34)<1e-9 && abs(pulse(5)-1)<1e-9)
precondition((0...500).allSatisfy{abs(pulse(Double($0)/10)-pulse(Double($0+1)/10))<0.05},"the pulse jumps")
for logo in GradientLogo.allCases {
    precondition(logo.phase(0)==0 && logo.phase(120)==0 && logo.phase(1)>0)
    for dark in [false,true] {
        let (a,b,c)=logo.colors(onDark:dark)
        for rgb in [a,b,c] {
            let light=MenuColors.luminance(rgb)
            precondition((dark ? (light+0.05)/0.05:1.05/(light+0.05))>=4.5)
        }
    }
}
for (mark,duration) in [("box",5.0),("aurora",6.0),("prism",8.0),("solar",5.0)] {
    var motion=LogoMotion()
    func frame(_ t:Double,_ hover:Bool=true,_ enabled:Bool=true)->(elapsed:Double,next:Double)? {
        motion.sample(mark,hovered:hover,enabled:enabled,at:t)
    }
    precondition(frame(0,false)==nil && frame(90,false)==nil,"idle desktop requested a logo frame")
    let start=frame(100)!
    precondition(start.elapsed==0 && start.next==100+(mark=="box" ? 0.1:1.0/15))
    precondition(frame(102)?.elapsed==2 && frame(100+duration-0.01)?.next==100+duration)
    precondition(frame(100+duration)==nil && frame(200)==nil,"parked pointer restarted animation")
    precondition(frame(201,false)==nil && frame(202)?.elapsed==0)
    precondition(frame(203,true,false)==nil && frame(204)==nil,"pause failed to cancel animation")
    precondition(frame(205,false,false)==nil && frame(206,true,false)==nil)
    precondition(motion.sample("cube",hovered:false,enabled:true,at:207)==nil)
    precondition(frame(208,false)?.elapsed==0 && frame(208+duration,false)==nil,"selection should play once")
    precondition(motion.sample("own:Pictures/Logo.png",hovered:true,enabled:true,at:220)==nil)
}
print("The N and gradient logos play once per hover or selection and rest without a timer.")
// Screenshots: the bar's parts follow each other without overlapping, and the area and corner picture stay on the screen.
do {
    let l=CaptureBarLayout(in:Box(0,30,1280,700),options:46,capture:48)
    precondition(l.bounds.cx==640 && l.bounds.bottom==704 && l.bounds.h==40)
    let parts=[l.close]+(0..<3).map{l.tool($0)}+[l.separators[0],l.options,l.separators[1],l.capture]
    for (a,b) in zip(parts,parts.dropFirst()) {precondition(a.right<=b.x,"the capture bar's parts overlap")}
    precondition(l.capture.right<=l.bounds.right && l.optionsText+46+6+CaptureBarLayout.chevron<=l.separators[1].x)
    precondition(captureArea(from:(700,450),to:(300,200),in:Box(0,0,1280,800))==Box(300,200,400,250))
    precondition(captureArea(from:(-20,700),to:(100,900),in:Box(0,0,1280,800))==Box(0,700,100,100))
    let shot="Screenshots/Screenshot 2026-12-26 at 3.03.38 PM.png"
    precondition(terminalBundlePath("Applications/Games/A b'$(x);.app")=="~/Applications/Games/A\\ b\\'\\$\\(x\\)\\;.app ")
    precondition(terminalBundlePath(".local/share/pacific-native-apps/test/files/My.app")=="~/.local/share/pacific-native-apps/test/files/My.app ")
    for path in ["Applications/../Test.app","Applications/Bad\n.app","Applications/Bad\u{1b}.app","/tmp/X.app","Applications/Tool","Applications//A.app"] {
        precondition(terminalBundlePath(path)==nil)
    }
    precondition(terminalFilePaths([shot])=="~/.local/share/pacific-native/Screenshots/Screenshot\\ 2026-12-26\\ at\\ 3.03.38\\ PM.png ")
    precondition(terminalFilePaths(["Desktop/a'b;$(x)","Documents/é"])=="~/.local/share/pacific-native/Desktop/a\\'b\\;\\$\\(x\\) ~/.local/share/pacific-native/Documents/é ")
    precondition(terminalFilePaths(["Clipboard/Screen shot.png"])=="~/.local/share/pacific-native/Clipboard/Screen\\ shot.png ")
    precondition(terminalFilePaths(["Clipboard/Screen shot.png"],imageRoot:"/tmp/Test Files")=="/tmp/Test\\ Files/Clipboard/Screen\\ shot.png")
    precondition(terminalFilePaths(["Pictures/test.JPG"],imageRoot:"~/Desktop")==nil)
    precondition(terminalFilePaths([shot],imageRoot:"/bad\nroot")==nil)
    precondition(terminalFilePaths(["Desktop/file.txt"],imageRoot:"/tmp")=="~/.local/share/pacific-native/Desktop/file.txt ")
    for invalid in ["Desktop/../file","Screenshots/line\nbreak","Pacific-Hybrid/Desktop/a","/tmp/a","Desktop//file"] {
        precondition(terminalFilePaths([shot,invalid])==nil)
    }
    let t=CaptureThumbLayout(screen:Box(0,0,1280,800),picture:(1280,800))
    precondition(t.bounds==Box(1280-14-200,800-14-125,200,125))
    precondition(CaptureThumbLayout(screen:Box(0,0,1280,800),picture:(1280,800),slide:1).bounds.x==1280)
    precondition(captureName("Screenshot 2026-12-24 at 6.10.23 PM",1)=="Screenshot 2026-12-24 at 6.10.23 PM.png")
    precondition(captureName("Screenshot 2026-12-24 at 6.10.23 PM",2)=="Screenshot 2026-12-24 at 6.10.23 PM 2.png")
    // Two rows, the bottom one red and the top one blue, made smaller to one pixel each and turned the right way up.
    let rows:[UInt8]=[255,0,0,255, 255,0,0,255, 0,0,255,255, 0,0,255,255]
    precondition(captureThumbnail(rows,2,2,1,2)==[0,0,255,255, 255,0,0,255])
    // Three by two pixels, numbered. The right two columns, bottom row first.
    let numbered:[UInt8]=(0..<18).map{UInt8($0)}
    precondition(capturePart(numbered,3,2,Box(1,0,2,2))==[12,13,14,255, 15,16,17,255, 3,4,5,255, 6,7,8,255])
    precondition(capturePart(numbered,3,2,Box(2,0,2,2)).isEmpty,"a part outside of the picture")
    var square=[UInt8](repeating:255,count:20*20*4)
    captureCorners(&square,20,20,radius:6)
    precondition(square[3]==0 && square[(10*20+10)*4+3]==255 && square[(19*20+19)*4+3]==0,"window corners")
}
print("Screenshots keep their bar, area and thumbnail in place.")
// The folders of the other variant.
do {
    precondition(OtherPlace.has("Pacific-Hybrid") && OtherPlace.has("Pacific-Hybrid/Documents") && !OtherPlace.has("Pacific-Hybrids") && !OtherPlace.has("Documents"))
    precondition(OtherPlace.inner("Pacific-Hybrid/Documents/Letters")=="Documents/Letters" && OtherPlace.inner("Pacific-Hybrid")=="" && OtherPlace.path("")=="Pacific-Hybrid")
    precondition(OtherPlace.packets("take",to:"Desktop",["Documents/a.txt","Documents/b.txt","Music/c.txt"])==["take\tmore\tDesktop\tDocuments\ta.txt\tb.txt","take\tlast\tDesktop\tMusic\tc.txt"])
    let many=(0..<900).map{"Documents/"+String(repeating:"é",count:100)+String($0)}
    let packets=OtherPlace.packets("give",to:"Documents/Letters",many)
    precondition(packets.count>40 && packets.allSatisfy{$0.utf8.count<=3910} && packets.filter{$0.hasPrefix("give\tlast\t")}.count==1 && packets.last!.hasPrefix("give\tlast\t"))
    precondition(packets.flatMap{$0.split(separator:"\t").dropFirst(4)}.count==900)
    precondition(VariantReport([])==nil && VariantReport([["error"]])==nil && VariantReport([["state","1","all","1"]])==nil)
    let r=VariantReport([["state","4","write","1"],["folder","Documents","","2","9"],["look","3","Documents/a.txt","3.txt",""],["job","2","done","5","5","1 hidden file"],["made","a 2.txt"],["made","../x"],["saved","2",""],["changed","Music"],["look","4","a","../../etc/passwd",""]])!
    precondition(r.answered==4 && r.there && r.folder?.others==2 && r.look?.file=="3.txt" && r.job?.running==false && r.made==["a 2.txt"] && r.saved?.number==2 && r.saved?.problem=="" && r.changed==["Music"])
    let items=VariantReport.items([["folder","Letters","0","5"],["file","a.txt","12","6"],["file",".secret","1","1"],["file","x"],["file","../y","1","1"]])
    precondition(items.map{$0.name}==["Letters","a.txt"] && items[0].directory && items[1].bytes==12)
}
print("The folders of the other variant passed.")

// Calculator: formulas, keys, graphs and the PDF
func f(_ s:String,_ deg:Bool=false,x:Double=0,y:Double=0,_ k:[String:Double]=[:])->String { do {return Formula.text(try Formula(s,known:k,degrees:deg)(x,y))} catch {return (error as! FormulaError).text} }
func eq(_ a:String,_ b:String,_ l:Int=#line) {precondition(a==b,"line \(l): got \(a), want \(b)")}
eq(f("1+2*3"),"7");eq(f("2^3^2"),"512");eq(f("-3^2"),"-9");eq(f("2x^2",x:3),"18");eq(f("sin 2x",x:.pi/4),"1");eq(f("sin x cos x",x:.pi/4),"0.5")
eq(f("sin^2 x + cos²x",x:1.3),"1");eq(f("sin^-1(1)",true),"90");eq(f("sin(180)",true),"0");eq(f("sin(210)",true),"-0.5");eq(f("cos(60)",true),"0.5");eq(f("cos(-60)",true),"0.5");eq(f("cos 90",true),"0");eq(f("tan 45",true),"1");eq(f("tan 135",true),"-1");eq(f("tan(-45)",true),"-1");eq(f("tan 90",true),"Undefined");eq(f("sin pi"),"0");eq(f("sin(17)",true),Formula.text(sin(17*Double.pi/180)))
eq(f("200+10%"),"220");eq(f("200-10%"),"180");eq(f("200*10%"),"20");eq(f("50+20%*3"),"50.6");eq(f("5!"),"120");eq(f("√16+∛27"),"7");eq(f("(-8)^(1/3)"),"-2");eq(f("root(3,-27)"),"-3");eq(f("log(8,2)"),"3");eq(f("log 1000"),"3");eq(f("ln e"),"1")
eq(f("xy",x:3,y:4),"12");eq(f("2pix",x:1),Formula.text(2*Double.pi));eq(f("|x-5|",x:1),"4");eq(f("a x + b",x:2,["a":3,"b":1]),"7");eq(f("1.5E3+1e-3"),"1500.001");eq(f("2e"),Formula.text(2*M_E));eq(f("min(3,1,2)"),"1");eq(f("mod(-1,3)"),"2");eq(f("x**2",x:5),"25")
eq(f(String(repeating:"(",count:300)),"Too many brackets.");eq(f(String(repeating:"-",count:400)+"1"),"Too many signs.")
func c(_ keys:String...)->String {var k=Calculator();keys.forEach{k.press($0)};return k.display}
eq(c("1","2","+","3","×","4","="),"24");eq(c("1","2","3","4",".","5"),"1,234.5");eq(c("5","+","3","=","="),"11");eq(c("5","±","²","="),"25");eq(c("9","√(",),"9√(");eq(c("√(","9","="),"3");eq(c("0",".","1","+","0",".","2","="),"0.3");eq(c("1","÷","0","="),"∞");eq(c("0","÷","0","="),"Undefined")
eq(c("2","^","1","0","="),"1,024");eq(c("8","ʸ√","3","="),"2");eq(c("5","+","×","2","="),"10");eq(c("1","E","5","="),"100,000");eq(c("sin(","3","0","="),"0.5");eq(c("1","2","⌫","⌫","⌫"),"0");eq(c("4","⁻¹","="),"0.25");eq(c("8","=","m+","AC","mr","×","2","="),"16");eq(c("1","0","0","+","5","%","="),"105");eq(c("3","=","7"),"7");eq(c("π"),"π");eq(c("5","+","±"),"5+");eq(c("²"),"0²")
eq(c("2","^","3","+","1","="),"9");eq(c("2","e","3","="),Formula.text(6*M_E));eq(c("5","10^","2","="),"500");eq(c("sin⁻¹(","1","="),"90");eq(f("sin(1,2)"),"sin takes one number.");eq(f("|x"),"A “|” is missing.");eq(f("2)"),"One “)” too many.")
do {
    func kind(_ s:String)->String {
        guard case .success(let p)=Plot.read([s])[0] else {return "bad"}
        return String(String(describing:p.kind).prefix{$0 != "("})
    }
    for (s,k) in [("y=sin x","function"),("sin x","function"),("f(x)=x^2","function"),("x=y^2","sideways"),("x=3","sideways"),("x^2+y^2=25","implicit"),("y=x+y^2","implicit"),("r=4cos(3θ)","polar"),("r=2","polar"),
                  ("(cos t,sin t)","curve"),("(2,3)","curve"),("(cos t,sin t,t)","wire"),("z=x y","surface"),("x y","surface"),("x^2+y^2+z^2=4","solid"),("a=2","number"),
                  ("y=t","bad"),("1=1","bad"),("a=x","bad"),("x=y=z","bad"),("(x,2)","bad"),("","bad"),("θ+x=1","bad")] {precondition(kind(s)==k,s+" is "+kind(s))}
    let parts=Plot.read(["y=a x","a=b+1","b=2"]);guard case .success(let line)=parts[0],case .function(let slope)=line.kind else {preconditionFailure()}
    precondition(slope(2)==6)
    func flat(_ s:String)->[Sketch.Line] {guard case .success(let p)=Plot.read([s])[0] else {preconditionFailure(s)};return GraphView().flat([(p,7)],600,400,.print).lines.filter{$0.rgb==7}}
    precondition(flat("sin x").count==1 && flat("floor(x)").count>=20 && flat("1/x").count==2)
    // √x begins at 0, in the middle of the picture, and tan has no line through its poles.
    let root=flat("√x");precondition(root.count==1 && abs(root[0].points[0].x-300)<0.01 && abs(root[0].points[0].y-200)<0.3)
    for l in flat("tan x") {for (p,q) in zip(l.points,l.points.dropFirst()) {precondition(q.y<=p.y+1e-6)}}
    for l in flat("x^2+y^2=25") {for p in l.points {precondition(abs(((p-[300,200])*(p-[300,200])).sum().squareRoot()-150)<0.2)}}
    guard case .success(let ball)=Plot.read(["x^2+y^2+z^2=49"])[0] else {preconditionFailure()}
    let v=GraphView(),seen=v.seen(v.scene([(ball,0x0a84ff)]),600,400,.print)
    precondition(seen.faces.count>5000 && seen.pixels(600,400,factor:1,paper:0xffffff)[200*600+300] != 0xffffffff)
    var paper=Paper();paper.text("Grüße (π)",20,bold:true);precondition(!paper.missing)
    paper.sketch(seen,600,400);for _ in 0..<80 {paper.text("line")};paper.text("日")
    let pdf=paper.file(title:"T"),text=String(decoding:pdf,as:UTF8.self)
    precondition(paper.missing && text.hasPrefix("%PDF-1.4") && text.hasSuffix("%%EOF\n") && text.contains("/Count 3"))
    precondition(storage.savePaper(pdf,at:"Documents/T.pdf") && !storage.savePaper(pdf,at:"Documents/T.pdf") && !storage.savePaper(pdf,at:"Documents/T.txt") && !storage.savePaper(pdf,at:"Trash/U.pdf"))
    precondition(storage.list("Documents").contains{$0.name=="T.pdf"} && storage.load("Documents/T.pdf")==nil)
}
print("Passed Calculator: formulas, keys, graphs and the PDF.")
// Questions: they belong to their window, stay on the screen, and the keys do what they do on a Mac
do {
    let wide:QuestionLayout.Measure={t,size,_ in t.count*size/2},screen=Box(0,0,1440,900),home=Box(300,200,640,400)
    func q(_ names:[String],_ over:Box?,tick:String?=nil)->QuestionLayout {QuestionLayout(title:"Do you want to terminate running processes in this window?",detail:"Closing this window will terminate the running process: sleep.",tick:tick,buttons:names,over:over,in:screen,top:28,measure:wide)}
    let a=q(["Terminate","Cancel"],home)
    precondition(a.panel.cx==home.cx && abs(a.panel.cy-home.cy)<=1 && a.panel.w==260 && a.title.count>1)
    precondition(a.buttons[0].x>a.buttons[1].right && a.buttons[0].y==a.buttons[1].y && a.buttons[0].bottom+16==a.panel.bottom)
    let three=q(["Save","Don’t Save","Cancel"],home,tick:"Apply to All")
    precondition(three.buttons.map(\.w)==[228,228,228] && three.buttons[0].y<three.buttons[1].y && three.buttons[2].bottom+16==three.panel.bottom && three.tick!.row.bottom<three.buttons[0].y)
    precondition(q(["OK"],nil).panel.cy<screen.cy && q(["OK"],nil).panel.cx==screen.cx)
    for corner in [Box(-500,-300,640,400),Box(1400,880,640,400)] {let p=q(["OK","Cancel"],corner).panel;precondition(p.x>=8 && p.y>=36 && p.right<=1432 && p.bottom<=892)}
    let f=QuestionLayout(form:"Save As",detail:String(repeating:"x",count:300),label:"Save As:",action:"Save",extra:"Delete",over:home,in:screen,top:28,measure:wide)
    precondition(f.detail.count==1 && f.detail[0].text.hasSuffix("…") && f.field.right==f.panel.right-20 && f.buttons[2].x==f.panel.x+20 && f.buttons[1].right+8==f.buttons[0].x && f.error.y<f.buttons[0].y)
    var e=NameEntry("Untitled.txt"),board="new\tname"
    precondition(e.press(118,0,command:true,clipboard:&board) == .typing && e.value=="")          // tabs never get into a name
    for c in "añ" {_=e.press(0,Int32(c.unicodeScalars.first!.value),clipboard:&board)}
    precondition(e.value=="añ");_=e.press(0xff08,clipboard:&board);precondition(e.value=="a")
    _=e.press(97,97,command:true,clipboard:&board);_=e.press(120,120,command:true,clipboard:&board);precondition(e.value=="" && board=="a")
    precondition(e.press(0xff0d,clipboard:&board) == .accept && e.press(46,46,command:true,clipboard:&board) == .cancel && e.press(46,46,clipboard:&board) == .typing && e.value==".")
    // The cursor, a selection and both ways of deleting.
    var n=NameEntry("Report.pdf",chosen:6)
    precondition(n.range==0..<6 && !n.selected);n.insert("Plan");precondition(n.value=="Plan.pdf" && n.caret==4)
    _=n.press(0xff51,shift:true,clipboard:&board);_=n.press(99,command:true,clipboard:&board);precondition(board=="n" && n.range==3..<4)
    _=n.press(0xffff,clipboard:&board);precondition(n.value=="Pla.pdf");_=n.press(0xff57,clipboard:&board);_=n.press(0xff08,clipboard:&board);precondition(n.value=="Pla.pd")
    _=n.press(0xff50,clipboard:&board);_=n.press(0xff08,clipboard:&board);_=n.press(0xff53,clipboard:&board);precondition(n.value=="Pla.pd" && n.caret==1)
    var g=NameEntry("ae",chosen:0);g.move(1);g.insert("\u{301}");precondition(g.value.count==2 && g.caret==1);g.insert("x");precondition(g.value=="a\u{301}xe")
}
print("Questions stay with their window.")

do {
    let board=Pasteboard(), custom=PasteboardType("org.example.cells")
    var count=0,first=PasteboardItem(),second=PasteboardItem()
    first.setString("one")
    first.setDataProvider(forType:.html) {count+=1;return Array("<b>one</b>".utf8)}
    first.setData([0,255],forType:custom)
    second.setString("two")
    board.writeObjects([first,second])
    first.setString("changed")
    precondition(board.types==[.string,.html,custom] && board.items.count==2)
    precondition(board.availableType(from:[.png,custom,.html])==custom && board.data(forType:custom)==[0,255])
    precondition(board.string()=="one\ntwo" && board.items[0].depositedData(forType:.html)==nil && count==0)
    precondition(board.string(forType:.html)=="<b>one</b>" && board.data(forType:.html) != nil && count==1)
    precondition(board.changeCount==1 && board.clearContents()==2 && board.types.isEmpty && board.string()==nil)
    board.setString("same");board.setString("same")
    precondition(board.changeCount==4 && board.data(forType:custom)==nil)
    var reply:PasteboardItem.Reply?,calls=0
    first.setDeferredRead(forType:.png){send in count+=1;reply=send}
    board.writeObjects([first])
    for _ in 0..<2 {board.loadData(forType:.png){bytes in precondition(bytes==nil);calls+=1}}
    precondition(count==2 && calls==0)
    board.setString("newer")
    reply?([42])
    precondition(calls==2 && board.string()=="newer")
    second.setDataProvider(forType:.html){board.clearContents();return [1]}
    board.writeObjects([second])
    precondition(board.data(forType:.html)==nil && board.items.isEmpty)
}
print("Passed pasteboard snapshots, preference, promises and replacement.")
do {
    let board=Pasteboard(),text="plain bold",marks=[UInt8](repeating:0,count:6)+[1,1,1,1]
    board.writeObjects([PasteboardItem(text:text,styles:marks)])
    precondition(board.items[0].depositedData(forType:.html)==nil)
    for _ in 0..<2 {board.loadStyles(for:text){precondition($0==marks)}}
    precondition(board.string(forType:.html)?.contains("plain <strong>bold</strong>")==true)
    board.writeObjects([PasteboardItem(filePath:"Documents/a"),PasteboardItem(filePath:"Desktop/b")])
    precondition(board.string()=="a\nb" && board.string(forType:.filePath)=="Documents/a\nDesktop/b")
    let image="Clipboard/One.png",bytes=Data([137,80,78,71,13,10,26,10])
    try bytes.write(to:URL(fileURLWithPath:root+"/"+image))
    precondition(storage.exists(image) && storage.list("Clipboard").isEmpty && !storage.save("a",at:"Clipboard/a.txt"))
    let transfer=try FileCopy(storage,image,into:"Desktop")
    while try !transfer.step() {}
    try transfer.finish(as:"One.png")
    let result=try Data(contentsOf:URL(fileURLWithPath:root+"/Desktop/One.png"))
    precondition(result==bytes)
}
print("Repeated rich paste, file names and private PNG staging passed.")

do {
    var profiles=TerminalProfiles(),work=TerminalProfile("Work")
    precondition(profiles.standard.shell == .bash && profiles.standard.theme==nil)
    for (_,palette) in TerminalTheme.presets {precondition(palette?.legible != false)}
    work.shell = .sh;work.folder="~/Project One";work.theme=TerminalTheme(0x141925,0xffffff,0x88bbff)
    profiles.list.append(work);profiles.preferred=work.id
    precondition(TerminalProfiles(profiles.saved)==profiles && profiles.standard==work)
    profiles.list[1].name="default"
    precondition(profiles.saved==nil)
    work.folder="~/../outside"
    precondition(work.issue != nil)
    work.folder="~";work.theme=TerminalTheme(0,0,0)
    precondition(work.issue != nil && TerminalProfiles("broken").list.count==1)
}
let terminalPath="/home/test/Projects/view.png"
let labeled=Array("Output [View a screenshot]("+terminalPath+") end")
precondition(TerminalLink.visible(labeled,at:15)==terminalPath)
precondition(TerminalLink.visible(labeled,at:2)==nil)
precondition(TerminalLink.visible(Array("[Inventory](<~/Documents/Review files/Inventory.tsv>)"),at:4)=="~/Documents/Review files/Inventory.tsv")
precondition(TerminalLink.visible(Array("[Script](<terminal:run>)"),at:3)==nil)
precondition(TerminalLink.visible(Array(terminalPath+"."),at:2)==terminalPath)
let webLink="https://example.invalid/Wiki_(term)?n=1&lang=en"
for label in [webLink,"URL="+webLink,"("+webLink+").","[URL]("+webLink+")"] {
    precondition(TerminalLink.visible(Array(label),at:14)==webLink)
}
precondition(TerminalLink.visible(Array("Startup (Pictures/Shoal/01-startup.png)"),at:13)=="~/Pictures/Shoal/01-startup.png")
precondition(TerminalLink.visible(Array("Look (Pictures/Trip One/1.png)."),at:20)=="~/Pictures/Trip One/1.png")
precondition(TerminalLink.visible(Array(".local/share/pacific-native/Desktop/tour.png"),at:4)=="~/.local/share/pacific-native/Desktop/tour.png")
precondition(TerminalLink.visible(Array("[Photo](Pictures/New.png)"),at:2)=="~/Pictures/New.png")
precondition(TerminalLink.visible(Array("Pictures/../file.png"),at:3)==nil)
precondition(TerminalLink.visible(Array("src/file.png"),at:3)==nil)
precondition(TerminalLink.target("Pictures/New.png")==nil)
precondition(TerminalLink.target("file:///home/test/a%20b.png") != nil)
precondition(TerminalLink.target("file:///home/test/x\nquit")==nil)
precondition(TerminalLink.target("terminal:rm")==nil && TerminalLink.target("open foo")==nil)
precondition(OtherPlace.terminalFolder("Pacific-Hybrid/Documents/Review notes"))
precondition(OtherPlace.terminalFolder("Pacific-Hybrid/Projects/Notes"))
for test in ["~/Projects/Field notes/", "/home/test/Projects/Field notes","Pacific-Hybrid/Projects/Field notes"] {
    precondition(OtherPlace.resolve(test,home:"/home/test")=="Pacific-Hybrid/Projects/Field notes")
}
for test in ["~/.ssh","~/Projects/../Documents","/home/testing/Projects","/etc","~/Projects//bad","~/Applications/A","~/x\tbad"] {
    precondition(OtherPlace.resolve(test,home:"/home/test")==nil)
}
precondition(!OtherPlace.terminalFolder("Pacific-Hybrid/Applications") && !OtherPlace.terminalFolder("Pacific-Hybrid"))
for name in ["Review.sh","Inventory.TSV","Report.CSV","Export.tab","Stock.psv","List.dsv"] {
    precondition(NativeVolume.previewOnly(name) && !NativeVolume.document(name))
}
do {
    var t=DelimitedTable("\u{feff}Name,Amount,Comment\r\n\"Hill, East\",10,\"line 1\r\nline 2\"\r\nNorth,2,\"a \"\"quote\"\"\"\r\nSouth,2,\r\nWest,-1.5,North\r\nOther\r\n",extension:"csv")!
    precondition(t.columns==3 && t.count==5 && t.title(0)=="Name")
    precondition(t.cell(1,0)=="Hill, East" && t.cell(1,2)=="line 1\r\nline 2" && t.cell(2,2)=="a \"quote\"")
    precondition(t.cell(3,2)=="" && t.cell(5,2)=="")
    t.sort(1);precondition(t.visible==[4,2,3,1,5])
    t.sort(1);precondition(t.visible==[1,2,3,4,5])
    t.filter("nOrTh");precondition(t.visible==[2,4])
    t.filter("NORTH",column:2);precondition(t.visible==[4])
    t.filter("unknown");precondition(t.visible.isEmpty)
    t.filter("line 2");precondition(t.visible==[1])
    t.filter("");precondition(t.visible==[1,2,3,4,5])
    t.sort(0);precondition(t.ascending && t.visible==[1,2,5,3,4])
    t.sort(nil);precondition(t.visible==[1,2,3,4,5])
    t.useHeader(false);precondition(t.visible==[0,1,2,3,4,5] && t.title(0)=="Column 1")
    t.useHeader(true);precondition(t.title(0)=="Name")
    var numbers=DelimitedTable("Value\n9007199254740993\n 2.5 \n9007199254740992\n2e1\n2a\n-4\n",extension:"csv")!
    numbers.sort(0);precondition(numbers.visible==[6,2,4,3,1,5])
    for (ext,sep) in [("tsv","\t"),("tab","\t"),("psv","|"),("dsv",";"),("csv",";"),("csv","\t")] {
        let s=DelimitedTable("\"Label, name\"\(sep)\(sep)C\nΔ\(sep)\"a\(sep)b\"\(sep)3\n\n",extension:ext)!
        precondition(s.title(1)=="Column 2" && s.cell(1,1)=="a\(sep)b" && s.columns==3 && s.count==1)
    }
    let excel=DelimitedTable("sep=;\r\nCity;Time\r\nOslo;10\r\n",extension:"csv")!
    precondition(excel.title(0)=="City" && excel.count==1)
    var wide=DelimitedTable(String(repeating:"a\t",count:20)+"z\n1\n"+String(repeating:"\t",count:20)+"tail",extension:"tsv")!
    wide.filter("tail",column:20);precondition(wide.columns==21 && wide.visible==[2])
    precondition(DelimitedTable("a,b\n",extension:"csv")?.count==0)
    precondition(DelimitedTable("a,b\n\"broken,2",extension:"csv")==nil)
    precondition(DelimitedTable("a,b\n1,2",extension:"sh")==nil)
    precondition(DelimitedTable("",extension:"csv")==nil)
    precondition(DelimitedTable(String(repeating:"a",count:NativeVolume.limit+1),extension:"csv")==nil)
    print("Delimited table previews, stable ordering and scoped filters passed.")
}

do {
    let original="\u{feff}sep=;\r\nName;Count;Comment\r\n\"Red\";10;\"A;B\"\r\n\r\nBlue;2\r\n"
    var t=DelimitedTable(original,extension:"csv")!
    t.sort(1);t.filter("blue")
    let found=t.find("BLUE")
    precondition(found==[.init(2,0)] && t.find("red").isEmpty)
    let changed=t.replacing(found[0],with:"Ice; \"blue\"\nWater")!
    precondition(changed.source=="\u{feff}sep=;\r\nName;Count;Comment\r\n\"Red\";10;\"A;B\"\r\n\r\n\"Ice; \"\"blue\"\"\nWater\";2\r\n")
    precondition(changed.sortedColumn==1 && changed.visible==[2] && changed.scope==nil && changed.query=="blue")
    precondition(t.replacing(.init(2,2),with:"added")?.source==original.dropLast(1)+";added\r\n")
    precondition(t.replacing(.init(2,0),with:"")?.visible.isEmpty==true)
    precondition(t.replacing(.init(2,1),with:"\u{0}")==nil)
    precondition(t.replacing(.init(2,0),with:String(repeating:"X",count:NativeVolume.limit))==nil)
    let file="Documents/Sheet.csv"
    precondition(storage.saveNew(Array(original.utf8),at:file))
    precondition(storage.saveTable(changed,at:file,previous:original))
    precondition(!storage.saveTable(t,at:file,previous:original) && storage.load(file)==changed.source)
    precondition(storage.permit(file,0o400)==nil && !storage.saveTable(t,at:file,previous:changed.source))
    precondition(storage.permit(file,0o700)==nil && !storage.saveTable(t,at:file,previous:changed.source))
    precondition(!storage.saveTable(t,at:"Documents/Run.sh",previous:original))
    print("Table find, precise cell replacement, stale, locked and executable saves passed.")
}

let folderAccess=VariantReport.items([["folder","Review","0","3","1","448"]]).first?.permissions
precondition(folderAccess?.mine==true && folderAccess?.bits==0o700)
print("Terminal link targets and visible labels passed.")

do {
    let a=FilePanel.Item("Documents/a.txt"),b=FilePanel.Item("Documents/b.txt"),c=FilePanel.Item("Documents/c.txt")
    let dir=FilePanel.Item("Documents/Letters",folder:true),off=FilePanel.Item("Documents/d.png",enabled:false)
    var p=FilePanel(.open,multiple:true)
    p.show([a,dir,off,b,c]);p.select(a);p.select(c,shift:true)
    precondition(p.action == .choose([a.path,b.path,c.path]))
    p.select(b,command:true);p.select(off)
    precondition(p.action == .choose([a.path,c.path]))
    p.query="c.";precondition(p.action == .choose([c.path]))
    p.query="";p.select(dir);precondition(p.action == .visit(dir.path))
    p.visit(dir.path);precondition(p.action==nil);p.step(-1);precondition(p.location=="Documents")
    var folder=FilePanel(.folder)
    folder.show([dir]);precondition(folder.action == .choose(["Documents"]))
    folder.select(dir);precondition(folder.action == .choose([dir.path]))
    var save=FilePanel(.save,name:"../no")
    save.show([a]);precondition(save.action==nil);save.select(a);precondition(save.action == .save(a.path))
    save.show([],destination:false);precondition(save.action==nil)
    let layout=FilePanelLayout(in:Box(0,0,580,400),over:nil,save:true,choices:true)
    precondition(layout.list.h>100 && layout.formats.right<layout.cancel.x && layout.side.right==layout.list.x)
}

do {
    let doc=TextBuffer()
    doc.format(1);doc.format(8);doc.insert("Ab")
    doc.format(0);doc.insert("c")
    precondition(doc.styles==[9,9,0] && doc.activeMarks==0)
    doc.undo();precondition(doc.text=="Ab" && doc.activeMarks==9)
    doc.select(0..<2);doc.format(0)
    precondition(doc.styles==[0,0]);doc.undo();precondition(doc.styles==[9,9])
    doc.insert("\nC\nD")
    doc.select(0..<5);precondition(doc.formatLines(.bullets))
    precondition(doc.text=="• Ab\n• C\nD" && doc.styles[2]==9)
    precondition(doc.formatLines(.numbers) && doc.text=="1. Ab\n2. C\nD")
    precondition(doc.formatLines(.indent) && doc.formatLines(.outdent))
    precondition(doc.formatLines(.plain) && doc.text=="Ab\nC\nD")
    doc.undo();precondition(doc.text=="1. Ab\n2. C\nD")
    let markup=TextBuffer("Hello 👋")
    markup.select(0..<5)
    precondition(markup.wrapHTML("strong") && markup.text=="<strong>Hello</strong> 👋" && markup.selected=="Hello")
    precondition(markup.wrapHTML("strong") && markup.text=="Hello 👋")
    markup.move(7);precondition(markup.wrapHTML("em") && markup.caret==11)
    markup.insert("!")
    precondition(RichText.decode(markup.text)?.styles.last==2 && !markup.wrapHTML("script"))
    print("TextEdit typing styles, lists, source tags and Undo passed.")
}

do {
    // What another program drags in. The name comes from a web page.
    let png:[UInt8]=[0x89,0x50,0x4e,0x47,13,10],jpg:[UInt8]=[0xff,0xd8,0xff,0xe0]
    precondition(Arrival("") == nil && Arrival("over x") == nil && Arrival("away 3") == nil)
    let fox=Arrival("over 3\ntext/html\nimage/png\ntext/uri-list")!,chrome=Arrival("drop 4\napplication/octet-stream;name=\"red.PNG\"\ntext/plain;charset=utf-8")!
    precondition(fox.number==3 && !fox.dropped && fox.picture && fox.addresses && !fox.text && chrome.dropped && chrome.picture && chrome.text)
    let paper=Arrival("over 5\napplication/octet-stream;name=a.pdf")!;precondition(paper.file && !paper.picture)
    let saved=[OtherPlace.path("Downloads/Field notes.pdf")]
    for extra in ["application/x-moz-file","application/vnd.portal.filetransfer"] {
        let hover=Arrival("over 7\ntext/uri-list\n"+extra)!,drop=Arrival("drop 7\ntext/uri-list\n"+extra)!
        precondition(hover.offersFile && hover.fileDrop(resolved:saved,name:"",data:nil)==nil)
        precondition(drop.fileDrop(resolved:saved,name:"",data:nil) == .copy(saved))
        for bad in ["file:///tmp/a","Desktop/../a","Trash/a","/Desktop/a","Downloads/.hidden",saved[0]] {
            precondition(drop.fileDrop(resolved:saved+[bad],name:"",data:nil)==nil)
        }
        precondition(drop.fileDrop(resolved:[],name:"",data:nil)==nil)
    }
    precondition(chrome.fileDrop(resolved:[],name:"../red.PNG",data:png) == .save(name:"red.PNG",bytes:png))
    let image=Arrival("drop 8\nimage/png\ntext/uri-list")!
    precondition(image.fileDrop(resolved:saved,name:"converted.png",data:png) == .copy(saved))
    precondition(image.fileDrop(resolved:[],name:"converted.gif",data:png) == .save(name:"converted.png",bytes:png))
    precondition(!Arrival("over 9\ntext/plain;charset=utf-8")!.offersFile)
    let name=Arrival.fileName
    precondition(name("\"red.png\"",png)=="red.png" && name("../../.bashrc",png)=="bashrc.png" && name("C:\\a\\b.jpeg",jpg)=="b.jpeg")
    precondition(name("photo.webp",png)=="photo.png" && name("cat.php",jpg)=="cat.php.jpg" && name("",png)=="Picture.png" && name("",[1,2]) == nil)
    precondition(name("a\u{202e}gnp.exe",[1])=="agnp.exe" && name(String(repeating:"é",count:300)+".png",png)!.utf8.count<=220)
    precondition(Arrival.address("# x\r\nhttps://me@example.org:80/a?b\r\n")!.host=="example.org:80" && Arrival.address("file:///etc/passwd") == nil)
}
print("Drops from other programs get safe names.")

do {
    let ids=TitleBarTheme.catalog.map{$0.id}
    precondition(Set(ids).count==ids.count && TitleBarTheme.resolve(nil)==nil && TitleBarTheme.resolve("../foo")==nil)
    let neutral=TitleBarTheme.resolve("GrayAcrylic")!
    precondition(neutral.acrylicColor=="Neutral" && neutral.saturation==0)
    precondition(neutral.light.fallback>neutral.dark.fallback)
    for m in [neutral.light,neutral.dark] {
        for rgb in [m.tint.rgb,m.fallback,m.text,m.tools,m.fill,m.symbol] {
            precondition(rgb==(rgb & 255)*0x010101)
        }
    }
    let gray=TitleBarTheme.resolve(neutral.id,acrylicColor:"Gray")!
    precondition(gray.acrylicColor=="Gray" && gray.saturation>0)
    precondition(TitleBarTheme.resolve("Solid",acrylicColor:"Ocean")?.acrylicColor==nil)
    precondition(TitleBarTheme.resolve(nil,acrylicColor:"Rose")==nil)
    func luminance(_ color:Int)->Double {
        func linear(_ shift:Int)->Double {
            let n=Double((color>>shift)&255)/255
            return n<=0.04045 ? n/12.92:pow((n+0.055)/1.055,2.4)
        }
        return 0.2126*linear(16)+0.7152*linear(8)+0.0722*linear(0)
    }
    func ratio(_ a:Int,_ b:Int)->Double {
        let x=luminance(a)+0.05,y=luminance(b)+0.05
        return max(x,y)/min(x,y)
    }
    for invalid in ["unknown","#abc","#GGGGGG","#1234567","112233","#+12345"] {
        precondition(TitleBarTheme.resolve(gray.id,acrylicColor:invalid)?.acrylicColor==neutral.acrylicColor)
    }
    for dark in [false,true] {
        for rgb in ["#000000","#ffffff","#757575","#239bdd","#970027"] {
            let theme=TitleBarTheme.resolve(gray.id,acrylicColor:rgb)!
            let m=theme.material(dark:dark)
            precondition(theme.customTint==rgb.uppercased() && m.fallback==Int(rgb.dropFirst(),radix:16))
            precondition(ratio(m.text,m.fallback)>=4.5 && m.tools==m.text)
            precondition(theme.frame(dark:dark,contrast:false,controls:.color)==gray.frame(dark:m.text != 0,contrast:false,controls:.color))
        }
        let acrylics=TitleBarTheme.acrylics
        precondition(Set(acrylics.map{$0.material(dark:dark).fallback}).count==acrylics.count)
        for theme in acrylics {
            let loaded=TitleBarTheme.resolve(gray.id,acrylicColor:theme.acrylicColor)!
            let m=loaded.material(dark:dark)
            precondition(loaded.acrylicColor==theme.acrylicColor && loaded.id==gray.id)
            precondition(m.background(contrast:false,reduceTransparency:true,backdrop:true)==Color(m.fallback))
            for bg in [m.tint.rgb,m.fallback] {
                precondition(ratio(m.text,bg)>=4.5 && ratio(m.tools,bg)>=4.5 && ratio(m.fill,bg)>=3)
            }
            precondition(ratio(m.symbol,m.fill)>=4.5)
        }
    }
    precondition(gray.preferred == .monochrome && WindowControls(saved:"stale")==gray.preferred)
    for dark in [false,true] {
        let m=gray.material(dark:dark)
        precondition(m.tint==Color(dark ? 0x27292d:0xe4e4e4,dark ? 0.73:0.68))
        for contrast in [false,true] {for reduce in [false,true] {for wallpaper in [false,true] {
            let background=m.background(contrast:contrast,reduceTransparency:reduce,backdrop:wallpaper)
            precondition(background==(contrast || reduce || !wallpaper ? Color(m.fallback):m.tint))
        }}}
    }
    for width in stride(from:150,through:1100,by:7) {
        for label in [nil,28,90,980] {
            let b=Box(-13,25,width,300)
            let bar=DiminutiveTitleBar(b,threeControls:true,tools:8,actionWidth:label)
            let lights=[bar.close,bar.minimize!,bar.zoom!]
            for (i,r) in lights.enumerated() {
                precondition(r==b.child(6+28*i,2,28,27))
                let mark=DiminutiveTitleBar.mark(r)
                precondition(mark.intersection(r)==mark && mark.w==24 && mark.h==25)
                precondition(mark.x+mark.right==r.x+r.right && mark.y+mark.bottom==2*b.y+DiminutiveTitleBar.height)
                for scale in [1,2] {
                    let x=(r.right-b.x)*scale
                    if i<2 {precondition(x==(lights[i+1].x-b.x)*scale && !r.has(r.right,r.cy))}
                }
            }
            precondition(bar.title.x==b.x+95 && bar.title.w>=32 && bar.content==b.child(5,31,width-10,264))
            for r in bar.tools {precondition(r.w==30 && r.h==25 && r.y==b.y+3)}
            let row=lights+[bar.title]+bar.tools.reversed()+[bar.actionHit].compactMap{$0}
            for (a,z) in zip(row,row.dropFirst()) {precondition(a.right<=z.x && z.intersection(b)==z)}
            if width>=600 && (label ?? 0)<150 {precondition(bar.tools.count==8)}
        }
    }
    // The words in the middle of a title bar: exactly in the middle when there is room, never over the title or the tools.
    for width in 200...1100 {
        let b=Box(-13,25,width,300),bar=DiminutiveTitleBar(b,threeControls:true,tools:4)
        let from=bar.title.x+90,to=bar.title.right-6
        guard let middle=DiminutiveTitleBar.centered(b,160,21,cy:bar.title.cy,from:from,to:to) else {precondition(to-from<160);continue}
        precondition(middle.w==160 && middle.x>=from && middle.right<=to && middle.y>b.y && middle.bottom<b.y+DiminutiveTitleBar.height)
        if width>=620 {precondition(abs(middle.cx-b.cx)<=1)}
    }
    precondition(DiminutiveTitleBar.centered(Box(0,0,900,300),0,21,cy:15,from:0,to:900)==nil)
    let entries=["Search","Share","Back","Forward"]
    var order=TitleToolOrder(entries,saved:"!Share|Back|Missing|Back")
    precondition(order.visible==["Back","Search","Forward"])
    order.move("Forward",to:0)
    precondition(TitleToolOrder(entries,saved:order.saved).visible==["Forward","Back","Search"])
    precondition(TitleToolOrder(entries,saved:nil).visible==entries)
    precondition(FrameAction.expansion(fullScreen:true,inFullScreen:false,zoomable:true,zoomed:false,option:false) == .enter)
    precondition(FrameAction.expansion(fullScreen:true,inFullScreen:true,zoomable:true,zoomed:false,option:false) == .exit)
    precondition(FrameAction.expansion(fullScreen:true,inFullScreen:false,zoomable:true,zoomed:true,option:true) == .restore)
    precondition(FrameAction.expansion(fullScreen:false,inFullScreen:false,zoomable:true,zoomed:false,option:false) == .zoom)
    precondition(FrameAction.expansion(fullScreen:false,inFullScreen:false,zoomable:false,zoomed:false,option:false)==nil)
    let viewport=Box(10,16,560,258)
    precondition(PreviewLayout(glass:viewport,viewing:true,borderless:true).canvas==viewport)
    precondition(PreviewLayout(glass:viewport,viewing:false,borderless:true).canvas.y==47)
    print("Title bar presets, actions, compact geometry, saved order and borderless previews passed.")
}

do {
    let defaults=IconSelection.desktop()
    precondition(defaults.letters == .deep && defaults.face(.finder,system:.whiteSur).asset=="letters-dark-finder")
    precondition(IconSelection.desktop(IconSelection().desktopPreferences).letters==nil)
    precondition(IconSelection.desktop(["iconTheme":"Tela-circle"]).letters==nil)
    precondition(IconSelection.desktop(["icon.letters":"invalid"]).letters==nil)
    precondition(IconSelection().fallback(process:"test",name:"A")==nil)
    let inkMark=LetterSet.ink.mark(.finder)
    precondition(inkMark.colors(IconStyle(),dark:true,accent:0,surface:0xffffff).fg==0)
    precondition(inkMark.colors(IconStyle(),dark:false,accent:0,surface:0).fg==0xffffff)
    for value in [""," ","AB","/",";","=","\n","\u{200b}","\u{202e}"] {
        precondition(IconSelection(["icon.finder":"mark:"+value]).finderSymbol==nil)
    }
    for symbol in ["Q","★","é","⚓","🌙"] {
        var custom=IconSelection(["icon.finder":"mark:"+symbol,"icon.terminal":"mark:X"])
        precondition(custom.finderSymbol==symbol && custom.overrides[.terminal]==nil)
        precondition(custom.face(.finder,system:.whiteSur).mark?.text==symbol)
        precondition(IconLook(IconLook("Symbol",custom).text)?.selection==custom)
        custom.reset(.finder)
        precondition(custom.finderSymbol==nil)
    }
    for set in LetterSet.allCases {
        var chosen=defaults
        chosen.letters=set
        let missing=chosen.fallback(process:"_quartz",name:"Different name")!.mark!
        precondition(missing.text=="Q" && missing==chosen.fallback(process:"_quartz",name:"Renamed")!.mark)
        precondition(set.processMark("",name:"Étoile").text=="É" && set.processMark("---",name:"").text=="?")
        precondition(chosen.face(.screenshot,system:.whiteSur).mark?.text=="S")
        precondition(chosen.face(.recorder,system:.whiteSur).mark?.text=="R")
        let download=chosen.face(.downloads,system:.whiteSur)
        precondition(download.mark?.download==true && IconCollection.files.pictures(matching:"downloads").contains(download.asset))
        var other=chosen
        other.overrides[.downloads]="folder-metal-silver"
        precondition(other.face(.downloads,system:.whiteSur).mark==nil)
        other.overrides[.finder]="finder-diagonal-ink"
        precondition(other.face(.finder,system:.whiteSur).mark==nil)
        other.reset(.finder)
        other.base=IconFinish(IconStyle(shape:.original,background:"white",tint:"white"),dark:IconStyle(shape:.original,background:"black",tint:"black"))
        let face=other.face(.finder,system:.whiteSur)
        for dark in [false,true] {
            let colors=face.mark!.colors(face.finish.style(dark:dark),dark:dark,accent:0xffffff)
            precondition(colors.fg==(dark ? 0xffffff:0))
            for name in IconStyle.colors {
                for tone in IconStyle.colors {
                    let style=IconStyle(shape:.original,background:name.name,tint:tone.name)
                    let pair=missing.colors(style,dark:dark,accent:0xffffff)
                    let a=MenuColors.luminance(pair.fg),b=MenuColors.luminance(pair.bg ?? (dark ? 0x242428:0xf4f4f6))
                    precondition((max(a,b)+0.05)/(min(a,b)+0.05)>=4.5)
                }
            }
        }
        precondition(IconSelection.desktop(chosen.desktopPreferences)==chosen)
        precondition(chosen.face(.folder,system:.whiteSur)==IconSelection().face(.folder,system:.whiteSur))
    }
    for kind in [ArtworkKind.icon,.dock] {
        let pixels=[UInt8](repeating:88,count:kind.width*kind.height*4)
        precondition(storage.storeArtwork(kind,[0])==nil)
        let id=storage.storeArtwork(kind,pixels)!
        precondition(kind.accepts(id) && !kind.accepts(id+"/..") && storage.artwork(kind,id)==pixels)
        precondition(storage.artwork(kind == .icon ? .dock:.icon,id)==nil)
        if kind == .icon {
            let custom=IconSelection.desktop(["icon.finder":id])
            precondition(custom.face(.finder,system:.whiteSur).asset==id && IconSelection.desktop(custom.desktopPreferences)==custom)
        }
    }
    precondition(Metric.dockGap==2 && Metric.dockPad==3 && Metric.dockDepth(52)==61)
    precondition(DockEdge.preferred(nil) == .left && DockEdge.preferred("Bottom") == .bottom)
    let pinned=DockFolder.unique(["Downloads","Documents/Work","Downloads","Trash","Documents/..","Desktop/.private","/home"].map{DockFolder($0)})
    precondition(pinned.map(\.path)==["Downloads","Documents/Work"])
    let screen=Box(0,0,1024,768)
    for edge in DockEdge.allCases {
        let slot=edge.box(245,6,52,52,in:screen)
        precondition(edge.axis(slot.x,slot.y)==245 && edge.distance(slot.cx,slot.cy,in:screen)==32)
        let work=DesktopLayout.workArea(screen,dock:52,hidden:false,edge:edge,acrylic:true)
        let hidden=DesktopLayout.workArea(screen,dock:52,hidden:true,edge:edge,acrylic:true)
        precondition(work==DesktopLayout.workArea(screen,dock:52,hidden:false,edge:edge))
        precondition(hidden.w-work.w+hidden.h-work.h==67)
        precondition(!work.has(slot.cx,slot.cy) && hidden.has(slot.cx,slot.cy))
        for n in [2,90] {
            let layout=DownloadLayout(mode:.automatic,items:n,anchorX:slot.cx,dockTop:690,screen:screen,edge:edge,anchorY:slot.cy)
            precondition(layout.mode==(n==2 ? .fan:.grid))
            for i in 0..<layout.count {
                let cell=layout.cell(i)
                precondition(cell.x>=work.x && cell.right<=work.right && cell.y>=work.y && cell.bottom<=work.bottom)
            }
        }
    }
}
print("Dark Pastels, saved icon overrides, PNG storage, Dock edges and folder layouts passed.")

do {
    precondition(DefaultApp.fileExtension(".CSV")=="csv" && DefaultApp.fileExtension("C++")=="c++")
    for invalid in ["",".","..pdf","a/b","a b","x.y","@","x\ty",String(repeating:"z",count:33)] {
        precondition(DefaultApp.fileExtension(invalid)==nil)
    }
    let report=DefaultApp.catalogue([
        ["category","text","viewer.desktop","single","1"],
        ["choice","text","viewer.desktop","Viewer","txt|md"],
        ["choice","text","bad","bad","txt"],
        ["category","images","viewer.desktop","mixed","1"],
        ["choice","images","viewer.desktop","Viewer","jpg|jpeg|png"],
        ["category","folders","manager.desktop","single","0"]
    ])
    let text=report["text"]!,folders=report["folders"]!
    precondition(text.choices.count==1 && text.changed && !folders.changed)
    precondition(text.selection(outside:["jpg"],quick:false,manager:nil)=="editor")
    precondition(text.selection(outside:[],quick:true,manager:nil)=="quick")
    precondition(text.selection(outside:["txt"],quick:false,manager:nil)=="mixed")
    precondition(text.selection(outside:["md","txt"],quick:true,manager:nil)=="viewer.desktop")
    precondition(report["images"]!.selection(outside:[],quick:false,manager:nil)=="quick")
    precondition(report["images"]!.selection(outside:["png","jpg","jpeg"],quick:false,manager:nil)=="mixed")
    precondition(folders.selection(outside:[],quick:true,manager:nil)=="finder")
    precondition(folders.selection(outside:[],quick:false,manager:"manager.desktop")=="manager.desktop")
    precondition(TerminalLink.visible(Array("mailto:user@example.invalid"),at:3)=="mailto:user@example.invalid")
    print("Default Apps built-in viewers, file overrides, folder selection and mail links passed.")
}
do {
    var calc=Calculator()
    func press(_ keys:String...) {keys.forEach{calc.press($0)}}
    press("2","+","3","=")
    precondition(calc.history.map(\.sum)==["2+3"] && calc.history[0].number=="5")
    press("=");precondition(calc.history.last?.sum=="5+3")
    press("×");calc.recall("5");press("=");precondition(calc.display=="40")
    calc.recall("7");precondition(calc.display=="7")
    press("1","÷","0","=");precondition(calc.history.last?.number==nil)
    press("√(");calc.recall("-4");precondition(calc.display=="√(−4")
    let saved=try JSONEncoder().encode(calc.history)
    var other=Calculator();other.restore(try JSONDecoder().decode([Calculator.Line].self,from:saved))
    precondition(other.history==calc.history && other.display=="0")
    for _ in 0...200 {press("AC","1","+","1","=")}
    precondition(calc.history.count==200)
    calc.forget();precondition(calc.history.isEmpty)
    print("Calculator history, recall and restore passed.")
}

do {
    precondition(HotCorners.at(-1,-1,900,720,HotCorners.reach)==nil)
    for set in LetterSet.allCases {
        var draft=IconSelection(["icon.letters":set.rawValue,"icon.finder":"finder-smile"])
        draft.copyIcon(from:.terminal,to:.finder,system:.whiteSur)
        let restored=IconSelection(draft.preferences)
        precondition(restored==draft && restored.face(.finder,system:.whiteSur).mark==restored.face(.terminal,system:.whiteSur).mark)
        draft.copyIcon(from:.finder,to:.launcher,system:.whiteSur)
        precondition(draft.overrides[.finder]==draft.overrides[.launcher])
    }
}

do {
    let teal=SaturationRamp(0x21b5b0)
    precondition(teal.percent==82 && teal.rgb(at:0)==0xb5b5b5 && teal.rgb(at:100)==0x00b5af)
    precondition(teal.rgb(at:82)==0x21b5b0 && teal.rgb(at:-1)==teal.rgb(at:0))
    precondition(SaturationRamp(0x808080,hue:0xff0000).rgb(at:50)==0x804040)
    precondition(SaturationRamp(0).rgb(at:100)==0 && SaturationRamp(0xffffff).percent==0)
    precondition(SaturationRamp(0x0000ff).rgb(at:120)==0x0000ff)
    print("Passed saturation endpoints, hue restoration, grays and clamping.")
}

do {
    var panes=PaneIdentifiers()
    let kept=panes.number("minimized")
    precondition(kept==1 && panes.number("")==0)
    for i in 1...1_000_000 {
        let key="document-\(i)",n=panes.number(key)
        precondition(n>1 && n<=999999 && panes.window(n)==key)
        panes.forget(key)
        precondition(panes.window(n)==nil)
    }
    precondition(panes.number("minimized")==kept && panes.window(kept)=="minimized")
}
print("A million document closures released pane identifiers without losing a minimized window.")

do {
    func packet(_ panes:[Pane])->String {
        Pane.layout(panes,screen:Box(0,0,99999,99999),grab:true,serial:123,raised:1)
    }
    let menu=Pane(id:0,box:Box(4,5,90,16),radius:6)
    let screen=Box(0,0,1440,900)
    let cover=[Pane(id:0,box:screen,radius:0)]
    precondition(Pane.layout(cover,screen:screen,grab:false,desktop:true,serial:1,raised:1)=="panes 1440 900 2 1 1|0,0,0,1440,900,0")
    precondition(Pane.layout(cover,screen:screen,grab:true,desktop:true,serial:1,raised:1).hasPrefix("panes 1440 900 3 "))
    let kept=Pane.keeping(bar:30,slim:26,edge:.right)
    precondition(kept==30<<16|26<<8|2<<2 && Pane.keeping(bar:999,slim:999,edge:.bottom)==0xffff00)
    precondition(Pane.layout(cover,screen:screen,grab:true,keeping:kept,serial:1,raised:1).hasPrefix("panes 1440 900 \(kept+1) "))
    let narrow=Pane(id:9,box:Box(-3,40,6,40),radius:0)
    precondition(packet([narrow,menu])=="panes 99999 99999 1 123 1|9,0,40,3,40,0|0,4,5,90,16,6")
    let many=(1...92).map{Pane(id:$0,box:menu.box,radius:6)}
    precondition(packet(many+[menu])==packet(Array(many.suffix(80))+[menu]))
    let small=(1...9).flatMap {id in (0..<25).map{Pane(id:id,box:Box($0,0,1,1),radius:0)}}
    let packed=packet(small+[menu])
    precondition(packed.split(separator:"|").count==1+6*24+1 && packed.contains("|9,24,0,1,1,0|0,"))
    let large=(999990...999999).flatMap {id in (10000..<10024).map{Pane(id:id,box:Box($0,10000,30000,20000),radius:10)}}
    let bounded=packet(large+[menu])
    precondition(bounded.utf8.count<=3900 && bounded.utf8.count>3100)
    precondition((bounded.split(separator:"|").count-2)%24==0 && bounded.hasSuffix("|999999,10023,10000,30000,20000,10|0,4,5,90,16,6"))
}

do {
    var gesture=DragGesture(300,260)
    precondition(!gesture.update(302,256) && gesture.update(301,265) && gesture.update(300,260))
    let work=Box(70,30,850,570)
    var saved=DesktopWidgets("Unknown,20,30|Clock,-1,200|Weather,30,40")
    precondition(saved.entries.count==1)
    for widget in Widget.allCases where widget.works {
        let box=DesktopWidgets.box(widget,-10,9000,in:work)
        precondition(box.x>=work.x && box.bottom<=work.bottom)
        saved.place(widget,box.x,box.y)
        saved.place(widget,box.x+10,box.y)
    }
    precondition(DesktopWidgets(saved.saved).saved==saved.saved)
    precondition(saved.entries.count==Widget.allCases.filter{$0.works}.count)
    saved.remove(.weather);precondition(!saved.contains(.weather))
    for dark in [true,false] {
        let palette=Palette(dark:dark)
        precondition(palette.pane.rgb==palette.alert.rgb && palette.alert.opacity==1)
    }
    precondition(NativeVolume.media("Film.webm") && NativeVolume.media("Music.M4A") && !NativeVolume.media("Not a track.txt"))
}

do {
    for base in TitleBarTheme.catalog {
        for color in ["Lagoon","Rose","#102030","#FEDCBA"] {
            let colored=TitleBarTheme.styled(base.id,color:color)!
            precondition(colored.id==base.id && colored.acrylicColor==color)
            precondition(colored.controlScale==base.controlScale && colored.rimmed==base.rimmed)
            precondition(colored.sigma==base.sigma && colored.preferred==base.preferred)
            for dark in [false,true] {
                let picked=TitleBarTheme.resolve("GrayAcrylic",acrylicColor:color)!
                precondition(colored.material(dark:dark).fallback==picked.material(dark:dark).fallback)
                let name=colored.frame(dark:dark,contrast:true,controls:.monochrome)
                precondition(TitleBarTheme.variants.contains{theme in [true,false].contains{theme.frame(dark:$0,contrast:true,controls:.monochrome)==name}})
            }
        }
        precondition(TitleBarTheme.styled(base.id,color:nil)!.light.fallback==base.light.fallback)
        precondition(TitleBarTheme.styled(base.id,color:"bad")!.light.fallback==base.light.fallback)
    }
    precondition(TitleBarTheme.styled("Standard",color:"Iris")==nil)
}
do {
    for theme in [nil]+TitleBarTheme.catalog.map(Optional.some) {
        let prefix=FrameAppearance.prefix(theme)
        for dark in [true,false] {
            func style(_ values:[String:String])->FrameAppearance {
                FrameAppearance(theme:theme,dark:dark,settings:Dictionary(uniqueKeysWithValues:values.map{(prefix+$0.key,$0.value)}))
            }
            let initial=style([:])
            precondition(initial.strokeEnabled==dark && initial.strokeColor==0xffffff && initial.shade==0)
            precondition(initial.decoration(contrast:false,controls:.color).hasSuffix(" stroke #FFFFFF")==dark)
            precondition(style(["strokeEnabled":"1"]).strokeEnabled)
            precondition(!style(["strokeEnabled":"0","stroke":"#123456"]).strokeEnabled)
            precondition(FrameAppearance(theme:theme,dark:dark,settings:["contrast":"1"]).strokeEnabled)
            let limits=10...(theme==nil ? 18:24)
            let normal=theme==nil ? 12:theme?.id=="Minimal" ? 19:23
            precondition(initial.buttonRange==limits && initial.buttonSize==normal && initial.buttonScale==1)
            for size in limits {
                let sized=style(["buttonSize":String(size)])
                let name=sized.decoration(contrast:true,controls:.color)
                precondition(sized.buttonSize==size && name.contains(" buttons ") == (size != normal))
                let diameter=theme.map{22.8 * $0.controlScale} ?? 12
                precondition(abs(sized.buttonScale*diameter-Float(size))<0.5)
            }
            for value in ["", "-1", "9", String(limits.upperBound+1), "9999999999999999999999999", "12px"] {
                precondition(style(["buttonSize":value]).buttonSize==normal)
            }
            if theme==nil || theme?.id=="Solid" {precondition(initial.transparency==0)}
            let clear=style(["acrylic":"100","stroke":"#ff9900","shade":"100"])
            precondition(clear.blur>0 && clear.material.tint==Color(0xffffff,0) && clear.material.text==0)
            precondition(clear.decoration(contrast:false,controls:.color).hasSuffix("Light #FFFFFF stroke #FF9900"))
            let solid=style(["acrylic":"0","strokeEnabled":"0","shade":"-100"])
            precondition(solid.material.tint==Color(0) && solid.material.tools==0xffffff)
            precondition(solid.decoration(contrast:false,controls:.monochrome).hasSuffix("Dark #000000"))
            let invalid=style(["shade":"-101","acrylic":"101","stroke":"#00000X","blur":"200"])
            precondition(invalid.strokeColor==0xffffff && invalid.shade==0 && invalid.blur==initial.blur)
            precondition(invalid.transparency==initial.transparency)
            let adjusted=style(["transparency":"-7","shade":"15","blur":"8"])
            precondition(adjusted.transparency==max(0,initial.transparency-7) && adjusted.blur==initial.blur+8)
            let fixed=style(["acrylic":"68","transparency":"-7"])
            precondition(fixed.transparency==68)
            precondition(solid.sidebar(contrast:false,reduceTransparency:false)==nil)
            precondition(solid.overrides(contrast:true,reduceTransparency:true).isEmpty)
            precondition(clear.overrides(contrast:false,reduceTransparency:false).isEmpty)
            precondition(clear.overrides(contrast:true,reduceTransparency:false).map{$0.key}==["contrast"])
            precondition(clear.overrides(contrast:true,reduceTransparency:true).map{$0.key}==["contrast","reduceTransparency"])
            precondition(clear.sidebar(contrast:true,reduceTransparency:false)==nil)
            precondition(clear.sidebar(contrast:false,reduceTransparency:true)==nil)
            if theme != nil {
                let a=clear.sidebar(contrast:false,reduceTransparency:false)!
                let b=fixed.sidebar(contrast:false,reduceTransparency:false)!
                precondition(a.opacity>0.5 && a.opacity<b.opacity && b.opacity<1 && a.rgb==b.rgb)
            } else {precondition(clear.sidebar(contrast:false,reduceTransparency:false)==nil)}
            for flags in [(true,false,true),(false,true,true),(false,false,false)] {
                precondition(fixed.material.background(contrast:flags.0,reduceTransparency:flags.1,backdrop:flags.2)==Color(fixed.material.fallback))
            }
        }
    }
}

do {
    let page=ReplyText("## Review\n- **Strong** and *gentle* with `code`\n```swift\nlet n = **2**\n```").buffer
    precondition(page.text=="Review\n•  Strong and gentle with code\nlet n = **2**")
    precondition(page.styles[0]==ReplyText.heading && page.styles[7]==ReplyText.bullet && page.styles[10]==1)
    precondition(page.styles.contains(2) && page.styles.last==ReplyText.code)
    precondition(ReplyText("unfinished **mark and `code").buffer.text=="unfinished **mark and `code")
    let header="## Day by day\n- day: directed packets blocked / other packets blocked / authentication failures / administrator uses / program crashes / hottest processor"
    let days=header+"\n- Mon 01 Jan: 1 / 200 / 0 / 1 / 9 / not measured\n- Tue 02 Jan: 0 / 90 / 0 / 0 / 0 / 45 °C"
    let parsed=DailyReadings(days)!
    precondition(parsed.days==["Mon 01 Jan","Tue 02 Jan"] && parsed.body=="## Day by day")
    precondition(parsed.values==[[1,200,0,1,9,nil],[0,90,0,0,0,45]])
    precondition(DailyReadings(days+"\n- partial")==nil && DailyReadings(days+"\n- Wed 03 Jan: 0 / 1 / 2 / 3 / 4 / NaN °C")==nil)
    print("Rich replies, literal code and daily chart readings passed.")
}

do {
    var owners=WindowOwners()
    let web="shared-0000000000000001",browser="shared-0000000000000002",window="0000000000000003"
    precondition(owners.owner(window,name:"Chromium")=="window-"+window)
    owners.register(web,name:"Web",running:true)
    owners.register(browser,name:"Chromium",running:false)
    owners.bind(window,to:web)
    let views=[window,window].map{owners.owner($0,name:"Chromium")}
    precondition(Set([web]+views)==[web])
    precondition(owners.owner("0000000000000002",name:"Web")==browser)
    owners.bind("unknown",to:"files")
    precondition(owners.owner("unknown",name:"Other")=="window-unknown")
    owners.register("first",name:"Viewer",running:false)
    owners.register("second",name:"Viewer",running:true)
    precondition(owners.owner("legacy",name:"Viewer")=="second")
    owners.bind("a",to:"first")
    owners.bind("b",to:"second")
    precondition(owners.owner("a",name:"Viewer")=="first" && owners.owner("b",name:"Viewer")=="second")
    owners=WindowOwners()
    owners.register(browser,name:"Chromium",running:true)
    precondition(owners.owner(window,name:"Chromium")==browser)
    print("Outside window ownership and launcher identity passed.")
}

do {
    for name in ["Read me.md","a.b.MD","notes.Markdown","a.MARKDOWN"] {
        precondition(Markdown.matches(name) && NativeVolume.document(name))
    }
    for name in ["draft.md.txt","md","group.md/file","site.html","a.mdx"] {precondition(!Markdown.matches(name))}
    precondition(DefaultApp.endings("text")==["txt","md","markdown"])
    let source="# Title\r\nfirst\r\nsecond\r\n\r\n| Name | Value |\n|:---|---:|\n| a | `p|q` |\n\n~~~swift\n# raw\n  **a**\n~~~\n- [x] ok\n2. next\n> text\n\n***"
    precondition(Markdown.parse(source)==[.heading(1,"Title"),.paragraph("first second"),.table([["Name","Value"],["a","`p|q`"]]),.code("# raw\n  **a**"),.item("☑",0,"ok"),.item("2.",0,"next"),.quote("text"),.rule])
    precondition(Markdown.parse("Title\n===\n\n```\n*raw*")==[.heading(1,"Title"),.code("*raw*")])
    let runs=Markdown.inline("**Bold** *italic* [label](path) `**literal**` \\*raw\\* file_name_here")
    precondition(runs.map(\.text).joined()=="Bold italic label **literal** *raw* file_name_here")
    precondition(runs[0].bold && runs[2].italic && runs[4].link && runs[6].code)
    print("Markdown extensions, paragraphs, headings, tables, lists, quotes, fences and inline styles passed.")
}

do {
    let source="<p>é &amp; <b>🌊</b></p>"
    let buffer=TextBuffer(source)
    let raw=#"[{"text":"é & ","boxes":[3,4,0,0,11,20,4,5,11,0,4,20,5,10,15,0,12,20,10,11,27,0,4,20],"marks":0,"points":16},{"text":"🌊","boxes":[14,15,31,0,22,20],"marks":1,"points":16}]"#
    let runs=try! JSONDecoder().decode([WebText.Run].self,from:Data(raw.utf8))
    let web=WebText(runs,in:buffer)
    web.point(19,8,word:true)
    precondition(web.selected=="&" && web.highlights==[Box(15,0,12,20)])
    web.point(54,5);web.point(1,9,extend:true)
    precondition(web.selected=="é & 🌊" && web.points==16 && web.marks==0)
    precondition(web.style("font-weight:bold"))
    precondition(buffer.text=="<p><span data-textedit style=\"font-weight:bold\">é &amp; </span><b><span data-textedit style=\"font-weight:bold\">🌊</span></b></p>")
    precondition(!web.current && !web.style("font-style:italic"))
    buffer.undo();precondition(buffer.text==source && !buffer.canUndo)
    let full=TextBuffer(source+String(repeating:"x",count:NativeVolume.limit-source.utf8.count))
    let overflow=WebText(runs,in:full)
    overflow.move(1,extend:true)
    precondition(!overflow.style("font-size:24px") && full.revision==0 && full.selection.isEmpty)
    print("Web View selection, entity boundaries, atomic formatting, undo and stale map rejection passed.")
}

do {
    let theme=TitleBarTheme.neutralAcrylic
    for step in [24,28,33,40] {
        for tools in [26,30,48] {
            let style=FrameAppearance(theme:theme,dark:true,settings:["frame.GrayAcrylic.buttonPitch":String(step),"frame.GrayAcrylic.toolPitch":String(tools)])
            precondition(style.decoration(contrast:false,controls:.color).contains(" pitch ") == (step != 28))
            for width in stride(from:184,through:860,by:11) {
                let frame=Box(-10,2,width,180)
                let b=style.titleBar(frame,tools:10,actionWidth:55)
                let buttons=[b.close,b.minimize!,b.zoom!]
                precondition(buttons.allSatisfy{$0.w==step && DiminutiveTitleBar.mark($0).intersection($0)==DiminutiveTitleBar.mark($0)})
                precondition(b.tools.allSatisfy{$0.w==tools})
                let row=buttons+[b.title]+b.tools.reversed()+[b.actionHit].compactMap{$0}
                for (left,right) in zip(row,row.dropFirst()) {precondition(left.right<=right.x && right.intersection(frame)==right)}
                precondition(!b.close.has(b.minimize!.x,b.close.cy) && b.minimize!.has(b.close.right,b.close.cy))
            }
        }
    }
    let bad=FrameAppearance(theme:theme,dark:true,settings:["frame.GrayAcrylic.buttonPitch":"41","frame.GrayAcrylic.toolPitch":"-4"])
    precondition(bad.buttonPitch==28 && bad.toolPitch==30)
    precondition(BarSpacing.pitch(["bar.pitch":"999"])==35 && BarSpacing.padding(["bar.padding":"-1"])==11)
    precondition(BarSpacing.fitted(54,icons:5,available:155)==31 && BarSpacing.fitted(56,icons:4,available:25)==24)
    precondition(BarSpacing.fitted(44,icons:0,available:0)==44)

    let source=["bar.icon.Search":"symbol:star","bar.pitch":"27","bar.blur":"32","bar.items":"Clock|!Desktops","bar_background":"0","logo":"aurora",
                "modules":"Weather","hidden":"Sound","clock_seconds":"1","bar.icon.Edit":"Pictures/Fish.png",
                "titleBarTheme":"GrayAcrylic","frame.GrayAcrylic.buttonPitch":"33","frame.GrayAcrylic.color":"Ocean",
                "frame.tools.terminal":"!Search|More","frame.icon.terminal.More":"symbol:bolt","frame.icon.control.0":"symbol:close",
                "frame.Solid.color":"Rose","reduceMotion":"0","do_not_disturb":"1","pins":"files","bar.unknown":"x"]
    let item=BarTheme(source)
    let database=try PacificPreferences(root:root)
    let name="org.pacific.bar-themes"
    try database.update(name){$0["Deep Blue 🌊"]=item.record}
    let fresh=try PacificPreferences(root:root).values(name)
    let reloaded=BarTheme(record:fresh["Deep Blue 🌊"]!)!
    precondition(item==reloaded && item.theme?.acrylicColor=="Ocean")
    precondition(item.values.count==source.count-5)
    precondition(BarTheme(record:.dictionary(["titleBarTheme":.string("Missing")]))==nil)
    precondition(BarTheme(record:.dictionary(["titleBarTheme":.string("Standard"),"bar.pitch":.integer(44)]))==nil)
    for scope in BarTheme.Scope.allCases {
        var target=["frame.Solid.color":"Sage","reduceMotion":"1","bar.icon.Clock":"symbol:moon","frame.GrayAcrylic.blur":"3","frame.tools.files":"!List","bar.pitch":"49","bar.blur":"0","do_not_disturb":"0"]
        reloaded.apply(to:&target,scope:scope)
        precondition(target["frame.Solid.color"]=="Sage" && target["reduceMotion"]=="1" && target["do_not_disturb"]=="0" && target["pins"]==nil)
        precondition(target["bar.blur"]==(scope == .title ? "0":"32"))
        precondition(target["bar.pitch"]==(scope == .title ? "49":"27"))
        precondition((target["bar.icon.Clock"]==nil)==(scope != .title))
        precondition((target["frame.GrayAcrylic.blur"]==nil)==(scope != .menu))
        precondition((target["frame.tools.files"]==nil)==(scope != .menu))
        if scope == .both {precondition(BarTheme(target)==item)}
    }
    print("Bar theme isolation, scope, icons, preference round trip and spacing passed.")
}

do {
    let book=try PreferenceCatalog(Data(contentsOf:URL(fileURLWithPath:"PreferenceDefaults.plist")))
    let store=try PacificPreferences(root:root)
    for domain in PacificPreferences.domains {
        try book.seed(store,domain,inheriting:[])
        let initial=try store.values(domain)
        for field in book.sections[domain]! {
            precondition(initial[field.key]==field.value)
            let alternate=field.choices.first{$0 != field.value}!
            try book.commit(store,domain,[field.key:alternate],expecting:initial)
            let saved=try PacificPreferences(root:root).values(domain)
            precondition(saved[field.key]==alternate)
            do {try book.commit(store,domain,[field.key:field.value],expecting:initial);fatalError()} catch PreferenceError.conflict {}
            try book.commit(store,domain,[field.key:field.value],expecting:saved)
        }
        let final=try PacificPreferences(root:root).values(domain)
        precondition(final==initial)
    }
    for pair:(String,PropertyValue) in [("networkIdleSeconds",.integer(0)),("wifiScanSeconds",.string("30")),("wifiScanSeconds",.integer(-1)),("pins",.boolean(true)),("noSelfRepair",.boolean(true))] {
        do {try book.commit(store,"org.pacific.network",[pair.0:pair.1],expecting:[:]);fatalError()} catch PreferenceError.invalidValue {}
    }
    print("Passed lock conflicts, defaults and round trips for \(book.fields.count) preferences across \(book.sections.count) domains.")
}

do {
    let scope=ControlScope("files","question",generation:14)
    let next=ControlScope("files","question",generation:15)
    let other=ControlScope("files2","question",generation:14)
    let box=Box(42,65,130,24)
    func button(_ key:String,_ owner:ControlScope=scope,_ bounds:Box=box,_ enabled:Bool=true)->ControlNode {
        ControlNode(ControlID(owner,key),.button,"Choose",bounds,enabled:enabled)
    }
    let a=button("one"),b=button("two"),off=button("off",scope,box,false)
    let hidden=button("hidden",scope,box.intersection(Box(0,0,10,20)))
    let order=ControlOrder(scope,[a,button("one",other),off,hidden,b])
    precondition(order.nodes.map{$0.id.key}==["one","off","two"])
    precondition(order.next(from:nil)==a.id && order.next(from:nil,backwards:true)==b.id)
    precondition(order.next(from:a.id)==b.id && order.next(from:a.id,backwards:true)==b.id)
    precondition(order.next(from:b.id)==a.id && order.resolve(off.id)==nil && order.resolve(hidden.id)==nil)
    let moved=button("two",scope,box.offset(20,40))
    precondition(ControlOrder(scope,[moved,a]).resolve(b.id) === moved)
    precondition(ControlOrder(scope,[a,button("one")]).resolve(a.id)==nil)
    precondition(ControlOrder(next,[button("one",next)]).resolve(a.id)==nil)
    precondition(ControlOrder(scope,[off]).next(from:nil)==nil)
    let field=ControlNode(ControlID(scope,"entry"),.passwordField,"Password",box)
    let row=ControlNode(ControlID(scope,"row"),.listItem,"Notes",box,checked:true,pressable:true)
    let label=ControlNode(ControlID(scope,"display"),.label,"Result",box,pressable:true)
    let inactive=ControlNode(off.id,.button,"Disabled",box,enabled:false,pressable:true)
    let privateField=ControlNode(field.id,.passwordField,"Password",box,pressable:true)
    let choices=ControlOrder(scope,[label,row,a,inactive,privateField])
    precondition(choices.next(from:nil)==row.id && choices.action(at:1) === row)
    for index in [-1,0,2,3,4,5,Int.max] {precondition(choices.action(at:index)==nil)}
    precondition(ControlOrder(scope,[row,row]).action(at:0)==nil)
    precondition(ControlOrder(other,[row]).action(at:0)==nil)
    let json=String(decoding:try! JSONEncoder().encode(field),as:UTF8.self)
    precondition(json.contains("passwordField") && !json.contains("value"))
    print("Control order, clipping, disabled controls, duplicate IDs, replacement and owner changes passed.")
}

do {
    let b=TextBuffer("Cat cat category _cat cat1 🐾cat. CaT")
    precondition(b.hits("cat",wholeWords:true)==[0..<3,4..<7,28..<31,33..<36])
    precondition(b.hits("cat",caseSensitive:true,wholeWords:true)==[4..<7,28..<31])
    precondition(b.hits("").isEmpty && b.hits("absent").isEmpty)
    precondition(TextBuffer("🧑‍💻café Cafe\u{301}").hits("CAFÉ")==[1..<5,6..<10])
    precondition(TextBuffer("aaaabaaaa").hits("aaab")==[1..<5])
    precondition(TextBuffer("aaaaa").hits("aa")==[0..<2,2..<4])
    let book=TextBuffer("Cat cat!",styles:[1,2,3,4,5,6,7,8])
    let old=book.styles
    precondition(book.replace(book.hits("cat"),with:"cart",rich:true))
    precondition(book.text=="cart cart!" && book.styles==[1,1,1,3,4,5,6,7,7,8])
    book.undo()
    precondition(book.styles==old && book.text=="Cat cat!" && !book.canUndo)
    book.redo()
    precondition(book.text=="cart cart!")
    precondition(book.replace(book.hits("cart"),with:"") && book.text==" !")
    book.undo()
    book.select(1..<3)
    let revision=book.revision
    precondition(!book.replace([1..<3,2..<4],with:"X"))
    precondition(!book.replace([0..<1],with:"\0"))
    precondition(!book.replace(book.hits("cart"),with:String(repeating:"x",count:NativeVolume.limit/2)))
    precondition(!book.replace(book.hits("cart"),with:String(repeating:"&",count:30000),rich:true))
    precondition(book.revision==revision && book.selection==1..<3 && book.text=="cart cart!")
}

do {
    let doc=TextBuffer("def example():\r\n    return 4 // 2\r\n")
    doc.move(14)
    precondition(doc.newline("Python")=="\r\n    ")
    precondition(doc.lineStarts()==[0,15,33])
    doc.select(0..<doc.chars.count)
    precondition(doc.toggleComment("#") && doc.text=="# def example():\r\n    # return 4 // 2\r\n")
    precondition(doc.toggleComment("#") && doc.text.hasPrefix("def "))
    doc.undo();precondition(doc.text.hasPrefix("# "));doc.undo()
    precondition(!SyntaxToken.scan(doc.chars,language:"Python").contains(.comment))
    precondition(SourceCode.language("Main.PY")=="Python" && SourceCode.detected(doc.chars)=="Python")
    for ext in SourceCode.languages.keys {precondition(NativeVolume.document("main."+ext))}
    precondition(!NativeVolume.document("script.sh"))
    let before=TextDraft(title:"one.py",path:"",location:"Documents",source:"local:Documents/one.py",html:false,saved:"",text:doc.text)
    var backups=EditorBackups(root)
    precondition(backups?.save(before)==true && EditorBackups(root)==nil)
    backups=nil
    let reopened=EditorBackups(root)!
    precondition(reopened.previous(source:before.source,title:"other")==before)
    precondition(reopened.previous(source:"local:Desktop/one.py",title:before.title)==nil)
    print("Editor code lines, comments, undo, private backup and reopen passed.")
}

do {
    let widgets=Widget.allCases.filter{$0.works}
    precondition(WidgetGrid.matches("agenda")==[.calendar] && WidgetGrid.matches("cpu")==[.monitor] && WidgetGrid.matches("spectrum")==[.monitor])
    precondition(WidgetGrid.matches("tasks")==[.tasks] && WidgetGrid.matches("music")==[.media])
    precondition(WidgetGrid.matches(" WIFI ") == [.wifi])
    precondition(WidgetGrid.matches("fast USER") == [.users])
    precondition(WidgetGrid.matches("nothing here").isEmpty)
    for width in stride(from:520,through:2010,by:7) {
        let window=Box(37,71,width,416)
        let first=WidgetGrid(window),last=WidgetGrid(window,scroll:10000)
        precondition(first.tiles.count==widgets.count && Set(first.tiles.map{$0.widget})==Set(widgets))
        precondition(first.tiles[0].caption.y==first.tiles[1].caption.y)
        precondition(last.offset==first.overflow && last.tiles.last!.caption.bottom<=last.viewport.bottom)
        for (i,entry) in first.tiles.enumerated() {
            let b=entry.preview.bounds
            precondition(b.x>=window.x && b.right<=window.right && b.y>=first.viewport.y)
            precondition(entry.caption.y>=b.bottom && entry.action.intersection(entry.caption)==entry.action)
            precondition(b.offset(0,-last.offset)==last.tiles[i].preview.bounds)
            for other in first.tiles.prefix(i) {
                precondition(other.caption.bottom<=b.y || other.caption.right<=b.x)
            }
        }
    }
    let work=Box(0,30,1280,690),clear=Box(0,0,0,0)
    let drag=WidgetDrag(.clock,from:Box(100,50,150,77),at:125,60)
    precondition(drag.frame(400,200,in:work)==Box(350,180,300,154))
    let original=DesktopWidgets("Display,100,100|Clock,700,300")
    let space=WidgetPlacement(in:work,widgets:original,excluding:.clock,icons:[Box(1100,200,88,116)])
    precondition(space.target(drag,455,125,dock:clear)==Box(411,100,300,154))
    precondition(space.target(drag,155,355,dock:clear)==Box(100,326,300,154))
    precondition(space.target(drag,750,320,dock:clear)==Box(700,300,300,154))
    precondition(space.target(drag,300,240,dock:clear)==nil)
    precondition(space.target(drag,1000,247,dock:clear)==nil)
    precondition(space.target(drag,700,29,dock:clear)==nil)
    precondition(space.target(drag,700,320,dock:Box(690,301,15,20))==nil)
    precondition(space.target(drag,1279,719,dock:clear)==Box(974,560,300,154))
    precondition(space.automatic(.clock)==Box(16,326,300,154))
    precondition(WidgetPlacement(in:work,widgets:original,excluding:.clock,icons:[work]).automatic(.clock)==nil)
    precondition(original.saved=="Display,100,100|Clock,700,300")
    print("Widget grid reflow, filtering, scrolling, drag anchors, snap, rejection and automatic placement passed.")
}

do {
    let service=LaunchServices.standard
    for (name,id) in [("photo.AVIF","local.pacific.Preview"),("a.txt","local.pacific.TextEdit"),
                      ("Info.plist","local.nautica.PlistExplorer"),("read.sh","local.pacific.QuickLookFiles"),
                      ("Archive.pkg.tar.ZST","local.nautica.Installer"),("Archive.tar.zst","local.nautica.Roller"),
                      ("settings.YAML","local.pacific.TextEdit"),("photo.NEF","local.pacific.Preview"),
                      ("video.mkv","local.pacific.Player"),("song.opus","local.pacific.Player"),
                      ("installer.pkg","local.nautica.Roller")] {precondition(service.handler(name)==id)}
    for ext in DelimitedTable.extensions {precondition(service.handler("Table."+ext)=="local.pacific.QuickLookFiles")}
    precondition(service.handler("a.sh.exe")==nil && service.handler("Documents.tar/readme")==nil)
    for name in ["sample.sh","sample.BASH","sample.zsh"] {
        let path="Documents/"+name
        precondition(storage.saveNew(Array("#!/bin/sh\n".utf8),at:path))
        precondition(storage.load(path)=="#!/bin/sh\n" && !storage.save("changed",at:path))
    }
    for ext in service.extensions(for:"local.pacific.TextEdit") {precondition(NativeVolume.document("sample."+ext))}
    precondition(service.extensions(for:"local.pacific.Player")==NativeVolume.audioTypes.union(NativeVolume.videoTypes))
    print("Document handlers and read-only shell scripts passed.")
}

do {
    let feb=WidgetMonth(now:1707998400,delta:0,monday:true)
    precondition(feb.days==29 && feb.offset==3 && feb.key(29)==20240229)
    let dec=WidgetMonth(now:1707998400,delta:-2,monday:false)
    precondition(dec.days==31 && dec.key(1)==20231201 && dec.offset==5)
    var event=AgendaItem(" 09:05   Studio visit ",day:feb.key(29))!
    event.done=true
    precondition(event.timeText=="9:05" && AgendaItem(event.value)==event)
    precondition(AgendaItem("Lunch",day:20230229)==nil && AgendaItem("Lunch",day:20240229)?.minutes==nil)
    for s in ["24:00 Lunch","15:60 Exit","13:45"," ",String(repeating:"A",count:513)] {
        precondition(AgendaItem(s,day:feb.key(1))==nil)
    }
}

do {
    let work=Box(0,30,1000,730),clear=Box(0,0,0,0)
    var widgets=DesktopWidgets("Clock,30,48|Display,344,48|Sound,344,350,S|Notes,40,540,X")
    precondition(widgets.saved=="Clock,30,48|Display,344,48|Sound,344,350,S")
    let layout=WidgetPlacement(in:work,widgets:widgets,excluding:.clock,icons:[])
    let frame=DesktopWidgets.box(.clock,30,48,in:work)
    precondition(layout.resized(.clock,from:frame,size:.large)==nil)
    let smaller=layout.resized(.clock,from:frame,size:.small)!
    precondition(smaller==Box(30,48,154,154))
    for widget in Widget.allCases where widget.works {
        let square=DesktopWidgetSize.small.frame(widget,x:0,y:0)
        precondition(square.w==square.h && square.w==frame.h)
        let from=Box(20,40,200,100)
        let lifted=WidgetDrag(widget,from:from,at:from.cx,from.cy,size:.small)
        precondition(lifted.frame(350,200,in:work)==Box(273,123,154,154))
    }
    precondition(DesktopWidgetSize.medium.frame(.weather,x:0,y:0)==Box(0,0,320,154))
    precondition(DesktopWidgetSize.large.frame(.weather,x:0,y:0).h>300)
    widgets.place(.clock,30,48,size:.small)
    let drag=WidgetDrag(.clock,from:smaller,at:40,58,size:widgets.size(of:.clock))
    precondition(layout.target(drag,40,58,dock:clear)==smaller)
    widgets.place(.clock,60,400)
    precondition(DesktopWidgets(widgets.saved).size(of:.clock) == .small)
    let area=WidgetPlacement(in:work,widgets:widgets,excluding:.calendar,icons:[])
    precondition(area.resized(.calendar,from:Box(540,333,0,0),size:.large) != nil)
    precondition(area.resized(.calendar,from:Box(492,333,0,0),size:.large)==nil)
}

do {
    var tabs=TerminalTabs(4)
    tabs.add(9);tabs.add(11);tabs.select(9);tabs.move(9,to:4)
    precondition(tabs.slots==[9,4,11] && tabs.active==9)
    tabs.cycle(-1);precondition(tabs.active==11)
    precondition(tabs.take(4) && tabs.active==11)
    precondition(tabs.take(11) && tabs.active==9 && !tabs.take(9))
    tabs.add(4)
    for i in 12...24 {tabs.add(Int32(i))}
    let bar=Box(20,40,380,TerminalTabs.height)
    for slot in tabs.slots {
        tabs.select(slot)
        let items=tabs.layout(bar)
        precondition(items.contains{$0.slot==slot} && items.allSatisfy{$0.box.x>=bar.x && $0.box.right<=bar.right-34})
    }
    let sample="commit abc\nAuthor: Example\nDate:   Today\n\n    Inspect the board\n\n    Long paragraph about games\n\n board.swift | 2 +-\n 1 file changed\n\ndiff --git a/a b/a\n--- a/a\n+++ b/a\n@@ -1 +1 @@\n-old\n+    new\n"
    let lines=GitReviewLine.layout(sample,history:true,width:168){text,size,_ in text.count*size/2}
    precondition(lines.first?.kind == .title && lines.first?.text=="Inspect the board")
    precondition(lines.contains{$0.face == .mono && $0.text==" board.swift | 2 +-"})
    precondition(lines.filter{$0.kind == .removed || $0.kind == .added}.map(\.text)==["-old","+    new"])
    let source="+\t"+String(repeating:"é",count:100)
    let narrow=GitReviewLine.layout("@@ section\n"+source,history:false,width:80){s,_,_ in s.count*8}
    precondition(narrow.allSatisfy{$0.text.count<=10})
    precondition(narrow.filter{$0.kind == .added}.map(\.text).joined()=="+    "+String(repeating:"é",count:100))
}
do {
    let tray=Box(10,20,400,28),words=[20,46,45,36,44],cells=Segments.cells(tray,words)
    // The same space on the left, right, top and bottom, and around every label.
    precondition(cells.first!.x-tray.x==Segments.pad && tray.right-cells.last!.right==Segments.pad)
    precondition(cells.allSatisfy{$0.y-tray.y==Segments.pad && tray.bottom-$0.bottom==Segments.pad})
    precondition(zip(cells,cells.dropFirst()).allSatisfy{$1.x-$0.right==Segments.gap})
    let air=zip(cells,words).map{$0.w-$1}
    precondition(air.max()!-air.min()!<=1)
    precondition(Segments.cells(Box(0,0,Segments.width(words),28),words).map{$0.w}==words.map{$0+24})
    let tight=Segments.cells(Box(0,0,120,28),words)
    precondition(tight.allSatisfy{$0.w>0} && tight.last!.right==120-Segments.pad && Segments.cells(tray,[]).isEmpty)
    precondition(Segments.radius-Segments.pad==Segments.inner)
    print("Segmented control spacing passed.")
}
do {
    func run(_ wires:[Wire],_ start:[String],rounds:Int=3,fails:Set<String>=[])->(order:[String],spent:String?) {
        var plan=WirePlan(wires,rounds:rounds),order=[String]()
        plan.begin(start){_ in false}
        while true {
            let next=plan.ready()
            order+=next.go
            if let n=next.spent {return (order,n)}
            if plan.done {return (order,nil)}
            for n in plan.running.sorted() {plan.ended(n,passed:!fails.contains(n))}
        }
    }
    let talk=[Wire("claude",.text,"codex"),Wire("codex",.text,"claude")]
    precondition(run(talk,["claude"],rounds:2) == (["claude","codex","claude","codex"],"claude"))
    let build=[Wire("a",.text,"c"),Wire("b",.text,"c"),Wire("c",.passed,"ship"),Wire("c",.failed,"fix")]
    precondition(run(build,["a","b"]).order==["a","b","c","ship"])
    precondition(run(build,["a","b"],fails:["c"]).order==["a","b","c","fix"])
    precondition(run(build,["a","b"],fails:["b"]).order==["a","b"] && run(build,["a"]).order==["a"])
    var again=WirePlan(build,rounds:1)
    again.begin(["a"]){$0=="b"};_=again.ready();again.ended("a",passed:true)
    precondition(again.ready().go==["c"])
    precondition(WirePlan.together("fix",build+talk)==["a","b","c","ship","fix"] && WirePlan.first(["a","b","c"],build)==["a","b"])
    precondition(WirePlan.first(["claude","codex"],talk).isEmpty)
    var lead=WirePlan([],rounds:3)
    lead.begin(["a"]){_ in false};_=lead.ready();lead.ended("a",passed:true);lead.help("a",["b","c"])
    precondition(lead.ready().go==["b","c"]);lead.ended("b",passed:true)
    precondition(lead.ready().go.isEmpty && !lead.done);lead.ended("c",passed:false)
    precondition(lead.ready().go==["a"]);lead.ended("a",passed:true)
    precondition(lead.done)
    // Helpers in waves don't use up the rounds.
    var waves=WirePlan([],rounds:1)
    waves.begin(["a"]){_ in false}
    for n in 0..<5 {precondition(waves.ready().go==["a"]);waves.ended("a",passed:true);waves.help("a",["h\(n)"]);precondition(waves.ready().go==["h\(n)"]);waves.ended("h\(n)",passed:n%2==0)}
    precondition(waves.ready().go==["a"]);waves.ended("a",passed:true);precondition(waves.done)
    var mixed=WirePlan(talk,rounds:3)
    mixed.begin(["claude"]){_ in false};_=mixed.ready();mixed.ended("claude",passed:true);mixed.help("claude",["h"])
    precondition(mixed.ready().go==["codex","h"]);mixed.ended("codex",passed:true);mixed.ended("h",passed:true)
    precondition(mixed.ready().go==["claude"]);mixed.ended("claude",passed:true);precondition(mixed.ready().go==["codex"])
    mixed.ended("codex",passed:true);precondition(mixed.ready().go==["claude"])
    for curve in [WireCurve((100,50),(400,200)),WireCurve((400,50),(100,60),below:300)] {
        let first=curve.points.first!,last=curve.points.last!
        precondition(curve.near(Int(first.x),Int(first.y)) && curve.near(Int(last.x),Int(last.y)) && !curve.near(250,500))
        precondition(curve.points[1].x>first.x && curve.points[curve.points.count-2].x<last.x)
    }
    precondition(WireCurve((400,50),(100,60),below:300).near(250,300))
    print("Wires between terminals passed.")
}
