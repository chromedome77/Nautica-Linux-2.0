/// A displayed label may have its own OSC 8 destination. Otherwise recognise a visible
/// Markdown link or a complete path. The host validates the destination before opening.
public enum TerminalLink {
    public static func target(_ value:String)->String? {
        guard value.utf8.count<=2048, value.unicodeScalars.allSatisfy({$0.value>=32 && $0.value != 127}) else {return nil}
        for prefix in ["file:///","file://localhost/","/home/","~/","/run/native-data/","vscode://file/","vscode-insiders://file/","https://","http://","mailto:"] where value.hasPrefix(prefix) {
            return value
        }
        return nil
    }

    public static func visible(_ line:[Character],at index:Int)->String? {
        guard line.indices.contains(index) else {return nil}
        func endOfLink(_ start:Int)->Int {
            var nesting=0
            for i in start..<line.count {
                if line[i]=="(" {nesting+=1}
                if line[i]==")" {if nesting==0 {return i};nesting-=1}
            }
            return line.count
        }
        // Codex prints paths relative to its working directory. Only infer a home
        // anchor for the user folders the host already knows how to validate.
        func displayed(_ value:String)->String? {
            if let link=target(value) {return link}
            let roots=["Pictures/","Documents/","Downloads/","Desktop/","Projects/",".local/share/pacific-native/"]
            guard roots.contains(where:{value.hasPrefix($0)}),!value.split(separator:"/").contains("..") else {return nil}
            return target("~/"+value)
        }
        if let start=line[...index].lastIndex(of:"["),let end=line[start...].firstIndex(of:"]"),
           end+2<line.count, line[end+1]=="(",case let close=endOfLink(end+2),close<line.count,index<=close,
           end+2<close {
            let value=line[(end+2)..<close]
            if value.first=="<",value.last==">" {return target(String(value.dropFirst().dropLast()))}
            if let link=displayed(String(value)) {return link}
        }
        // Preserve paired parentheses in URLs, including the ones inside Markdown.
        if !line[index].isWhitespace {
            let token=line[..<index].lastIndex(where:{$0.isWhitespace}).map{$0+1} ?? 0
            for i in token...index where line[i]=="h" && (i==token || "<>\"'\u{201c}\u{2018}\u{0060}[(=".contains(line[i-1])) {
                if !line[i...].starts(with:"https://") && !line[i...].starts(with:"http://") {continue}
                let bound=line[i...].firstIndex(where:{$0.isWhitespace || "<>\"'\u{201d}\u{2019}\u{0060}]".contains($0)}) ?? line.count
                var to=min(bound,endOfLink(i))
                while to>i && ".,;:!?".contains(line[to-1]) {to-=1}
                if index<to {return target(String(line[i..<to]))}
            }
        }
        // A rendered transcript may show "label (Pictures/Trip One/1.png)".
        if let open=line[...index].lastIndex(of:"("),open+1<line.count {
            let close=endOfLink(open+1)
            if index>open && index<close && close<line.count,
               let link=displayed(String(line[(open+1)..<close])) {return link}
        }
        func separator(_ c:Character)->Bool {c.isWhitespace || "<>\"'`[]()".contains(c)}
        guard !separator(line[index]) else {return nil}
        let from=line[..<index].lastIndex(where:separator).map{$0+1} ?? 0
        var to=line[index...].firstIndex(where:separator) ?? line.count
        while to>from && ".,;:!?".contains(line[to-1]) {to-=1}
        return index<to ? displayed(String(line[from..<to])):nil
    }
}
