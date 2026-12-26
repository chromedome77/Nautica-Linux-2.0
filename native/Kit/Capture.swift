/// Screenshots as on a Mac: the capture bar of ⇧⌘5, the area that ⇧⌘4 draws, and the small picture in the corner.
/// Measured from Apple's picture of the macOS 15 bar (help.apple.com, “The Screenshot panel”, 746 × 80 pixels at two per point).
/// Native can't record the screen, so its bar is the Mac's without the two recording tools and their separator.

public enum CaptureMode:String,CaseIterable {
    case screen, window, portion
    public var title:String {
        switch self {
        case .screen:return "Capture Entire Screen"
        case .window:return "Capture Selected Window"
        case .portion:return "Capture Selected Portion"
        }
    }
    public var symbol:String {"capture-"+rawValue}
}

public struct CaptureBarLayout {
    public static let height=40, radius=6, chevron=8
    public let bounds:Box
    private let optionsWide:Int, captureWide:Int
    public static func width(options:Int,capture:Int)->Int {146+optionsSpan(options)+1+captureSpan(capture)}
    /// Apple's Options has 14 points before its words and 10 after the chevron, and Capture 14 on each side.
    static func optionsSpan(_ text:Int)->Int {14+text+6+chevron+10}
    static func captureSpan(_ text:Int)->Int {14+text+14}
    /// Centred, a little above the Dock's edge of the work area. `options` and `capture` are the widths of the two words.
    public init(in work:Box,options:Int=40,capture:Int=46) {
        optionsWide=Self.optionsSpan(options);captureWide=Self.captureSpan(capture)
        let w=Self.width(options:options,capture:capture)
        bounds=Box(work.cx-w/2,work.bottom-Self.height-26,w,Self.height)
    }
    /// The grey circle with the cross, 10 points across.
    public var close:Box {bounds.child(4,8,24,24)}
    public var closeCenter:(Int,Int) {(bounds.x+16,bounds.y+20)}
    /// The tools sit 38 points apart, on 32-point squares that are grey when chosen.
    public func tool(_ i:Int)->Box {bounds.child(28+38*i,4,32,32)}
    public var separators:[Box] {[bounds.child(145,6,1,28),bounds.child(146+optionsWide,6,1,28)]}
    public var options:Box {bounds.child(146,4,optionsWide,32)}
    public var optionsText:Int {bounds.x+146+14}
    public var capture:Box {bounds.child(147+optionsWide,4,captureWide,32)}
}

/// The crosshair's numbers, beside it and a little below.
public func captureLabel(_ x:Int,_ y:Int,line:Int)->(Int,Int) {(x+12,y+22+13*line)}

/// The picture of a new screenshot in the lower right corner: at most 200 × 130 points, 14 from the edges.
public struct CaptureThumbLayout {
    public static let most=(200,130), margin=14, radius=8, shown=5.0
    public let bounds:Box
    /// `slide` is 0 while it sits in the corner and 1 when it is just outside the screen.
    public init(screen:Box,picture:(Int,Int),slide:Double=0) {
        let (w,h)=picture
        let r=min(Double(Self.most.0)/Double(max(1,w)),Double(Self.most.1)/Double(max(1,h)),1)
        let tw=max(1,Int((Double(w)*r).rounded())),th=max(1,Int((Double(h)*r).rounded()))
        let resting=screen.right-Self.margin-tw
        let x=resting+Int((Double(screen.right-resting)*slide).rounded())
        bounds=Box(x,screen.bottom-Self.margin-th,tw,th)
    }
}

/// An area on the screen that a person drags, from where the drag began to where the pointer is now.
public func captureArea(from a:(Int,Int),to b:(Int,Int),in screen:Box)->Box {
    let left=max(screen.x,min(a.0,b.0)),top=max(screen.y,min(a.1,b.1))
    let right=min(screen.right,max(a.0,b.0)),bottom=min(screen.bottom,max(a.1,b.1))
    return Box(left,top,max(0,right-left),max(0,bottom-top))
}

/// The Mac's name for a new screenshot, from the clock's words, for example “Screenshot 2026-12-24 at 6.10.23 PM”.
/// A second one in the same second gets a number, as in Finder.
public func captureName(_ stamp:String,_ n:Int)->String {n<2 ? stamp+".png":stamp+" \(n).png"}

/// RGBA rows as glReadPixels gives them, bottom row first, made smaller to w × h and turned the right way up.
public func captureThumbnail(_ pixels:[UInt8],_ width:Int,_ height:Int,_ w:Int,_ h:Int)->[UInt8] {
    var out=[UInt8](repeating:0,count:w*h*4)
    guard width>0,height>0,w>0,h>0,pixels.count>=width*height*4 else {return out}
    for y in 0..<h {
        let y0=y*height/h,y1=max(y0+1,(y+1)*height/h)
        for x in 0..<w {
            let x0=x*width/w,x1=max(x0+1,(x+1)*width/w)
            var sum=(0,0,0),n=0
            var sy=y0
            while sy<y1 {
                let row=(height-1-sy)*width
                var sx=x0
                while sx<x1 {
                    let i=(row+sx)*4
                    sum.0+=Int(pixels[i]);sum.1+=Int(pixels[i+1]);sum.2+=Int(pixels[i+2]);n+=1
                    sx+=1
                }
                sy+=1
            }
            let o=(y*w+x)*4
            out[o]=UInt8(sum.0/n);out[o+1]=UInt8(sum.1/n);out[o+2]=UInt8(sum.2/n);out[o+3]=255
        }
    }
    return out
}

/// A part of a picture with three bytes for each pixel and the top row first, as the window server gives it, in the form of
/// glReadPixels. `area` is in pixels and lies inside.
public func capturePart(_ rgb:UnsafePointer<UInt8>,_ width:Int,_ height:Int,_ area:Box)->[UInt8] {
    guard area.x>=0,area.y>=0,area.w>0,area.h>0,area.right<=width,area.bottom<=height else {return []}
    return [UInt8](unsafeUninitializedCapacity:area.w*area.h*4) {out,count in
        var o=0
        for y in stride(from:area.bottom-1,through:area.y,by:-1) {
            var i=(y*width+area.x)*3
            for _ in 0..<area.w {
                out[o]=rgb[i];out[o+1]=rgb[i+1];out[o+2]=rgb[i+2];out[o+3]=255
                i+=3;o+=4
            }
        }
        count=o
    }
}

/// A window's picture has see-through corners, as on a Mac. `radius` is in pixels. The rows are bottom first.
public func captureCorners(_ pixels:inout [UInt8],_ width:Int,_ height:Int,radius:Int) {
    guard radius>0,width>=2*radius,height>=2*radius,pixels.count>=width*height*4 else {return}
    let r=Double(radius)
    for dy in 0..<radius {
        for dx in 0..<radius {
            // The distance of the pixel's middle from the corner circle's centre.
            let fx=r-Double(dx)-0.5,fy=r-Double(dy)-0.5
            let d=(fx*fx+fy*fy).squareRoot()-r
            let keep=max(0,min(1,0.5-d))
            if keep>=1 {continue}
            for (x,y) in [(dx,dy),(width-1-dx,dy),(dx,height-1-dy),(width-1-dx,height-1-dy)] {
                let i=(y*width+x)*4+3
                pixels[i]=UInt8(Double(pixels[i])*keep)
            }
        }
    }
}
