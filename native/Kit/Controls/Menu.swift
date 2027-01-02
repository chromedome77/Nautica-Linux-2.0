import Glibc

/// Shared geometry in logical pixels. The same row rectangles drive rendering and input.
public struct MenuLayout {
    public static let row=22, separator=11, tags=26, padding=5, inset=6, label=29, trailing=14
    public let frame:Box
    public let rows:[Box]
    public let overflow:Int
    public init(screen:Box, x:Int, y:Int, width:Int, heights:[Int], parent:Box?=nil, scroll:Int=0, swatches:Int=0, trailing:Bool=false) {
        let w=min(width,screen.w)
        let count=max(0,min(swatches,heights.count))
        let total=heights.dropFirst(max(0,count-1)).reduce(Self.padding*2,+)
        let h=min(total,screen.h)
        let left=parent.map{$0.right+w<=screen.right ? $0.right-1:$0.x-w+1} ?? (trailing ? x-w:x)
        let b=Box(max(screen.x,min(left,screen.right-w)),max(screen.y,min(y,screen.bottom-h)),w,h)
        frame=b
        overflow=total-h
        var top=b.y+Self.padding-min(overflow,max(0,scroll))
        rows=heights.enumerated().map {i,height in
            if i<count {
                let span=b.w-2*Self.inset,left=span*i/count,right=span*(i+1)/count
                let cell=Box(b.x+Self.inset+left,top,right-left,heights[count-1])
                if i==count-1 {top+=cell.h}
                return cell
            }
            defer {top+=height}
            return Box(b.x+Self.inset,top,w-2*Self.inset,height)
        }
    }
    /// Where a menu of the Dock starts: above its icon, in the middle of it, clear of the Dock.
    public static func overDock(center:Int, top:Int, width:Int, heights:[Int], gap:Int=6)->(x:Int,y:Int) {
        (center-width/2,top-gap-heights.reduce(2*padding,+))
    }
    public static func next(_ active:Int, by step:Int, enabled:[Bool])->Int {
        guard !enabled.isEmpty else {return -1}
        var index=active<0 && step<0 ? 0:active
        for _ in enabled.indices {
            index=(index+step+enabled.count)%enabled.count
            if enabled[index] {return index}
        }
        return -1
    }
}

public struct MenuColors {
    public let background:Color
    public let text, secondary, disabled, highlight, selected:Int
    public let useWallpaper:Bool
    public init(dark:Bool, accent:Int, overWindow:Bool, opaque:Bool, contrast:Bool) {
        useWallpaper = !overWindow && !opaque && !contrast
        // Window menus must occlude the glyphs underneath. Only mix in the
        // cached wallpaper on a bare desktop, where it is the actual backdrop.
        background=Color(dark ? 0x222226:0xfafafc,useWallpaper ? 0.91:1)
        text=dark ? 0xf5f5f7:0x202024
        secondary=dark ? 0xc5c5ca:0x535359
        disabled=contrast ? (dark ? 0xb9b9bf:0x63636a):(dark ? 0xa0a0a7:0x818188)
        // Keep light labels on the default blue. Bright accents need dark ink.
        highlight=accent==0x0a7aff ? 0x0868db:accent
        selected=Self.luminance(highlight)>0.183 ? 0x000000:0xffffff
    }
    /// A menu in the color of the window theme. Its transparency gives way only as far as the text needs on any wallpaper.
    public init(on material:TitleBarTheme.Material, accent:Int, contrast:Bool) {
        self.init(on:material.tint,ink:material.text,accent:accent,contrast:contrast)
    }
    public init(on tint:Color,ink:Int?=nil,accent:Int,contrast:Bool) {
        let surface=tint.rgb,ink=ink ?? (Self.luminance(tint.rgb)>0.179 ? 0:0xffffff)
        text=ink
        secondary=Self.mix(ink,surface,contrast ? 0.08:0.20)
        disabled=Self.mix(ink,surface,contrast ? 0.25:0.45)
        // Bound the brightest backdrop for light labels and the darkest for dark labels.
        let light=Self.luminance(ink)>0.5
        var part=Double(tint.opacity)
        var edge=Self.mix(light ? 0xffffff:0,surface,part)
        while part<1 && (Self.ratio(ink,edge)<4.6 || Self.ratio(secondary,edge)<3) {
            part=min(1,part+0.02)
            edge=Self.mix(light ? 0xffffff:0,surface,part)
        }
        background=Color(surface,Float(part))
        useWallpaper=part<1 && !contrast
        // Slate and other middle tones can disappear in the blurred wallpaper.
        let base=accent==0x0a7aff ? 0x0868db:accent
        let bound=Self.luminance(edge)+0.05
        var mark=base
        for step in 1...10 {
            let value=Self.luminance(mark)+0.05
            if light ? value>=1.5*bound:bound>=1.5*value {break}
            mark=Self.mix(base,ink,Double(step)/10)
        }
        highlight=mark
        selected=Self.luminance(mark)>0.183 ? 0x000000:0xffffff
    }

    public var backdropLimit:Float {
        let light=Self.luminance(text)>0.5
        let edge=Self.mix(light ? 0xffffff:0,background.rgb,Double(background.opacity))
        return Float(Self.luminance(edge))*(light ? 1:-1)
    }
    public static func mix(_ from:Int,_ to:Int,_ part:Double)->Int {
        [16,8,0].reduce(0) {sum,at in
            let a=Double((from>>at)&255),b=Double((to>>at)&255)
            return sum|(Int((a+(b-a)*part).rounded())<<at)
        }
    }
    public static func ratio(_ a:Int,_ b:Int)->Double {
        let x=luminance(a),y=luminance(b)
        return (max(x,y)+0.05)/(min(x,y)+0.05)
    }
    public static func luminance(_ rgb:Int)->Double {
        func linear(_ shift:Int)->Double {
            let v=Double((rgb>>shift)&255)/255
            return v<=0.04045 ? v/12.92:pow((v+0.055)/1.055,2.4)
        }
        return 0.2126*linear(16)+0.7152*linear(8)+0.0722*linear(0)
    }
}
