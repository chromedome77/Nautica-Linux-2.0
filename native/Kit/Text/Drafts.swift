import Glibc

/// A text that isn't saved yet.
public struct TextDraft:Equatable,Sendable {
    public var title,path,location,source:String
    public var html:Bool
    public var rich=false,closed=false
    /// What the document held when it was last saved, and what it holds now.
    public var saved,text:String
    /// Grapheme position in the editor, before any rich text serialization.
    public var caret:Int?
    public init(title:String,path:String,location:String,source:String,html:Bool,saved:String,text:String) {
        self.title=title;self.path=path;self.location=location;self.source=source
        self.html=html;self.saved=saved;self.text=text
    }
}

/// Keeps unsaved texts in files that only this account can read, so that they survive a crash.
/// One session at a time has them. The lock ends with its process, however that ends.
public final class TextDrafts:@unchecked Sendable {
    public static let slots=512
    private static let limit=4*NativeVolume.limit
    private let folder:Int32

    public init?(_ root:String,backups:Bool=false) {
        let directory=backups ? "Editor Backups":"Unsaved"
        let flags=O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC
        let top=open(root,flags)
        guard top>=0 else {return nil}
        defer {close(top)}
        _=mkdirat(top,directory,0o700)
        let fd=openat(top,directory,flags)
        guard fd>=0 else {return nil}
        var meta=stat()
        guard fstat(fd,&meta)==0,meta.st_uid==geteuid(),meta.st_mode & 0o077==0,lockfForDirectory(fd) else {close(fd);return nil}
        folder=fd
    }
    deinit {close(folder)}

    private func name(_ slot:Int)->String? {(1...Self.slots).contains(slot) ? String(slot):nil}
    /// Invalid and unreadable entries still occupy a slot. Never overwrite one with a new draft.
    public func occupied()->[Int:Int] {
        var entries=[Int:Int]()
        for slot in 1...Self.slots {
            var meta=stat()
            if fstatat(folder,String(slot),&meta,AT_SYMLINK_NOFOLLOW)==0 {entries[slot]=meta.st_mtim.tv_sec}
            else if errno != ENOENT {entries[slot]=0}
        }
        return entries
    }
    /// tries counts how often the text was opened without staying open.
    public func write(_ draft:TextDraft,_ slot:Int,tries:Int=0)->Bool {
        let fields=[draft.title,draft.path,draft.location,draft.source]
        guard let name=name(slot),!fields.contains(where:{$0.unicodeScalars.contains{$0.value<32 || $0.value==127}}) else {return false}
        let saved=Array(draft.saved.utf8),text=Array(draft.text.utf8)
        let kind=draft.rich ? "rich":draft.html ? "html":"text"
        var header=[draft.caret==nil ? "2":"3",String(tries),kind,String(saved.count),String(text.count)]
        header += fields+[draft.closed ? "closed":"open"]
        if let caret=draft.caret {header.append(String(caret))}
        let head=header.joined(separator:"\t")+"\n"
        let bytes=Array(head.utf8)+saved+text
        guard bytes.count<=Self.limit else {return false}
        let next="next"
        unlinkat(folder,next,0)
        let fd=openat(folder,next,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard fd>=0 else {return false}
        defer {close(fd);unlinkat(folder,next,0)}
        let complete=bytes.withUnsafeBytes { buffer -> Bool in
            var i=0
            while i<buffer.count {
                let n=Glibc.write(fd,buffer.baseAddress!+i,buffer.count-i)
                guard n>0 else {return false}
                i+=n
            }
            return true
        }
        return complete && fsync(fd)==0 && renameat(folder,next,folder,name)==0 && fsync(folder)==0
    }
    public func read(_ slot:Int)->(draft:TextDraft,tries:Int)? {
        guard let name=name(slot) else {return nil}
        let fd=openat(folder,name,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK)
        guard fd>=0 else {return nil}
        defer {close(fd)}
        var meta=stat()
        guard fstat(fd,&meta)==0,meta.st_mode & S_IFMT==S_IFREG,meta.st_uid==geteuid(),meta.st_nlink==1,
              (1...Self.limit).contains(meta.st_size) else {return nil}
        var bytes=[UInt8](repeating:0,count:meta.st_size),at=0
        while at<bytes.count {
            let n=bytes.withUnsafeMutableBytes {Glibc.read(fd,$0.baseAddress!+at,$0.count-at)}
            guard n>0 else {return nil}
            at+=n
        }
        guard let end=bytes.firstIndex(of:10),let head=String(validating:bytes[..<end],as:UTF8.self) else {return nil}
        let row=head.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
        let legacy=row.count==9 && row[0]=="1"
        let positioned=row.count==11 && row[0]=="3"
        let current=positioned || (row.count==10 && row[0]=="2")
        guard legacy || (current && ["closed","open"].contains(row[9])),
              ["text","html","rich"].contains(row[2]),let tries=Int(row[1]),let first=Int(row[3]),let second=Int(row[4]),
              first>=0,second>=0,first<=bytes.count,second<=bytes.count,end+1+first+second==bytes.count,
              let saved=String(validating:bytes[(end+1)..<(end+1+first)],as:UTF8.self),
              let text=String(validating:bytes[(end+1+first)...],as:UTF8.self) else {return nil}
        var draft=TextDraft(title:row[5],path:row[6],location:row[7],source:row[8],html:row[2] != "text",saved:saved,text:text)
        draft.rich=row[2]=="rich";draft.closed = !legacy && row[9]=="closed"
        // Position is optional. Bad metadata must never cost the recovered text.
        if positioned,let caret=Int(row[10]),caret>=0,caret<=second {draft.caret=caret}
        return (draft,tries)
    }
    @discardableResult public func clear(_ slot:Int)->Bool {
        guard let name=name(slot) else {return false}
        return (unlinkat(folder,name,0)==0 || errno==ENOENT) && fsync(folder)==0
    }
}
