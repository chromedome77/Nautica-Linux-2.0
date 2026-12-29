import Glibc

private func shellPath(_ argument:String)->String {
    var text=""
    for scalar in argument.unicodeScalars {
        if scalar.isASCII && !scalar.properties.isAlphabetic && !"/._-+,:@%0123456789".unicodeScalars.contains(scalar) {text+="\\"}
        text.unicodeScalars.append(scalar)
    }
    return text
}

public func terminalBundlePath(_ path:String)->String? {
    let parts=path.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
    let copy=parts.count==6 && parts.prefix(3).elementsEqual([".local","share","pacific-native-apps"]) && parts[4]=="files"
    guard (copy || parts.first=="Applications"),parts.count>1,path.hasSuffix(".app"),
          parts.dropFirst().allSatisfy(NativeVolume.valid),
          path.unicodeScalars.allSatisfy({$0.properties.generalCategory != .control && $0.properties.generalCategory != .format}) else {return nil}
    return "~/"+shellPath(path)+" "
}

/// Native file drops and clipboard pastes insert shell arguments without a final newline.
public func terminalFilePaths(_ paths:[String],imageRoot:String?=nil)->String? {
    guard !paths.isEmpty else {return nil}
    let picture=paths.count==1 && NativeVolume.image(paths[0]) ? imageRoot:nil
    if let picture {
        guard picture.hasPrefix("/"),picture.utf8.allSatisfy({$0>=32 && $0 != 127}) else {return nil}
    }
    var text=""
    for path in paths {
        let parts=path.split(separator:"/",omittingEmptySubsequences:false).map(String.init)
        guard let root=parts.first,NativeVolume.roots.contains(root) || (root=="Clipboard" && parts.count==2),
              parts.allSatisfy(NativeVolume.valid) else {return nil}
        if picture==nil {text+="~/.local/share/pacific-native/"}
        let argument=picture.map{$0+"/"+path} ?? path
        text+=shellPath(argument)
        if picture==nil {text+=" "}
    }
    return text
}

public enum FileProblem:String,Error,Equatable {
    case changed="An item changed during the transfer. Check it and try again."
    case sync="The copy is visible, but the disk could not confirm the final rename. Keep the original."
    case recovery="The original is in the Trash. Its previous name could not be restored."
    case missing="The item is no longer there."
    case taken="Another item with this name is there now."
    case inside="A folder can’t go inside itself."
    case deep="There are too many folders inside each other there."
    case unsupported="It contains a link or a special file, which Native doesn’t copy."
    case space="There isn’t enough free space."
    case refused="Native can’t change this place."
    case failed="The file system reported a problem."
}
/// Exclude access time. Reading a file can change it.
public struct FileRevision:Equatable {
    private let device:dev_t,inode:ino_t,mode:mode_t,links:nlink_t
    fileprivate let bytes:Int,modified:Int,modifiedNS:Int,changed:Int,changedNS:Int
    fileprivate var folder:Bool {mode & S_IFMT == S_IFDIR}
    fileprivate var plain:Bool {mode & S_IFMT == S_IFREG && links==1}
    fileprivate init(_ st:stat) {
        device=st.st_dev;inode=st.st_ino;mode=st.st_mode;links=st.st_nlink;bytes=st.st_size
        modified=st.st_mtim.tv_sec;modifiedNS=st.st_mtim.tv_nsec
        changed=st.st_ctim.tv_sec;changedNS=st.st_ctim.tv_nsec
    }
    fileprivate static func at(_ fd:Int32,_ name:String)->Self? {
        var st=stat()
        return fstatat(fd,name,&st,AT_SYMLINK_NOFOLLOW)==0 ? Self(st):nil
    }
    fileprivate func sameItem(_ other:Self?)->Bool {device==other?.device && inode==other?.inode}
}
public struct FileSurvey:Equatable {
    /// The bytes of all files, how many items there are, and how many folders lie inside each other below the item.
    public var bytes=0,items=1,depth=0
}

/// What the list hides, such as names with a dot in front, still belongs to its folder. Everything here therefore
/// reads the directory itself, and never only what list() shows.
extension NativeVolume {
    public static let levels=12
    enum Sort {case file, folder, other}
    static func depth(_ path:String)->Int {path.split(separator:"/").count}
    static func sort(_ fd:Int32,_ name:String)->Sort? {
        var meta=stat()
        guard fstatat(fd,name,&meta,AT_SYMLINK_NOFOLLOW)==0 else {return nil}
        if meta.st_mode & S_IFMT == S_IFDIR {return .folder}
        return meta.st_mode & S_IFMT == S_IFREG && meta.st_nlink==1 ? .file:.other
    }
    static func entries(_ fd:Int32)->[String]? {
        // A second descriptor, because closedir takes the one it reads.
        let own=openat(fd,".",flags)
        guard own>=0 else {return nil}
        guard let stream=fdopendir(own) else {close(own);return nil}
        defer {closedir(stream)}
        var names=[String]()
        while true {
            errno=0
            guard let record=readdir(stream) else {return errno==0 ? names.sorted():nil}
            let name=withUnsafePointer(to:&record.pointee.d_name) {
                $0.withMemoryRebound(to:CChar.self,capacity:256){String(validatingCString:$0)}
            }
            guard let name=name else {return nil}
            if name != "." && name != ".." {names.append(name)}
        }
    }
    /// The staging folder is only a copy source. Keep it out of browsing, saving and moving.
    func sourceFolder(_ path:String)->Int32 {
        let parent=Self.parent(path)
        if parent=="Clipboard",Self.valid(Self.name(path)),[".png",".wav"].contains(where:Self.name(path).lowercased().hasSuffix) {
            return openat(root,"Clipboard",Self.flags)
        }
        return directory(parent)
    }
    public func revision(_ path:String)->FileRevision? {
        guard Self.valid(Self.name(path)) else {return nil}
        if Self.roots.contains(path) {return FileRevision.at(root,path)}
        let fd=sourceFolder(path)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        return FileRevision.at(fd,Self.name(path))
    }
    public func exists(_ path:String)->Bool {
        let fd=sourceFolder(path)
        guard fd>=0 else {return false}
        defer {close(fd)}
        return Self.sort(fd,Self.name(path)) != nil
    }
    public func isFolder(_ path:String)->Bool {
        let fd=directory(path)
        if fd>=0 {close(fd)}
        return fd>=0
    }
    public var capacity:(total:Int,available:Int)? {
        var info=statvfs()
        guard fstatvfs(root,&info)==0,info.f_blocks>0,info.f_frsize>0,
              info.f_blocks<=UInt(Int.max)/info.f_frsize,info.f_bavail<=info.f_blocks else {return nil}
        return (Int(info.f_blocks*info.f_frsize),Int(info.f_bavail*info.f_frsize))
    }
    public var free:Int {capacity?.available ?? 0}
    public func survey(_ path:String)->FileSurvey? {
        let parent=sourceFolder(path)
        guard parent>=0 else {return nil}
        defer {close(parent)}
        var found=FileSurvey(items:0)
        func look(_ fd:Int32,_ name:String,_ depth:Int)->Bool {
            var meta=stat()
            guard depth<=64,fstatat(fd,name,&meta,AT_SYMLINK_NOFOLLOW)==0 else {return false}
            found.items+=1
            switch Self.sort(fd,name) {
            case .file:found.bytes+=meta.st_size
            case .folder:
                found.depth=max(found.depth,depth)
                let next=openat(fd,name,Self.flags)
                guard next>=0 else {return false}
                defer {close(next)}
                guard let names=Self.entries(next) else {return false}
                return names.allSatisfy{look(next,$0,depth+1)}
            default:break
            }
            return true
        }
        return look(parent,Self.name(path),0) ? found:nil
    }
    /// Says why an item can't go into a folder, before anything is touched.
    public func obstacle(_ path:String,into folder:String)->FileProblem? {
        guard exists(path),let size=survey(path) else {return .missing}
        if folder==path || folder.hasPrefix(path+"/") {return .inside}
        guard isFolder(folder) else {return .refused}
        return isFolder(path) && Self.depth(folder)+1+size.depth>Self.levels ? .deep:nil
    }
    /// A name that nothing in the folder has: “Memo 2.txt”, or “Memo copy.txt” for a copy beside the original.
    public func unused(_ name:String,in folder:String,copy:Bool=false,directory:Bool=false)->String {
        Self.unused(name,copy:copy,directory:directory){exists(folder+"/"+$0)}
    }
    public static func unused(_ name:String,copy:Bool=false,directory:Bool=false,taken:(String)->Bool)->String {
        if !copy && !taken(name) {return name}
        var stem=name,ext=""
        if !directory,let dot=name.lastIndex(of:"."),dot != name.startIndex,name[dot...].utf8.count<=40 {stem=String(name[..<dot]);ext=String(name[dot...])}
        // “Memo copy 2” goes on with 3, and “Memo 2” with 3 as well.
        var words=stem.split(separator:" ",omittingEmptySubsequences:false).map(String.init),number=copy ? 1:2
        if words.count>1,let last=Int(words.last!),last>1,last<100000,String(last)==words.last!,!copy || (words.count>2 && words[words.count-2]=="copy") {
            words.removeLast();number=last+1
        } else if copy && words.count>1 && words.last=="copy" {number=2}
        if copy && (words.count==1 || words.last != "copy") {words.append("copy")}
        while true {
            let tail=number==1 ? "":" "+String(number)
            var body=words.joined(separator:" ")
            // The marks at the end are what makes the name different, so a long name loses letters before them.
            let mark=copy ? " copy":""
            if copy {body=String(body.dropLast(5))}
            while body.utf8.count+mark.utf8.count+tail.utf8.count+ext.utf8.count>220 && !body.isEmpty {body.removeLast()}
            while body.last==" " {body.removeLast()}
            while body.first==" " {body.removeFirst()}
            if body.isEmpty {body="Item"}
            let next=body+mark+tail+ext
            if !taken(next) {return next}
            number+=1
        }
    }
    /// Do not change Finder metadata or history until we know which moves survived.
    public func replacing(_ path:String,expected:FileRevision,kept:(String)->Void,
                          install:() throws(FileProblem)->Void) throws(FileProblem) {
        let name=Self.name(path)
        guard Self.valid(name),path.contains("/"),!path.hasPrefix("Trash/") else {throw .refused}
        let backup=unused(name,in:"Trash",directory:expected.folder)
        guard revision(path)==expected else {throw .changed}
        guard move(path,to:"Trash",name:backup) else {throw .refused}
        let saved="Trash/"+backup
        do {try install()} catch {
            guard move(saved,to:Self.parent(path),name:name) else {
                kept(saved);throw .recovery
            }
            throw error
        }
        kept(saved)
    }
    /// Deletes for good. Only what lies in the Trash can be deleted, never the Trash itself.
    public func erase(_ path:String)->Bool {
        guard path.hasPrefix("Trash/") else {return false}
        let fd=directory(Self.parent(path))
        guard fd>=0 else {return false}
        defer {close(fd)}
        return Self.remove(fd,Self.name(path))
    }
    /// Everything in the Trash, also what the list doesn't show. Gives how many items are left.
    public func emptyTrash()->Int {
        let fd=directory("Trash")
        guard fd>=0,let names=Self.entries(fd) else {if fd>=0 {close(fd)};return 1}
        defer {close(fd)}
        return names.filter{!Self.remove(fd,$0)}.count
    }
    public var trashCount:Int {
        let fd=directory("Trash")
        guard fd>=0 else {return 0}
        defer {close(fd)}
        return Self.entries(fd)?.count ?? 0
    }
    /// A link is removed itself. What it points to is never touched.
    static func remove(_ fd:Int32,_ name:String,_ depth:Int=0)->Bool {
        guard depth<=64,name != ".",name != "..",!name.contains("/") else {return false}
        guard sort(fd,name) == .folder else {return unlinkat(fd,name,0)==0}
        let next=openat(fd,name,flags)
        guard next>=0 else {return false}
        defer {close(next)}
        guard let names=entries(next) else {return false}
        let gone=names.map{remove(next,$0,depth+1)}.allSatisfy{$0}
        return gone && unlinkat(fd,name,AT_REMOVEDIR)==0
    }
}

/// Copies a file or a folder a little at a time, so that the desktop goes on between the steps.
/// The copy has a hidden name until it is complete. If it fails or is stopped, nothing half done stays.
public final class FileCopy {
    public private(set) var done=0
    public private(set) var total=0
    private let volume:NativeVolume,source:Int32,target:Int32,temporary=".copy-"+String(UInt64.random(in:1...UInt64.max))
    private let first:String,path:String,folder:String
    private struct Work {let path:[String],revision:FileRevision}
    private var work=[Work](),index=0,checked=0,input:Int32 = -1,output:Int32 = -1,buffer=[UInt8](repeating:0,count:1<<20)
    private var finished=false,remaining=0,staged:FileRevision?
    public init(_ volume:NativeVolume,_ path:String,into folder:String) throws(FileProblem) {
        guard folder != path,!folder.hasPrefix(path+"/") else {throw .inside}
        guard folder.split(separator:"/").first != "Trash" else {throw .refused}
        self.volume=volume;self.path=path;self.folder=folder
        first=NativeVolume.name(path)
        source=volume.sourceFolder(path);target=volume.directory(folder)
        guard source>=0,NativeVolume.valid(first) else {throw .missing}
        guard target>=0 else {throw .refused}
        try collect(source,first,[])
        guard total<volume.free else {throw .space}
    }
    deinit {
        discard()
        if source>=0 {close(source)}
        if target>=0 {close(target)}
    }
    private func collect(_ fd:Int32,_ name:String,_ parts:[String]) throws(FileProblem) {
        guard let entry=FileRevision.at(fd,name) else {throw .missing}
        work.append(Work(path:parts,revision:entry))
        if entry.plain {
            guard entry.bytes<=Int.max-total else {throw .space}
            total+=entry.bytes
        } else if entry.folder {
            guard NativeVolume.depth(folder)+1+parts.count<=NativeVolume.levels else {throw .deep}
            let next=openat(fd,name,NativeVolume.flags)
            guard next>=0 else {throw .missing}
            defer {close(next)}
            guard let names=NativeVolume.entries(next) else {throw .failed}
            for child in names {try collect(next,child,parts+[child])}
        } else {throw .unsupported}
    }
    /// The folder that holds an item of the tree. The names can be hidden ones, so directory() doesn't do.
    private func holder(_ base:Int32,_ top:String,_ path:[String])->(Int32,String)? {
        var fd=dup(base)
        guard fd>=0 else {return nil}
        let all=[top]+path
        for part in all.dropLast() {
            let next=openat(fd,part,NativeVolume.flags)
            close(fd)
            guard next>=0 else {return nil}
            fd=next
        }
        return (fd,all.last!)
    }
    private func closeFiles() {
        if input>=0 {close(input)}
        if output>=0 {close(output)}
        input = -1;output = -1
    }
    private func check(_ item:Work) throws(FileProblem) {
        guard let (fd,name)=holder(source,first,item.path) else {throw .changed}
        defer {close(fd)}
        guard FileRevision.at(fd,name)==item.revision else {throw .changed}
    }
    private var writeProblem:FileProblem {errno==ENOSPC || errno==EDQUOT ? .space:.failed}
    /// Run on a worker. A step handles one entry or up to a megabyte, including delayed write errors.
    public func step() throws(FileProblem)->Bool {
        guard !finished else {throw .failed}
        if output>=0 {
            let n=buffer.withUnsafeMutableBytes{Glibc.read(input,$0.baseAddress,min(remaining,$0.count))}
            guard n>=0 else {throw .failed}
            if n>0 {
                var at=0
                while at<n {
                    let sent=buffer.withUnsafeBytes{Glibc.write(output,$0.baseAddress!+at,n-at)}
                    guard sent>0 else {throw writeProblem}
                    at+=sent
                }
                remaining-=n;done+=n;return false
            }
            var meta=stat()
            guard remaining==0,fstat(input,&meta)==0,FileRevision(meta)==work[index].revision else {throw .changed}
            var stamps=[meta.st_atim,meta.st_mtim]
            _=futimens(output,&stamps)
            guard fsync(output)==0 else {throw writeProblem}
            guard fstat(output,&meta)==0,meta.st_size==work[index].revision.bytes,meta.st_nlink==1 else {throw .failed}
            if index==0 {staged=FileRevision(meta)}
            let fd=output;output = -1
            guard close(fd)==0 else {throw writeProblem}
            closeFiles();index+=1;return false
        }
        if index==work.count {
            // A sibling can change while another file is being copied. Check the root last.
            if checked<work.count {
                let item=work[work.count-1-checked]
                try check(item)
                if item.revision.folder {
                    guard let (fd,name)=holder(target,temporary,item.path) else {throw .failed}
                    defer {close(fd)}
                    let dir=openat(fd,name,NativeVolume.flags)
                    guard dir>=0 else {throw .failed}
                    defer {close(dir)}
                    guard fsync(dir)==0 else {throw writeProblem}
                }
                checked+=1
            }
            return checked==work.count
        }
        let item=work[index]
        guard let (from,name)=holder(source,first,item.path) else {throw .missing}
        defer {close(from)}
        guard let (to,next)=holder(target,temporary,item.path) else {throw .failed}
        defer {close(to)}
        if item.revision.folder {
            guard FileRevision.at(from,name)==item.revision else {throw .changed}
            guard mkdirat(to,next,0o700)==0 else {throw writeProblem}
            if index==0 {staged=FileRevision.at(to,next)}
            index+=1;return false
        }
        input=openat(from,name,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK)
        var meta=stat()
        guard input>=0,fstat(input,&meta)==0,FileRevision(meta)==item.revision else {throw .changed}
        remaining=meta.st_size
        output=openat(to,next,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard output>=0 else {throw writeProblem}
        if index==0 {
            guard fstat(output,&meta)==0 else {throw .failed}
            staged=FileRevision(meta)
        }
        return false
    }
    /// A sync failure after rename is a committed item for history. Never roll back over it.
    public private(set) var synced=false
    public func finish(as name:String) throws(FileProblem) {
        guard !finished,checked==work.count,done==total,NativeVolume.valid(name) else {throw .failed}
        var dest=stat()
        guard volume.revision(path)==work[0].revision,fstat(target,&dest)==0,
              FileRevision(dest).sameItem(volume.revision(folder)),
              let staged,let current=FileRevision.at(target,temporary),
              staged.folder ? staged.sameItem(current):staged==current else {throw .changed}
        let ok=temporary.withCString{a in name.withCString{b in renameNoReplace(target,a,target,b,1)==0}}
        guard ok else {throw errno==EEXIST ? .taken:.failed}
        finished=true;synced=fsync(target)==0
    }
    public func discard() {
        closeFiles()
        if !finished,let staged,staged.sameItem(FileRevision.at(target,temporary)) {_=NativeVolume.remove(target,temporary)}
        finished=true
    }
}

/// What ⌘Z takes back. A move also stands for a new name and for the Trash.
public enum FilePart:Equatable {
    case move(String,String)
    /// Something new. Taking it back puts it into the Trash, at the second place.
    case made(String,String?)
}
public struct FileStep:Equatable {
    public let name:String
    public var parts:[FilePart]
    public init(_ name:String,_ parts:[FilePart]) {self.name=name;self.parts=parts}
}
public struct FileHistory {
    public static let limit=40
    public private(set) var steps=[FileStep](),at=0
    public init() {}
    public var undo:String? {at>0 ? steps[at-1].name:nil}
    public var redo:String? {at<steps.count ? steps[at].name:nil}
    public mutating func note(_ step:FileStep) {
        if step.parts.isEmpty {return}
        steps=Array((steps[..<at]+[step]).suffix(Self.limit));at=steps.count
    }
    /// What was deleted for good can't come back, so its steps go too.
    public mutating func forget(_ path:String) {
        func touches(_ other:String?)->Bool {other.map{$0==path || $0.hasPrefix(path+"/")} ?? false}
        for i in steps.indices.reversed() where steps[i].parts.contains(where:{part in
            switch part {
            case .move(let a,let b):return touches(a) || touches(b)
            case .made(let a,let b):return touches(a) || touches(b)
            }
        }) {
            steps.remove(at:i)
            if i<at {at-=1}
        }
    }
    /// The moves that take the next step back, or do it again. A place in the Trash is found when it is needed.
    public func moves(back:Bool)->[(from:String,to:String?)] {
        guard back ? at>0:at<steps.count else {return []}
        let parts=steps[back ? at-1:at].parts
        return (back ? parts.reversed():parts).map { part in
            switch part {
            case .move(let a,let b):return back ? (b,a):(a,b)
            case .made(let path,let kept):return back ? (path,nil):(kept ?? "",path)
            }
        }
    }
    /// Notes that the step is taken. trashed holds where new items were put, in the order of moves(back:).
    public mutating func turned(back:Bool,trashed:[String?]) {
        let i=back ? at-1:at
        guard steps.indices.contains(i) else {return}
        if back {
            for (n,place) in zip(steps[i].parts.indices.reversed(),trashed) {
                if case .made(let path,_)=steps[i].parts[n] {steps[i].parts[n] = .made(path,place)}
            }
        }
        at+=back ? -1:1
    }
    /// A step that no longer fits leaves the list.
    public mutating func drop(back:Bool) {
        let i=back ? at-1:at
        guard steps.indices.contains(i) else {return}
        steps.remove(at:i)
        if back {at-=1}
    }
}
/// The keys between two items, both included, in the order they are shown.
public func fileRange(_ rows:[String],_ from:String,_ to:String)->[String] {
    guard let b=rows.firstIndex(of:to) else {return []}
    let a=rows.firstIndex(of:from) ?? b
    return Array(rows[min(a,b)...max(a,b)])
}
/// Items that lie inside another one of the same list go along with it.
public func outermost(_ paths:[String])->[String] {
    let all=Set(paths)
    return paths.filter { path in
        var up=NativeVolume.parent(path)
        while !up.isEmpty {
            if all.contains(up) {return false}
            up=NativeVolume.parent(up)
        }
        return true
    }
}
