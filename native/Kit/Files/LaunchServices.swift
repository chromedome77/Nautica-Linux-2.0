import FoundationEssentials

/// A declaration chooses a viewer. File access and the right to run code stay with the services.
public struct LaunchServices {
    private struct Registry:Decodable {
        struct Entry:Decodable {
            let LSHandlerContentType:String
            let LSHandlerRoleViewer,LSHandlerRoleEditor:String?
            let CFBundleTypeExtensions:[String]
        }
        let LSHandlers:[Entry]
    }
    private var byExtension=[String:String]()
    public static let standard=read("icons/LaunchServices.plist") ?? LaunchServices()
    public static func read(_ path:String)->LaunchServices? {
        guard let bytes=try? Data(contentsOf:URL(fileURLWithPath:path)),bytes.count<=65536,
              let registry=try? PropertyListDecoder().decode(Registry.self,from:bytes),!registry.LSHandlers.isEmpty else {return nil}
        var result=LaunchServices(),types=Set<String>()
        for item in registry.LSHandlers {
            guard types.insert(item.LSHandlerContentType).inserted,
                  let app=item.LSHandlerRoleEditor ?? item.LSHandlerRoleViewer,!app.isEmpty,
                  !item.CFBundleTypeExtensions.isEmpty else {return nil}
            for ext in item.CFBundleTypeExtensions {
                guard ext.split(separator:".",omittingEmptySubsequences:false).allSatisfy({DefaultApp.fileExtension(String($0))==String($0)}),
                      result.byExtension.updateValue(app,forKey:ext)==nil else {return nil}
            }
        }
        return result
    }
    public func handler(_ name:String)->String? {
        let parts=NativeVolume.name(name).lowercased().split(separator:".",omittingEmptySubsequences:false)
        for n in 1..<max(1,parts.count) {
            if let app=byExtension[parts[n...].joined(separator:".")] {return app}
        }
        return nil
    }
    public func extensions(for app:String)->Set<String> {Set(byExtension.compactMap{$0.value==app ? $0.key:nil})}
}
