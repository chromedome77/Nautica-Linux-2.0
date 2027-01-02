import Dispatch
import FoundationEssentials
import Glibc
import PacificNativeKit

// Snapshot decoded pixels in the private clipboard folder. Only publish if no newer copy took the seat.
private let copyLock=DispatchSemaphore(value:1)
private var copiedPicture:(name:String,revision:Int)?
private(set) var copyingPicture=false
private var stagedCopies=[String:FileRevision]()
func copyPicture(_ index:Int,path:String) {
    guard !copyingPicture else {return}
    let revision=Pasteboard.general.changeCount
    let stamp=String(cString:clock_text("Pasted %Y-%m-%d %H.%M.%S"))
    let name=stamp+" "+String(UUID().uuidString.prefix(8)).lowercased()+".png"
    copyingPicture=true
    DispatchQueue.global(qos:.userInitiated).async {
        let image=ImageDecoder.Picture(index,thumbnail:false,path:path)
        let ok=image.bytes.map{write_png("Clipboard",name,$0,image.width,image.height,0) != 0} ?? false
        copyLock.wait();copiedPicture=(ok ? name:"",revision);copyLock.signal()
        pixels_ready()
    }
}
func finishPictureCopy() {
    if copyingPicture {
        copyLock.wait();let result=copiedPicture;copiedPicture=nil;copyLock.signal()
        if let result {
            copyingPicture=false
            let path="Clipboard/"+result.name
            guard !result.name.isEmpty,let revision=volume.revision(path) else {
                complain("Couldn’t copy this picture as a PNG up to 64 MB.");return
            }
            stagedCopies[result.name]=revision
            if result.revision==Pasteboard.general.changeCount {copyFiles([path])}
        }
    }
    guard !stagedCopies.isEmpty,fileJob==nil else {return}
    for (name,revision) in stagedCopies where !fileClip.paths.contains("Clipboard/"+name) {
        stagedCopies[name]=nil
        guard volume.revision("Clipboard/"+name)==revision else {continue}
        let dir=open("/run/native-data/Clipboard",O_DIRECTORY|O_RDONLY|O_NOFOLLOW|O_CLOEXEC)
        if dir>=0 {_=unlinkat(dir,name,0);close(dir)}
    }
}
