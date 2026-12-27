/// A rendered selection belongs to one version of the HTML buffer. The renderer
/// reports Unicode scalar offsets, while TextBuffer edits whole graphemes.
public final class WebText {
    public struct Run:Decodable {
        let text:String,boxes:[Int],marks:UInt8,points:Int
    }
    private struct Glyph {
        let char:Character,source:Range<Int>,box:Box,run:Int,marks:UInt8,points:Int
    }
    private var glyphs=[Glyph]()
    private let buffer:TextBuffer,revision:Int
    public var current:Bool {revision==buffer.revision}
    public var count:Int {glyphs.count}
    public private(set) var anchor=0,caret=0
    public var selection:Range<Int> {min(anchor,caret)..<max(anchor,caret)}
    public private(set) var highlights=[Box](),marks:UInt8=0,points=0
    public init(_ runs:[Run],in buffer:TextBuffer) {
        self.buffer=buffer;revision=buffer.revision
        var positions=[0]
        for (i,c) in buffer.chars.enumerated() {
            for _ in 1..<c.unicodeScalars.count {positions.append(-1)}
            positions.append(i+1)
        }
        var end=0
        for (id,run) in runs.enumerated() {
            let data=run.boxes
            guard data.count==6*run.text.count,run.points>=0,run.points<=65536 else {continue}
            for (index,c) in run.text.enumerated() {
                let i=index*6,a=data[i],b=data[i+1]
                guard positions.indices.contains(a),positions.indices.contains(b),
                      positions[a]>=end,positions[b]>positions[a],
                      data[i+2...i+5].allSatisfy({(-65536...65536).contains($0)}),data[i+4]>0,data[i+5]>0 else {continue}
                let range=positions[a]..<positions[b]
                let raw=buffer.chars[range]
                guard !raw.contains("<"),(raw.count==1 && raw.first==c) || raw.first=="&" || (c.isWhitespace && raw.allSatisfy({$0.isWhitespace})) else {continue}
                end=range.upperBound
                let box=Box(data[i+2],data[i+3],data[i+4],data[i+5])
                glyphs.append(Glyph(char:c,source:range,box:box,run:id,marks:run.marks,points:run.points))
            }
        }
    }
    public func move(_ to:Int,extend:Bool=false) {
        caret=max(0,min(count,to))
        if !extend {anchor=caret}
        highlights.removeAll(keepingCapacity:true)
        marks=selection.isEmpty ? 0:15
        points=selection.isEmpty ? 0:glyphs[selection.lowerBound].points
        for glyph in glyphs[selection] {
            marks &= glyph.marks
            if points != glyph.points {points=0}
            let b=glyph.box
            if let last=highlights.last,last.y==b.y,last.h==b.h,b.x<=last.right+1,b.right>=last.x-1 {
                let x=min(b.x,last.x)
                highlights[highlights.count-1]=Box(x,b.y,max(b.right,last.right)-x,b.h)
            } else {highlights.append(b)}
        }
    }
    public func point(_ x:Int,_ y:Int,extend:Bool=false,word:Bool=false) {
        var best=Int.max,hit=0
        for (i,g) in glyphs.enumerated() {
            let b=g.box
            let distance=max(0,b.y-y,y-b.bottom)*2048+max(0,b.x-x,x-b.right)
            if distance<best {best=distance;hit=i}
            if b.has(x,y) {hit=i;break}
        }
        guard !glyphs.isEmpty else {return}
        if word && !glyphs[hit].char.isWhitespace {
            var start=hit,end=hit+1
            while start>0 && !glyphs[start-1].char.isWhitespace && !lineBreak(start) {start-=1}
            while end<count && !glyphs[end].char.isWhitespace && !lineBreak(end) {end+=1}
            move(start);move(end,extend:true)
        } else {move(hit+(x>=glyphs[hit].box.cx ? 1:0),extend:extend)}
    }
    private func lineBreak(_ i:Int)->Bool {
        let a=glyphs[i-1],b=glyphs[i]
        return a.run != b.run && (b.box.y>=a.box.bottom || a.box.y>=b.box.bottom)
    }
    public var selected:String {
        var result=""
        for i in selection {
            if i>selection.lowerBound && lineBreak(i) {result.append("\n")}
            result.append(glyphs[i].char)
        }
        return result
    }
    private static func valid(_ css:String)->Bool {
        css.utf8.count<=96 && css.contains(":") &&
        css.allSatisfy({"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 -:#,".contains($0)})
    }
    // Coalesce repeated changes to the same run. Only our own exact wrapper
    // may be replaced. Never parse or regenerate an author's inline CSS.
    private func styled(_ range:Range<Int>,_ css:String)->(Range<Int>,String) {
        let prefix="<span data-textedit style=\"",suffix="</span>"
        let start=range.lowerBound,stop=range.upperBound,chars=buffer.chars
        var target=range,styles=[String]()
        if chars[stop...].starts(with:suffix),let left=chars[max(0,start-256)..<start].lastIndex(of:"<") {
            let head=String(chars[left..<start])
            if head.hasPrefix(prefix),head.hasSuffix("\">") {
                let declarations=head.dropFirst(prefix.count).dropLast(2).split(separator:";").map(String.init)
                if declarations.allSatisfy(Self.valid) {
                    target=left..<stop+suffix.count
                    styles=declarations
                }
            }
        }
        let property=css.prefix(while:{$0 != ":"})+":"
        styles.removeAll{$0.hasPrefix(property)}
        if css != "text-decoration:none" {styles.append(css)}
        let text=String(chars[range])
        if styles.isEmpty {return (target,text)}
        return (target,prefix+styles.joined(separator:";")+"\">"+text+suffix)
    }
    /// Edit only mapped text, leaving links, entities and intervening tags
    /// verbatim. All runs share a single undo record and byte-limit check.
    public func style(_ css:String)->Bool {
        guard current,!selection.isEmpty,Self.valid(css) else {return false}
        var i=selection.lowerBound,start=0,at=0,result=""
        while i<selection.upperBound {
            let first=glyphs[i]
            var stop=first.source.upperBound
            i+=1
            while i<selection.upperBound && glyphs[i].run==first.run &&
                  buffer.chars[stop..<glyphs[i].source.lowerBound].allSatisfy({$0.isWhitespace}) {
                stop=glyphs[i].source.upperBound;i+=1
            }
            let (range,html)=styled(first.source.lowerBound..<stop,css)
            if at==0 {start=range.lowerBound}
            else if range.lowerBound<at {return false}
            else {result+=String(buffer.chars[at..<range.lowerBound])}
            result+=html
            if result.utf8.count>NativeVolume.limit {return false}
            at=range.upperBound
        }
        if buffer.chars[start..<at].elementsEqual(result) {return true}
        let previous=buffer.selection
        buffer.select(start..<at)
        guard buffer.insert(result) else {buffer.select(previous);return false}
        return true
    }
}
