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
        if let start=line[...index].lastIndex(of:"["),let end=line[start...].firstIndex(of:"]"),
           end+2<line.count, line[end+1]=="(",let close=line[(end+2)...].firstIndex(of:")"), index<=close,
           let link=target(String(line[(end+2)..<close])) {return link}
        func separator(_ c:Character)->Bool {c.isWhitespace || "<>\"'`[]()".contains(c)}
        guard !separator(line[index]) else {return nil}
        let from=line[..<index].lastIndex(where:separator).map{$0+1} ?? 0
        var to=line[index...].firstIndex(where:separator) ?? line.count
        while to>from && ".,;:!?".contains(line[to-1]) {to-=1}
        return index<to ? target(String(line[from..<to])):nil
    }
}
