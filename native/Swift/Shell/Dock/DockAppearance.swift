import PacificNativeKit
import Glibc
import FoundationEssentials

enum DockLook:String,CaseIterable,Codable {
    case match="Match Windows",standard="Standard",acrylic="Gray Acrylic",graphite="Graphite",solid="Solid",custom="Custom"
    var theme:TitleBarTheme? {
        switch self {
        case .match:return titleTheme
        case .standard:return nil
        case .acrylic,.custom:return .grayAcrylic
        default:return TitleBarTheme.resolve(rawValue)
        }
    }
}
struct DockDesign:Codable,Equatable {
    var look=DockLook.match,opacity=76,radius=40,border=true,rgb=0xcccccc,texture=""
    var frostedTint:Color {
        look == .custom ? Color(rgb,Float(opacity)/100):dark ? Color(0x191923,0.42):Color(0xf7f7ff,0.34)
    }
    var menuSurface:MenuSurface {
        switch look {
        case .match:return .window
        case .standard,.custom:return .frost(frostedTint)
        default:return look.theme.map{.acrylic($0.material(dark:dark))} ?? .plain
        }
    }
    var iconSurface:Int? {
        if look == .custom {return rgb}
        return look.theme?.id=="Graphite" ? 0x292e34:nil
    }
    var saved:String {
        let encoder=JSONEncoder();encoder.outputFormatting=[.sortedKeys]
        return String(decoding:(try? encoder.encode(self)) ?? Data(),as:UTF8.self)
    }
    var valid:Bool {(40...100).contains(opacity) && (0...50).contains(radius) && (0...0xffffff).contains(rgb) && (texture.isEmpty || ArtworkKind.dock.accepts(texture))}
}
var dockDesign=DockDesign()
private var draft=DockDesign(),image="",palette=[Int](),requesting=false
private var bin=Box(0,0,0,0)
var dockLook:DockLook {dockDesign.look == .match && titleTheme==nil ? .standard:dockDesign.look}
var dockInk:Int {
    if dockLook == .standard || dockLook == .graphite || dockLook == .match && titleTheme?.id=="Graphite" {return 0xffffff}
    if dockLook == .custom {return (dockDesign.rgb>>8)&255<128 ? 0xffffff:0x273138}
    return dark ? 0xffffff:0x273138
}
func restoreDockDesign(_ raw:String?) {
    if let raw,let saved=try? JSONDecoder().decode(DockDesign.self,from:Data(raw.utf8)),saved.valid {dockDesign=saved}
    draft=dockDesign;image=draft.texture
}
func dockPlate(_ b:Box,_ radius:Int,_ design:DockDesign=dockDesign) {
    guard let theme=design.look.theme else {
        for n in 0..<8 {gpu.rect(b.inset(-n).offset(0,3),0,radius+n,0.022)}
        gpu.frost(b,radius)
        gpu.paint(b,design.frostedTint,radius)
        gpu.outline(b,radius,0xffffff,0.26);return
    }
    let custom=design.look == .custom
    let r=custom ? min(b.w,b.h)*design.radius/100:radius
    gpu.rect(b.inset(-32).offset(0,7),0,r,0.30,-4)
    if custom {
        let opaque=on("contrast") || on("reduceTransparency") || gpu.wallpaperID<0
        if !opaque {gpu.frost(b,r)}
        gpu.paint(b,opaque ? Color(design.rgb):design.frostedTint,r)
        if !opaque,!design.texture.isEmpty,let uv=gpu.artwork(design.texture,.dock) {
            let alpha=Float(design.opacity)/100
            if b.h>b.w {
                gpu.rotated(b.cx,b.cy,.pi/2){gpu.rect(Box(b.cx-b.h/2,b.cy-b.w/2,b.h,b.w),0xffffff,r,alpha,1,uv)}
            } else {gpu.rect(b,0xffffff,r,alpha,1,uv)}
        }
        if design.border || on("contrast") {gpu.outline(b,r,on("contrast") ? ink:0xffffff,on("contrast") ? 1:0.65)}
    } else {gpu.titleMaterial(b,r,theme,panel:true,dock:design.look)}
}
func dockAppearanceRow()->PrefRow {
    prefAction("Dock theme",dockDesign.look.rawValue+"…"){
        settingsPage("docktheme")
    }
}
func iconStudioRow()->PrefRow {
    {b in
        gpu.icon("iconpreview",b.x+29,b.cy,34)
        gpu.text("Icon Studio",b.x+56,b.cy-8,13,ink,face:.semibold)
        gpu.text("Change icon sets, colors and individual apps.",b.x+56,b.cy+9,11,muted,limit:b.w-220)
        smallButton(b.child(b.w-158,9,144,27),"Open Icon Studio",primary:true){openPage("iconpreview")}
    }
}

private func proposeDesign() {
    guard !requesting,!palette.isEmpty else {return}
    let colors=palette.map{"#"+String($0|0x1000000,radix:16).dropFirst()}.joined(separator:", ")
    let initial=draft
    struct Proposal:Decodable {let tint:String,opacity:Int,radius:Int,border:Bool}
    requesting=true
    let problem=askModel(colors,task:"dock"){text,error in
        requesting=false;dirty()
        guard draft==initial,pane=="docktheme" else {return}
        guard error.isEmpty,let answer=try? JSONDecoder().decode(Proposal.self,from:Data(text.utf8)),
              answer.tint.utf8.count==6,answer.tint.allSatisfy({$0.isHexDigit}),let color=Int(answer.tint,radix:16) else {
            complain(error.isEmpty ? "No usable theme was returned. Your draft is unchanged.":error);return
        }
        let next=DockDesign(look:.custom,opacity:answer.opacity,radius:answer.radius,border:answer.border,rgb:color)
        if next.valid {draft=next} else {complain("The suggested theme is outside the supported range.")}
    }
    if !problem.isEmpty {requesting=false;complain(problem)}
}
private var section=0,iconSet:DockIconSet?
func beginDockTheme() {
    draft=dockDesign;image=draft.texture;palette=[];section=0;iconSet=nil
}
private func dockSample(_ preview:Box) {
    gpu.thumbnail(max(0,gpu.wallpaperID),preview,12)
    let size=44,pitch=size+Metric.dockGap,depth=Metric.dockDepth(size)
    let divider=Metric.dockDivider+Metric.dockGap
    let roles=pins.compactMap{$0=="files" ? IconRole.finder:IconRole(rawValue:$0)}
    let icons=Array(roles.prefix(max(2,(preview.w-44)/pitch-2)))+[.downloads,.trash]
    let w=icons.count*pitch+divider+2*Metric.dockPad-Metric.dockGap
    let plate=Box(preview.cx-w/2,preview.cy-depth/2,w,depth)
    dockPlate(plate,Metric.dockPad+size/4,draft)
    gpu.iconSurface=draft.iconSurface
    let style=iconSet?.applying(to:savedIcons) ?? savedIcons
    for (i,role) in icons.enumerated() {
        let x=Metric.dockPad+i*pitch
        if i==icons.count-2 {gpu.rect(plate.child(x+divider/2-3,8,1,depth-16),ink,0,0.36)}
        let cell=plate.child(x+(i>=icons.count-2 ? divider:0),Metric.dockPad,size,size)
        if button(cell.inset(-2),{openIcons(for:role);openIconLibrary()}) {
            gpu.rect(cell.inset(-2),0xffffff,10,0.24)
            gpu.outline(cell.inset(-2),10,0xffffff,0.75)
        }
        gpu.face(gpu.iconFace(role,style),cell.cx,cell.cy,size,dark:dark)
    }
    gpu.iconSurface=nil
}
func dockThemePane(_ b:Box) {
    let height=b.h<475 ? 76:112
    dockSample(b.child(0,0,b.w,height))
    gpu.text("Click a preview icon to change it in Icon Studio.",b.cx,b.y+height+15,12,muted,center:true)
    let bar=b.child(0,height+37,b.w,32)
    gpu.paint(bar,colors.fill,8)
    for (i,label) in ["Icons","Background","Texture"].enumerated() {
        let spot=bar.child(bar.w*i/3+2,2,bar.w/3-4,bar.h-4)
        if section==i {card(spot,6,colors.key.rgb,colors.keyline.rgb)}
        if windowTool(spot,"dock.tab."+label,label,checked:section==i,{if section != i {section=i;scroll=0}}) && section != i {gpu.rect(spot,ink,6,0.06)}
        gpu.text(label,spot.cx,spot.cy,13,section==i ? ink:muted,center:true,face:.medium)
    }
    let body=b.child(0,height+84,b.w,b.h-height-136)
    bin=Box(0,0,0,0)
    settingsScroll(body,section==0 ? (body.w>=500 ? 212:276):section==1 ? 225:195){r in
        if section==0 {
            dockIconChoices(Box(r.x,r.y,r.w,max(body.h,body.w>=500 ? 212:276)),iconSet ?? DockIconSet(savedIcons)){iconSet=$0}
        } else if section==1 {dockBackground(r)}
        else {dockTexture(r,b)}
    }
    let y=b.h-34
    gpu.rect(b.child(0,y-13,b.w,1),stroke)
    action(b.child(0,y,130,28),"Restore Defaults"){draft=DockDesign();iconSet=DockIconSet(.desktop());palette=[];image=""}
    let changed=draft != dockDesign || iconSet.map{DockIconSet($0.applying(to:savedIcons)) != DockIconSet(savedIcons)} == true
    let scope=windowScope("settings")
    smallButton(b.child(b.w-181,y,81,28),changed ? "Cancel":"Done",primary:!changed,id:ControlID(scope,"dock.done")){
        beginDockTheme();stepSettings(0)
    }
    smallButton(b.child(b.w-90,y,90,28),changed ? "Apply":"Applied",enabled:changed,primary:changed,id:ControlID(scope,"dock.apply")){
        dockDesign=draft
        if let basis=iconSet {applyDockIconSet(basis);iconSet=nil}
        nativePrefs.changed();dirty()
    }
}
private func dockBackground(_ r:Box) {
    let group=SettingsGroup(r,5,pitch:45);group.draw()
    let original=DockDesign()
    let first=resetSpace(group.row(0),draft.look != original.look){draft.look=original.look}
    gpu.text("Appearance",first.x+13,first.cy,13,ink)
    let picker=first.child(first.w-194,9,180,27)
    smallButton(picker,draft.look.rawValue,menu:.down){
        titlePopup(picker,DockLook.allCases.map{value in MenuItem(value.rawValue,checked:value==draft.look){draft.look=value}})
    }
    let opacity=resetSpace(group.row(1),draft.opacity != original.opacity){draft.opacity=original.opacity}
    prefScale("Opacity",draft.opacity,40,100,"%"){draft.opacity=$0;draft.look = .custom}(opacity)
    let radius=resetSpace(group.row(2),draft.radius != original.radius){draft.radius=original.radius}
    prefScale("Corner radius",draft.radius,0,50,"%"){draft.radius=$0;draft.look = .custom}(radius)
    let border=resetSpace(group.row(3),draft.border != original.border){draft.border=original.border}
    prefSwitch("Highlight edge",draft.border){draft.border.toggle();draft.look = .custom}(border)
    let colors=resetSpace(group.row(4),draft.rgb != original.rgb){draft.rgb=original.rgb}
    gpu.text("Tint",colors.x+13,colors.cy,13,ink)
    let swatches=Array(([0xd8dbde,0x35393e,0x7596bd,0x9777a6,0x537c70]+palette).prefix(10))
    for (i,c) in swatches.enumerated() {
        let circle=Box(colors.right-36-(swatches.count-1-i)*29,colors.cy-10,20,20)
        gpu.rect(circle,c,10);gpu.outline(circle,10,ink,0.2)
        if c==draft.rgb {gpu.outline(circle.inset(-2),12,tint)}
        button(circle.inset(-3)){draft.rgb=c;draft.look = .custom;draft.texture=""}
    }
}
private func dockTexture(_ r:Box,_ b:Box) {
    let drop=r.child(0,0,r.w,66)
    bin=drop.intersection(b)
    gpu.rect(drop,0x0867d9,9,0.07);gpu.outline(drop,9,0x0867d9,0.48)
    gpu.text(image.isEmpty ? "Drop a PNG here from Finder":"PNG imported",drop.x+14,drop.cy-9,13,ink,face:.semibold)
    gpu.text("Use its colors or image.",drop.x+14,drop.cy+10,12,muted)
    smallButton(drop.child(drop.w-218,20,88,26),"Texture",enabled:!image.isEmpty){draft.texture=image;draft.look = .custom}
    smallButton(drop.child(drop.w-121,20,107,26),requesting ? "Designing…":"Design with AI",enabled:!palette.isEmpty && !requesting,proposeDesign)
    gpu.text("Design with AI shares only five color samples from the PNG.",r.x+3,r.y+87,12,muted,limit:r.w-6)
    if !draft.texture.isEmpty {
        smallButton(r.child(0,115,136,26),"Remove Texture"){draft.texture=""}
    }
}
func dockArtworkDrop(_ drag:FileDrag)->DropArea? {
    guard pane=="docktheme",section==2 else {return nil}
    return artworkDrop(drag,bin,"settings",.dock){id,colors in
        focus("settings");image=id;palette=colors
        draft.look = .custom;draft.rgb=colors.first ?? 0xd5d6d7;draft.texture=id
    }
}
func artworkDrop(_ drag:FileDrag,_ bin:Box,_ window:String,_ kind:ArtworkKind,_ done:@escaping (String,[Int])->Void)->DropArea? {
    guard drag.paths.count==1,let path=drag.paths.first,bin.has(pointerX,pointerY),path.lowercased().hasSuffix(".png") else {return nil}
    return DropArea(box:bin,folder:"",radius:10,window:window,tab:nil){
        func read(_ file:String) {
            var w:Int32=0,h:Int32=0
            guard let data=load_png(file,&w,&h) else {complain("This PNG could not be read.");return}
            defer {free(data)}
            let pixels=reduced(data,Int(w),Int(h),kind.width,strip:kind == .dock ? kind.height:nil)
            guard let id=volume.storeArtwork(kind,pixels) else {complain("This artwork couldn’t be saved.");return}
            var counts=[Int:Int]()
            for i in stride(from:0,to:pixels.count,by:16) where pixels[i+3]>64 {
                let rgb=Int(pixels[i])<<16 | Int(pixels[i+1])<<8 | Int(pixels[i+2])
                counts[rgb & 0xf8f8f8,default:0]+=1
            }
            let samples=counts.keys.sorted{(counts[$0]!, $0)>(counts[$1]!, $1)}
            done(id,Array(samples.prefix(5)));dirty()
        }
        if OtherPlace.has(path) {importSharedPNG(path,read);return}
        let fd=volume.openImage(path)
        guard fd>=0 else {complain("The original picture is unavailable.");return}
        defer {close(fd)}
        read("/proc/self/fd/"+String(fd))
    }
}
