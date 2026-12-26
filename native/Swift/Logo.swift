import Glibc
import PacificNativeKit

/// The mark at the left end of the menu bar. Everybody can choose another one, or a picture of their own.
let logoChoices=[("box","N"),("cube","Cube"),("outline","Cube, Outline"),("silver","Cube, Silver"),("sunset","Cube, Sunset"),
                 ("star","Star"),("heart","Heart"),("leaf","Leaf"),("bolt","Bolt")]
let logoPrefix="own:"
var logo:String {prefs["logo"] ?? "box"}
var logoSaved:Bool {logoChoices.contains{$0.0==logo} || logo.hasPrefix(logoPrefix) && NativeVolume.image(String(logo.dropFirst(logoPrefix.count)))}

func drawLogo(_ x:Int,_ y:Int,_ color:Int) {
    switch logo {
    case "cube":gpu.icon("logo-cube",x,y,20,color)
    case "outline":gpu.icon("logo-outline",x,y,20,color)
    case "silver","sunset":gpu.icon("cube-"+logo,x,y,20)
    case "star","heart","leaf","bolt":gpu.icon("pk-"+logo,x,y,16,color)
    case let own where own.hasPrefix(logoPrefix):
        if !gpu.ownPicture(String(own.dropFirst(logoPrefix.count)),x,y,20) {boxLogo(x,y,color)}
    default:boxLogo(x,y,color)
    }
}
/// The N slowly fades and comes back. Ten small steps a second look smooth at this pace and leave the graphics card asleep in between.
private func boxLogo(_ x:Int,_ y:Int,_ color:Int) {
    gpu.icon("logo-frame",x,y,20,color)
    var strength=1.0
    if logoPulses {
        strength=pulse(frame_time())
        pulse_at(frame_time()+0.1)
    }
    gpu.icon("logo-letter",x,y,20,color,Float(strength))
}
var logoPulses:Bool {!on("logoStill") && !on("reduceMotion") && !on("lowPower")}
func logoRows()->[PrefRow] {
    var list=logoChoices
    if logo.hasPrefix(logoPrefix) {list.append((logo,"Own Picture"))}
    return [resettable(choiceRow("Logo","logo",171,logo,list),logo != "box"){prefs["logo"]=nil},
            prefSwitch("The N slowly pulses",!on("logoStill"),default:true){toggle("logoStill")},
            prefAction("Own picture: right-click a PNG in Finder, then “Use as Logo”","Show Pictures"){navigate("Pictures")}]
}
func canBeLogo(_ path:String)->Bool {path.lowercased().hasSuffix(".png") && NativeVolume.image(path)}
func useAsLogo(_ path:String) {
    gpu.forgetOwnPictures()
    guard gpu.ownPicture(path,-100,-100,20) else {complain("This picture can’t be read. A logo has to be a PNG of at most 4096 points.");return}
    prefs["logo"]=logoPrefix+path;dirty()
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
