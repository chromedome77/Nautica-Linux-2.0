import PacificNativeKit
import Glibc

// These window-local allocations were captured from the running Hybrid apps via AT-SPI.
// The reference excludes the 96 px left and 82 px upper decoration margins.
var actual=[String:Box]()
for height in [390,420,458,459,480,481,482,900] {
    for count in [0,1,2,3,9] {
        let l=ControlCenterLayout(width:960,height:height,listeners:count)
        precondition(l.panel.right==960-Metric.controlAir && l.panel.bottom<=height)
        precondition(l.media.bottom<=l.activity.y && l.panel.x+Metric.controlAir==l.media.x)
        precondition(l.rows<=min(3,count) && (l.rows>0)==(count>0))
        precondition(l.activity.bottom<=l.more.y && l.more.right<l.preferences.x)
        precondition(l.more.x==l.media.x && l.preferences.right==l.media.right)
        precondition(l.connections.bottom==l.stage.bottom && l.capture.right==l.media.right)
        precondition(l.focus.bottom<l.stage.y && l.connections.right<l.focus.x && l.stage.right<l.capture.x)
        precondition(l.connections.bottom<l.display.y && l.display.bottom<l.sound.y && l.sound.bottom<l.media.y)
        for r in [l.connections,l.focus,l.stage,l.capture,l.display,l.sound,l.media,l.activity,l.more,l.preferences] {precondition(r.intersection(l.panel)==r)}
    }
}
for automatic:Bool? in [nil,false,true] {
    for on in [false,true] {
        let toggle=OnOffControl(on:on,automatic:automatic)
        precondition(toggle.labels==(automatic==nil ? ["ON","OFF"]:["ON","OFF","Auto"]))
        precondition(toggle.choices[toggle.active]==(automatic==true ? .auto:on ? .on:.off))
        precondition(toggle.choices.prefix(2)==[.on,.off])
    }
}
precondition(OnOffControl.onIndex(["Off","On"])==1 && OnOffControl.onIndex(["ON","OFF"])==0)
precondition(OnOffControl.onIndex(["Off","On","Auto"])==nil && OnOffControl.onIndex(["No","Yes"])==nil)
func recordWindow(_ id:String) -> Box {
    let screen=Box(0,0,1440,900)
    let work=DesktopLayout.workArea(screen,dock:52,hidden:false)
    let f=DesktopLayout.window(id,in:work)
    let r=Box(0,0,f.w,f.h)
    actual[id]=r
    return r
}
actual["textedit.body"]=DesktopLayout.editorBody(recordWindow("textedit"))
let settings=SettingsLayout(recordWindow("settings"))
let compact=SettingsLayout(Box(0,0,850,475))
precondition(compact.row(11,scroll:compact.reveal(11,offset:0)).bottom==compact.list.bottom)
precondition(compact.reveal(0,offset:300)==74)
precondition(settings.reveal(11,offset:0)==0)
precondition(compact.row(6,gaps:1).y-compact.row(4).bottom==13)
let down=compact.reveal(22,offset:0,gaps:3)
precondition(compact.row(22,scroll:down,gaps:3).bottom==compact.list.bottom)
let up=compact.reveal(6,offset:down,gaps:1)
precondition(compact.row(6,scroll:up,gaps:1).y==compact.list.y)
for theme in [true,false] {
    let full=SettingsLayout(Box(0,0,850,theme ? 676:660),compact:theme,categories:19,breaks:4)
    precondition(full.row(22,gaps:4).bottom<=full.list.bottom-8)
    precondition(full.row(0).y>=full.account.bottom+8 && full.row(0).h>=25)
    for height in [420,580,660,850] {
        let list=SettingsLayout(Box(0,0,782,height),compact:theme,categories:19,breaks:4)
        let selected=list.row(22,scroll:list.reveal(22,offset:0,gaps:4),gaps:4)
        precondition(selected.intersection(list.list)==selected)
    }
}
for width in [782,850,1140] {
    let screen=SettingsLayout(Box(10,20,width,458)),bar=screen.navigationCapsule
    precondition(bar.x-screen.window.x-DesktopLayout.sidebar("settings")>=10)
    precondition(bar.y-screen.window.y>=10 && screen.window.y+Metric.titleUnified-bar.bottom>=10)
    precondition(screen.headingX-bar.right>=12 && screen.content.y-bar.bottom>=18)
    for i in 0...1 {precondition(screen.navigation(i).has(bar.x+18+i*36,bar.cy))}
}
let gallery=GalleryLayout(settings.content)
actual["settings.search"]=settings.search
actual["settings.account"]=settings.account
actual["settings.back"]=settings.navigation(0)
actual["settings.forward"]=settings.navigation(1)
actual["settings.choose"]=gallery.choose
actual["settings.collection"]=gallery.collection
actual["settings.filter"]=gallery.search
actual["settings.title"]=gallery.title
actual["settings.preview"]=gallery.preview
for i in 0..<9 {actual["settings.cell\(i)"]=gallery.grid.cell(i)}
let calc=recordWindow("math")
for i in 0..<20 {actual["math.key\(i)"]=DesktopLayout.key(calc,i)}
let finder=FinderLayout(recordWindow("files"))
for path in [false,true] {
    for status in [false,true] {
        let window=Box(40,70,740,480)
        let layout=FinderLayout(window,sidebar:164,path:path,status:status)
        precondition((layout.pathBar != nil)==path && (layout.statusBar != nil)==status)
        var edge=layout.body.bottom
        for row in [layout.pathBar,layout.statusBar].compactMap({$0}) {
            precondition(row.y==edge && row.x==layout.body.x && row.right==window.right)
            edge=row.bottom
        }
        precondition(edge==window.bottom && layout.grid(64).bounds.bottom==layout.body.bottom-1)
        precondition(layout.strip.bounds.bottom==layout.body.bottom-25)
        if status {precondition(layout.statusBar!.intersection(layout.sizeSlider)==layout.sizeSlider)}
    }
}
for i in 0..<15 {actual["files.row\(i)"]=finder.row(i)}
for i in 0..<8 {actual["files.cell\(i)"]=finder.grid(64).cell(i)}
for (i,name) in ["Favorites","Locations","Tags"].enumerated() {actual["files."+name]=finder.section(i)}
for i in 0..<7 {
    actual["files.strip\(i)"]=finder.strip.cell(i)
    actual["files.list\(i)"]=finder.nameCell(i,columns:false)
    actual["files.column\(i)"]=finder.nameCell(i,columns:true)
}
actual["files.galleryImage"]=finder.galleryImage
actual["files.galleryTitle"]=finder.galleryTitle
actual["files.galleryKind"]=finder.galleryKind
actual["files.Search"]=finder.search
actual["files.Icon Size"]=finder.sizeSlider
let pictures=PicturesLayout(recordWindow("pictures"))
for i in 0..<4 {actual["pictures.row\(i)"]=pictures.row(i)}
let about=AboutLayout(recordWindow("about"))
actual["about.Nautica OS"]=about.title
actual["about.System details"]=about.details
for (i,name) in ["Processor","Graphics","Memory","Operating system","Display"].enumerated() {
    actual["about."+name]=about.key(i)
}
let camera=CameraLayout(recordWindow("imagecapture"))
actual["imagecapture.device"]=camera.device(0)
actual["imagecapture.choose"]=camera.chooseFolder
actual["imagecapture.pane"]=camera.pane
actual["imagecapture.refresh"]=camera.refresh
actual["imagecapture.options"]=camera.options
for i in 0..<3 {actual["imagecapture.segment\(i)"]=camera.segment(i,review:true)}
for (i,name) in ["import","none","dates"].enumerated() {actual["imagecapture."+name]=camera.trailing([98,78,59])[i]}
for i in [0,1,5] {actual["imagecapture.cell\(i)"]=camera.cell(i,140,review:true)}
let photo=Box(0,0,1376,794),preview=PreviewLayout(photo)
actual["preview"]=photo
// The glass panel, measured on a screen of 1600 x 1000 with a photo of 1616 x 1080.
let seen=PreviewLayout.viewer(1616,1080,screen:(1600,1000),density:1),open=PreviewLayout.editor(seen,screen:(1600,1000))
let glass=Box(212,78,seen.0,seen.1),wide=Box(88,78,open.0,open.1)
actual["preview.glass"]=glass;actual["preview.glass.photo"]=PreviewLayout(glass:glass,viewing:true).canvas
actual["preview.glass.edit"]=wide;actual["preview.glass.canvas"]=PreviewLayout(glass:wide,viewing:false).canvas
actual["preview.glass.more"]=PreviewLayout(glass:wide,viewing:false).more
actual["preview.glass.pill"]=PreviewLayout.pill(glass,99)
for i in 0..<2 {actual["preview.segment\(i)"]=preview.segment(i)}
for i in 0..<14 {actual["preview.control\(i)"]=preview.control(i)}
for i in 0..<5 {actual["preview.sign\(i)"]=preview.sign(i)}
for i in 0..<3 {actual["preview.tool\(i)"]=preview.tool(i)}
for (name,box) in [("canvas",preview.canvas),("curve",preview.curve),("straighten",preview.straighten),("look",preview.popup(199,87)),("shape",preview.popup(82,96)),
                   ("dropper",preview.dropper),("auto",preview.auto),("resetCrop",preview.resetCrop),("reset",preview.reset),("more",preview.more),("save",preview.save)] {
    actual["preview."+name]=box
}
let count=actual.count
let file=fopen(CommandLine.arguments[1],"r")!
var line=[CChar](repeating:0,count:512)
var errors=0
while fgets(&line,512,file) != nil {
    let fields=String(cString:line).dropLast().split(separator:"\t")
    let id=String(fields[0])
    let a=fields.dropFirst().map{Int($0)!}
    let expected=Box(a[0],a[1],a[2],a[3])
    let value=actual.removeValue(forKey:id)
    if expected != value {print(id,expected,"vs",value as Any); errors+=1}
}
fclose(file)
precondition(actual.isEmpty && errors==0,"Hybrid geometry changed")
// Test the gap distribution at widths that leave one or more remainder pixels.
for w in 300...2560 {
    let flow=Flow(Box(0,0,w,640),minimum:156,rowHeight:128,gap:10,spacing:12)
    precondition(flow.cell(flow.columns-1).right==w)
    for i in 1..<flow.columns {precondition(flow.cell(i).x==flow.cell(i-1).right+10)}
}
print("Matched all \(count) Hybrid allocations. Checked 2261 grid widths.")

let a=SIMD4<Float>(1,3,100,54),b=SIMD4<Float>(42,30,1080,600)
let transition=WindowMotion(a,b,at:2,duration:0.2,fadeFrom:0)
precondition(transition.sample(1).bounds==a && transition.sample(2).alpha==0)
for rate in [30,60,90,120,144] {
    var last:Float=0
    for n in 0...rate {
        let value=transition.sample(2+Double(n)/Double(rate))
        precondition(value.alpha>=last && value.alpha<=1 && value.bounds.z<=1080)
        if value.done {precondition(value.bounds==b && value.alpha==1)}
        last=value.alpha
    }
}
for w in [640,1024,1280,1920,2560] {
    let work=DesktopLayout.workArea(Box(0,0,w,w*9/16),dock:52,hidden:false)
    let t=DesktopLayout.window("terminal",in:work)
    precondition(t.intersection(work)==t && t.w==min(work.w,650) && t.h==min(work.h,428))
}
print("Terminal sizing and window timing passed.")

for width in [448,508,576,900] {
    let area=Box(37,80,width,376)
    for offset in stride(from:-21,through:352,by:5) {
        let row=area.child(0,offset,width,45)
        let reset=SettingReset(row)
        precondition(reset.content.right==reset.button.x && reset.content.cy==reset.button.cy)
        precondition(!reset.content.has(reset.button.x,row.cy) && reset.button.has(reset.button.x,row.cy))
        precondition(reset.button.intersection(row)==reset.button)
        let badge=reset.badge(in:area,textWidth:118)
        precondition(area.intersection(badge)==badge && badge.intersection(reset.button).h==0)
    }
}
print("Per-setting reset targets and hover badges fit the scrolled viewport.")

do {
    for frame in [Box(20,50,594,324),Box(10,20,858,482),Box(0,0,1800,1000)] {
        var player=PlayerTransition()
        let music=player.layout(frame,at:0,still:false).layout
        precondition(music.stage.bottom<music.seek.y && music.seek.bottom<music.play.y)
        precondition(music.play.bottom<music.list.y && music.list.w==frame.w && music.list.bottom==frame.bottom)
        precondition(music.list.h>music.stage.h)
        player.video=true
        let start=player.layout(frame,at:1,still:false)
        precondition(start.moving && start.layout.play==music.play)
        let mid=player.layout(frame,at:1.12,still:false).layout
        precondition(mid.play.cy>music.play.cy && mid.play.cy<frame.bottom-24)
        player.video=false
        precondition(player.layout(frame,at:1.12,still:false).layout.stage==mid.stage)
        player.video=true
        let film=player.layout(frame,at:2,still:true)
        precondition(!film.moving && film.layout.stage.w==frame.w && film.layout.stage.bottom<film.layout.seek.y)
        precondition(film.layout.play.cx==frame.cx && film.layout.play.bottom<=frame.bottom && !player.list)
        player.list=true
        _=player.layout(frame,at:3,still:false)
        let final=player.layout(frame,at:4,still:false)
        let both=final.layout
        precondition(!final.moving && both.stage.w==frame.w && both.list.w==frame.w)
        precondition(both.stage.h>=104 && both.play.bottom<both.list.y && both.list.h>=110)
        player.video=false;player.list=false;player.video=true
        precondition(player.list)
    }
}

do {
    let work=Box(0,30,1120,770),initial=DesktopLayout.window("player",in:work)
    precondition(initial.w==680 && initial.h==460)
    var player=PlayerTransition()
    var box=player.frame(initial,in:work,opening:true,at:0,still:true)
    func update(_ area:Box=work)->Box {
        box=player.frame(box,in:area,opening:false,at:1,still:true)
        precondition(box.intersection(area)==box)
        return box
    }
    let audio=box
    precondition(audio==initial)
    func controls(_ frame:Box)->PlayerLayout {
        player.layout(PlayerLayout.body(frame),at:1,still:true).layout
    }
    let expanded=controls(audio)
    for width in [536,680,1200] {
        let frame=Box(31,82,width,460),bar=frame.child(0,0,width,Metric.titleHeight)
        let picture=PlayerLayout.pictureButton(frame),body=PlayerLayout.body(frame)
        precondition(picture.cy==bar.cy && picture.intersection(bar)==picture && picture.right==body.right)
        precondition(picture.y-bar.y==bar.bottom-picture.bottom && body.y-bar.bottom==10)
        for i in 0..<3 {
            let light=DesktopLayout.light(frame,"player",i)
            precondition(light.cy==bar.cy && DesktopLayout.lightTarget(light).intersection(bar)==DesktopLayout.lightTarget(light))
        }
    }
    for app in ["assistant","uifix","settings","files","terminal","textedit","player","math","about","unknown"] {
        for i in 0..<3 {
            let mark=DesktopLayout.light(audio,app,i)
            precondition(mark==audio.child(11+20*i,11,12,12))
            precondition(DesktopLayout.lightTarget(mark)==audio.child(7+20*i,7,20,20))
        }
    }
    for (app,height) in [("files",56),("settings",52),("player",34),("terminal",34),("assistant",44),("recorder",50)] {
        let header=audio.child(0,0,audio.w,DesktopLayout.headerHeight(app))
        precondition(header.h==height)
        let target=DesktopLayout.lightTarget(DesktopLayout.light(audio,app,0))
        precondition(target.intersection(header)==target)
    }
    player.search=true
    let open=update(),found=controls(open)
    precondition(open.h==audio.h+PlayerLayout.searchHeight && found.play==expanded.play && found.list.h==expanded.list.h)
    precondition(found.search.y>found.play.bottom && found.search.bottom+6==found.list.y)
    player.results=true
    let result=controls(update())
    precondition(result.search.h==found.search.h+PlayerLayout.resultHeight && result.list.h>=62 && result.play==found.play)
    player.results=false;player.search=false
    precondition(update()==audio)
    var inline=PlayerTransition()
    let body=PlayerLayout.body(audio)
    _=inline.layout(body,at:0,still:false)
    inline.search=true
    _=inline.layout(body,at:1,still:false)
    let part=inline.layout(body,at:1.06,still:false)
    precondition(part.moving && part.layout.search.h>0 && part.layout.search.h<found.search.h)
    inline.search=false
    precondition(inline.layout(body,at:1.06,still:false).layout.search==part.layout.search)
    precondition(inline.layout(body,at:2,still:false).layout.list==expanded.list)
    inline.video=true;inline.search=true
    let videoSearch=inline.layout(body,at:3,still:true).layout
    precondition(videoSearch.search.h==found.search.h && videoSearch.list.h>0)
    inline.search=false
    precondition(!inline.list)
    player.list=false
    let compact=update()
    precondition(compact.y==audio.y && compact.h==227 && compact.bottom<audio.bottom)
    precondition(controls(compact).play==expanded.play)
    player.video=true
    let video=update()
    precondition(video.y<compact.y && video.bottom==compact.bottom+77)
    player.list=true
    let both=update()
    precondition(both.y==video.y && both.bottom==audio.bottom)
    for _ in 0..<10 {
        player.video=false
        precondition(update()==compact)
        player.video=true
        precondition(update()==both)
    }
    box=both.offset(-25,10)
    let moved=box
    precondition(update()==moved)
    box.w=620
    box.h=390
    let resized=box
    precondition(update()==resized)
    player.video=false
    precondition(update().h>=DesktopLayout.least("player").1)
    _=update(Box(0,30,620,390))
}
print("Player grows above for video and below for playlists, with independent choices and no drift.")

// Reposition the entire sheet before laying out its controls, even beside a side Dock.
do {
    let screen=Box(0,0,1120,800),work=Box(72,30,1048,770)
    let rule=FirewallForm.bounds(in:screen,rule:true)
    precondition(DesktopLayout.sheet(rule.offset(-700,-450),screen:screen,work:work)==Box(72,30,540,438))
    precondition(DesktopLayout.sheet(rule.offset(650,600),screen:screen,work:work)==Box(580,362,540,438))
    precondition(DesktopLayout.sheet(Box(40,100,540,760),screen:screen,work:Box(0,30,1120,700))==Box(40,40,540,760))
    let offset:(Box)->Box={$0.offset(95,-41)}
    let picker=FilePanelLayout(in:screen,over:nil,save:true)
    let moved=FilePanelLayout(in:screen,over:nil,save:true,position:offset)
    precondition(moved.filename==offset(picker.filename) && moved.cancel==offset(picker.cancel) && moved.list==offset(picker.list))
    let network=NetworkLayout(screen,position:offset)
    precondition(network.row(2)==offset(NetworkLayout(screen).row(2)))
    let form=QuestionLayout(form:"Name",detail:"",action:"OK",over:nil,in:screen,top:30,position:offset){_,_,_ in 20}
    let base=QuestionLayout(form:"Name",detail:"",action:"OK",over:nil,in:screen,top:30){_,_,_ in 20}
    precondition(form.field==offset(base.field) && form.buttons==base.buttons.map(offset))
}
