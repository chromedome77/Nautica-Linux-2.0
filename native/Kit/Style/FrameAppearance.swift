/// One resolved frame for Native windows, the sample windows and the seat's decorations.
public struct FrameAppearance {
    public let palette:TitleBarTheme?
    public let base:TitleBarTheme.Material,material:TitleBarTheme.Material
    public let shade,transparency,baseBlur,blur:Int
    public let buttonRange:ClosedRange<Int>,defaultButtonSize:Int,buttonSize:Int
    public let buttonScale:Float
    public let buttonPitch,toolPitch:Int
    public let saturation:Float
    public let strokeEnabled:Bool,strokeColor:Int
    public let standardTint:Bool
    private let theme:TitleBarTheme?,dark:Bool
    public static func prefix(_ theme:TitleBarTheme?)->String {"frame."+(theme?.id ?? "Standard")+"."}
    public static func hex(_ rgb:Int)->String {"#"+String(String(0x1000000|rgb,radix:16,uppercase:true).suffix(6))}

    public init(theme:TitleBarTheme?,dark:Bool,settings:[String:String]) {
        self.theme=theme
        self.dark=dark
        let prefix=Self.prefix(theme)
        func saved(_ key:String)->String? {settings[prefix+key]}
        func number(_ key:String,_ range:ClosedRange<Int>)->Int? {
            guard let value=saved(key).flatMap(Int.init),range.contains(value) else {return nil}
            return value
        }
        // Keep the original artwork at its native size until an override is chosen.
        let diameter=theme.map{22.8 * $0.controlScale} ?? Float(Metric.titleLight)
        buttonRange=10...(theme==nil ? 18:24)
        defaultButtonSize=Int(diameter.rounded())
        buttonSize=number("buttonSize",buttonRange) ?? defaultButtonSize
        buttonScale=buttonSize==defaultButtonSize ? 1:Float(buttonSize)/diameter
        buttonPitch=theme == nil ? 28:number("buttonPitch",24...40) ?? 28
        toolPitch=theme == nil ? 30:number("toolPitch",26...48) ?? 30
        let standard=Palette(dark:dark)
        palette=theme ?? saved("color").flatMap{TitleBarTheme.resolve("GrayAcrylic",acrylicColor:$0)}
        base=palette?.material(dark:dark) ?? .init(tint:standard.bar,fallback:standard.bar.rgb,text:standard.text.rgb,
                                                   tools:standard.text.rgb,fill:standard.text.rgb,symbol:standard.bar.rgb)
        let level=number("shade",-100...100) ?? 0
        shade=level
        let sigma=Int(theme?.sigma ?? 0)
        baseBlur=sigma>0 ? sigma:Int(TitleBarTheme.grayAcrylic.sigma)
        saturation=sigma>0 ? theme?.saturation ?? 0:TitleBarTheme.grayAcrylic.saturation
        blur=baseBlur+(number("blur",-4...14) ?? 0)
        // Older releases saved an offset from the preset. New choices stay fixed across swatches and light/dark mode.
        let original=theme==nil ? 0:Int(((1-base.tint.opacity)*100).rounded())
        transparency=number("acrylic",0...100) ?? max(0,min(58,original+(number("transparency",-15...14) ?? 0)))
        standardTint=theme==nil && (palette != nil || level != 0 || transparency>0)
        let rgb=Self.shaded(base.tint.rgb,level),solid=Self.shaded(base.fallback,level)
        let ink=MenuColors.luminance(solid)>0.179 ? 0:0xffffff
        material = .init(tint:Color(rgb,Float(100-transparency)/100),fallback:solid,
                         text:level==0 ? base.text:ink,tools:level==0 ? base.tools:ink,fill:base.fill,symbol:base.symbol)
        strokeEnabled=saved("strokeEnabled").map{$0=="1"} ?? (dark || saved("stroke") != nil || settings["contrast"]=="1")
        if let color=saved("stroke"),color.first=="#",color.utf8.count==7,color.dropFirst().allSatisfy(\.isHexDigit),
           let value=Int(color.dropFirst(),radix:16) {strokeColor=value} else {strokeColor=0xffffff}
    }

    /// The accessibility settings that keep this frame solid although its transparency is above zero.
    public func overrides(contrast:Bool,reduceTransparency:Bool)->[(name:String,key:String)] {
        guard transparency>0 else {return []}
        return (contrast ? [("Increase contrast","contrast")]:[])+(reduceTransparency ? [("Reduce transparency","reduceTransparency")]:[])
    }

    // Sidebar labels keep their light/dark colors even on a fully transparent frame.
    public func sidebar(contrast:Bool,reduceTransparency:Bool)->Color? {
        guard theme != nil,transparency>0,overrides(contrast:contrast,reduceTransparency:reduceTransparency).isEmpty else {return nil}
        return Color(dark ? 0x14161c:0xfcfcff,1-Float(transparency)*(dark ? 0.0039:0.0042))
    }

    private static func shaded(_ rgb:Int,_ level:Int)->Int {
        if level==0 {return rgb}
        let weight=100-abs(level),bias=max(0,level)*255+50
        return [16,8,0].reduce(0){($0<<8) | ((((rgb>>$1)&255)*weight+bias)/100)}
    }

    public func titleBar(_ frame:Box,tools:Int=0,actionWidth:Int?=nil)->DiminutiveTitleBar {
        DiminutiveTitleBar(frame,threeControls:true,tools:tools,actionWidth:actionWidth,buttonPitch:buttonPitch,toolPitch:toolPitch)
    }

    public func decoration(contrast:Bool,controls:WindowControls)->String {
        let bright=MenuColors.luminance(material.text)>0.5
        var name=theme?.frame(dark:dark,contrast:contrast,controls:controls,foreground:shade==0 ? nil:bright)
            ?? Palette(dark:bright).frameTheme(contrast:contrast)
        if shade != 0 || palette?.customTint != nil || (theme?.id != TitleBarTheme.neutralAcrylic.id && palette?.acrylicColor != nil) {
            name+=" "+Self.hex(material.fallback)
        }
        if strokeEnabled {name+=" stroke "+Self.hex(strokeColor)}
        if buttonScale != 1 {name+=" buttons "+String(Int((buttonScale*1000).rounded()))}
        if buttonPitch != 28 {name+=" pitch "+String(buttonPitch)}
        return name
    }
}
