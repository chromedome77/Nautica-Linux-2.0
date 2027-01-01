import PacificNativeKit

/// Named visual settings, kept separate from the live preference domains.
/// New components opt in here. Never copy the entire settings dictionary.
struct DesktopTheme {
    enum Part:String,CaseIterable {
        case style="Colors and fonts",bars="Menu and title bars",dock="Dock and icons"
        case apps="Widgets, Spotlight and Terminal",wallpaper="Current wallpaper",cursor="Cursor"
    }
    static let fields=["systemFont","systemFontSize","systemFontWeight","widgetTheme","spotlightTheme","pointerStyle"]
    static let layout:Set<String>=["hidden","modules","clock_day","clock_date","clock_24h","clock_ampm","clock_seconds","dayFirst","logoStill","bar.stats"]
    let values:[String:String]
    init(_ source:[String:String]) {
        var settings=BarTheme(source).values.filter{!Self.layout.contains($0.key)}
        for key in Self.fields+["accent","dark","dockDesign","dock_size","desktop_icon_size","terminalFont","paper"] {
            settings[key]=source[key]
        }
        settings.merge(IconSelection.desktop(source).desktopPreferences){_,new in new}
        values=settings
    }
    var record:PropertyValue {
        .dictionary(["version":.integer(1),"appearance":.dictionary(values.mapValues(PropertyValue.string))])
    }
    init?(record:PropertyValue) {
        guard case .dictionary(let item)=record,item["version"] == .integer(1),
              case .dictionary(let raw)=item["appearance"],raw.count<=512 else {return nil}
        var source=[String:String]()
        for (key,value) in raw {
            guard key.utf8.count<=128,case .string(let text)=value,text.utf8.count<=4096,
                  !text.utf8.contains(where:{$0<32 || $0==127}) else {return nil}
            source[key]=text
        }
        guard ["0","1"].contains(source["dark"] ?? ""),source["accent"] != nil,
              source["dockDesign"] != nil,source["terminalFont"] != nil else {return nil}
        if let cursor=source["pointerStyle"],nativePrefs.book.fields["pointerStyle"]?.parse(cursor)==nil {return nil}
        self.init(source)
        guard values==source else {return nil}
    }
    static func current()->Self {
        var values=currentBars().values
        for key in fields {values[key]=prefs[key]}
        values["dark"]=dark ? "1":"0"
        values["accent"]=prefs["accent"].flatMap{accentNames.contains($0) ? $0:nil} ?? "blue"
        values["dockDesign"]=dockDesign.saved
        values["dock_size"]=String(dockSize)
        values["desktop_icon_size"]=String(number("desktop_icon_size",64))
        values["terminalFont"]=String(number("terminalFont",13))
        let paper=desktopPapers[activeDesktop]
        values["paper"]=SolidWallpaper(id:paper)?.key ?? (artKeys.indices.contains(paper) ? artKeys[paper]:nil)
        values.merge(savedIcons.desktopPreferences){_,new in new}
        return Self(values)
    }
    func apply(_ parts:Set<Part>) {
        func field(_ key:String) {
            if let raw=values[key],let parsed=nativePrefs.book.fields[key]?.parse(raw) {
                prefs[key]=PreferenceField.text(parsed)
            }
        }
        func size(_ key:String,_ range:ClosedRange<Int>)->Int? {
            guard let n=values[key].flatMap(Int.init),range.contains(n) else {return nil}
            return n
        }
        if parts.contains(.style) {
            dark=values["dark"]=="1"
            if let name=values["accent"],accentNames.contains(name) {prefs["accent"]=name}
            for key in Self.fields where key.hasPrefix("systemFont") {field(key)}
        }
        if parts.contains(.bars) {
            var bars=values
            for key in Self.layout {bars[key]=prefs[key]}
            let theme=BarTheme(bars)
            theme.apply(to:&prefs,scope:.both)
            barBackground=prefs["bar_background"] != "0"
            if !logoSaved {prefs["logo"]=nil}
            chooseTitleTheme(theme.style)
            if let mode=values["windowControls"] {windowControls=WindowControls(saved:mode)}
        }
        if parts.contains(.dock) {
            restoreDockDesign(values["dockDesign"])
            if let n=size("dock_size",dockSizes) {dockSize=n}
            if let n=size("desktop_icon_size",32...128) {prefs["desktop_icon_size"]=String(n)}
            savedIcons=IconSelection.desktop(values)
            refreshIconStyle()
        }
        if parts.contains(.apps) {
            field("widgetTheme");field("spotlightTheme")
            if let n=size("terminalFont",9...28) {applyTerminalSize(n)}
        }
        if parts.contains(.cursor) {field("pointerStyle")}
        if parts.contains(.wallpaper),let key=values["paper"],
           let index=SolidWallpaper(key:key)?.id ?? artKeys.firstIndex(of:key) {choosePaper(index)}
        gpu.forgetOwnPictures()
        dirty()
    }
}
