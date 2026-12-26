import Glibc

public enum LetterSet:String,CaseIterable,Sendable {
    case deep="Dark Pastels",pastel="Light Pastels",ink="Ink",paper="Paper",color="Color",graphite="Graphite"
    public func asset(_ role:IconRole)->String? {
        guard self == .deep || self == .pastel,IconRole.apps.contains(role) else {return nil}
        return "letters-"+(self == .deep ? "dark-":"light-")+role.rawValue
    }
    public func mark(_ role:IconRole)->(text:String,fg:Int,bg:Int?) {
        let colors=(0x535e75,0xc9d5e7,0x324057)
        let text=String(role.title.prefix(1)).uppercased()
        let vivid:[IconRole:Int]=[.finder:0x0665cc,.launcher:0x7041cb,.textedit:0x007968,.pictures:0xc32851,.weather:0x096288,.math:0xaa4c04,.terminal:0x272d3a,.settings:0x50596a,.iconpreview:0x5235a6]
        let letter=role == .textedit ? "Te":text
        switch self {
        case .ink:return (letter,0x212731,nil)
        case .paper:return (letter,vivid[role] ?? colors.0,0xf8f8f8)
        case .color:return (letter,0xffffff,vivid[role] ?? colors.0)
        case .graphite:return (letter,0xf3f4f6,0x292e34)
        case .pastel:return (text,colors.2,colors.1)
        case .deep:return (text,0xffffff,colors.0)
        }
    }
}

public enum ArtworkKind:String {
    case dock="dock",icon="icon"
    public var width:Int {self == .dock ? 768:192}
    public var height:Int {self == .dock ? 128:192}
    public func accepts(_ id:String)->Bool {
        id.hasPrefix(rawValue+"-") && id.utf8.count==rawValue.count+17 && id.suffix(16).utf8.allSatisfy{(48...57).contains($0) || (97...102).contains($0)}
    }
}
extension NativeVolume {
    /// Store only normalized RGBA pixels. Look names, preference strings and source paths never select files.
    public func storeArtwork(_ kind:ArtworkKind,_ bytes:[UInt8])->String? {
        guard bytes.count==kind.width*kind.height*4 else {return nil}
        let id=kind.rawValue+"-"+String(UInt64.random(in:(1<<60)...UInt64.max),radix:16)
        return write(bytes,"",".art-"+id,nil) ? id:nil
    }
    public func artwork(_ kind:ArtworkKind,_ id:String)->[UInt8]? {
        guard kind.accepts(id) else {return nil}
        let fd=openat(root,".art-"+id,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        let count=kind.width*kind.height*4
        var meta=stat()
        guard fstat(fd,&meta)==0,meta.st_mode & S_IFMT==S_IFREG,meta.st_nlink==1,meta.st_size==count else {return nil}
        var pixels=[UInt8](repeating:0,count:count)
        return pixels.withUnsafeMutableBytes{Glibc.read(fd,$0.baseAddress!,count)}==count ? pixels:nil
    }
}
