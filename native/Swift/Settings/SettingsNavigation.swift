enum SettingsNavigation {
    static let general = [
        ["about","update","storage","report"],
        ["datetime","language","sharing","screenshots"],
        ["apps","defaults","login","extensions"]
    ]
    static let compatibility = ["windows","games"]

    static func parent(_ key:String)->String {
        if key=="customize" || general.contains(where:{$0.contains(key)}) {return "general"}
        if key=="appaccess" || compatibility.contains(key) {return "apps"}
        switch key {
        case "systemfont":return "appearance"
        case "docktheme":return "dock"
        case "logo":return "menubar"
        case "email":return "users"
        case "shortcuts":return "keyboard"
        case "firewall","traffic":return "network"
        default:return key
        }
    }
    static func root(_ key:String)->String {
        let id=parent(key)
        return key==id ? key:root(id)
    }
    static func sidebar(_ panes:[[String]])->[[String]] {
        var rows=[[String]](),gap=false
        for row in panes {
            guard let key=row.first,row.count>=3 else {gap = !rows.isEmpty;continue}
            guard parent(key)==key else {continue}
            if gap {rows.append(["-"]);gap=false}
            rows.append(row)
        }
        return rows
    }
}
