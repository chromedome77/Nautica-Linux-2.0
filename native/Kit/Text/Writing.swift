/// Inert HTML fragments. Rendering never follows links, loads resources or runs code.
/// Unsupported markup remains editable in source mode, without a lossy conversion.
public enum RichText {
    private static let tags:[(String,UInt8)]=[("strong",1),("em",2),("u",4),("s",8)]
    public static func encode(_ buffer:TextBuffer)->String {
        var result="",active:UInt8=0
        func switchTo(_ mark:UInt8) {
            if active==mark {return}
            for (tag,mask) in tags.reversed() where active & mask != 0 {result+="</"+tag+">"}
            for (tag,mask) in tags where mark & mask != 0 {result+="<"+tag+">"}
            active=mark
        }
        for (i,c) in buffer.chars.enumerated() {
            switchTo(buffer.styles[i])
            switch c {
            case "&":result+="&amp;"
            case "<":result+="&lt;"
            case ">":result+="&gt;"
            case "\n":result+="<br>"
            default:result.append(c)
            }
        }
        switchTo(0)
        return result
    }
    public static func decode(_ source:String)->TextBuffer? {
        var rest=source[...],text="",marks=[UInt8](),stack=[(String,UInt8)]()
        var active:UInt8=0
        func emit(_ c:Character){text.append(c);marks.append(active)}
        let names:[String:UInt8]=["strong":1,"b":1,"i":2,"em":2,"u":4,"s":8,"strike":8,"del":8,"p":0,"div":0,"html":0,"body":0,"pre":0]
        let entities:[String:Character]=["&amp;":"&","&lt;":"<","&gt;":">","&quot;":"\"","&apos;":"'","&nbsp;":"\u{a0}"]
        while let first=rest.first {
            if first=="<" {
                guard let stop=rest.prefix(32).firstIndex(of:">") else {return nil}
                let tag=rest[..<stop].dropFirst().lowercased()
                rest=rest[rest.index(after:stop)...]
                if tag=="br" || tag=="br/" || tag=="br /" {emit("\n");continue}
                if tag.hasPrefix("/") {
                    guard let (open,old)=stack.popLast(),open==tag.dropFirst() else {return nil}
                    active=old
                    if (open=="p" || open=="div") && !rest.isEmpty && rest.first != "\n" {emit("\n")}
                } else {
                    guard let mask=names[tag],stack.count<32 else {return nil}
                    stack.append((tag,active));active|=mask
                }
            } else if first=="&",let code=entities.first(where:{rest.hasPrefix($0.key)}) {
                emit(code.value);rest=rest.dropFirst(code.key.count)
            } else {emit(first);rest=rest.dropFirst()}
        }
        guard stack.isEmpty,text.count==marks.count else {return nil}
        return TextBuffer(text,styles:marks)
    }
}

/// The marks of a text on their way through the clipboard: “LENGTH:MASK LENGTH:MASK …”. Lengths are code points, because
/// the service at the other end doesn't count characters as Swift does. See clipboard_styles.py.
public enum TextMarks {
    public static func runs(_ text:String,_ styles:[UInt8])->String {
        guard styles.contains(where:{$0 != 0}),styles.count==text.count else {return ""}
        var parts=[(Int,UInt8)]()
        for (c,mark) in zip(text,styles) {
            let n=c.unicodeScalars.count
            if parts.last?.1==mark {parts[parts.count-1].0+=n} else {parts.append((n,mark))}
        }
        return parts.map{"\($0.0):\($0.1)"}.joined(separator:" ")
    }
    public static func styles(_ text:String,_ runs:String)->[UInt8] {
        var ends=[(end:Int,mark:UInt8)](),end=0
        for part in runs.split(separator:" ") {
            let pair=part.split(separator:":")
            guard pair.count==2,let n=Int(pair[0]),n>0,n<=1<<24,let mark=UInt8(pair[1]),mark<16 else {return []}
            end+=n;ends.append((end,mark))
        }
        guard !ends.isEmpty,end==text.unicodeScalars.count else {return []}
        var at=0,run=0,result=[UInt8]()
        for c in text {
            while at>=ends[run].end {run+=1}
            result.append(ends[run].mark)
            at+=c.unicodeScalars.count
        }
        return result
    }
}

public enum SyntaxToken:UInt8 {
    case plain,keyword,string,number,comment,tag
    public func ink(dark:Bool,normal:Int)->Int {
        switch self {
        case .plain:return normal
        case .keyword:return dark ? 0xf4a4d6:0x913272
        case .string:return dark ? 0xffb897:0xa32d24
        case .number:return dark ? 0xacc9ff:0x284aac
        case .comment:return dark ? 0x89c6a2:0x32734e
        case .tag:return dark ? 0x81d3ee:0x00637b
        }
    }
    private static let words:Set<String>=["import","func","let","var","if","else","enum","struct","class","private","public","static","switch","case","default","return","in","for","while","break","continue","guard","as","try","throw","throws","do","catch","true","false","nil","self","async","await","def","from","elif","with","pass","except","lambda","None","True","False","const","new","function","export","null","typeof","this","raise","is","not","and","or","assert","finally","del","nonlocal","global","yield","inout","extension","protocol","mutating","override","include","int","void","bool","float","double","char","long","auto","package","interface","type","fn","impl","use","pub","mut","match","where","defer","go","select","map","range","chan","fallthrough","operator","init","internal","fileprivate","open","final","weak","lazy","some","get","set"]
    public static func scan(_ chars:[Character],html:Bool=false,language:String?=nil)->[SyntaxToken] {
        var tokens=Array(repeating:SyntaxToken.plain,count:chars.count),i=0,tag=false
        let hash=language==nil || language=="Python" || language=="Shell" || language=="Code"
        let slash=language != "Python" && language != "Shell" && language != "JSON" && language != "CSS"
        func match(_ s:String)->Bool {chars[i...].starts(with:s)}
        while i<chars.count {
            let start=i,c=chars[i]
            var kind:SyntaxToken = .plain
            if html && match("<!--") {
                i+=4
                while i<chars.count && !match("-->") {i+=1}
                i=min(chars.count,i+3);kind = .comment
            } else if html && c=="<" {tag=true;i+=1;kind = .tag}
            else if html && c==">" {tag=false;i+=1;kind = .tag}
            else if html && !tag {i+=1}
            else if !html && ((slash && match("//")) || (hash && c=="#")) {
                while i<chars.count && !chars[i].isNewline {i+=1}
                kind = .comment
            } else if !html && (slash || language=="CSS") && match("/*") {
                i+=2
                while i<chars.count && !match("*/") {i+=1}
                i=min(chars.count,i+2);kind = .comment
            } else if c=="\"" || c=="'" {
                i+=1
                while i<chars.count && !chars[i].isNewline {
                    let current=chars[i];i+=1
                    if current==c {break}
                    if current=="\\" && i<chars.count {i+=1}
                }
                kind = .string
            } else if c.isNumber {
                i+=1
                while i<chars.count && (chars[i].isNumber || chars[i]==".") {i+=1}
                kind = .number
            } else if c.isLetter || c=="_" {
                i+=1
                while i<chars.count && (chars[i].isLetter || chars[i].isNumber || chars[i]=="_") {i+=1}
                if tag {kind = .tag} else if words.contains(String(chars[start..<i])) {kind = .keyword}
            } else {i+=1}
            if kind != .plain {for j in start..<i {tokens[j]=kind}}
        }
        return tokens
    }
}

extension TextBuffer {
    public enum LineFormat {case indent,outdent,bullets,numbers,plain}

    /// Rebuild just the affected lines so one Undo restores their inline marks too.
    @discardableResult public func formatLines(_ action:LineFormat)->Bool {
        let old=selection
        var start=old.lowerBound,end=old.upperBound
        while start>0 && !chars[start-1].isNewline {start-=1}
        if old.isEmpty || !chars[end-1].isNewline {
            while end<chars.count && !chars[end].isNewline {end+=1}
        } else {end-=1}
        var content=[Character](),marks=[UInt8](),line=start,number=1,delta=0
        while line<=end {
            var stop=line
            while stop<end && !chars[stop].isNewline {stop+=1}
            var at=line,prefix=""
            switch action {
            case .indent:prefix="    "
            case .outdent:
                if at<stop && chars[at]=="\t" {at+=1}
                else {while at<min(stop,line+4) && chars[at]==" " {at+=1}}
            default:
                while at<stop && (chars[at]==" " || chars[at]=="\t") {at+=1}
                content+=chars[line..<at];marks+=styles[line..<at]
                if chars[at..<stop].starts(with:"• ") {at+=2}
                else {
                    var i=at
                    while i<stop && chars[i].isNumber {i+=1}
                    if i>at && chars[i..<stop].starts(with:". ") {at=i+2}
                }
                if action == .numbers {prefix="\(number). "}
                if action == .bullets {prefix="• "}
            }
            content+=prefix;marks+=Array(repeating:0,count:prefix.count)
            if line==start {delta=content.count-(at-start)}
            let next=stop<end ? stop+1:stop
            content+=chars[at..<next];marks+=styles[at..<next]
            line=stop+1;number+=1
        }
        if chars[start..<end].elementsEqual(content) {return true}
        select(start..<end)
        guard insert(String(content),styles:marks) else {select(old);return false}
        if old.isEmpty {move(max(start,old.lowerBound+delta))}
        else {select(start..<start+content.count)}
        return true
    }

    @discardableResult public func wrapHTML(_ tag:String)->Bool {
        guard ["strong","em","u","s","p","pre","div"].contains(tag) else {return false}
        let open="<"+tag+">",close="</"+tag+">",old=selection,body=selected
        let left=old.lowerBound-open.count,right=old.upperBound+close.count
        let remove=left>=0 && right<=chars.count && chars[left..<old.lowerBound].elementsEqual(open)
            && chars[old.upperBound..<right].elementsEqual(close)
        if remove {select(left..<right)}
        let start=remove ? left:old.lowerBound+open.count
        guard insert(remove ? body:open+body+close) else {select(old);return false}
        select(start..<start+old.count)
        return true
    }
}
