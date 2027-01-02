/// Control names and placement shared by the bar, settings and widget gallery.
public enum WidgetGroup:String,CaseIterable {
    case desktop="Desktop",core="Control Center",optional="Optional Modules",bar="Menu Bar Only"
}
public enum Widget:String,CaseIterable {
    case wifi="Wi-Fi",bluetooth="Bluetooth",airdrop="AirDrop",focus="Focus"
    case stage="Stage Manager",mirror="Screen Mirroring",display="Display",sound="Sound",media="Now Playing"
    case accessibility="Accessibility Shortcuts",battery="Battery",recognition="Music Recognition"
    case hearing="Hearing",users="Fast User Switching",keyboard="Keyboard Brightness"
    case clock="Clock",search="Spotlight",assistant="Siri",backup="Time Machine",vpn="VPN",weather="Weather"
    case calendar="Calendar",tasks="Reminders",monitor="System Monitor",storage="Storage",notes="Notes"
    public var group:WidgetGroup {
        switch self {
        case .calendar,.tasks,.monitor,.storage,.notes,.media:return .desktop
        case .clock,.search,.assistant,.backup,.vpn,.weather:return .bar
        case .accessibility,.battery,.recognition,.hearing,.users,.keyboard:return .optional
        default:return .core
        }
    }
    /// Whether something is behind it. The others only say that a service is missing, so no list offers them.
    public var works:Bool {
        switch self {
        case .airdrop,.mirror,.recognition,.hearing,.keyboard,.assistant,.backup:return false
        default:return true
        }
    }
    public var glyph:String {
        switch self {
        case .calendar:return "pax-calendar"
        case .tasks:return "list"
        case .monitor:return "activity"
        case .storage:return "disk"
        case .notes:return "stickies"
        case .wifi:return "wifi"
        case .bluetooth:return "bluetooth"
        case .airdrop:return "airdrop"
        case .focus:return "moon"
        case .stage:return "stage"
        case .mirror:return "mirror"
        case .display:return "brightness"
        case .sound:return "speaker-2"
        case .media:return "media"
        case .accessibility:return "accessible"
        case .battery:return "battery"
        case .recognition:return "wave"
        case .hearing:return "hearing"
        case .users:return "people"
        case .keyboard:return "keyboard"
        case .clock:return "clock"
        case .search:return "search"
        case .assistant:return "voice"
        case .backup:return "backup"
        case .vpn:return "vpn"
        case .weather:return "conditions"
        }
    }
    public var symbol:String {
        switch self {
        case .calendar,.tasks,.storage:return "pk-"+glyph
        case .monitor,.notes:return glyph
        default:return "control-"+glyph
        }
    }
    public var illustrative:Bool {
        [.display,.battery,.weather,.monitor,.tasks,.notes,.media,.storage,.wifi,.sound,.bluetooth,.vpn,.calendar].contains(self)
    }
    public var panelSize:(Int,Int) {
        switch self {
        case .calendar:return (600,490)
        case .monitor:return (600,454)
        case .notes,.tasks:return (600,380)
        case .weather:return (620,578)
        case .battery:return (620,382)
        case .display:return (598,428)
        default:return (600,308)
        }
    }
}

/// Reference points are in two pixels per logical point. Round both ends of a
/// rectangle so adjacent controls keep a shared edge at every output scale.
public struct WidgetLayout {
    public let bounds:Box
    public let scale:Double
    public init(_ widget:Widget,x:Int,y:Int,scale:Double=1) {
        let (w,h)=widget.panelSize
        self.scale=scale
        bounds=Box(x,y,Int((Double(w)*scale/2).rounded()),Int((Double(h)*scale/2).rounded()))
    }
    public func length(_ value:Int)->Int {Int((Double(value)*scale/2).rounded())}
    public func x(_ offset:Int)->Int {bounds.x+length(offset)}
    public func y(_ offset:Int)->Int {bounds.y+length(offset)}
    public func rect(_ left:Int,_ top:Int,_ w:Int,_ h:Int)->Box {
        Box(x(left),y(top),x(left+w)-x(left),y(top+h)-y(top))
    }
    public var brightness:Box {rect(29,101,540,44)}
    public func displayMode(_ index:Int)->Box {rect([74,263,452][index],173,72,72)}
    public var energy:Box {rect(28,182,52,52)}
    public func hour(_ index:Int)->Box {rect(38+126*index,218,40,40)}
    public func city(_ index:Int)->Box {rect(14,338+54*index,592,54)}
    public func rule(_ top:Int,span:Int=564)->Box {rect(28,top,span,2)}
}
