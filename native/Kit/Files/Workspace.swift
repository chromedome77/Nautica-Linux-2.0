import Glibc

// The Native session has exactly one writable data volume. Traverse relative to
// directory descriptors so a symlink can never redirect a read, save or move.
@_silgen_name("renameat2")
func renameNoReplace(_ from:Int32,_ old:UnsafePointer<CChar>,_ to:Int32,
                             _ new:UnsafePointer<CChar>,_ flags:UInt32)->Int32

public struct NativeItem {
    public let name:String
    public let directory:Bool
    public let bytes:Int
    public let modified:Int
    public var permissions:(mine:Bool,bits:UInt32)?=nil
    public var changed=0
    /// Whether Native has a view for it. Everything else is listed all the same, and opens in the person's own program.
    public var shown=true
    public var link=false
}

public final class NativeVolume {
    public static let limit=256*1024
    public static let roots=["Desktop","Documents","Downloads","Music","Pictures","Videos","Screenshots","Trash"]
    let root:Int32
    static let flags=O_RDONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW

    public init(_ path:String) {
        root=open(path,Self.flags)
        if root>=0 {
            for name in Self.roots { _=mkdirat(root,name,0o700) }
        }
    }
    deinit { if root>=0 {close(root)} }
    public var available:Bool {root>=0}
    public static func valid(_ name:String)->Bool {
        guard !name.isEmpty, !name.hasPrefix("."),name.utf8.count<=220,
              name.first != " ", name.last != " ", !name.contains("/") else {return false}
        return !name.unicodeScalars.contains{$0.value<32 || $0.value==127}
    }
    public static func parent(_ path:String)->String {
        path.lastIndex(of:"/").map{String(path[..<$0])} ?? ""
    }
    public static func name(_ path:String)->String {
        path.lastIndex(of:"/").map{String(path[path.index(after:$0)...])} ?? path
    }
    func directory(_ path:String)->Int32 {
        guard root>=0 else {return -1}
        let parts=path.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        guard parts.count<=Self.levels,let first=parts.first,Self.roots.contains(first),parts.allSatisfy(Self.valid) else {return -1}
        var fd=dup(root)
        for part in parts {
            let next=openat(fd,part,Self.flags)
            close(fd)
            guard next>=0 else {return -1}
            fd=next
        }
        return fd
    }
    public static func document(_ name:String)->Bool {
        guard let ext=name.split(separator:".",omittingEmptySubsequences:false).last,name.contains(".") else {return false}
        return ["txt","html","htm","swift","js","py","json","css"].contains(ext.lowercased()) || Markdown.extensions.contains(ext.lowercased())
    }
    public static func previewOnly(_ name:String)->Bool {
        let lower=name.lowercased()
        return lower.hasSuffix(".tsv") || lower.hasSuffix(".sh")
    }
    public static func image(_ name:String)->Bool {
        let lower=name.lowercased()
        return lower.hasSuffix(".png") || lower.hasSuffix(".jpg") || lower.hasSuffix(".jpeg")
    }
    /// Returns a checked descriptor owned by the decoder.
    public func openImage(_ path:String)->Int32 {
        let name=Self.name(path),parent=directory(Self.parent(path))
        guard parent>=0 else {return -1}
        defer {close(parent)}
        guard Self.valid(name),Self.image(name) else {return -1}
        let fd=openat(parent,name,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK)
        guard fd>=0 else {return -1}
        var meta=stat()
        guard fstat(fd,&meta)==0,meta.st_mode & S_IFMT == S_IFREG,meta.st_nlink==1,
              meta.st_size>0,meta.st_size<=48*1024*1024 else {close(fd);return -1}
        return fd
    }
    private func entry(_ fd:Int32,_ name:String)->NativeItem? {
        guard Self.valid(name) else {return nil}
        var meta=stat()
        guard fstatat(fd,name,&meta,AT_SYMLINK_NOFOLLOW)==0 else {return nil}
        let folder=meta.st_mode & S_IFMT == S_IFDIR
        let shown=folder || (meta.st_mode & S_IFMT == S_IFREG && meta.st_nlink==1 &&
                             meta.st_size<=(Self.document(name) || Self.previewOnly(name) ? Self.limit:Self.image(name) || name.lowercased().hasSuffix(".pax") ? 48*1024*1024:-1))
        return NativeItem(name:name,directory:folder,bytes:meta.st_size,modified:meta.st_mtim.tv_sec,changed:meta.st_ctim.tv_sec &* 1_000_000_000 &+ meta.st_ctim.tv_nsec,shown:shown,link:meta.st_mode & S_IFMT == S_IFLNK)
    }
    public func list(_ path:String)->[NativeItem] {listing(path).items}
    /// Everything in the folder, of any kind. others counts only what has a name that Native can't use, or is beyond the first 1000.
    /// Files with a dot in front are hidden on purpose.
    public func listing(_ path:String)->(items:[NativeItem],others:Int) {
        let fd=directory(path)
        guard fd>=0 else {return ([],0)}
        guard let d=fdopendir(fd) else {close(fd);return ([],0)}
        defer { closedir(d) }
        var result=[NativeItem](),others=0,seen=0
        while seen<20000,let record=readdir(d) {
            seen+=1
            let name=withUnsafePointer(to:&record.pointee.d_name) {
                $0.withMemoryRebound(to:CChar.self,capacity:256){String(validatingCString:$0)}
            }
            if name?.hasPrefix(".")==true {continue}
            if result.count<1000,let name=name,let item=entry(fd,name) {result.append(item)} else {others+=1}
        }
        return (result.sorted{$0.name.lowercased()<$1.name.lowercased()},others)
    }
    /// Who may do what with an item, as the disk has it: whether it is the person's own, and the permission bits.
    public func permissions(_ path:String)->(mine:Bool,bits:UInt32)? {
        let above=Self.parent(path),fd=above.isEmpty ? directory(path):directory(above)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        var meta=stat()
        guard above.isEmpty ? fstat(fd,&meta)==0:Self.valid(Self.name(path)) && fstatat(fd,Self.name(path),&meta,AT_SYMLINK_NOFOLLOW)==0 else {return nil}
        return (meta.st_uid==geteuid(),UInt32(meta.st_mode & 0o777))
    }
    public static func privilege(_ bits:UInt32)->String {
        switch bits & 6 {
        case 6:return "Read & Write"
        case 4:return "Read only"
        case 2:return "Write only"
        default:return "No access"
        }
    }
    /// Playback has its own list. Audio must never reach the text loader.
    public static func media(_ name:String)->Bool {
        guard valid(name),name.contains("."),let ext=name.split(separator:".").last else {return false}
        return ["mp3","wav","flac","ogg","opus","m4a","aac","mp4","m4v","mov","mkv","webm","avi","ogv"].contains(ext.lowercased())
    }
    public func tracks(in folder:String="Music")->[String] {
        guard folder=="Music" || folder=="Videos" else {return []}
        let fd=directory(folder)
        guard fd>=0 else {return []}
        guard let stream=fdopendir(fd) else {close(fd);return []}
        defer {closedir(stream)}
        var names=[String]()
        var scanned=0
        while scanned<5000,let item=readdir(stream),names.count<1000 {
            scanned+=1
            let text=withUnsafePointer(to:&item.pointee.d_name) {
                $0.withMemoryRebound(to:CChar.self,capacity:256){String(validatingCString:$0)}
            }
            guard let name=text,Self.media(name) else {continue}
            var meta=stat()
            if fstatat(fd,name,&meta,AT_SYMLINK_NOFOLLOW)==0,meta.st_mode & S_IFMT == S_IFREG,
               meta.st_nlink==1,meta.st_uid==geteuid(),meta.st_size>0,meta.st_size<=8589934592 {names.append(name)}
        }
        return names.sorted()
    }
    public func createFolder(_ folder:String,_ name:String)->Bool {
        guard Self.valid(name),!folder.hasPrefix("Trash"),folder.split(separator:"/").count<Self.levels else {return false}
        let fd=directory(folder)
        guard fd>=0 else {return false}
        defer {close(fd)}
        return mkdirat(fd,name,0o700)==0
    }
    public func move(_ path:String,to folder:String,name:String)->Bool {
        guard Self.valid(name) else {return false}
        let old=Self.name(path),src=directory(Self.parent(path)),dst=directory(folder)
        defer {if src>=0 {close(src)}; if dst>=0 {close(dst)}}
        guard src>=0,dst>=0,let sort=Self.sort(src,old) else {return false}
        // A file keeps its kind. A link is moved itself, never what it points to. A folder may only go where everything in it can still be reached.
        if sort != .folder {guard Self.image(old)==Self.image(name),Self.document(old)==Self.document(name) else {return false}}
        else {guard let size=survey(path),Self.depth(folder)+1+size.depth<=Self.levels else {return false}}
        return old.withCString { a in name.withCString { b in renameNoReplace(src,a,dst,b,1)==0 } }
    }
    private func read(_ fd:Int32,_ name:String)->String? {
        guard !Self.image(name),let item=entry(fd,name),item.shown,!item.directory else {return nil}
        let f=openat(fd,name,O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard f>=0 else {return nil}
        defer {close(f)}
        var meta=stat()
        guard fstat(f,&meta)==0,meta.st_mode & S_IFMT == S_IFREG,meta.st_nlink==1,meta.st_size==item.bytes else {return nil}
        var data=[UInt8](repeating:0,count:item.bytes+1)
        let n=data.withUnsafeMutableBytes {Glibc.read(f,$0.baseAddress,$0.count)}
        guard n==item.bytes,!data.prefix(n).contains(0) else {return nil}
        return String(validating:data.prefix(n),as:UTF8.self)
    }
    public func load(_ path:String)->String? {
        let dir=Self.parent(path)
        let fd=dir.isEmpty && ["Preferences.txt","Weather.txt"].contains(path) ? openat(root,".",Self.flags):directory(dir)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        return read(fd,Self.name(path))
    }
    /// Pass the last contents when replacing a file. An intervening edit must
    /// never be silently replaced by another open Native session.
    public func save(_ text:String,at path:String,previous:String?=nil)->Bool {
        let dir=Self.parent(path),name=Self.name(path)
        guard Self.valid(name),Self.document(name),text.utf8.count<=Self.limit,
              !text.utf8.contains(0) else {return false}
        return write(Array(text.utf8),dir,name,previous)
    }
    /// Something new from another program. The name was checked by Arrival, and it never replaces a file.
    public func saveNew(_ data:[UInt8],at path:String)->Bool {
        Self.valid(Self.name(path)) && write(data,Self.parent(path),Self.name(path),nil)
    }
    /// A finished PDF. It never replaces another one.
    public func savePaper(_ data:[UInt8],at path:String)->Bool {
        Self.valid(Self.name(path)) && Self.paper(path) && data.count<=48*1024*1024 && write(data,Self.parent(path),Self.name(path),nil)
    }
    public static func paper(_ name:String)->Bool {name.lowercased().hasSuffix(".pdf")}
    func write(_ bytes:[UInt8],_ dir:String,_ name:String,_ previous:String?)->Bool {
        guard dir.split(separator:"/").first != "Trash" else {return false}
        let fd=dir.isEmpty && (name=="Preferences.txt" || name.hasPrefix(".art-")) ? openat(root,".",Self.flags):directory(dir)
        guard fd>=0 else {return false}
        defer {close(fd)}
        guard lockfForDirectory(fd) else {return false}
        if let expected=previous,read(fd,name) != expected {return false}
        let tmp=".write-"+String(UInt64.random(in:1...UInt64.max))
        let file=openat(fd,tmp,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard file>=0 else {return false}
        defer {close(file);unlinkat(fd,tmp,0)}
        let complete=bytes.withUnsafeBytes { buffer -> Bool in
            var i=0
            while i<buffer.count {
                let n=Glibc.write(file,buffer.baseAddress!+i,buffer.count-i)
                guard n>0 else {return false}
                i+=n
            }
            return true
        }
        guard complete && fsync(file)==0 else {return false}
        let ok=tmp.withCString { a in name.withCString { b in renameNoReplace(fd,a,fd,b,previous==nil ? 1:0)==0 } }
        if ok {_=fsync(fd)}
        return ok
    }
}

@_silgen_name("flock")
func fileLock(_ fd:Int32,_ operation:Int32)->Int32
func lockfForDirectory(_ fd:Int32)->Bool {fileLock(fd,LOCK_EX|LOCK_NB)==0}
