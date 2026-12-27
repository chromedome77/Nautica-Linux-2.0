/// Paper, title strip and button outline of a note. Yellow is measured from Apple's guide.
public enum StickyColor:String,CaseIterable,Sendable {
    case yellow,blue,green,pink,purple,gray
    public var title:String {rawValue.prefix(1).uppercased()+rawValue.dropFirst()}
    public var paper:Int {[0xfef49c,0xadf4ff,0xb2ffa1,0xffc7c7,0xb6caff,0xeeeeee][place]}
    public var strip:Int {[0xfeeb3d,0x81e9fb,0x86f26f,0xffa5a5,0x95b0fb,0xd9d9d9][place]}
    public var line:Int {[0xdcc80a,0x4fc3d9,0x58c640,0xe07a7a,0x6c8ae0,0xababab][place]}
    private var place:Int {Self.allCases.firstIndex(of:self)!}
}

/// One saved note. Styles hold a byte for each character: bold 1, italic 2, underline 4, strikethrough 8.
public struct StickyNote:Equatable {
    public static let domain="org.pacific.stickies"
    public static let strip=11, least=(110,60), maximum=100, capacity=160_000
    public static let sizes=[9,10,11,12,13,14,16,18,20,24,28,32,36]
    public let id:String
    public var text="",styles=[UInt8](),size=12,color=StickyColor.yellow
    public var frame=Box(60,100,240,200)
    public var collapsed=false,floating=false,translucent=false
    public var made=0,changed=0
    public var key:String {"note."+id}

    public init(id:String=String(UInt64.random(in:1...UInt64.max),radix:16),now:Int) {
        self.id=id;made=now;changed=now
    }
    /// Values outside their range fall back to usual ones. Only an unusable ID or text rejects a note.
    public init?(key:String,_ value:PropertyValue,now:Int) {
        guard key.hasPrefix("note."),case .dictionary(let saved)=value else {return nil}
        let name=String(key.dropFirst(5))
        guard (1...16).contains(name.utf8.count),name.utf8.allSatisfy({(48...57).contains($0) || (97...102).contains($0)}),
              case .string(let body)?=saved["text"],!body.utf8.contains(0) else {return nil}
        func number(_ key:String,_ usual:Int,_ range:ClosedRange<Int>)->Int {
            guard case .integer(let n)?=saved[key] else {return usual}
            return min(range.upperBound,max(range.lowerBound,n))
        }
        func flag(_ key:String)->Bool {saved[key] == .boolean(true)}
        self.init(id:name,now:now)
        text=body
        let count=body.count
        styles=Array(repeating:0,count:count)
        if case .string(let runs)?=saved["styles"] {styles=Self.styles(runs,count:count)}
        if case .string(let c)?=saved["color"] {color=StickyColor(rawValue:c) ?? .yellow}
        let points=number("size",12,9...36)
        size=Self.sizes.contains(points) ? points:12
        frame=Box(number("x",60,-20000...20000),number("y",100,-20000...20000),
                  number("width",240,Self.least.0...8000),number("height",200,Self.least.1...8000))
        collapsed=flag("collapsed");floating=flag("floating");translucent=flag("translucent")
        made=number("made",now,0...(1<<40));changed=number("changed",now,0...(1<<40))
    }
    public var property:PropertyValue {
        .dictionary(["text":.string(text),"styles":.string(Self.runs(styles)),"size":.integer(size),"color":.string(color.rawValue),
                     "x":.integer(frame.x),"y":.integer(frame.y),"width":.integer(frame.w),"height":.integer(frame.h),
                     "collapsed":.boolean(collapsed),"floating":.boolean(floating),"translucent":.boolean(translucent),
                     "made":.integer(made),"changed":.integer(changed)])
    }
    /// "start:length:mask" for each styled stretch.
    static func runs(_ styles:[UInt8])->String {
        var parts=[String](),i=0
        while i<styles.count {
            var end=i+1
            while end<styles.count && styles[end]==styles[i] {end+=1}
            if styles[i] != 0 {parts.append("\(i):\(end-i):\(styles[i])")}
            i=end
        }
        return parts.joined(separator:";")
    }
    static func styles(_ runs:String,count:Int)->[UInt8] {
        var result=[UInt8](repeating:0,count:count)
        for run in runs.split(separator:";") {
            let n=run.split(separator:":",omittingEmptySubsequences:false).compactMap{Int($0)}
            guard n.count==3,n[0]>=0,n[0]<count,n[1]>0,(1...15).contains(n[2]) else {continue}
            for i in n[0]..<(n[0]+min(n[1],count-n[0])) {result[i]=UInt8(n[2])}
        }
        return result
    }
    /// Bytes that a text needs in a binary property list, where anything beyond ASCII is UTF-16.
    public static func weight(_ text:String)->Int {
        text.utf8.allSatisfy{$0<128} ? text.utf8.count:text.utf16.count*2
    }
    public var title:String {
        for line in text.split(whereSeparator:{$0.isNewline}) {
            let visible=line.drop(while:{$0.isWhitespace})
            if !visible.isEmpty {return String(visible.prefix(80))}
        }
        return ""
    }
    /// A document name from the first line.
    public var filename:String {
        let raw=title.filter{$0 != "/" && !$0.unicodeScalars.contains{$0.value<32 || $0.value==127}}.prefix(50)
        var name=String(raw.drop(while:{$0=="." || $0==" "}))
        while name.last==" " || name.last=="." {name.removeLast()}
        return name.isEmpty || !NativeVolume.valid(name) ? "Note":name
    }
    /// Notes from back to front. Entries that can't be read are left out, and stay as they are in the file.
    public static func restore(_ values:PacificPreferences.Values,now:Int)->[StickyNote] {
        var order=[String:Int]()
        if case .array(let ids)?=values["order"] {
            for (i,entry) in ids.enumerated() {if case .string(let id)=entry {order[id]=i}}
        }
        return values.compactMap{StickyNote(key:$0.key,$0.value,now:now)}.sorted {
            let a=order[$0.id] ?? Int.max,b=order[$1.id] ?? Int.max
            return a==b ? ($0.made,$0.id)<($1.made,$1.id):a<b
        }
    }
    /// What Return and Space do in a list. The range is replaced by the text.
    public static func list(_ chars:[Character],caret:Int,space:Bool)->(Range<Int>,String)? {
        var start=caret
        while start>0 && !chars[start-1].isNewline {start-=1}
        let line=chars[start..<caret]
        if space {return line==["-"] || line==["*"] ? (start..<caret,"-\t"):nil}
        guard line.starts(with:["-","\t"]) else {return nil}
        return line.count==2 ? (start..<caret,""):(caret..<caret,"\n-\t")
    }
}
