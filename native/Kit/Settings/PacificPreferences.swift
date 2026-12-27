import FoundationEssentials
import Glibc

public enum PreferenceError:Error {case unsafeFile, invalidDomain, invalidValue, conflict, unavailable, unsupportedVersion}
private final class DecodeLimit {
    var nodes=8192,bytes=524288
    static let key=CodingUserInfoKey(rawValue:"PacificPreferences.budget")!
}

/// Native property list values. Encode directly into plist types, without enum tags.
public enum PropertyValue:Codable,Equatable,Sendable {
    case string(String),integer(Int),real(Double),boolean(Bool),date(Date),data(Data)
    case array([PropertyValue]),dictionary([String:PropertyValue])

    public init(from decoder:Decoder)throws {
        guard decoder.codingPath.count<=24 else {throw PreferenceError.invalidValue}
        let budget=decoder.userInfo[DecodeLimit.key] as? DecodeLimit
        if let budget=budget {
            budget.nodes-=1
            budget.bytes-=decoder.codingPath.last?.stringValue.utf8.count ?? 0
            guard budget.nodes>=0,budget.bytes>=0 else {throw PreferenceError.invalidValue}
        }
        let v=try decoder.singleValueContainer()
        if let b=try? v.decode(Bool.self) {self = .boolean(b)}
        else if let s=try? v.decode(String.self) {budget?.bytes-=s.utf8.count;self = .string(s)}
        else if let n=try? v.decode(Int.self) {self = .integer(n)}
        else if let f=try? v.decode(Double.self),f.isFinite {self = .real(f)}
        else if let d=try? v.decode(Date.self),d.timeIntervalSince1970.isFinite {self = .date(d)}
        else if let d=try? v.decode(Data.self) {budget?.bytes-=d.count;self = .data(d)}
        else if var list=try? decoder.unkeyedContainer() {
            var a=[PropertyValue]()
            while !list.isAtEnd {a.append(try list.decode(PropertyValue.self))}
            self = .array(a)
        } else {self = .dictionary(try v.decode([String:PropertyValue].self))}
        if let budget=budget,budget.bytes<0 {throw PreferenceError.invalidValue}
    }
    public func encode(to encoder:Encoder)throws {
        var box=encoder.singleValueContainer()
        guard encoder.codingPath.count<=24 else {throw PreferenceError.invalidValue}
        switch self {
        case .string(let v):try box.encode(v)
        case .integer(let v):try box.encode(v)
        case .boolean(let v):try box.encode(v)
        case .real(let v):guard v.isFinite else {throw PreferenceError.invalidValue};try box.encode(v)
        case .date(let v):guard v.timeIntervalSince1970.isFinite else {throw PreferenceError.invalidValue};try box.encode(v)
        case .data(let v):try box.encode(v)
        case .array(let v):try box.encode(v)
        case .dictionary(let v):try box.encode(v)
        }
    }
}

/// Confine an instance to one queue. All domains are relative to a private directory.
/// Notifications contain changed keys only. Call reload when another process commits.
public final class PacificPreferences {
    public typealias Values=[String:PropertyValue]
    public static let domains=["global","desktop","appearance","windowmanager","menubar","dock","display","input","power","network","compositor","notifications","launcher","services","privacy","finder","weather","camera","sound","activity"].map{"org.pacific."+$0}
    public static let limit=262144
    private let directory:Int32
    private var cache=[String:Values]()
    public var changed:((String,Set<String>)->Void)?
    public var defaults=Values(),overrides=Values()
    // Swift's decoder accepts exact whole-number reals as integers. Retain
    // those paths so a saved 1.0 round-trips as a real in either encoding.
    private struct Envelope:Codable {let version:Int;let values:Values;let integralReals:[String]?}
    private static func numbers(_ v:PropertyValue,_ path:String,_ hints:Set<String>?,_ found:inout [String],_ depth:Int=0)->PropertyValue {
        if depth>=24 {return v}
        switch v {
        case .real(let r):
            if Int(exactly:r) != nil {found.append(path)}
        case .integer(let n) where hints?.contains(path)==true:return .real(Double(n))
        case .array(let values):
            return .array(values.enumerated().map{numbers($0.element,path+"/a"+String($0.offset),hints,&found,depth+1)})
        case .dictionary(let values):
            var result=Values()
            for (key,child) in values {
                result[key]=numbers(child,path+"/k"+String(key.utf8.count)+":"+key,hints,&found,depth+1)
            }
            return .dictionary(result)
        default:break
        }
        return v
    }

    public init(root:String)throws {
        let flags=O_RDONLY|O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC
        let rootFD=open(root,flags)
        guard rootFD>=0 else {throw PreferenceError.unavailable}
        defer {close(rootFD)}
        _=mkdirat(rootFD,"Preferences",0o700)
        let fd=openat(rootFD,"Preferences",flags)
        guard fd>=0 else {throw PreferenceError.unsafeFile}
        var st=stat()
        guard fstat(fd,&st)==0,st.st_uid==geteuid(),st.st_mode & 0o077==0 else {
            close(fd);throw PreferenceError.unsafeFile
        }
        directory=fd
    }
    deinit {close(directory)}
    private func filename(_ domain:String)throws->String {
        guard domain.utf8.count<=128,domain.hasPrefix("org.pacific."),!domain.hasSuffix("."),!domain.contains(".."),
              domain.utf8.allSatisfy({(65...90).contains($0) || (97...122).contains($0) || (48...57).contains($0) || $0==45 || $0==46})
              else {throw PreferenceError.invalidDomain}
        return domain+".plist"
    }
    private func read(_ name:String)throws->Values {
        let fd=openat(directory,name,O_RDONLY|O_NOFOLLOW|O_CLOEXEC|O_NONBLOCK)
        if fd<0 && errno==ENOENT {return [:]}
        guard fd>=0 else {throw PreferenceError.unsafeFile}
        defer {close(fd)}
        var st=stat()
        guard fstat(fd,&st)==0,st.st_uid==geteuid(),st.st_mode & S_IFMT==S_IFREG,st.st_mode & 0o077==0,
              st.st_nlink==1,(1...Self.limit).contains(st.st_size) else {throw PreferenceError.unsafeFile}
        var bytes=Data(count:st.st_size+1)
        let n=bytes.withUnsafeMutableBytes {Glibc.read(fd,$0.baseAddress,$0.count)}
        guard n==st.st_size else {throw PreferenceError.unsafeFile}
        bytes.removeLast()
        return try Self.decode(bytes)
    }
    public static func decode(_ bytes:Data)throws->Values {
        guard bytes.count<=limit else {throw PreferenceError.invalidValue}
        let decoder=PropertyListDecoder()
        decoder.userInfo[DecodeLimit.key]=DecodeLimit()
        let file=try decoder.decode(Envelope.self,from:bytes)
        guard file.version==1 else {throw PreferenceError.unsupportedVersion}
        if let fields=file.integralReals {
            var unused=[String]()
            guard case .dictionary(let values)=numbers(.dictionary(file.values),"",Set(fields),&unused) else {throw PreferenceError.invalidValue}
            return values
        }
        return file.values
    }
    public static func encode(_ values:Values,xml:Bool=false)throws->Data {
        let encoder=PropertyListEncoder()
        encoder.outputFormat=xml ? .xml:.binary
        var hints=[String]()
        _=numbers(.dictionary(values),"",nil,&hints)
        let data=try encoder.encode(Envelope(version:1,values:values,integralReals:hints.isEmpty ? nil:hints.sorted()))
        guard data.count<=limit,try decode(data)==values else {throw PreferenceError.invalidValue}
        return data
    }
    public func values(_ domain:String)throws->Values {
        if let found=cache[domain] {return found}
        let current=try read(filename(domain))
        cache[domain]=current
        return current
    }
    public func value(_ key:String,in domain:String)throws->PropertyValue? {
        if let override=overrides[key] {return override}
        if let local=try values(domain)[key] {return local}
        return try values("org.pacific.global")[key] ?? defaults[key]
    }
    public func reload(_ domain:String)throws {
        let current=try read(filename(domain))
        publish(current,domain)
    }
    private func publish(_ values:Values,_ domain:String) {
        let old=cache[domain] ?? [:]
        cache[domain]=values
        let keys=Set(old.keys).union(values.keys).filter{values[$0] != old[$0]}
        if !keys.isEmpty {changed?(domain,keys)}
    }
    public func update(_ domain:String,xml:Bool=false,create:Bool=false,_ edit:(inout Values)throws->Void)throws {
        let name=try filename(domain)
        let result:Values=try {
            guard lockfForDirectory(directory) else {throw PreferenceError.unavailable}
            defer {_=fileLock(directory,LOCK_UN)}
            let previous=try read(name)
            var next=previous
            try edit(&next)
            guard next != previous || (create && faccessat(directory,name,F_OK,AT_SYMLINK_NOFOLLOW) != 0 && errno==ENOENT) else {return previous}
            let data=try Self.encode(next,xml:xml)
            let temp=".pending-"+String(UInt64.random(in:1...UInt64.max))
            let fd=openat(directory,temp,O_CREAT|O_EXCL|O_NOFOLLOW|O_WRONLY|O_CLOEXEC,0o600)
            guard fd>=0 else {throw PreferenceError.unavailable}
            defer {close(fd);unlinkat(directory,temp,0)}
            try data.withUnsafeBytes {buffer in
                var i=0
                while i<buffer.count {
                    let count=Glibc.write(fd,buffer.baseAddress!+i,buffer.count-i)
                    guard count>0 else {throw PreferenceError.unavailable}
                    i+=count
                }
            }
            guard fsync(fd)==0,renameat(directory,temp,directory,name)==0,fsync(directory)==0 else {throw PreferenceError.unavailable}
            return next
        }()
        publish(result,domain)
    }
}
