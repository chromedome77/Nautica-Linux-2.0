import FoundationEssentials

/// Row identifiers always refer to the original records, even after sorting and filtering.
public struct DelimitedTable {
    public static let extensions:Set<String>=["csv","tsv","tab","psv","dsv"]
    public struct Cell:Equatable {
        public let row:Int,column:Int
        public init(_ row:Int,_ column:Int) {self.row=row;self.column=column}
    }
    public let source:String
    private let ranges:[[Range<Int>]],delimiter:UInt8,ext:String
    public let records:[[String]],columns:Int
    public private(set) var header=true,sortedColumn:Int?,ascending=true,scope:Int?,query=""
    public private(set) var visible=[Int]()
    private var order=[Int]()
    public var count:Int {order.count}

    public init?(_ text:String,extension ext:String) {
        guard Self.extensions.contains(ext),text.utf8.count<=NativeVolume.limit else {return nil}
        let bytes=Array(text.utf8)
        var i=bytes.starts(with:[239,187,191]) ? 3:0
        let delimiter:UInt8
        switch ext {
        case "tsv","tab":delimiter=9
        case "psv":delimiter=124
        default:
            // Excel's separator declaration, or the unquoted separators in the header.
            var quoted=false,counts=[UInt8:Int]()
            for byte in bytes.dropFirst(i) {
                if byte==34 {quoted.toggle()}
                if quoted {continue}
                if byte==10 || byte==13 {
                    if !counts.isEmpty {break}
                } else if [44,59,9,124].contains(byte) {counts[byte,default:0]+=1}
            }
            delimiter=[44,59,9,124].max{counts[$0,default:0]<counts[$1,default:0]}!
        }
        if bytes.count>=i+6,bytes[i+5]==10 || bytes[i+5]==13,
           String(decoding:bytes[i..<i+4],as:UTF8.self).lowercased()=="sep=",bytes[i+4]==delimiter {i+=5}
        var ranges=[[Range<Int>]](),spans=[Range<Int>](),start=i
        var records=[[String]](),row=[String](),field=[UInt8](),quoted=false,started=false,closed=false,n=0
        while i<bytes.count {
            let byte=bytes[i];i+=1
            if quoted {
                if byte==34 {
                    if i<bytes.count,bytes[i]==34 {field.append(34);i+=1}
                    else {quoted=false;closed=true}
                } else {field.append(byte)}
                continue
            }
            if byte==delimiter || byte==10 || byte==13 {
                defer {start=i}
                if byte != delimiter && !started && row.isEmpty {continue}
                spans.append(start..<(i-1))
                row.append(String(decoding:field,as:UTF8.self))
                field.removeAll(keepingCapacity:true);started=false;closed=false
                if byte != delimiter {ranges.append(spans);spans=[];records.append(row);n=max(n,row.count);row=[]}
            } else if byte==34 && !started {quoted=true;started=true}
            else if closed {
                guard byte==32 || byte==9 else {return nil}
            } else {field.append(byte);started=true}
        }
        guard !quoted else {return nil}
        if started || !row.isEmpty {
            spans.append(start..<i);ranges.append(spans)
            row.append(String(decoding:field,as:UTF8.self))
            records.append(row);n=max(n,row.count)
        }
        guard (1...512).contains(n) else {return nil}
        self.records=records;columns=n
        self.ext=ext;self.delimiter=delimiter;source=text;self.ranges=ranges
        reorder()
    }

    public func cell(_ row:Int,_ column:Int)->String {
        records[row].indices.contains(column) ? records[row][column]:""
    }
    public func title(_ column:Int)->String {
        let value=header ? cell(0,column):""
        return value.allSatisfy(\.isWhitespace) ? "Column \(column+1)":value
    }
    public mutating func useHeader(_ on:Bool) {
        header=on;reorder()
    }
    public mutating func sort(_ column:Int?) {
        guard column.map({(0..<columns).contains($0)}) ?? true else {return}
        ascending=column==nil || sortedColumn != column || !ascending
        sortedColumn=column
        reorder()
    }
    public func find(_ text:String)->[Cell] {
        guard !text.isEmpty else {return []}
        var found=[Cell]()
        let needle=text.lowercased()
        for row in visible {
            for (column,value) in records[row].enumerated() where value.lowercased().contains(needle) {
                found.append(Cell(row,column))
            }
        }
        return found
    }

    /// Replace one original byte range. Never serialize the sorted or filtered view.
    public func replacing(_ cell:Cell,with value:String)->Self? {
        let r=cell.row,c=cell.column
        guard ranges.indices.contains(r),(0..<columns).contains(c),!value.utf8.contains(0),value.utf8.count<=NativeVolume.limit else {return nil}
        var bytes=Array(source.utf8)
        let spans=ranges[r],end=spans.last!.upperBound
        let span=spans.indices.contains(c) ? spans[c]:end..<end
        var replacement=[UInt8](repeating:delimiter,count:max(0,c-spans.count+1))
        let quote=value.isEmpty || bytes[span].first==34 || value.utf8.contains{[34,10,13,44,59,9,124].contains($0)}
        if quote {replacement.append(34)}
        for byte in value.utf8 {
            if byte==34 {replacement.append(byte)}
            replacement.append(byte)
        }
        if quote {replacement.append(34)}
        bytes.replaceSubrange(span,with:replacement)
        guard bytes.count<=NativeVolume.limit,var next=Self(String(decoding:bytes,as:UTF8.self),extension:ext),
              next.delimiter==delimiter,next.records.count==records.count,next.cell(r,c).utf8.elementsEqual(value.utf8) else {return nil}
        next.header=header;next.sortedColumn=sortedColumn;next.ascending=ascending
        next.scope=scope;next.query=query;next.reorder()
        return next
    }

    private struct Key {
        let value:String,number:Decimal?
        init(_ raw:String) {
            let s=raw.drop(while:\.isWhitespace)
            value=String(s[..<(s.lastIndex(where:{!$0.isWhitespace}).map{s.index(after:$0)} ?? s.startIndex)]).lowercased()
            // Decimal accepts numeric prefixes. Validate the entire field before converting.
            number=value.utf8.count<=64 && Double(value)?.isFinite==true && !value.contains("x") ? Decimal(string:value):nil
        }
        static func <(a:Key,b:Key)->Bool {
            if let x=a.number,let y=b.number {return x<y}
            if a.number != nil || b.number != nil {return a.number != nil}
            return a.value<b.value
        }
    }
    private mutating func reorder() {
        order=Array(records.indices.dropFirst(header ? 1:0))
        if let column=sortedColumn {
            let keys=records.indices.map{Key(cell($0,column))},up=ascending
            order.sort {
                let a=keys[$0],b=keys[$1]
                if a.value.isEmpty || b.value.isEmpty {return !a.value.isEmpty}
                return up ? a<b:b<a
            }
        }
        filter(query,column:scope)
    }
    public mutating func filter(_ text:String,column:Int?=nil) {
        guard column.map({(0..<columns).contains($0)}) ?? true else {return}
        query=text;scope=column
        let needle=text.lowercased()
        if needle.isEmpty {visible=order;return}
        visible=order.filter {row in
            if let column {return cell(row,column).lowercased().contains(needle)}
            return records[row].contains{$0.lowercased().contains(needle)}
        }
    }
}
