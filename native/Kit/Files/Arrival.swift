/// What another program drags over Native, as windowserver/file-drag.c tells it: "over 3" or "drop 3", then one type a line.
public struct Arrival:Equatable {
    public let number:Int,dropped:Bool,types:[String]
    public init?(_ note:String) {
        let lines=note.split(separator:"\n",omittingEmptySubsequences:false).map(String.init),head=(lines.first ?? "").split(separator:" ")
        guard head.count==2,["over","drop"].contains(head[0]),let n=Int(head[1]) else {return nil}
        number=n;dropped=head[0]=="drop";types=Array(lines.dropFirst())
    }
    private static let named="application/octet-stream;name="
    /// A picture with its data. Chromium names the file, Firefox offers the kinds that it can make.
    public var picture:Bool {
        types.contains{type in (type.hasPrefix("image/") && !type.hasPrefix("image/svg")) || (type.hasPrefix(Self.named) && Self.kinds.contains{type.lowercased().contains("."+$0.0)})}
    }
    public var file:Bool {picture || types.contains{$0.hasPrefix(Self.named)}}
    public var text:Bool {types.contains("text/plain;charset=utf-8") || types.contains("UTF8_STRING")}
    /// Files from a file manager, or an address.
    public var addresses:Bool {types.contains("text/uri-list")}
    /// At hover time a URI list might still be just a web link.
    public var offersFile:Bool {file || addresses}
    public enum FileDrop:Equatable {
        case copy([String])
        case save(name:String,bytes:[UInt8])
    }
    /// After release, pass only the relative paths resolved by the file broker. Never open a URI as a path.
    public func fileDrop(resolved:[String],name:String,data:[UInt8]?)->FileDrop? {
        guard dropped else {return nil}
        if addresses && !resolved.isEmpty {
            guard resolved.count<=500,Set(resolved).count==resolved.count,resolved.allSatisfy({path in
                let parts=path.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
                return parts.count>1 && parts.allSatisfy(NativeVolume.valid) &&
                    (OtherPlace.has(path) ? OtherPlace.accountPath(OtherPlace.inner(path)):NativeVolume.roots.contains(parts[0]) && parts[0] != "Trash")
            }) else {return nil}
            return .copy(resolved)
        }
        guard file,let data,!data.isEmpty,data.count<=64<<20,let safe=Self.fileName(name,data) else {return nil}
        return .save(name:safe,bytes:data)
    }
    private static let kinds:[(String,[UInt8])]=[("png",[0x89,0x50,0x4e,0x47]),("jpg",[0xff,0xd8,0xff]),("jpeg",[0xff,0xd8,0xff]),("gif",Array("GIF8".utf8)),
                                                 ("webp",Array("RIFF".utf8)),("avif",[])]
    /// The name for a new file. It comes from a web page: a path, a dot in front or an ending that hides the kind don't get through.
    public static func fileName(_ raw:String,_ bytes:[UInt8])->String? {
        var name=raw
        if name.count>=2,name.hasPrefix("\""),name.hasSuffix("\"") {name=String(name.dropFirst().dropLast())}
        name=name.split(whereSeparator:{$0=="/" || $0=="\\"}).last.map(String.init) ?? ""
        name=String(String.UnicodeScalarView(name.unicodeScalars.filter{$0.value>=32 && $0.value != 127 && $0.properties.generalCategory != .format}))
        while let c=name.first,c=="." || c==" " {name.removeFirst()}
        let real=kinds.first{!$0.1.isEmpty && bytes.starts(with:$0.1)}?.0
        var base=name,ext=""
        if let dot=name.lastIndex(of:"."),name.distance(from:dot,to:name.endIndex)<=9 {base=String(name[..<dot]);ext=String(name[name.index(after:dot)...])}
        if ["svg","svgz"].contains(ext.lowercased()) && real==nil {return nil}
        if let real=real,!kinds.contains(where:{$0.0==ext.lowercased() && $0.1==kinds.first{$0.0==real}!.1}) {
            if !kinds.contains(where:{$0.0==ext.lowercased()}) {base=name}
            ext=real
        }
        while base.utf8.count>180 {base.removeLast()}
        while let c=base.last,c==" " || c=="." {base.removeLast()}
        if base.isEmpty {guard real != nil else {return nil};base="Picture"}
        let whole=ext.isEmpty ? base:base+"."+ext
        return NativeVolume.valid(whole) ? whole:nil
    }
    /// The first web address of a list, and the place it names.
    public static func address(_ uris:String)->(url:String,host:String)? {
        for line in uris.split(whereSeparator:\.isNewline).map(String.init) {
            guard line.hasPrefix("https://") || line.hasPrefix("http://"),let slashes=line.firstRange(of:"//") else {continue}
            return (line,String(line[slashes.upperBound...].prefix{!"/?#".contains($0)}.split(separator:"@").last ?? ""))
        }
        return nil
    }
}
