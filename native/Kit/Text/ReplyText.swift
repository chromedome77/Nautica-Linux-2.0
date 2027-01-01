/// Read-only presentation. Keep model output separate for copying, saving and subsequent turns.
public struct ReplyText {
    public let buffer:TextBuffer
    public static let heading:UInt8=16,code:UInt8=32,bullet:UInt8=64

    public init(_ text:String) {
        var chars=[Character](),marks=[UInt8](),fenced=false
        func put(_ s:Substring,_ mark:UInt8=0) {
            chars.append(contentsOf:s)
            marks.append(contentsOf:repeatElement(mark,count:chars.count-marks.count))
        }
        for var line in text.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}) {
            if line.hasPrefix("```") {fenced.toggle();continue}
            if !chars.isEmpty {put("\n")}
            if fenced {put(line,Self.code);continue}
            var base:UInt8=0
            let hashes=line.prefix(while:{$0=="#"}).count
            if (1...6).contains(hashes),line.dropFirst(hashes).first==" " {
                if chars.count>1,chars[chars.count-2] != "\n" {put("\n")}
                base=Self.heading;line=line.dropFirst(hashes+1)
            } else if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("• ") {
                put("•  ",Self.bullet);line=line.dropFirst(2)
            }
            // Only matched inline delimiters have meaning. Code spans are literal.
            while let start=line.firstIndex(where:{$0=="`" || $0=="*"}) {
                put(line[..<start],base)
                line=line[start...]
                let delimiter:Substring=line.first=="`" ? "`":line.hasPrefix("**") ? "**":"*"
                line=line.dropFirst(delimiter.count)
                if let end=line.firstIndex(of:delimiter.first!),end != line.startIndex,line[end...].hasPrefix(delimiter),
                   delimiter != "*" || line.first?.isWhitespace==false {
                    put(line[..<end],base | (delimiter=="`" ? Self.code:delimiter=="**" ? 1:2))
                    line=line[end...].dropFirst(delimiter.count)
                } else {put(delimiter,base)}
            }
            put(line,base)
        }
        buffer=TextBuffer(String(chars),styles:marks)
    }
}

/// The local facts sheet ends with a six-column time series. Partial or unfamiliar rows stay visible as prose.
public struct DailyReadings {
    public let body:String,days:[String],values:[[Double?]]
    public static let metrics=["Directed packets blocked","Other packets blocked","Authentication failures","Administrator uses","Program crashes","Peak CPU temperature (°C)"]
    public init?(_ text:String) {
        let lines=text.split(separator:"\n",omittingEmptySubsequences:false)
        guard let header=lines.firstIndex(where:{$0=="- day: directed packets blocked / other packets blocked / authentication failures / administrator uses / program crashes / hottest processor" ||
              $0=="- day: connection attempts blocked / harmless packets blocked / wrong passwords / administrator uses / program crashes / hottest processor"}),
              header>0,lines[header-1]=="## Day by day",(2...10).contains(lines.count-header-1) else {return nil}
        var names=[String](),table=[[Double?]]()
        for line in lines.dropFirst(header+1) {
            let pair=line.dropFirst(2).split(separator:":",maxSplits:1)
            guard line.hasPrefix("- "),pair.count==2,(1...22).contains(pair[0].count) else {return nil}
            let fields=pair[1].split(separator:"/",omittingEmptySubsequences:false)
            guard fields.count==6 else {return nil}
            var row=[Double?]()
            for (i,cell) in fields.enumerated() {
                let s=cell.drop(while:{$0==" "})
                if i==5,s=="not measured" {row.append(nil);continue}
                let suffix=i==5 ? " °C":" "
                guard s.hasSuffix(suffix),let n=Int(s.dropLast(suffix.count)),(0...1_000_000_000_000).contains(n) else {return nil}
                row.append(Double(n))
            }
            names.append(String(pair[0]));table.append(row)
        }
        days=names;values=table
        body=lines.prefix(header).joined(separator:"\n")
    }
}
