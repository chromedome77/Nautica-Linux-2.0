public struct OnOffControl {
    public enum Choice:String {case on,off,auto}
    public let choices:[Choice],active:Int
    /// Omit automatic for binary settings. Otherwise its value indicates whether the automatic policy is selected.
    public init(on:Bool,automatic:Bool?=nil) {
        choices=automatic==nil ? [.on,.off]:[.on,.off,.auto]
        active=automatic==true ? 2:on ? 0:1
    }
    public var labels:[String] {choices.map{$0 == .auto ? "Auto":$0.rawValue.uppercased()}}
    public static func onIndex(_ labels:[String])->Int? {
        guard labels.count==2 else {return nil}
        switch labels.map({$0.lowercased()}) {
        case ["on","off"]:return 0
        case ["off","on"]:return 1
        default:return nil
        }
    }
}
