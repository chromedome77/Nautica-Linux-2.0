import FoundationEssentials

public struct NativeRelease {
    public let version,build,developer:String
    public var package:String {version+"-"+build}
    public var details:String {"Nautica OS Native\nVersion "+version+" (Build "+build+")\n"+developer}
    private let numbers:[Int]

    public init?(_ data:Data) {
        struct Info:Decodable {
            let CFBundleIdentifier,CFBundleShortVersionString,CFBundleVersion,CFBundleDeveloperName:String
        }
        func parts(_ value:String)->[Int]? {
            guard (1...24).contains(value.utf8.count),value.utf8.allSatisfy({(48...57).contains($0) || $0==46}) else {return nil}
            let fields=value.split(separator:".",omittingEmptySubsequences:false)
            let numbers=fields.compactMap{Int($0)}
            return fields.count==numbers.count ? numbers:nil
        }
        guard data.count<32768,let info=try? PropertyListDecoder().decode(Info.self,from:data),
              info.CFBundleIdentifier=="org.pacific.desktop",
              let release=parts(info.CFBundleShortVersionString),release.count==3,
              let revision=parts(info.CFBundleVersion),(1...2).contains(revision.count),
              !info.CFBundleDeveloperName.isEmpty else {return nil}
        version=info.CFBundleShortVersionString
        build=info.CFBundleVersion
        developer=info.CFBundleDeveloperName
        numbers=release+revision
    }

    public func newer(than other:Self)->Bool {other.numbers.lexicographicallyPrecedes(numbers)}
    public static func read(_ path:String)->Self? {
        (try? Data(contentsOf:URL(fileURLWithPath:path))).flatMap(Self.init)
    }
    // The login binds this file alongside the executable. A package update replaces the copy under /usr.
    public static let running=read("/opt/pacific-native/Info.plist")
}

extension Metric {
    public static let nativeVersion=NativeRelease.running?.package ?? "Unavailable"
}
