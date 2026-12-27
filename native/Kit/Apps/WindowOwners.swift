/// Rebuilt from each catalogue snapshot. A window can arrive before its launcher.
public struct WindowOwners {
    private var available=Set<String>()
    private var windows=[String:String](),names=[String:String]()
    public init() {}

    public mutating func register(_ id:String,name:String,running:Bool) {
        available.insert(id)
        if names[name]==nil || running {names[name]=id}
    }
    public mutating func bind(_ key:String,to id:String) {
        if available.contains(id) {windows[key]=id}
    }
    public func owner(_ key:String,name:String)->String {
        if let id=windows[key] {return id}
        // Direct Wayland clients can report the same desktop ID as their Hybrid launcher.
        let direct="shared-"+key
        return available.contains(direct) ? direct:names[name] ?? "window-"+key
    }
}
