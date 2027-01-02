public enum WindowControls:String,CaseIterable {
    case monochrome="Monochrome", color="Color"
    public init(saved:String?) {self=Self(rawValue:saved ?? "") ?? .monochrome}
}

/// Compact themes are data. A missing or unknown id selects the existing Standard renderer.
public struct TitleBarTheme {
    public struct Material {
        public let tint:Color, fallback:Int, text:Int, tools:Int, fill:Int, symbol:Int
        public func tinted(_ tint:Color)->Self {Self(tint:tint,fallback:fallback,text:text,tools:tools,fill:fill,symbol:symbol)}
        public func background(contrast:Bool,reduceTransparency:Bool,backdrop:Bool)->Color {
            contrast || reduceTransparency || !backdrop ? Color(fallback):tint
        }
    }
    public let id:String, name:String, light:Material, dark:Material
    public let primary:Int, sigma:Float, saturation:Float
    public var preferred:WindowControls = .monochrome
    public var controlScale:Float=1
    public var rimmed=true
    public private(set) var acrylicColor:String?

    // One saved style and one set of material adjustments, with a distinct frame export for each color.
    private static func acrylic(_ color:String,_ light:Material,_ dark:Material,saturation:Float=0.48)->Self {
        Self(id:"GrayAcrylic",name:"Acrylic",light:light,dark:dark,primary:0x0867d9,sigma:14,saturation:saturation,acrylicColor:color)
    }
    public static let neutralAcrylic=acrylic("Neutral",
        Material(tint:Color(0xf6f6f6,0.68),fallback:0xeaeaea,text:0x222222,tools:0x333333,fill:0x484848,symbol:0xffffff),
        Material(tint:Color(0x1c1c1c,0.73),fallback:0x292929,text:0xf8f8f8,tools:0xeeeeee,fill:0xeaeaea,symbol:0x252525),
        saturation:0)
    public static let grayAcrylic=acrylic("Gray",
        Material(tint:Color(0xe4e4e4,0.68),fallback:0xd5d6d7,text:0x292c2e,tools:0x34383a,fill:0x414448,symbol:0xf2f3f4),
        Material(tint:Color(0x27292d,0.73),fallback:0x3b3e42,text:0xf7f8fa,tools:0xeff1f4,fill:0xefefef,symbol:0x303337))
    public static let acrylics=[
        neutralAcrylic,grayAcrylic,
        acrylic("Ocean",
            Material(tint:Color(0xb7d9ff,0.82),fallback:0xbcd8f5,text:0x10294a,tools:0x1c4067,fill:0x204e82,symbol:0xf0f8ff),
            Material(tint:Color(0x103358,0.82),fallback:0x1d3b60,text:0xf5faff,tools:0xd2eaff,fill:0xa9d8ff,symbol:0x102e52)),
        acrylic("Lagoon",
            Material(tint:Color(0x9ce5db,0.82),fallback:0xabe0d9,text:0x092e35,tools:0x10474e,fill:0x105760,symbol:0xe1fffa),
            Material(tint:Color(0x074442,0.82),fallback:0x154846,text:0xf1fffc,tools:0xc4f6ed,fill:0x8ceadc,symbol:0x073b40)),
        acrylic("Sage",
            Material(tint:Color(0xcbe1b3,0.82),fallback:0xcedfbb,text:0x20351f,tools:0x34492b,fill:0x3a592e,symbol:0xf7ffea),
            Material(tint:Color(0x2b402a,0.82),fallback:0x354a32,text:0xf8fff1,tools:0xdeefcf,fill:0xc2e6a7,symbol:0x243a20)),
        acrylic("Honey",
            Material(tint:Color(0xffd696,0.82),fallback:0xf5d5a4,text:0x422509,tools:0x57370e,fill:0x704216,symbol:0xfff6db),
            Material(tint:Color(0x513313,0.82),fallback:0x593c20,text:0xfff9ec,tools:0xffe7b9,fill:0xffcf7d,symbol:0x442709)),
        acrylic("Rose",
            Material(tint:Color(0xffc6d4,0.82),fallback:0xf3cbd5,text:0x441b2b,tools:0x60293e,fill:0x78304a,symbol:0xfff0f3),
            Material(tint:Color(0x522139,0.82),fallback:0x592f42,text:0xfff6f8,tools:0xffdae4,fill:0xffb2c9,symbol:0x491931)),
        acrylic("Iris",
            Material(tint:Color(0xd6c8ff,0.82),fallback:0xd6cef4,text:0x2d1e50,tools:0x43316b,fill:0x513785,symbol:0xf8f4ff),
            Material(tint:Color(0x35235e,0.82),fallback:0x403264,text:0xfbf8ff,tools:0xe7deff,fill:0xcdbaff,symbol:0x2f1d51))
    ]
    public static let catalog=[
        neutralAcrylic,
        Self(id:"Classic",name:"Classic",
             light:Material(tint:Color(0xf7f7f9,0.90),fallback:0xededf0,text:0x212124,tools:0x39393e,fill:0x59595c,symbol:0xffffff),
             dark:Material(tint:Color(0x29292e,0.90),fallback:0x303035,text:0xffffff,tools:0xededf4,fill:0xf7f7fa,symbol:0x313136),
             primary:0x0867d9,sigma:10,saturation:0.72,preferred:.color),
        Self(id:"Graphite",name:"Graphite",
             light:Material(tint:Color(0x303842,0.92),fallback:0x363f49,text:0xffffff,tools:0xf3f5f7,fill:0xd2dae4,symbol:0x242b34),
             dark:Material(tint:Color(0x15191e,0.94),fallback:0x1a2027,text:0xf4f6f9,tools:0xe0e8f2,fill:0xc8d1dc,symbol:0x181b21),
             primary:0x0867d9,sigma:12,saturation:0.25),
        Self(id:"Crystal",name:"Crystal",
             light:Material(tint:Color(0xf5fbff,0.56),fallback:0xe0e9ef,text:0x0e2234,tools:0x102638,fill:0x263948,symbol:0xffffff),
             dark:Material(tint:Color(0x101b2c,0.62),fallback:0x233041,text:0xffffff,tools:0xf2f8ff,fill:0xf7fbff,symbol:0x102e46),
             primary:0x0867d9,sigma:24,saturation:0.92),
        Self(id:"Solid",name:"Solid",
             light:Material(tint:Color(0xeeeeef),fallback:0xeeeeef,text:0x161719,tools:0x24262a,fill:0x303236,symbol:0xffffff),
             dark:Material(tint:Color(0x232427),fallback:0x232427,text:0xffffff,tools:0xf3f4f7,fill:0xf7f8fa,symbol:0x161719),
             primary:0x0867d9,sigma:0,saturation:0),
        Self(id:"Minimal",name:"Minimal",
             light:Material(tint:Color(0xfafafa,0.96),fallback:0xfafafa,text:0x242528,tools:0x393a3e,fill:0x4b4c4e,symbol:0xffffff),
             dark:Material(tint:Color(0x222325,0.96),fallback:0x222325,text:0xf6f7fa,tools:0xf3f4f6,fill:0xe1e2e3,symbol:0x26272a),
             primary:0x0867d9,sigma:6,saturation:0.25,controlScale:0.82,rimmed:false)
    ]
    public static let variants = catalog + acrylics.dropFirst()
    public static func resolve(_ id:String?,acrylicColor:String?=nil)->Self? {
        if id==neutralAcrylic.id,let acrylicColor {
            if let match=acrylics.first(where:{$0.acrylicColor==acrylicColor}) {return match}
            if acrylicColor.first=="#",acrylicColor.utf8.count==7,acrylicColor.dropFirst().allSatisfy(\.isHexDigit),
               let rgb=Int(acrylicColor.dropFirst(),radix:16) {
                let text=MenuColors.luminance(rgb)>0.179 ? 0:0xffffff
                let m=Material(tint:Color(rgb,0.88),fallback:rgb,text:text,tools:text,fill:text,symbol:rgb)
                return acrylic(acrylicColor.uppercased(),m,m)
            }
        }
        return catalog.first{$0.id==id}
    }
    // Reuse the picker’s light/dark pair while preserving each style’s own geometry and material.
    public static func styled(_ id:String?,color:String?)->Self? {
        if id==neutralAcrylic.id {return resolve(id,acrylicColor:color)}
        guard let base=resolve(id),let color,color != "Neutral",
              let choice=resolve(neutralAcrylic.id,acrylicColor:color),choice.acrylicColor != "Neutral" else {return resolve(id)}
        func material(_ base:Material,_ chosen:Material)->Material {
            let opacity=choice.customTint==nil ? base.tint.opacity:1
            return Material(tint:Color(chosen.tint.rgb,opacity),fallback:chosen.fallback,text:chosen.text,tools:chosen.tools,fill:chosen.fill,symbol:chosen.symbol)
        }
        return Self(id:base.id,name:base.name,light:material(base.light,choice.light),dark:material(base.dark,choice.dark),
                    primary:base.primary,sigma:base.sigma,saturation:base.saturation,preferred:base.preferred,
                    controlScale:base.controlScale,rimmed:base.rimmed,acrylicColor:choice.acrylicColor)
    }
    public var customTint:String? {acrylicColor?.first=="#" ? acrylicColor:nil}
    public func material(dark:Bool)->Material {dark ? self.dark:light}
    public func frame(dark:Bool,contrast:Bool,controls:WindowControls,foreground:Bool?=nil)->String {
        // Custom colors reuse the shipped controls with the contrasting foreground.
        if foreground != nil || (id != Self.neutralAcrylic.id && acrylicColor != nil) {
            let m=material(dark:dark)
            let bright=foreground ?? (MenuColors.luminance(m.text)>0.5)
            let base=Self.catalog.first{$0.id==id}!
            let matching=MenuColors.luminance(base.material(dark:bright).text)>0.5
            return (matching==bright ? base:Self.grayAcrylic).frame(dark:bright,contrast:contrast,controls:controls)
        }
        if customTint != nil {return Self.grayAcrylic.frame(dark:light.text != 0,contrast:contrast,controls:controls)}
        let variant=acrylicColor.map{$0+"Acrylic"} ?? id
        return "PacificNative"+variant+controls.rawValue+(dark ? "Dark":"Light")+(contrast ? "Contrast":"")
    }
}

public enum FrameAction:String {
    case close="Close", minimize="Minimize", enter="Enter Full Screen", exit="Exit Full Screen", zoom="Zoom", restore="Restore"
    public static func expansion(fullScreen:Bool,inFullScreen:Bool,zoomable:Bool,zoomed:Bool,option:Bool)->Self? {
        if inFullScreen {return .exit}
        if fullScreen && (!option || !zoomable) {return .enter}
        return zoomable ? (zoomed ? .restore:.zoom):nil
    }
}

/// Ignore stale and duplicate actions, append new tools in registration order.
public struct TitleToolOrder {
    public var names:[String]
    public var hidden:Set<String>
    public init(_ defaults:[String],saved:String?) {
        var remaining=Set(defaults)
        names=[];hidden=[]
        for entry in (saved ?? "").split(separator:"|") {
            let hide=entry.first=="!"
            let name=String(entry.dropFirst(hide ? 1:0))
            if remaining.remove(name) != nil {names.append(name);if hide {hidden.insert(name)}}
        }
        for name in defaults where remaining.remove(name) != nil {names.append(name)}
    }
    public var visible:[String] {names.filter{!hidden.contains($0)}}
    public var saved:String {names.map{(hidden.contains($0) ? "!":"")+$0}.joined(separator:"|")}
    public mutating func move(_ item:String,to index:Int) {
        guard names.indices.contains(index),let from=names.firstIndex(of:item),index != from else {return}
        names.insert(names.remove(at:from),at:index)
    }
}
