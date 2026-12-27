// Keep names only while this set of keys is current. No filesystem access, and
// no packing until someone searches. The Swift fallback compares grapheme clusters.
final class FileNameIndex {
    let keys:[String]
    private var bytes=[UInt8](),rows=[FileNameRow]()
    private let title:(String)->String

    init(_ keys:[String],title:@escaping (String)->String) {
        self.keys=keys
        self.title=title
    }
    func matches(_ term:String,limit:Int=Int.max)->[String] {
        let capacity=min(keys.count,limit)
        guard capacity>0 else {return []}
        guard !term.isEmpty else {return Array(keys.prefix(capacity))}
        if rows.isEmpty {
            bytes.reserveCapacity(keys.count*24)
            rows.reserveCapacity(keys.count)
            for key in keys {
                let name=title(key).lowercased().utf8
                let row=FileNameRow(offset:UInt32(bytes.count),length:UInt32(name.count),ascii:name.allSatisfy{$0<128})
                bytes.append(contentsOf:name)
                rows.append(row)
            }
        }
        var query=term.lowercased()
        let hits=[Int32](unsafeUninitializedCapacity:capacity) { buffer,count in
            count=query.withUTF8 { utf8 in
                matching_names(bytes,bytes.count,rows,rows.count,utf8.baseAddress,utf8.count,buffer.baseAddress,capacity) {
                    name,n,needle,m in
                    String(decoding:UnsafeBufferPointer(start:name,count:n),as:UTF8.self)
                        .contains(String(decoding:UnsafeBufferPointer(start:needle,count:m),as:UTF8.self))
                }
            }
        }
        return hits.map{keys[Int($0)]}
    }
}

func sortedByTitle(_ items:[(String,String)],_ title:(String)->String)->[(String,String)] {
    let names=items.map{title($0.0).lowercased()}
    return items.indices.sorted{names[$0]<names[$1]}.map{items[$0]}
}
