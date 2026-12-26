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
    public static func endings(_ key:String)->Set<String> {
        switch key {
        case "text":return ["txt","md"]
        case "images":return ["png","jpg","jpeg"]
        case "browser":return ["htm","html"]
        default:return []
        }
    }
    public func selection(outside:Set<String>,quick:Bool,manager:String?)->String {
        if key=="folders" {return manager ?? "finder"}
        if key=="text" || key=="images" {
            let used=outside.intersection(Self.endings(key))
            if used.isEmpty {return key=="images" || quick ? "quick":"editor"}
            if let choice=choices.first(where:{$0.id==current}),choice.endings != used {return "mixed"}
        }
        return mixed ? "mixed":current
    }
}
