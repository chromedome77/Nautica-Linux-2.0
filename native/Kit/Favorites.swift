/// Finder's favorites: one list in the person's own order. Nothing in it is fixed, the standard ones only come first when
/// nothing was ever changed. An item is a place ("Recents"), a folder ("Documents/Work") or a saved search ("Search invoice").
public struct Favorites: Equatable {
    public static let standard=["AirDrop","Recents","Applications","Desktop","Documents","Screenshots","Downloads","Pictures","Music","Videos"]
    public static let limit=64
    public private(set) var items:[String]
    /// `older` are the folders and searches of versions before 0.4.0-23, which came after ten fixed rows.
    public init(_ saved:String?=nil,older:[String]=[],keep:(String)->Bool={_ in true}) {
        var seen=Set<String>()
        let list=saved.map{$0.split(separator:"|").map(String.init)} ?? Self.standard+older
        items=Array(list.filter{keep($0) && seen.insert($0).inserted}.prefix(Self.limit))
    }
    public var saved:String {items.joined(separator:"|")}
    public var folders:[String] {items.filter{$0.contains("/") && !$0.hasPrefix("Search ")}}
    public var searches:[String] {items.filter{$0.hasPrefix("Search ")}.map{String($0.dropFirst(7))}}
    public var missing:[String] {Self.standard.filter{!items.contains($0)}}
    public func has(_ item:String)->Bool {items.contains(item)}
    /// Adds or moves. `slot` counts the rows as they are shown now, also those that are being moved.
    public mutating func place(_ new:[String],at slot:Int?=nil) {
        var seen=Set<String>()
        let new=new.filter{!$0.isEmpty && !$0.contains("|") && seen.insert($0).inserted}
        let rest=items.filter{!seen.contains($0)}
        guard !new.isEmpty,rest.count+new.count<=Self.limit else {return}
        let at=items.prefix(max(0,slot ?? items.count)).filter{!seen.contains($0)}.count
        items=Array(rest[..<at])+new+Array(rest[at...])
    }
    public mutating func remove(_ item:String) {items.removeAll{$0==item}}
    public mutating func reset() {
        let own=items.filter{!Self.standard.contains($0)}
        items=Self.standard+own
    }
    /// A folder got another path. Nil: it is gone.
    public mutating func follow(_ change:(String)->String?) {
        items=items.compactMap{Self.standard.contains($0) || $0.hasPrefix("Search ") ? $0:change($0)}
    }
    /// Where something held at `y` goes: only near the line between two rows when the row itself could take it.
    public static func slot(y:Int,rows:[Box],into:Bool)->Int? {
        let at=DockIcons.slot(x:y,centers:rows.map(\.cy))
        if !into {return at}
        return rows.contains{abs($0.y-y)<=6 || abs($0.bottom-y)<=6} ? at:nil
    }
}
