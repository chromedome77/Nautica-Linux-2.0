import Glibc

public enum LetterSet:String,CaseIterable,Sendable {
    case deep="Dark Pastels",pastel="Light Pastels",ink="Ink",paper="Paper",color="Color",graphite="Graphite"
    public func asset(_ role:IconRole)->String? {
        guard self == .deep || self == .pastel,IconRole.apps.contains(role),role != .screenshot,role != .recorder else {return nil}
        return "letters-"+(self == .deep ? "dark-":"light-")+role.rawValue
    }
    public var download:String {"downloads-"+rawValue.lowercased().split(separator:" ").joined(separator:"-")}
    public static let downloads=Dictionary(uniqueKeysWithValues:allCases.map{($0.download,$0)})

    // Each row pairs the two pastel collections with a saturated swatch for Paper and Color.
    private static let palette:[(dark:Int,light:Int,ink:Int,vivid:Int)]=[
        (0x456697,0xbad8fc,0x203f6d,0x0665cc),(0x79588f,0xe3c8f6,0x503365,0x7041cb),
        (0x337367,0xa8e7d1,0x174b42,0x007968),(0x9a516a,0xf9bdd0,0x661e3a,0xc32851),
        (0x356e86,0xa6e1f4,0x10465f,0x096288),(0x985739,0xffc9a3,0x692f17,0xaa4c04),
        (0x52528f,0xc2c4ff,0x31306a,0x272d3a),(0x535f74,0xc9d5e6,0x2a384f,0x50596a),
        (0x874579,0xf0bde8,0x5f2154,0x5235a6),(0x82612b,0xfadb91,0x573a0c,0x945702),
        (0x546e4a,0xc4e3b1,0x31491f,0x386627),(0xa24f51,0xffbeba,0x6b2427,0xb13846)]
    private static let swatches:[IconRole:Int]=[
        .finder:0,.launcher:1,.textedit:2,.pictures:3,.weather:4,.math:5,.terminal:6,.settings:7,.iconpreview:8,
        .downloads:0,.widgets:9,.about:5,.details:8,.stickies:9,.imagecapture:0,.preview:9,.player:10,
        .activity:2,.care:10,.assistant:1,.browser:6,.steam:2,.blender:5,.mpv:7,.citrix:4,.photosApp:4,
        .imagecaptureApp:10,.playerApp:6,.calculatorApp:11,.disksApp:7,.keychainApp:9,.consoleApp:8,.recorder:11,.screenshot:4]

    public func mark(_ role:IconRole,symbol:String?=nil)->LetterMark {
        let text=symbol ?? (role == .textedit && self != .deep && self != .pastel ? "Te":role == .textedit ? "T":String(role.title.prefix(1)).uppercased())
        return mark(text,Self.swatches[role] ?? 7,download:role == .downloads)
    }
    public func processMark(_ process:String,name:String)->LetterMark {
        let key=process.contains(where:{$0.isLetter || $0.isNumber}) ? process:name
        let initial=key.first(where:{$0.isLetter}) ?? key.first(where:{$0.isNumber}) ?? "?"
        let index=key.lowercased().utf8.reduce(0){($0*31+Int($1))%Self.palette.count}
        return mark(String(initial.uppercased().prefix(1)),index)
    }
    private func mark(_ text:String,_ index:Int,download:Bool=false)->LetterMark {
        let c=Self.palette[index]
        let pair:(Int,Int?)
        switch self {
        case .ink:pair=(0x212731,nil)
        case .paper:pair=(c.vivid,0xf8f8f8)
        case .color:pair=(0xffffff,c.vivid)
        case .graphite:pair=(0xf3f4f6,0x292e34)
        case .pastel:pair=(c.ink,c.light)
        case .deep:pair=(0xfffcf9,c.dark)
        }
        return LetterMark(text:text,fg:pair.0,bg:pair.1,download:download)
    }
}

public struct LetterMark:Equatable,Sendable {
    public let text:String,fg:Int,bg:Int?,download:Bool
    public func colors(_ style:IconStyle,dark:Bool,accent:Int,surface:Int?=nil)->(fg:Int,bg:Int?) {
        let chosen=IconStyle.rgb(style.background,accent:accent),color=IconStyle.rgb(style.tint,accent:accent)
        func legible(_ a:Int,_ b:Int)->Bool {
            let x=MenuColors.luminance(a),y=MenuColors.luminance(b)
            return (max(x,y)+0.05)/(min(x,y)+0.05)>=4.5
        }
        // A tint that can't be read on the tile colors the tile, so that the choice always shows.
        let own=bg==nil && dark ? 0xf1f2f4:fg
        let plate=chosen ?? (color != nil && bg != nil && !legible(color!,bg!) ? color:bg)
        let back=plate ?? surface ?? (dark ? 0x242428:0xf4f4f6)
        let foreground=color ?? own
        return (legible(foreground,back) ? foreground:(MenuColors.luminance(back)>0.179 ? 0:0xffffff),plate)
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
        if kind == .icon,let pixels=libraryPixels(.logos,id+".rgba",kind.width*kind.height*4) {return pixels}
        return Self.pixels(root,".art-"+id,kind.width*kind.height*4)
    }
    static func pixels(_ dir:Int32,_ name:String,_ count:Int,privateFile:Bool=false,prefix:Int?=nil)->[UInt8]? {
        let fd=openat(dir,name,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        var meta=stat()
        guard fstat(fd,&meta)==0,meta.st_mode & S_IFMT==S_IFREG,meta.st_nlink==1,meta.st_size==count else {return nil}
        if privateFile && (meta.st_uid != geteuid() || meta.st_mode & 0o177 != 0) {return nil}
        let count=prefix ?? count
        var pixels=[UInt8](repeating:0,count:count)
        return pixels.withUnsafeMutableBytes{Glibc.read(fd,$0.baseAddress!,count)}==count ? pixels:nil
    }
}

extension NativeVolume {
    // One private slot per signed-in account. No history, external file name or preference to share in a theme.
    static let profileName=".art-profile"
    public static let profileSide=128
    private static var profileBytes:Int {profileSide*profileSide*4}
    public func profilePicture()->[UInt8]? {
        Self.pixels(root,Self.profileName,Self.profileBytes,privateFile:true)
    }
    public static func profilePreview(at path:String)->[UInt8]? {
        pixels(AT_FDCWD,path,profileBytes)
    }
    public func setProfilePicture(_ pixels:[UInt8]?)->Bool {
        guard let pixels else {
            guard unlinkat(root,Self.profileName,0)==0 else {return errno==ENOENT}
            _=fsync(root)
            return true
        }
        return pixels.count==Self.profileBytes && write(pixels,"",Self.profileName,nil)
    }
}

extension NativeVolume {
    private enum Shelf:String {case logos="Logos",lock="Lock Screen"}
    // Private support files never become Finder roots. Resolve each directory beneath the Native volume.
    private func shelf(_ kind:Shelf,create:Bool=false)->Int32 {
        var fd=dup(root)
        guard fd>=0 else {return -1}
        for name in ["Library","Application Support","org.pacific.desktop",kind.rawValue] {
            if create && mkdirat(fd,name,0o700) != 0 && errno != EEXIST {close(fd);return -1}
            let child=openat(fd,name,Self.flags)
            close(fd)
            guard child>=0 else {return -1}
            var st=stat()
            guard fstat(child,&st)==0,st.st_uid==geteuid(),st.st_mode & 0o022==0 else {close(child);return -1}
            fd=child
        }
        return fd
    }
    private func libraryPixels(_ kind:Shelf,_ name:String,_ count:Int,prefix:Int?=nil)->[UInt8]? {
        let fd=shelf(kind)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        return Self.pixels(fd,name,count,privateFile:true,prefix:prefix)
    }
    public func storeLogo(_ bytes:[UInt8])->String? {
        guard bytes.count==ArtworkKind.icon.width*ArtworkKind.icon.height*4 else {return nil}
        let fd=shelf(.logos,create:true)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        let id="icon-"+String(UInt64.random(in:(1<<60)...UInt64.max),radix:16)
        return writeFile(bytes,in:fd,name:id+".rgba",replace:false) ? id:nil
    }
    public func savedLogos()->[String] {
        let fd=shelf(.logos)
        guard fd>=0 else {return []}
        guard let dir=fdopendir(fd) else {close(fd);return []}
        defer {closedir(dir)}
        var items=[(String,Int)]()
        while items.count<512,let row=readdir(dir) {
            let name=withUnsafePointer(to:&row.pointee.d_name){$0.withMemoryRebound(to:CChar.self,capacity:256){String(validatingCString:$0)}}
            guard let name,name.hasSuffix(".rgba") else {continue}
            let id=String(name.dropLast(5))
            var st=stat()
            guard ArtworkKind.icon.accepts(id),fstatat(fd,name,&st,AT_SYMLINK_NOFOLLOW)==0,st.st_mode & S_IFMT==S_IFREG,
                  st.st_uid==geteuid(),st.st_mode & 0o177==0,st.st_nlink==1,st.st_size==192*192*4 else {continue}
            items.append((id,st.st_mtim.tv_sec))
        }
        return items.sorted{$0.1==$1.1 ? $0.0<$1.0:$0.1>$1.1}.map{$0.0}
    }

    private static let lockName="Background.rgba",legacyLock=".art-lock"
    private static let thumbnailBytes=240*135*4,lockBytes=(240*135+1920*1080)*4
    public func lockPicture()->[UInt8]? {
        if let bytes=libraryPixels(.lock,Self.lockName,Self.lockBytes,prefix:Self.thumbnailBytes) {return bytes}
        return Self.pixels(root,Self.legacyLock,Self.lockBytes,privateFile:true,prefix:Self.thumbnailBytes)
    }
    public func importLockPicture(at path:String)->Bool {
        guard let bytes=Self.pixels(AT_FDCWD,path,Self.lockBytes) else {return false}
        let fd=shelf(.lock,create:true)
        guard fd>=0 else {return false}
        defer {close(fd)}
        return writeFile(bytes,in:fd,name:Self.lockName,replace:true)
    }
    public func removeLockPicture()->Bool {
        let fd=shelf(.lock)
        guard fd>=0 || errno==ENOENT else {return false}
        defer {if fd>=0 {close(fd)}}
        guard unlinkat(root,Self.legacyLock,0)==0 || errno==ENOENT else {return false}
        _=fsync(root)
        if fd>=0 {
            guard unlinkat(fd,Self.lockName,0)==0 || errno==ENOENT else {return false}
            _=fsync(fd)
        }
        return true
    }
}
