public struct GitReviewLine {
    public enum Kind {case title,body,meta,section,stat,file,hunk,code,added,removed}
    public let kind:Kind,text:String
    public var size:Int {kind == .title ? 16:kind == .body ? 13:12}
    public var face:Typeface {
        switch kind {
        case .title,.section:return .semibold
        case .body,.meta:return .regular
        case .file:return .monoBold
        default:return .mono
        }
    }
    public static func layout(_ raw:String,history:Bool,width:Int,measure:(String,Int,Typeface)->Int)->[Self] {
        var lines=[Self]()
        func add(_ kind:Kind,_ value:String) {
            let style=Self(kind:kind,text:value)
            var line="",used=0
            func flush() {lines.append(Self(kind:kind,text:line));line="";used=0}
            for c in value {
                let part=c=="\t" ? "    ":String(c)
                let n=measure(part,style.size,style.face)
                if used+n>width && !line.isEmpty {
                    if (kind == .body || kind == .title || kind == .meta),let split=line.lastIndex(of:" ") {
                        let rest=String(line[line.index(after:split)...])
                        line=String(line[..<split]);flush()
                        line=rest;used=measure(rest,style.size,style.face)
                    } else {flush()}
                }
                line+=part;used+=n
            }
            flush()
        }
        var header=history,subject=false,patch = !history,hunk=false
        let prose = !history && !raw.hasPrefix("diff --") && !raw.hasPrefix("@@")
        var details=[String]()
        for row in raw.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}) {
            let s=String(row)
            if prose {add(.body,s);continue}
            if header {
                if s.isEmpty {header=false} else {details.append(s)}
                continue
            }
            if !patch && s.hasPrefix("    ") {
                add(subject ? .body:.title,String(s.dropFirst(4)))
                if !subject {
                    for detail in details {add(.meta,detail)}
                    details=[];subject=true
                }
                continue
            }
            if !details.isEmpty {for detail in details {add(.meta,detail)};details=[]}
            if !patch && s=="---" {add(.section,"Files changed")}
            else if s.hasPrefix("diff --") {patch=true;hunk=false;add(.file,s)}
            else if !patch {add(s.hasPrefix(" ") ? .stat:.body,s)}
            else if s.hasPrefix("@@") {hunk=true;add(.hunk,s)}
            else if hunk && s.hasPrefix("+") {add(.added,s)}
            else if hunk && s.hasPrefix("-") {add(.removed,s)}
            else {add(.code,s)}
        }
        for detail in details {add(.meta,detail)}
        return lines
    }
}
