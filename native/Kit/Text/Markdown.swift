/// A presentation of the source, never a serialization format. Links and images are inert.
public enum Markdown {
    public static let extensions:Set<String>=["md","markdown"]
    public static func matches(_ name:String)->Bool {
        guard let dot=name.lastIndex(of:".") else {return false}
        return extensions.contains(name[name.index(after:dot)...].lowercased())
    }
    public enum Block:Equatable {
        case heading(Int,String),paragraph(String),quote(String),item(String,Int,String),code(String),rule
        case table([[String]])
    }
    public struct Run:Equatable {
        public let text:String
        public let bold:Bool,italic:Bool,code:Bool,link:Bool
    }
    static func trim(_ value:Substring)->Substring {
        var s=value
        while s.first?.isWhitespace==true {s.removeFirst()}
        while s.last?.isWhitespace==true {s.removeLast()}
        return s
    }
    private static func cells(_ line:Substring)->[String]? {
        guard line.contains("|") else {return nil}
        var s=trim(line)
        if s.first=="|" {s.removeFirst()}
        var escaped=false,code=false,start=s.startIndex,result=[String]()
        for i in s.indices {
            if escaped {escaped=false;continue}
            if s[i]=="\\" {escaped=true;continue}
            if s[i]=="`" {code.toggle()}
            if !code && s[i]=="|" {
                result.append(String(trim(s[start..<i])))
                start=s.index(after:i)
            }
        }
        if start<s.endIndex {result.append(String(trim(s[start...])))}
        return result.isEmpty ? nil:result
    }
    public static func parse(_ text:String)->[Block] {
        let lines=text.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline})
        var blocks=[Block](),paragraph="",i=0
        func flush() {if !paragraph.isEmpty {blocks.append(.paragraph(paragraph));paragraph=""}}
        while i<lines.count {
            let line=lines[i],s=trim(line)
            i+=1
            guard let first=s.first else {flush();continue}
            if first=="`" || first=="~" {
                let fence=s.prefix(while:{$0==first})
                if fence.count>=3 {
                    flush()
                    let start=i
                    while i<lines.count {
                        let end=trim(lines[i])
                        if end.hasPrefix(fence) && end.allSatisfy({$0==first}) {break}
                        i+=1
                    }
                    blocks.append(.code(lines[start..<i].joined(separator:"\n")))
                    i+=1;continue
                }
            }
            if i<lines.count,let head=cells(s),let div=cells(lines[i]),div.count==head.count,
               div.allSatisfy({cell in
                   var d=cell[...]
                   if d.first==":" {d.removeFirst()}
                   if d.last==":" {d.removeLast()}
                   return !d.isEmpty && d.allSatisfy{$0=="-"}
               }) {
                flush();i+=1
                var rows=[head]
                while i<lines.count,let row=cells(lines[i]) {rows.append(row);i+=1}
                blocks.append(.table(rows));continue
            }
            if first=="#" {
                let n=s.prefix(while:{$0=="#"}).count
                if n<=6,s.dropFirst(n).first?.isWhitespace==true {
                    flush()
                    var title=trim(s.dropFirst(n))
                    if let last=title.lastIndex(where:{$0 != "#"}),title[last].isWhitespace {title=trim(title[..<last])}
                    blocks.append(.heading(n,String(title)));continue
                }
            }
            if !paragraph.isEmpty,(first=="-" || first=="="),s.allSatisfy({$0==first}) {
                blocks.append(.heading(first=="=" ? 1:2,paragraph));paragraph="";continue
            }
            if "-*_".contains(first),s.count>=3,s.allSatisfy({$0==first}) {flush();blocks.append(.rule);continue}
            if first==">" {flush();blocks.append(.quote(String(trim(s.dropFirst()))));continue}
            let numbers=s.prefix(10).prefix(while:{$0.isNumber})
            let marker=s.dropFirst(numbers.count).first
            if numbers.isEmpty ? "-*+".contains(first):(marker=="." || marker==")") {
                let rest=s.dropFirst(numbers.count+1)
                if rest.first?.isWhitespace==true {
                    flush()
                    var content=trim(rest),bullet=numbers.isEmpty ? "•":String(numbers)+"."
                    if ["[ ] ","[x] ","[X] "].contains(String(content.prefix(4))) {
                        bullet=content.hasPrefix("[ ]") ? "☐":"☑";content=content.dropFirst(4)
                    }
                    let indent=line.prefix(while:{$0.isWhitespace}).count
                    blocks.append(.item(bullet,indent,String(content)));continue
                }
            }
            if !paragraph.isEmpty {paragraph+=" "}
            paragraph+=s
            if line.hasSuffix("  ") {flush()}
        }
        flush()
        return blocks
    }

    public static func inline(_ text:String)->[Run] {
        var runs=[Run]()
        let c=Array(text),mayLink=text.contains("](")
        func scan(_ range:Range<Int>,bold:Bool=false,italic:Bool=false,link:Bool=false,depth:Int=0) {
            var i=range.lowerBound,start=i
            func emit(_ end:Int,code:Bool=false) {
                if end>start {runs.append(Run(text:String(c[start..<end]),bold:bold,italic:italic,code:code,link:link))}
            }
            // Bound speculative matching on incomplete markup in a large draft.
            while i<range.upperBound && depth<5 {
                let ch=c[i],limit=min(i+2048,range.upperBound)
                guard i+1<limit else {break}
                if ch=="\\",c[i+1].isPunctuation || c[i+1].isSymbol {
                    emit(i);start=i+1;i+=2;continue
                }
                if mayLink,ch=="[" || (ch=="!" && c[i+1]=="[") {
                    let a=i+(ch=="!" ? 2:1)
                    if let b=c[a..<limit].firstIndex(of:"]"),b+1<limit,c[b+1]=="(",
                       let end=c[(b+2)..<limit].firstIndex(of:")") {
                        emit(i)
                        scan(a..<b,bold:bold,italic:italic,link:true,depth:depth+1)
                        i=end+1;start=i;continue
                    }
                    i+=1;continue
                }
                guard ch=="*" || ch=="_" || ch=="`" else {i+=1;continue}
                if ch=="_",i>range.lowerBound,c[i-1].isLetter || c[i-1].isNumber {i+=1;continue}
                let n=c[i..<limit].prefix(3).prefix(while:{$0==ch}).count
                let a=i+n
                guard a<limit,ch=="`" || !c[a].isWhitespace else {i=a;continue}
                var j=a
                while j+n<=limit {
                    if c[j]==ch,c[j..<(j+n)].allSatisfy({$0==ch}),ch=="`" || !c[j-1].isWhitespace {
                        if j+n==limit || c[j+n] != ch {break}
                    }
                    j+=1
                }
                guard j>a,j+n<=limit else {i=a;continue}
                emit(i)
                if ch=="`" {start=a;emit(j,code:true)}
                else {scan(a..<j,bold:bold || n>=2,italic:italic || n != 2,link:link,depth:depth+1)}
                i=j+n;start=i
            }
            emit(range.upperBound)
        }
        scan(c.indices)
        return runs
    }
}
