@main struct SearchTests {
    static func main() {
        var rows=[[String]]()
        while let line=readLine() {rows.append(line.split(separator:"\t").map(String.init))}
        let search=SettingsSearch(rows)
        for row in rows where row.count>=3 {
            precondition(search.matches(row[1]).first?.row==row,row[1])
        }
        for (term,id) in [("LAN sharing","sharing"),("SSH tunnel","sharing"),("Profile picture","users"),("avatar","users"),("Auto clear caches","storage"),("Largest folders","storage"),("Folder sizes","storage"),("Partitions","storage"),("partition editor","storage"),("App Permissions","appaccess"),("Internet only","appaccess"),("direct GPU","appaccess"),("network access","appaccess"),("OptiX","appaccess"),("pacman","update"),("paused updates","update"),("uninstall","apps"),("WiFi","wifi"),(" WI-FI password ","wifi"),("Date and Time","datetime"),
                          ("DPI","displays"),("Larger Text","displays"),("More Space","displays"),("System font","appearance"),("Text size","appearance"),("Font weight","appearance"),("Noto Serif","appearance"),("Widget theme","appearance"),("Ink widgets","appearance"),("Spotlight theme","appearance"),("dark MODE","appearance"),("neutral frame","appearance"),("stroke","appearance"),("acrylic transparency","appearance"),("gradient logo","logo"),("size dock","dock"),("default browser","defaults"),
                          ("menu bar transparency","menubar"),("menu bar opacity","menubar"),("menu bar blur","menubar"),("Control Center","controlcenter"),("solid colors","wallpaper"),("background","wallpaper"),("system report","about"),("nextdns","vpn"),("control d","vpn"),("gmail","email"),("logo","logo"),("firewall","firewall"),("Auto Resolve","traffic")] {
            precondition(search.matches(term).first?.row[0]==id,term)
        }
        for module in SettingsModule.all {
            let partial=SettingsSearch(rows,hidden:[module.hideKey])
            precondition(search.matches(module.title).first?.row[0]==module.pane)
            precondition(!partial.matches(module.title).contains{$0.row[0]==module.pane})
            precondition(partial.matches("Disk space").first?.row[0]=="storage")
        }
        let expanded=rows+[["newpane","Example Pane","ff0000"]]
        let full=SettingsCatalog(expanded,removed:"",tools:[])
        precondition(full.sidebar.last?.first=="newpane")
        precondition(full.search.matches("Customize Settings").first?.row.first=="general")
        let some=SettingsCatalog(expanded,removed:"network,storage,apps,newpane,general",tools:[])
        precondition(some.hidden==["network","storage","apps","newpane"])
        precondition(some.visible.contains{$0[0]=="general"} && !some.general.joined().contains("storage"))
        for id in ["network","firewall","traffic","storage","apps","appaccess","games","windows","newpane"] {
            precondition(!some.visible.contains{$0[0]==id} && !some.sidebar.contains{$0.first==id})
        }
        precondition(!some.search.matches("Bootable USB").contains{$0.row[0]=="storage"})
        let keys=full.choices.flatMap{$0.1.map{$0[0]}}
        let empty=SettingsCatalog(expanded,removed:keys.joined(separator:","),tools:[])
        precondition(empty.general.isEmpty && empty.sidebar.map{$0[0]}==["general"])
        precondition(SettingsCatalog(rows,removed:"newpane",tools:[]).hidden.isEmpty)
        let sidebar=SettingsNavigation.sidebar(rows).map{$0[0]}
        let nested=SettingsNavigation.general.flatMap{$0}.filter{$0 != "report"}
        precondition(nested.contains("screenshots") && Set(nested).count==nested.count)
        for id in nested {
            precondition(rows.contains{$0.first==id} && !sidebar.contains(id) && SettingsNavigation.parent(id)=="general",id)
        }
        precondition(sidebar.last != "-" && sidebar.first != "-" && !zip(sidebar,sidebar.dropFirst()).contains{$0=="-" && $1=="-"})
        for id in ["general","keyboard","dock","notifications","wallpaper"] {precondition(sidebar.contains(id))}
        for term in ["print screen","screen capture","remember last selection","screenshot timer","screenshots clipboard"] {
            precondition(search.matches(term).first?.row[0]=="screenshots",term)
        }
        for (id,root) in [("appaccess","general"),("games","general"),("windows","general"),("defaults","general"),("shortcuts","keyboard"),("email","users"),("logo","menubar"),("docktheme","dock"),("systemfont","appearance")] {
            precondition(!sidebar.contains(id) && SettingsNavigation.root(id)==root && sidebar.contains(root))
        }
        let mic=search.matches("microphone")
        precondition(mic.map{$0.row[0]}==["sound","privacy"] && mic[1].detail=="Microphone permissions")
        for term in ["","  ","---","no such setting"] {precondition(search.matches(term).isEmpty)}
        print("Passed settings titles, nested pages, related terms, ranking and empty results.")
    }
}
