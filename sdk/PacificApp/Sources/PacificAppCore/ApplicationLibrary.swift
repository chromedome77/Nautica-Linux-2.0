import Foundation
import Glibc

/// Keep each app in the home it actually runs in, even when the sandbox remaps HOME.
public struct ApplicationLibrary {
    public let preferences, support, caches, logs, savedState: URL

    public init(_ identifier:String, home: URL = FileManager.default.homeDirectoryForCurrentUser) throws {
        guard identifier.utf8.count <= 200, identifier.contains("."),
              identifier.split(separator:".",omittingEmptySubsequences:false).allSatisfy({ !$0.isEmpty && $0.utf8.allSatisfy {
                  (65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0==45 || $0==95
              }}) else {throw CocoaError(.fileWriteInvalidFileName)}
        func folder(_ base:Int32,_ name:String)throws->Int32 {
            if mkdirat(base,name,0o700) != 0 && errno != EEXIST {throw CocoaError(.fileWriteNoPermission)}
            let fd=openat(base,name,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
            guard fd>=0 else {throw CocoaError(.fileReadNoPermission)}
            return fd
        }
        let root=open(home.path,O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC)
        guard root>=0 else {throw CocoaError(.fileReadNoPermission)}
        defer {close(root)}
        let library=try folder(root,"Library")
        defer {close(library)}
        let url=home.appendingPathComponent("Library")
        func location(_ name:String)throws->URL {
            let fd=try folder(library,name)
            defer {close(fd)}
            close(try folder(fd,identifier))
            return url.appendingPathComponent(name).appendingPathComponent(identifier)
        }
        support=try location("Application Support")
        caches=try location("Caches")
        logs=try location("Logs")
        savedState=try location("Saved Application State")
        let prefs=try folder(library,"Preferences"), filename=identifier+".plist"
        defer {close(prefs)}
        preferences=url.appendingPathComponent("Preferences").appendingPathComponent(filename)
        // A competing first launch or an update must never erase existing settings.
        let raw=try PropertyListSerialization.data(fromPropertyList:[String:String](),format:.xml,options:0)
        let tmp="."+UUID().uuidString
        let fd=openat(prefs,tmp,O_CREAT|O_EXCL|O_WRONLY|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard fd>=0 else {throw CocoaError(.fileWriteNoPermission)}
        defer {close(fd);unlinkat(prefs,tmp,0)}
        guard raw.withUnsafeBytes({write(fd,$0.baseAddress,$0.count)})==raw.count,
              linkat(prefs,tmp,prefs,filename,0)==0 || errno==EEXIST else {throw CocoaError(.fileWriteUnknown)}
        var meta=stat()
        guard fstatat(prefs,filename,&meta,AT_SYMLINK_NOFOLLOW)==0,meta.st_mode & S_IFMT==S_IFREG,
              meta.st_uid==geteuid() else {throw CocoaError(.fileReadNoPermission)}
    }
}
