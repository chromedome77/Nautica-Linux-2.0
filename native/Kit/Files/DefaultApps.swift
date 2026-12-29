/// Only the host knows desktop entries. Native handles its own viewers before asking the host.
public struct DefaultApp {
    public struct Choice {
        public let id:String,name:String,endings:Set<String>
    }
    public let key:String,current:String,mixed:Bool,changed:Bool,choices:[Choice]
    public static func catalogue(_ rows:[[String]])->[String:DefaultApp] {
        var result=[String:DefaultApp]()
        for row in rows where row.count==5 && row[0]=="category" {
            let key=row[1]
            let choices=rows.compactMap { item -> Choice? in
                guard item.count==5,item[0]=="choice",item[1]==key,item[2].hasSuffix(".desktop"),!item[3].isEmpty else {return nil}
                return Choice(id:item[2],name:item[3],endings:Set(item[4].split(separator:"|").map(String.init)))
            }
            result[key]=DefaultApp(key:key,current:row[2],mixed:row[3]=="mixed",changed:row[4]=="1",choices:choices)
        }
        return result
    }
    public static func fileExtension(_ value:String)->String? {
        let ext=(value.hasPrefix(".") ? String(value.dropFirst()):value).lowercased()
        func alphaNumeric(_ c:UInt8)->Bool {(97...122).contains(c) || (48...57).contains(c)}
        guard let first=ext.utf8.first,alphaNumeric(first),ext.utf8.count<=32,
              ext.utf8.allSatisfy({alphaNumeric($0) || $0==95 || $0==43 || $0==45}) else {return nil}
        return ext
    }
    public static func endings(_ key:String)->Set<String> {
        switch key {
        case "text":return Markdown.extensions.union(["txt"])
        case "pdf":return ["pdf"]
        case "images":return LaunchServices.standard.extensions(for:"local.pacific.Preview").union(["png","jpg","jpeg"])
        case "browser":return ["htm","html"]
        case "music":return NativeVolume.audioTypes
        case "video":return NativeVolume.videoTypes
        default:return []
        }
    }
    public func selection(outside:Set<String>,quick:Bool,manager:String?)->String {
        if key=="folders" {return manager ?? "finder"}
        if key=="music" || key=="video" || key=="text" || key=="pdf" || key=="images" {
            let used=outside.intersection(Self.endings(key))
            if used.isEmpty {
                if key=="music" || key=="video" {return "player"}
                return key != "text" || quick ? "quick":"editor"
            }
            if let choice=choices.first(where:{$0.id==current}),choice.endings != used {return "mixed"}
        }
        return mixed ? "mixed":current
    }
}
