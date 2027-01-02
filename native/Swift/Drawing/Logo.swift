import Glibc
import PacificNativeKit

private let logoChoices=GradientLogo.allCases.map{($0.rawValue,$0.title)} + [
    ("box","Nautica"),("cube","Cube"),("outline","Outline Cube"),
    ("silver","Silver Cube"),("sunset","Sunset Cube"),("star","Star"),
    ("heart","Heart"),("leaf","Leaf"),("bolt","Bolt")
]
private let logoPrefix="own:"
var logo:String {prefs["logo"] ?? "box"}
var logoSaved:Bool {logoChoices.contains{$0.0==logo} || ArtworkKind.icon.accepts(logo) || logo.hasPrefix(logoPrefix) && canBeLogo(String(logo.dropFirst(logoPrefix.count)))}

private func drawPictureLogo(_ mark:String,_ x:Int,_ y:Int)->Bool {
    if ArtworkKind.icon.accepts(mark) {return drawBarIcon(mark,Box(x-10,y-10,20,20),0xffffff,size:20)}
    return mark.hasPrefix(logoPrefix) && gpu.ownPicture(String(mark.dropFirst(logoPrefix.count)),x,y,20)
}

private var animationPause:String? {
    if on("reduceMotion") {return "Paused by Reduce Motion"}
    if on("lowPower") {return "Paused by Low Power Mode"}
    return nil
}

private var menuLogoMotion=LogoMotion(),galleryLogoMotion=LogoMotion()

private func logoTime(_ motion:inout LogoMotion,_ mark:String,_ hovered:Bool)->Double {
    guard let frame=motion.sample(mark,hovered:hovered,enabled:!on("logoStill") && animationPause==nil,at:frame_time()) else {return 0}
    pulse_at(frame.next)
    return frame.elapsed
}

func drawMenuLogo(_ x:Int,_ y:Int,_ color:Int,hovered:Bool) {
    drawMark(logo,x,y,color,elapsed:logoTime(&menuLogoMotion,logo,hovered))
}

func drawMark(_ mark:String,_ x:Int,_ y:Int,_ color:Int,size:Int=20,elapsed:Double=0) {
    let suffix=size>20 ? "-large":""
    if let gradient=GradientLogo(rawValue:mark) {
        let phase=gradient.phase(elapsed)
        let colors=gradient.colors(onDark:MenuColors.luminance(color)>0.5)
        let box=Box(x-size/2,y-size/2,size,size)
        func paint(_ mask:String) {gpu.gradientLogo("logo-"+mask+suffix,box,gradient,colors,phase)}
        switch gradient {
        case .aurora:paint("frame");paint("letter")
        case .prism:paint("cube")
        case .solar:paint("solar")
        }
        return
    }
    switch mark {
    case "cube","outline":gpu.icon("logo-"+mark+suffix,x,y,size,color)
    case "silver","sunset":gpu.icon("cube-"+mark,x,y,size)
    case "star","heart","leaf","bolt":gpu.icon("pk-"+mark,x,y,size*4/5,color)
    default:
        if drawPictureLogo(mark,x,y) {return}
        gpu.icon("logo-frame"+suffix,x,y,size,color)
        gpu.icon("logo-letter"+suffix,x,y,size,color,Float(pulse(elapsed)))
    }
}

// Opening the gallery can put a different logo under the stationary pointer.
private var galleryEntry:(Int,Int)?
func logoGalleryButton(_ row:Box,primary:Bool=true) {
    drawMark(logo,row.x+27,row.cy,ink)
    smallButton(Box(row.x+48,row.cy-13,124,27),"Logo Gallery…",primary:primary,openLogoGallery)
}
func openLogoGallery() {
    galleryEntry=(pointerX,pointerY)
    settingsPage("logo")
}

func logoGallery(_ b:Box) {
    let grid=Flow(b.child(0,108,b.w,0),minimum:142,rowHeight:80,gap:10,spacing:8,limit:3)
    let controls=grid.cell(logoChoices.count-1).bottom-b.y+14
    settingsScroll(b,controls+112){p in
        if let entry=galleryEntry,entry != (pointerX,pointerY) {galleryEntry=nil}
        var previewTime:Double?
        var preview=logo,caption="Choose the logo that opens the system menu at the top left."
        for (i,(mark,title)) in logoChoices.enumerated() {
            let cell=grid.cell(i,scroll:b.y-p.y)
            if cell.bottom<=b.y || cell.y>=b.bottom {continue}
            let picked=logo==mark
            let hover=button(cell,{prefs["logo"]=mark=="box" ? nil:mark}) && galleryEntry==nil && page=="settings" && overlay.isEmpty && !asking
            let elapsed=hover ? logoTime(&galleryLogoMotion,mark,true):0
            if hover {previewTime=elapsed}
            if hover && !picked {
                preview=mark
                caption="Previewing "+title+". Click to use this logo."
            }
            card(cell,11,tile,colors.s_line.rgb)
            if picked || hover {
                gpu.rect(cell,tint,11,picked ? 0.10:0.05)
                gpu.outline(cell,11,tint,picked ? 1:0.45)
            }
            if picked {
                gpu.outline(cell.inset(1),10,tint)
                gpu.rect(cell.child(cell.w-27,9,18,18),tint,9)
                symbol("check",cell.right-18,cell.y+18,12,0xffffff)
            }
            drawMark(mark,cell.cx,cell.y+30,ink,size:40,elapsed:elapsed)
            gpu.text(title,cell.cx,cell.y+62,13,ink,center:true,face:.medium)
        }
        if previewTime==nil {galleryLogoMotion=LogoMotion()}
        menuBarPreview(p,mark:preview,caption:caption,elapsed:previewTime ?? 0)
        _=resetSpace(p.child(0,52,p.w,44),logo != "box"){prefs["logo"]=nil}
        let group=SettingsGroup(p,2,pitch:49,offset:controls)
        group.draw()
        let motion=group.row(0)
        prefSwitch("Animate logos",!on("logoStill"),default:true){toggle("logoStill")}(motion)
        if !on("logoStill") {
            trailing(animationPause ?? "Once on hover or selection",motion.right-91,motion.cy,motion.w-215,12)
        }
        let row=group.row(1)
        pictureDropZone=b.intersection(gpu.clip)
        let own=drawPictureLogo(logo,row.x+25,row.cy)
        let x=row.x+(own ? 46:14)
        let title=own ? "Custom picture selected":(logo.hasPrefix(logoPrefix) || ArtworkKind.icon.accepts(logo)) ? "Picture unavailable. Using the Nautica N.":"Use your own picture"
        gpu.text(title,x,row.cy-9,13,ink,face:.medium)
        gpu.text("Drop a PNG here or choose one from the gallery.",x,row.cy+9,12,muted,limit:row.right-x-151)
        smallButton(Box(row.right-137,row.cy-13,124,27),"Choose Image…",primary:true,id:ControlID(windowScope("settings"),"chooseLogo")){
            FinderSheet.present(title:"Choose a Menu Bar Logo",format:"PNG",includeBinary:true,pictures:.logo,accepts:canBeLogo){path,_ in
                if ArtworkKind.icon.accepts(path) {
                    guard volume.artwork(.icon,path) != nil else {return "This logo is unavailable."}
                    prefs["logo"]=path;nativePrefs.changed();return nil
                }
                return importLogo(path)
            }
        }
    }
}
func canBeLogo(_ path:String)->Bool {path.lowercased().hasSuffix(".png") && NativeVolume.image(path)}
func useAsLogo(_ path:String) {
    if let problem=importLogo(path) {complain(problem)}
}
func importLogo(_ path:String)->String? {
    guard let image=importBarPicture(path,logo:true) else {return "Couldn’t save this logo. Use a local PNG up to 4096 × 4096."}
    prefs["logo"]=image;nativePrefs.changed();dirty()
    return nil
}

/// A picture made smaller to at most `side` points, in the middle of a square. Empty parts stay empty.
func reduced(_ data:UnsafePointer<UInt8>,_ w:Int,_ h:Int,_ side:Int,strip:Int?=nil)->[UInt8] {
    var out=[UInt8](repeating:0,count:side*(strip ?? side)*4)
    let long=max(w,h),wide=strip==nil ? max(1,w*side/long):side,high=strip ?? max(1,h*side/long)
    let left=(side-wide)/2,top=((strip ?? side)-high)/2
    for y in 0..<high {
        let y0=y*h/high,y1=max(y0+1,(y+1)*h/high)
        for x in 0..<wide {
            let x0=x*w/wide,x1=max(x0+1,(x+1)*w/wide)
            var sum=(0,0,0,0)
            for sy in y0..<y1 {
                for sx in x0..<x1 {
                    let p=data+(sy*w+sx)*4,a=Int(p[3])
                    sum=(sum.0+Int(p[0])*a,sum.1+Int(p[1])*a,sum.2+Int(p[2])*a,sum.3+a)
                }
            }
            guard sum.3>0 else {continue}
            let at=((y+top)*side+x+left)*4
            out[at]=UInt8(sum.0/sum.3);out[at+1]=UInt8(sum.1/sum.3);out[at+2]=UInt8(sum.2/sum.3)
            out[at+3]=UInt8(sum.3/((y1-y0)*(x1-x0)))
        }
    }
    return out
}
