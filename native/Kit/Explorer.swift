public struct FolderTab {
    public var location:String
    public var backward=[String](),forward=[String]()
    public init(_ location:String) {self.location=location}
    public mutating func visit(_ value:String) {
        if value != location {backward.append(location);forward=[];location=value}
    }
    public mutating func step(_ delta:Int) {
        if delta<0,let previous=backward.popLast() {forward.append(location);location=previous}
        else if delta>0,let next=forward.popLast() {backward.append(location);location=next}
    }
}
public struct FolderTabs {
    public private(set) var tabs=[FolderTab("home")]
    public private(set) var index=0
    public var current:FolderTab {tabs[index]}
    public init() {}
    public mutating func visit(_ location:String) {tabs[index].visit(location)}
    public mutating func step(_ delta:Int) {tabs[index].step(delta)}
    public mutating func create(_ location:String) {
        if tabs.count>=16 {return}
        index+=1;tabs.insert(FolderTab(location),at:index)
    }
    public mutating func select(_ i:Int) {if tabs.indices.contains(i) {index=i}}
    public mutating func move(_ i:Int,_ destination:Int) {
        guard tabs.indices.contains(i),tabs.indices.contains(destination) else {return}
        let value=tabs.remove(at:i)
        tabs.insert(value,at:destination)
        index=destination
    }
    public mutating func close(_ i:Int) {
        guard tabs.count>1,tabs.indices.contains(i) else {return}
        tabs.remove(at:i)
        if i<index || index>=tabs.count {index-=1}
    }
}
public enum StackStyle:String,CaseIterable,Codable {case automatic="Automatic", fan="Fan", grid="Grid", list="List"}
public struct FolderToolbar {
    public static let available=["Back/Forward","Path","Group","View","Action","Eject","Burn","Space","Flexible Space","New Folder","Delete","Connect","Get Info","Search","Quick Look","Share","Edit Tags","Preview","AirDrop","iCloud"]
    public static let standard=["Back/Forward","View","Space","Group","Share","Edit Tags","Action","Search"]
    public private(set) var items:[String]
    public init(_ saved:String?=nil) {
        items=[]
        if let saved=saved {
            for v in saved.split(separator:"|").map(String.init) where Self.available.contains(v) && !items.contains(v) {items.append(v)}
        }
        if items.isEmpty {items=Self.standard}
    }
    public mutating func place(_ item:String,at destination:Int?) {
        guard Self.available.contains(item) else {return}
        items.removeAll{$0==item}
        if let at=destination {items.insert(item,at:min(items.count,max(0,at)))}
        if items.isEmpty {items=Self.standard}
    }
    public var saved:String {items.joined(separator:"|")}
}
/// Native bookmarks never contain credentials or shell commands.
public func serverAddress(_ input:String)->Bool {
    guard input.utf8.count<180,let scheme=["smb://","sftp://","nfs://","https://"].first(where:{input.hasPrefix($0)}) else {return false}
    let path=input.dropFirst(scheme.count)
    guard !path.isEmpty,path.first != "/",!path.contains("..") else {return false}
    return path.allSatisfy{$0.isLetter || $0.isNumber || ".-/:_[]".contains($0)}
}
