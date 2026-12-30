/// A saved look owns the menu and one title style. Other style slots, the Dock,
/// accessibility, app state and system services never travel with the look.
public struct BarTheme:Equatable {
    public enum Scope:Int,CaseIterable {case menu,title,both}
    public let values:[String:String]
    public var style:String {values["titleBarTheme"]!}
    public var theme:TitleBarTheme? {TitleBarTheme.styled(style,color:values["frame."+style+".color"])}
    private static let menu:Set<String>=["bar_background","logo","logoStill","hidden","modules","clock_day","clock_date","clock_24h","clock_ampm","clock_seconds","dayFirst","bar.base","bar.strength","bar.opacity","bar.blur","bar.color","bar.items","bar.menus","bar.pitch","bar.padding","bar.stats"]
    private static let frame:Set<String>=["controls","buttonSize","buttonPitch","toolPitch","color","shade","acrylic","transparency","blur","stroke","strokeEnabled"]
    private static func owns(_ key:String,_ style:String,_ scope:Scope)->Bool {
        if scope != .title && (menu.contains(key) || key.hasPrefix("bar.icon.") || key.hasPrefix("bar.active.")) {return true}
        guard scope != .menu else {return false}
        if ["titleBarTheme","windowControls","frame.borderless"].contains(key) || key.hasPrefix("frame.tools.") || key.hasPrefix("frame.icon.") {return true}
        let prefix="frame."+style+"."
        return key.hasPrefix(prefix) && frame.contains(String(key.dropFirst(prefix.count)))
    }
    public init(_ settings:[String:String]) {
        let style=TitleBarTheme.resolve(settings["titleBarTheme"])?.id ?? "Standard"
        var result=settings.filter{Self.owns($0.key,style,.both)}
        result["titleBarTheme"]=style
        values=result
    }
    public func apply(to target:inout [String:String],scope:Scope) {
        for key in target.keys where Self.owns(key,style,scope) {target[key]=nil}
        for (key,value) in values where Self.owns(key,style,scope) {target[key]=value}
    }
    public var record:PropertyValue {.dictionary(values.mapValues(PropertyValue.string))}
    public init?(record:PropertyValue) {
        guard case .dictionary(let fields)=record,case .string(let style)=fields["titleBarTheme"],
              style=="Standard" || TitleBarTheme.resolve(style) != nil else {return nil}
        var settings=[String:String]()
        for (key,field) in fields {
            guard case .string(let value)=field,key.utf8.count<128,value.utf8.count<=4096 else {return nil}
            settings[key]=value
        }
        self.init(settings)
    }
}

public enum BarSpacing {
    public static func pitch(_ settings:[String:String])->Int {
        guard let value=settings["bar.pitch"].flatMap(Int.init),(24...56).contains(value) else {return 35}
        return value
    }
    public static func padding(_ settings:[String:String])->Int {
        guard let value=settings["bar.padding"].flatMap(Int.init),(4...20).contains(value) else {return 11}
        return value
    }
    /// Spend space on labels first. Tighten icons together before omitting an item.
    public static func fitted(_ pitch:Int,icons:Int,available:Int)->Int {
        icons>0 ? max(24,min(pitch,available/icons)):pitch
    }
}
