import Dispatch
import Glibc

/// One decode at a time per queue. Only the render thread uploads textures.
final class ImageDecoder: @unchecked Sendable {
    final class Picture {
        let index:Int
        let width,height:Int32
        let bytes:UnsafeMutablePointer<UInt8>?
        init(_ index:Int, thumbnail:Bool, path:String="") {
            self.index=index
            var w:Int32=0,h:Int32=0
            bytes=picture(Int32(index),&w,&h,thumbnail ? 1:0,index>=120 ? volume.openImage(path):-1)
            width=w; height=h
        }
        deinit { free(bytes) }
    }
    private let queue:DispatchQueue
    private let lock=DispatchSemaphore(value:1)
    private let thumbnail:Bool
    private var result:Picture?
    // This flag is only accessed on the event loop, never the worker.
    private(set) var busy=false
    init(thumbnail:Bool) {
        self.thumbnail=thumbnail
        queue=DispatchQueue(label:thumbnail ? "Pacific.thumbnails":"Pacific.wallpaper",
                            qos:thumbnail ? .utility:.userInitiated)
    }
    func request(_ index:Int,path:String="") {
        guard !busy else {return}
        busy=true
        queue.async { [self] in
            let image=Picture(index,thumbnail:thumbnail,path:path)
            lock.wait()
            result=image
            lock.signal()
            pixels_ready()
        }
    }
    func take()->Picture? {
        guard busy else {return nil}
        lock.wait()
        let item=result
        result=nil
        lock.signal()
        if item != nil {busy=false}
        return item
    }
}
