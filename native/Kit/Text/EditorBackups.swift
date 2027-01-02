/// One durable before-image per document. Separate from the autosave queue and never
/// reopened as a working draft. The most recent 64 documents share a bounded store.
public final class EditorBackups {
    private let store:TextDrafts
    private var slots=[String:Int]()
    private var recent=[Int]()
    private static let capacity=64
    private func key(_ item:TextDraft)->String {item.source.isEmpty ? "draft:"+item.title:item.source}
    public init?(_ root:String) {
        guard let files=TextDrafts(root,backups:true) else {return nil}
        store=files
        let times=files.occupied()
        for n in times.keys.filter({$0<=Self.capacity}).sorted(by:{(times[$0]!, $0)<(times[$1]!, $1)}) {
            guard let item=files.read(n)?.draft else {continue}
            slots[key(item)]=n;recent.append(n)
        }
    }
    @discardableResult public func save(_ item:TextDraft)->Bool {
        let id=key(item)
        guard let n=slots[id] ?? (1...Self.capacity).first(where:{!recent.contains($0)}) ?? recent.first,
              store.write(item,n) else {return false}
        slots=slots.filter{$0.value != n}
        slots[id]=n
        recent.removeAll{$0==n};recent.append(n)
        return true
    }
    public func previous(source:String,title:String)->TextDraft? {
        let id=source.isEmpty ? "draft:"+title:source
        guard let n=slots[id],let item=store.read(n)?.draft,key(item)==id else {return nil}
        return item
    }
}
