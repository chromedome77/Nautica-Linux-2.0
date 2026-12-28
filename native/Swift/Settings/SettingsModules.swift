// Optional destinations share visibility and search across Settings and Spotlight.
struct SettingsModule {
    let pane:String,title:String,hideKey:String,topics:String
    static let partitions=SettingsModule(pane:"storage",title:"Disks & Partitions",hideKey:"hidePartitions",topics:"Disk Utility|Partition editor|Format disk")
    static let bootUSB=SettingsModule(pane:"storage",title:"Create Boot USB",hideKey:"hideBootUSB",topics:"Bootable USB|USB installer|Flash drive|ISO image|Recovery media")
    static let all=[partitions,bootUSB]

    static func topics(for pane:String,hidden:Set<String>)->[String] {
        all.filter{$0.pane==pane && !hidden.contains($0.hideKey)}.flatMap{[$0.title]+$0.topics.split(separator:"|").map(String.init)}
    }
}

// Visibility affects discovery only. The General page and direct links remain reachable.
struct SettingsCatalog {
    let sidebar:[[String]],general:[[String]],visible:[[String]]
    let choices:[(String,[[String]])],hidden:Set<String>
    let search:SettingsSearch
    init(_ rows:[[String]],removed:String,tools:Set<String>) {
        let pages=rows.filter{$0.count>=3}
        let sidebarChoices=SettingsNavigation.sidebar(rows).filter{$0.count>=3 && $0[0] != "general"}
        let generalChoices=SettingsNavigation.general.joined().compactMap { id in
            id=="report" ? ["report","System Report","647589"]:pages.first{$0[0]==id}
        }
        choices=[("Sidebar",sidebarChoices),("General",generalChoices)]
        let optional=Set((sidebarChoices+generalChoices).map{$0[0]})
        let omitted=optional.intersection(removed.split(separator:",").map(String.init))
        hidden=omitted
        func included(_ id:String)->Bool {
            let parent=SettingsNavigation.parent(id)
            return !omitted.contains(id) && (parent==id || included(parent))
        }
        let filtered=rows.filter{$0.count<3 || included($0[0])}
        sidebar=SettingsNavigation.sidebar(filtered)
        general=SettingsNavigation.general.map{$0.filter{optional.contains($0) && included($0)}}.filter{!$0.isEmpty}
        visible=filtered.filter{$0.count>=3}
        search=SettingsSearch(visible,hidden:tools)
    }
}
