import Dispatch

/// Only the worker writes the staging tree. Only Finder can publish a completed result.
public final class FilePreparation: @unchecked Sendable {
    private static let queue=DispatchQueue(label:"Pacific.fileCopies",qos:.utility)
    private let lock=DispatchSemaphore(value:1)
    private var stopped=false,bytes=0,result:Result<FileCopy,FileProblem>?

    public init(_ volume:NativeVolume,_ path:String,into folder:String) {
        Self.queue.async { [self] in
            let outcome:Result<FileCopy,FileProblem>
            do throws(FileProblem) {
                let copy=try FileCopy(volume,path,into:folder)
                while true {
                    lock.wait()
                    let cancelled=stopped
                    bytes=copy.done
                    lock.signal()
                    if cancelled {return}
                    if try copy.step() {break}
                }
                outcome = .success(copy)
            } catch {outcome = .failure(error)}
            lock.wait()
            if !stopped {result=outcome}
            lock.signal()
        }
    }
    public var progress:Int {
        lock.wait();defer {lock.signal()}
        return bytes
    }
    public func take() throws(FileProblem)->FileCopy? {
        lock.wait();defer {result=nil;lock.signal()}
        return try result?.get()
    }
    public func cancel() {
        lock.wait();stopped=true;let pending=result;result=nil;lock.signal()
        if case .success(let copy)=pending {copy.discard()}
    }
}
