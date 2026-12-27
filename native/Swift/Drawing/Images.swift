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
            bytes=picture(Int32(index),&w,&h,thumbnail ? 1:0,index<120 ? -1:path.hasPrefix(lookFolder) ? open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC):volume.openImage(path))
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

/// Previews that the camera service has written. Two at a time, and only the render thread uploads them.
final class PhotoLoader: @unchecked Sendable {
    final class Item {
        let path:String,large:Bool,width,height:Int32
        let bytes:UnsafeMutablePointer<UInt8>?
        init(_ path:String,_ limit:Int,_ large:Bool) {
            var w:Int32=0,h:Int32=0
            bytes=photo(path,Int32(limit),&w,&h)
            self.path=path;self.large=large;width=w;height=h
        }
        deinit {free(bytes)}
    }
    private let queue=DispatchQueue(label:"Pacific.photos",qos:.userInitiated,attributes:.concurrent)
    private let lock=DispatchSemaphore(value:1)
    private var finished=[(Int,Item)]()
    // Only the event loop touches these two.
    private var asked=Set<String>(),round=0
    func request(_ path:String,_ limit:Int,large:Bool=false) {
        guard asked.count<3,asked.insert(path).inserted else {return}
        let now=round
        queue.async { [self] in
            let item=Item(path,limit,large)
            lock.wait()
            finished.append((now,item))
            lock.signal()
            pixels_ready()
        }
    }
    func take()->[Item] {
        guard !asked.isEmpty else {return []}
        lock.wait()
        let ready=finished
        finished=[]
        lock.signal()
        let current=ready.filter{$0.0==round}.map{$0.1}
        for item in current {asked.remove(item.path)}
        return current
    }
    func forget() {asked=[];round+=1}
}
