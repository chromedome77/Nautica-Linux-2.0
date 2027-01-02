/// Finder Open and Save use volume-relative identities. Only the host portal translates them into URLs.
public struct FilePanel {
    public enum Mode:String,Codable {case open,folder,save}
    public struct Item:Codable,Equatable {
        public let path:String,folder:Bool,enabled:Bool,bytes:Int
        public var name:String {NativeVolume.name(path)}
        public init(_ path:String,folder:Bool=false,enabled:Bool=true,bytes:Int=0) {
            self.path=path;self.folder=folder;self.enabled=enabled;self.bytes=bytes
        }
    }
    public enum Action:Equatable {case visit(String),choose([String]),save(String)}
    public let mode:Mode,multiple:Bool
    public private(set) var history:FolderTab
    public var location:String {history.location}
    public private(set) var items=[Item](),visible=[Item](),selected=Set<String>(),lead="",anchor=""
    public var query="" {didSet {filter()}}
    public var name:String
    public private(set) var destination=false
    public init(_ mode:Mode,in folder:String="Documents",multiple:Bool=false,name:String="") {
        self.mode=mode;self.multiple=multiple && mode != .save;history=FolderTab(folder);self.name=name
    }
    public mutating func visit(_ path:String) {history.visit(path);reset()}
    public mutating func step(_ delta:Int) {history.step(delta);reset()}
    private mutating func reset() {items=[];destination=false;query=""}
    public mutating func show(_ rows:[Item],destination:Bool=true) {
        self.destination=destination;items=rows;filter()
    }
    private mutating func filter() {
        let term=query.lowercased()
        visible=term.isEmpty ? items:items.filter{$0.name.lowercased().contains(term)}
        selected.formIntersection(visible.filter(\.enabled).map(\.path))
        if !selected.contains(lead) {lead=selection.first?.path ?? ""}
        if !selected.contains(anchor) {anchor=lead}
    }
    public var selection:[Item] {visible.filter{selected.contains($0.path)}}
    private func accepts(_ item:Item)->Bool {item.enabled && item.folder==(mode == .folder)}
    public mutating func selectAll() {
        guard multiple else {return}
        let paths=visible.filter(accepts).map(\.path)
        selected=Set(paths);lead=paths.last ?? "";anchor=paths.first ?? ""
    }
    public mutating func select(_ item:Item,command:Bool=false,shift:Bool=false) {
        guard item.enabled,visible.contains(item) else {return}
        let key=item.path
        if multiple && accepts(item) && shift && !anchor.isEmpty {
            let paths=visible.filter(accepts).map(\.path)
            let range=Set(fileRange(paths,anchor,key))
            selected=command ? selected.union(range):range
            if !selected.contains(anchor) {anchor=key}
        } else if multiple && accepts(item) && command {
            if !selected.insert(key).inserted {selected.remove(key)}
            if mode == .open {selected=Set(selection.filter(accepts).map(\.path))}
            anchor=selected.contains(key) ? key:selection.first?.path ?? ""
        } else {
            selected=[key];anchor=key
            if mode == .save && !item.folder {name=item.name}
        }
        lead=selected.contains(key) ? key:anchor
    }
    public mutating func unselect() {selected=[];lead="";anchor=""}
    public var action:Action? {
        let chosen=selection
        if chosen.count==1,chosen[0].folder,mode != .folder {return .visit(chosen[0].path)}
        if mode == .save {
            guard destination,NativeVolume.valid(name) else {return nil}
            return .save(location+"/"+name)
        }
        if chosen.isEmpty {return mode == .folder && destination && query.isEmpty ? .choose([location]):nil}
        return chosen.allSatisfy(accepts) ? .choose(chosen.map(\.path)):nil
    }
}

public struct FilePanelLayout {
    public let panel,side,list,search,filename,accept,cancel,formats:Box
    public init(in screen:Box,over owner:Box?,save:Bool,choices:Bool=false,standalone:Bool=false,position:(Box)->Box={$0}) {
        let b=standalone ? screen:position(QuestionLayout.place(min(760,screen.w-16),min(508,screen.h-50),over:owner,in:screen,top:30))
        panel=b
        let left=min(178,b.w/4),top=save ? 122:82,bottom=choices ? 95:65
        side=b.child(0,40,left,b.h-40-bottom)
        list=b.child(left,top,b.w-left,b.h-top-bottom)
        search=b.child(b.w-min(184,b.w/3)-14,48,min(184,b.w/3),26)
        filename=b.child(left+87,86,b.w-left-101,26)
        accept=b.child(b.w-155,b.h-45,139,28)
        cancel=accept.offset(-97,0).child(0,0,88,28)
        formats=b.child(16,b.h-45,min(228,b.w-288),28)
    }
}
