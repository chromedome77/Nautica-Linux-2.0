/// The last applied tag determines the folder tint. Removing it reveals
/// the previous tint. A single color name also reads older preference files.
public struct FolderTags:Equatable {
    public static let colors=[("Red",0xff453a),("Orange",0xff9f0a),("Yellow",0xffd60a),("Green",0x30d158),("Blue",0x0a84ff),("Purple",0xbf5af2),("Gray",0x8e8e93)]
    public static let symbols=["heart","star","briefcase","leaf","bolt","camera","music","gamepad","code","cloud","lock","shared","recent","videos","home","airdrop"]
    /// Lucide drawings that a color can carry, as pk-tag-NAME.
    public static let icons=["archive","book-open","bookmark","briefcase","calendar","camera","circle-check","clock","code","dollar-sign","flag","graduation-cap","heart","house","lightbulb","palette","plane","shopping-cart","star","user","users"]
    public private(set) var names=[String]()
    public init(_ saved:String="") {
        for value in saved.split(separator:"|").map(String.init) where Self.colors.contains(where:{$0.0==value}) {
            if !names.contains(value) {names.append(value)}
        }
    }
    public var saved:String {names.joined(separator:"|")}
    public var tint:String? {names.last}
    public mutating func toggle(_ name:String) {
        guard Self.colors.contains(where:{$0.0==name}) else {return}
        if let i=names.firstIndex(of:name) {names.remove(at:i)} else {names.append(name)}
    }
    public static func move<T>(_ values:inout [String:T],from:String,to:String) {
        // Shared directories use bare paths. Trash uses Native keys, including for descendants.
        let shared=OtherPlace.has(to)
        for key in Array(values.keys) {
            let bare=OtherPlace.has(key),folder=bare || key.hasPrefix("group:")
            guard folder || key.hasPrefix("local:") || key.hasPrefix("other:") else {continue}
            let path=bare ? key:String(key.dropFirst(6))
            if path==from || path.hasPrefix(from+"/") {
                let prefix=folder ? (shared ? "":"group:"):(shared ? "other:":"local:")
                let next=prefix+to+String(path.dropFirst(from.count))
                values[next]=values.removeValue(forKey:key)
            }
        }
    }
}
