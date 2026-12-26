import PacificNativeKit
import Glibc

/// The clipboard that Native shares with the other apps. See clipboard_service.py.
private var known=(text:"",styles:[UInt8](),files:[String]())
private let mostText=1024*1024

/// Called with every picture, so texts that are only lent for a moment, as in typeText, never leave Native.
func clipboardTick() {
    let files=fileClip.paths,styles=pasteStyles
    guard pasteboard != known.text || styles != known.styles || files != known.files else {return}
    known=(pasteboard,styles,files)
    guard !pasteboard.isEmpty else {return}
    let marks=files.isEmpty ? TextMarks.runs(pasteboard,styles):""
    let kind=files.isEmpty ? (marks.isEmpty ? "text":"styled"):"files"
    let body=files.isEmpty ? (marks.isEmpty ? "":marks+"\n")+pasteboard:files.joined(separator:"\n")
    sendClipboard(kind,body)
}
func sendClipboard(_ kind:String,_ body:String) {
    let bytes=Array(body.utf8)
    guard bytes.count<=mostText else {message="This text is too large to paste into other apps.";return}
    let fd=open("/run/clipboard/text",O_WRONLY|O_NONBLOCK|O_NOFOLLOW|O_CLOEXEC)
    guard fd>=0 else {return}
    defer {_=close(fd)}
    let packet=Array("\(kind) \(bytes.count)\n".utf8)+bytes
    var sent=0
    while sent<packet.count {
        let count=packet.withUnsafeBytes{write(fd,$0.baseAddress!+sent,packet.count-sent)}
        if count>0 {sent+=count;continue}
        var wait=pollfd(fd:fd,events:Int16(POLLOUT),revents:0)
        guard count<0,errno==EAGAIN || errno==EINTR,poll(&wait,1,300)>0 else {return}
    }
}
/// Something was copied in another app.
func receiveClipboard() {
    guard let fp=fopen("/run/clipboard/status","r") else {return}
    defer {fclose(fp)}
    var bytes=[UInt8](repeating:0,count:4*mostText)
    let count=fread(&bytes,1,bytes.count,fp)
    guard let line=bytes[..<count].firstIndex(of:10) else {return}
    let head=String(decoding:bytes[..<line],as:UTF8.self).split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
    guard head.count==3 else {return}
    switch head[0] {
    case "text":
        let text=String(decoding:bytes[(line+1)..<count],as:UTF8.self)
        pasteboard=text;pasteStyles=TextMarks.styles(text,head[2])
    case "files":
        let names=String(decoding:bytes[(line+1)..<count],as:UTF8.self).split(separator:"\n").map(String.init)
        refreshNativeFiles()
        pasteboard=names.map(NativeVolume.name).joined(separator:"\n");fileClip=(names,false)
    case "picture":
        refreshNativeFiles()
        pasteboard=NativeVolume.name(head[2]);fileClip=([head[2]],false)
    case "clear":pasteboard=""
    default:return
    }
    known=(pasteboard,pasteStyles,fileClip.paths)
    dirty()
}
