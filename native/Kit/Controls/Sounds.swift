/// The sounds of the interface and the rules for when they are heard.
public enum InterfaceSound:String,CaseIterable,Sendable {
    case trash,shutter,poof,drop,done,notice,volume
}
public enum AlertSound:String,CaseIterable,Sendable {
    case pebble,marimba,lagoon,crystal,harbor,cricket
    public var title:String {rawValue.prefix(1).uppercased()+rawValue.dropFirst()}
}
public struct SoundSettings:Equatable,Sendable {
    /// “Play user interface sound effects”. Alerts have their volume for that, as on a Mac.
    public var effects=true,feedback=false,notices=true
    public var alert=AlertSound.pebble,level=75
    public init() {}
    public init(_ values:[String:String]) {
        effects=values["soundEffects"] != "0"
        feedback=values["soundFeedback"]=="1"
        notices=values["soundNotices"] != "0"
        alert=values["alertSound"].flatMap(AlertSound.init(rawValue:)) ?? .pebble
        if let n=Int(values["alertVolume"] ?? ""),(0...100).contains(n) {level=n}
    }
    public var preferences:[String:String] {
        ["soundEffects":effects ? "1":"0","soundFeedback":feedback ? "1":"0","soundNotices":notices ? "1":"0",
         "alertSound":alert.rawValue,"alertVolume":String(level)]
    }
    /// What to ask the player for, or nothing if it stays quiet.
    public func request(_ sound:InterfaceSound,focus:Bool)->String? {
        let wanted:Bool
        switch sound {
        case .notice:wanted=notices && !focus
        case .volume:wanted=feedback
        default:wanted=effects
        }
        return wanted ? SoundSettings.packet(sound.rawValue,level):nil
    }
    public var alertRequest:String? {SoundSettings.packet(alert.rawValue,level)}
    private static func packet(_ name:String,_ level:Int)->String? {level>0 ? name+"\t\(level);":nil}
}
