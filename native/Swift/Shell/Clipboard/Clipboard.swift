import PacificNativeKit
import Glibc
import Dispatch

private let board=Pasteboard.general
private let audioPath=PasteboardType("org.pacific.audio-path")
private let picturePath=PasteboardType("org.pacific.picture-path")
private var published=0,lastWrite=0,remote=0
private let limit=4*1024*1024
private var textRevision = -1,plain=""
var typedText:String?    // Character Viewer input never owns the clipboard.
var pasteboard:String {
    get {
        if let typedText {return typedText}
        if textRevision != board.changeCount {
            textRevision=board.changeCount
            plain=board.string() ?? ""
        }
        return plain
    }
    set {
        if newValue.isEmpty {board.clearContents()} else {board.setString(newValue)}
    }
}

private var filesAt = -1,files=(paths:[String](),cut:false)
private(set) var fileCopyNumber=0
var fileClip:(paths:[String],cut:Bool) {
    if filesAt != board.changeCount {
        filesAt=board.changeCount
        let paths=board.items.compactMap{$0.string(forType:.filePath)}
        files=(paths,false)
        if !paths.isEmpty {fileCopyNumber+=1}
    }
    return files
}
func copyFiles(_ paths:[String],cut:Bool=false,followingMove:Bool=false) {
    if paths.isEmpty {
        if followingMove {board.clearContents()}
        return
    }
    if !followingMove {fileCopyNumber+=1}
    filesAt=board.writeObjects(paths.map{PasteboardItem(filePath:$0)})
    files=(paths,cut)
}
func updateCopiedFiles(_ change:(String)->String?) {
    let old=fileClip,paths=old.paths.compactMap(change)
    if paths != old.paths {copyFiles(paths,cut:old.cut,followingMove:true)}
}
var canPastePicture:Bool {board.types.contains(picturePath)}
var canPasteMedia:Bool {canPastePicture || board.types.contains(audioPath)}
func loadClipboardMedia(_ take:@escaping (String)->Void) {
    let revision=board.changeCount,owner=page
    board.loadData(forType:canPastePicture ? picturePath:audioPath){bytes in
        guard revision==board.changeCount,page==owner else {return}
        guard let bytes,let path=String(validating:bytes,as:UTF8.self),NativeVolume.parent(path)=="Clipboard",
              NativeVolume.valid(NativeVolume.name(path)),volume.exists(path) else {
            complain("The copied media is no longer available.");return
        }
        take(path)
    }
}
func pasteMedia(_ place:String) {
    loadClipboardMedia {path in
        if writableFolder(place) {transfer([path],to:place,move:false)}
    }
}

// One ordered writer. A slow or absent service must never block a frame.
private let writer=DispatchQueue(label:"Pacific.pasteboard")
private let slots=DispatchSemaphore(value:8)
func sendClipboard(_ kind:String,_ text:String) {_=send(kind,Array(text.utf8))}
private func send(_ kind:String,_ data:[UInt8])->Bool {
    guard data.count<=limit+1024,slots.wait(timeout:.now()) == .success else {return false}
    writer.async {
        defer {slots.signal()}
        let fd=open("/run/clipboard/text",O_WRONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)
        guard fd>=0 else {return}
        defer {_=close(fd)}
        let packet=Array("\n\(kind) \(data.count)\n".utf8)+data
        var sent=0
        while sent<packet.count {
            let n=packet.withUnsafeBytes{write(fd,$0.baseAddress!+sent,packet.count-sent)}
            if n>0 {sent+=n;continue}
            var wait=pollfd(fd:fd,events:Int16(POLLOUT),revents:0)
            guard n<0,errno==EAGAIN || errno==EINTR,poll(&wait,1,300)>0 else {return}
        }
    }
    return true
}

/// The desktop's one seat has one offer. File and text lists use their standard combined representation.
private func publish()->Bool {
    guard board.types.count<=32 else {return false}
    var packet=Array("\(published)\n".utf8)
    for type in board.types {
        if !fileClip.paths.isEmpty && type != .filePath {continue}
        let id=type.rawValue
        guard !id.isEmpty,id.utf8.count<=128,id.utf8.allSatisfy({
            (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0==45 || $0==46
        }),!id.hasPrefix("-"),!id.hasPrefix(".") else {return false}
        let bytes=type == .marks ? board.data(forType:.marks):board.items.count>1 && (type == .string || type == .filePath) ?
            board.string(forType:type).map{Array($0.utf8)}:board.items.first{$0.types.contains(type)}?.depositedData(forType:type)
        packet+=Array("\(id) \(bytes?.count ?? -1)\n".utf8)
        if let bytes {packet+=bytes}
        guard packet.count<=limit else {return false}
    }
    return send("board",packet)
}

func clipboardTick() {
    finishPictureCopy()
    if let first=reads.first,first.until>0,frame_time()>=first.until {finishRead(nil)}
    guard published != board.changeCount else {return}
    cancelReads()
    published=board.changeCount
    if publish() {lastWrite=published}
    else {message="This copy is available only in Native."}
}

private func packet(_ name:String,_ most:Int=4*1024*1024)->ArraySlice<UInt8>? {
    let fd=open("/run/clipboard/"+name,O_RDONLY|O_NOFOLLOW|O_CLOEXEC)
    guard fd>=0 else {return nil}
    defer {_=close(fd)}
    let size=lseek(fd,0,SEEK_END)
    guard size>0,size<=most,lseek(fd,0,SEEK_SET)==0 else {return nil}
    var bytes=[UInt8](repeating:0,count:size)
    guard read(fd,&bytes,size)==size else {return nil}
    return bytes[...]
}
private func header(_ bytes:inout ArraySlice<UInt8>)->[String] {
    guard let line=bytes.prefix(256).firstIndex(of:10) else {return []}
    defer {bytes=bytes[(line+1)...]}
    return String(decoding:bytes[..<line],as:UTF8.self).split(separator:" ").map(String.init)
}

/// The service asks for a representation only when a receiver actually requests its MIME type.
func provideClipboard() {
    guard var bytes=packet("provide",256) else {return}
    let fields=header(&bytes)
    guard fields.count==3,let revision=Int(fields[0]),revision==board.changeCount,let number=Int(fields[1]) else {return}
    board.loadData(forType:PasteboardType(fields[2])){data in
        guard board.changeCount==revision else {return}
        let value=data.flatMap{$0.count<=limit ? $0:nil}
        _=send("supply",Array("\(revision) \(number) \(value == nil ? 0:1)\n".utf8)+(value ?? []))
    }
}

private struct Read {
    let number:Int,type:PasteboardType,reply:PasteboardItem.Reply
    var until=0.0
}
private var reads=[Read](),serial=0
private func request(_ type:PasteboardType,_ version:Int,_ reply:@escaping PasteboardItem.Reply) {
    guard remote==version,board.changeCount==published,reads.count<32 else {reply(nil);return}
    serial+=1
    reads.append(Read(number:serial,type:type,reply:reply))
    if reads.count==1 {startRead()}
}
private func startRead() {
    guard let next=reads.first,next.until==0 else {return}
    reads[0].until=frame_time()+6
    writer.asyncAfter(deadline:.now()+6.05){pixels_ready()}
    if !send("read",Array("\(remote) \(next.number) \(next.type.rawValue)".utf8)) {finishRead(nil)}
}
private func finishRead(_ data:[UInt8]?) {
    let next=reads.removeFirst()
    next.reply(data)
    startRead()
}
private func cancelReads() {
    let old=reads
    reads=[]
    for next in old {next.reply(nil)}
}
func clipboardAnswer() {
    guard let next=reads.first,var bytes=packet("answer",64*1024*1024+256) else {return}
    let fields=header(&bytes)
    guard fields.count==3,Int(fields[0])==remote,Int(fields[1])==next.number else {return}
    finishRead(fields[2]=="1" ? Array(bytes):nil)
    dirty()
}

func receiveClipboard() {
    guard published==board.changeCount,var bytes=packet("status") else {return}
    let fields=header(&bytes)
    guard fields.count==3,let version=Int(fields[1]),version>remote,Int(fields[2])==lastWrite else {return}
    remote=version
    if fields[0]=="failed" {message="This copy is available only in Native.";dirty();return}
    var item=PasteboardItem(),paths=[String]()
    while !bytes.isEmpty {
        let row=header(&bytes)
        guard row.count==2,let n=Int(row[1]),n >= -1,n<=bytes.count else {return}
        let type=PasteboardType(row[0])
        if n == -1 {
            item.setDeferredRead(forType:type){reply in request(type,version,reply)}
        } else {
            let data=Array(bytes.prefix(n));bytes=bytes.dropFirst(n)
            if type == .filePath {
                paths=String(decoding:data,as:UTF8.self).split(separator:"\n").map(String.init)
            } else {item.setData(data,forType:type)}
        }
    }
    if !paths.isEmpty {refreshNativeFiles();copyFiles(paths)}
    else {board.writeObjects(item.types.isEmpty ? []:[item])}
    published=board.changeCount
    plain=""
    cancelReads()
    dirty()
}
