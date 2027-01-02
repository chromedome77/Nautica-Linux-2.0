import Glibc

/// A small PDF: text in the fonts that every PDF program has, and drawings as lines and faces, sharp at every size.
public struct Paper {
    public static let width=595.0,height=842.0,margin=54.0
    private var pages=[[UInt8]](),page=[UInt8](),y=margin
    public private(set) var missing=false
    public init() {}
    /// Widths of Helvetica from the space to ~, thousandths of the size.
    private static let widths=[278,278,355,556,556,889,667,191,333,333,389,584,278,333,278,278,556,556,556,556,556,556,556,556,556,556,278,278,584,584,584,556,
        1015,667,667,722,722,667,611,778,722,278,500,667,556,833,722,778,667,778,722,667,611,722,667,944,667,667,611,278,278,278,469,556,
        333,556,556,500,556,556,278,556,556,222,222,500,222,833,556,556,556,556,333,500,278,556,500,722,500,500,500,334,260,334,584]
    /// What Latin-1 lacks. From the font Symbol, whose Greek letters lie on the Latin ones.
    private static let symbols:[Character:(UInt8,Int)] = {
        var all:[Character:(UInt8,Int)]=["√":(0xd6,549),"−":(0x2d,549),"∞":(0xa5,713),"≤":(0xa3,549),"≥":(0xb3,549),"≠":(0xb9,549),"≈":(0xbb,549),"∫":(0xf2,274),"∑":(0xe5,713),"∂":(0xb6,494),"∈":(0xce,713),"→":(0xae,987),"⋅":(0xd7,250)]
        for (g,l,w) in zip3("αβγδεζηθικλμνξοπρστυφχψωΓΔΘΛΞΠΣΦΨΩ","abgdezhqiklmnxoprstufcywGDQLXPSFYW",[631,549,411,494,439,494,603,521,329,549,549,576,521,493,549,549,549,603,439,576,521,549,686,686,603,612,741,686,645,768,592,763,795,768]) {all[g]=(l,w)}
        return all
    }()
    private static let western:[Character:UInt8]=["€":0x80,"…":0x85,"‘":0x91,"’":0x92,"“":0x93,"”":0x94,"„":0x84,"‚":0x82,"•":0x95,"–":0x96,"—":0x97,"™":0x99,"Š":0x8a,"š":0x9a,"Ž":0x8e,"ž":0x9e,"Œ":0x8c,"œ":0x9c,"Ÿ":0x9f]
    private static let plainer:[Character:String]=["⁻":"-","⁰":"0","⁴":"4","⁵":"5","⁶":"6","⁷":"7","⁸":"8","⁹":"9","∛":"3√","\u{202f}":" ","\u{2011}":"-","\t":"    "]
    /// font 0: Helvetica, 1: Symbol. A sign that neither has becomes a question mark, and `missing` tells it.
    private static func glyph(_ c:Character)->(font:Int,code:UInt8,width:Int)? {
        if let s=symbols[c] {return (1,s.0,s.1)}
        if let w=western[c] {return (0,w,c=="…" || c=="—" || c=="™" ? 1000:c=="’" || c=="‘" || c=="‚" ? 222:c=="“" || c=="”" || c=="„" ? 333:c=="•" ? 350:611)}
        guard c.unicodeScalars.count==1,let v=c.unicodeScalars.first?.value else {return nil}
        if (32..<127).contains(v) {return (0,UInt8(v),widths[Int(v)-32])}
        if (0xa0...0xff).contains(v) {return (0,UInt8(v),[0xb2,0xb3,0xb9].contains(v) ? 333:v==0xb7 ? 278:v==0xb0 ? 400:v==0xd7 || v==0xf7 || v==0xb1 ? 584:v>=0xe0 ? (0xec...0xef).contains(v) ? 278:v==0xe6 ? 889:556:v>=0xc0 ? (0xcc...0xcf).contains(v) ? 278:v==0xc6 ? 1000:722:556)}
        return nil
    }
    private static func simple(_ s:String)->[Character] {s.flatMap{plainer[$0].map(Array.init) ?? [$0]}}
    public static func measure(_ s:String,_ size:Double)->Double {
        Double(simple(s).reduce(0){$0+(glyph($1)?.width ?? 556)})*size/1000
    }
    static func number(_ v:Double)->String {
        let n=Int((v*100).rounded()),a=abs(n)
        return (n<0 ? "-":"")+String(a/100)+(a%100==0 ? "":"."+(a%100<10 ? "0":"")+String(a%10==0 ? a%100/10:a%100))
    }
    private static func tone(_ rgb:Int)->String {[16,8,0].map{let v=(Double(rgb>>$0&255)/255*1000).rounded()/1000;return v==v.rounded() ? String(Int(v)):String(v)}.joined(separator:" ")}
    private mutating func put(_ s:String) {page+=Array(s.utf8)}
    private mutating func write(_ s:String,_ x:Double,_ y:Double,_ size:Double,_ rgb:Int,bold:Bool) {
        put("BT \(Self.tone(rgb)) rg \(Self.number(x)) \(Self.number(Self.height-y)) Td ")
        var font = -1
        for c in Self.simple(s) {
            let g=Self.glyph(c);if g==nil {missing=true}
            let (kind,code)=(g?.font ?? 0,g?.code ?? 63)
            if kind != font {
                if font>=0 {put(") Tj ")}
                put("/F\(kind==1 ? 3:bold ? 2:1) \(Self.number(size)) Tf (");font=kind
            }
            if [0x28,0x29,0x5c].contains(code) {page.append(0x5c)}
            page.append(code)
        }
        put(font>=0 ? ") Tj ET\n":"ET\n")
    }
    private mutating func room(_ h:Double) {
        if y+h>Self.height-Self.margin && y>Self.margin {pages.append(page);page=[];y=Self.margin}
    }
    public mutating func space(_ h:Double) {y+=h}
    public mutating func rule() {
        put("0.85 G 0.6 w \(Self.number(Self.margin)) \(Self.number(Self.height-y)) m \(Self.number(Self.width-Self.margin)) \(Self.number(Self.height-y)) l S\n");y+=14
    }
    /// A paragraph. Words that are longer than the line are divided.
    public mutating func text(_ s:String,_ size:Double=11,bold:Bool=false,rgb:Int=0x1d1d1f,dot:Int?=nil,trailing:String="") {
        let left=Self.margin+(dot==nil ? 0:16),end=Self.measure(trailing,size),wide=Self.width-Self.margin-left-(end>0 ? end+16:0)
        var first=true
        for paragraph in s.split(separator:"\n",omittingEmptySubsequences:false) {
            var rows=[""]
            for word in paragraph.split(separator:" ",omittingEmptySubsequences:false) {
                let row=rows[rows.count-1],next=row.isEmpty ? String(word):row+" "+word
                if Self.measure(next,size)<=wide {rows[rows.count-1]=next;continue}
                if !row.isEmpty {rows.append("")}
                for c in word {
                    if Self.measure(rows[rows.count-1]+String(c),size)>wide {rows.append("")}
                    rows[rows.count-1].append(c)
                }
            }
            for row in rows {
                room(size*1.4)
                if first,let dot=dot {put("\(Self.tone(dot)) rg \(Self.number(Self.margin)) \(Self.number(Self.height-y-size*0.95)) 9 9 re f\n")}
                write(row,left,y+size,size,rgb,bold:bold)
                if first && end>0 {write(trailing,Self.width-Self.margin-end,y+size,size,rgb,bold:true)}
                first=false;y+=size*1.4
            }
        }
    }
    /// Keeps the next `h` points together on one page.
    public mutating func together(_ h:Double) {room(min(h,Self.height-2*Self.margin))}
    /// A drawing that was made w × h large, as wide as the text.
    public mutating func sketch(_ s:Sketch,_ w:Double,_ h:Double) {
        let k=(Self.width-2*Self.margin)/w,n=Self.number
        room(h*k)
        put("q \(n(Self.margin)) \(n(Self.height-y-h*k)) \(n(w*k)) \(n(h*k)) re W n 1 j 1 J\n")
        func at(_ x:Double,_ v:Double)->String {n(Self.margin+x*k)+" "+n(Self.height-y-v*k)}
        for l in s.lines where l.points.count>1 {
            put("\(Self.tone(l.rgb)) RG \(n(l.width*k)) w "+at(l.points[0].x,l.points[0].y)+" m ")
            var last=l.points[0]
            for (i,p) in l.points.enumerated().dropFirst() {
                // Steps that nobody can see only make the file larger.
                let d=p-last
                if i<l.points.count-1 && (d*d).sum()<0.3 {continue}
                put(at(p.x,p.y)+" l ");last=p
            }
            put("S\n")
        }
        /// Tenths of a point are enough for one of thousands of faces.
        func near(_ p:SIMD3<Float>)->String {
            [Self.margin+Double(p.x)*k,Self.height-y-Double(p.y)*k].map{let v=Int(($0*10).rounded());return (v<0 ? "-":"")+String(abs(v)/10)+(v%10==0 ? " ":".\(abs(v)%10) ")}.joined()
        }
        // From the back to the front. A hair of the same color closes the seams between two faces.
        var color = -1
        if !s.faces.isEmpty {put("0.25 w\n")}
        for f in s.faces.sorted(by:{$0.a.z+$0.b.z+$0.c.z>$1.a.z+$1.b.z+$1.c.z}) {
            if f.rgb != color {color=f.rgb;put("\(Self.tone(color)) rg \(Self.tone(color)) RG ")}
            put(near(f.a)+"m "+near(f.b)+"l "+near(f.c)+"l b\n")
        }
        for l in s.labels {
            let wide=Self.measure(l.text,11*k)
            write(l.text,Self.margin+l.x*k-(l.align==0 ? wide/2:l.align>0 ? wide:0),y+l.y*k+4*k,11*k,l.rgb,bold:false)
        }
        put("Q\n");y+=h*k+12
    }
    public func file(title:String)->[UInt8] {
        let all=pages+[page]
        var out=Array("%PDF-1.4\n%".utf8)+[0xe2,0xe3,0xcf,0xd3,10],places=[Int]()
        func add(_ body:String,_ stream:[UInt8]?=nil) {
            places.append(out.count)
            out+=Array("\(places.count) 0 obj\n\(body)\n".utf8)
            if let s=stream {out+=Array("stream\n".utf8)+s+Array("\nendstream\n".utf8)}
            out+=Array("endobj\n".utf8)
        }
        let name="<FEFF"+title.utf16.map{let h=String($0,radix:16,uppercase:true);return String(repeating:"0",count:4-h.count)+h}.joined()+">"
        add("<< /Type /Catalog /Pages 2 0 R >>")
        add("<< /Type /Pages /Count \(all.count) /Kids [\(all.indices.map{"\(7+2*$0) 0 R"}.joined(separator:" "))] >>")
        add("<< /Title \(name) /Producer (Pacific Calculator) >>")
        for font in ["Helvetica /Encoding /WinAnsiEncoding","Helvetica-Bold /Encoding /WinAnsiEncoding","Symbol"] {add("<< /Type /Font /Subtype /Type1 /BaseFont /\(font) >>")}
        for (i,p) in all.enumerated() {
            add("<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R /F2 5 0 R /F3 6 0 R >> >> /Contents \(8+2*i) 0 R >>")
            add("<< /Length \(p.count) >>",p)
        }
        let start=out.count
        out+=Array("xref\n0 \(places.count+1)\n0000000000 65535 f \n".utf8)
        for p in places {let s=String(p);out+=Array((String(repeating:"0",count:10-s.count)+s+" 00000 n \n").utf8)}
        out+=Array("trailer\n<< /Size \(places.count+1) /Root 1 0 R /Info 3 0 R >>\nstartxref\n\(start)\n%%EOF\n".utf8)
        return out
    }
}
private func zip3(_ a:String,_ b:String,_ c:[Int])->[(Character,UInt8,Int)] {zip(zip(a,b.utf8),c).map{($0.0.0,$0.0.1,$0.1)}}
