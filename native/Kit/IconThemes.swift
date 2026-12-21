/// Stable names shared by the desktop, Finder and the picker. A preference can
/// select a pack for a role, never a path, command or different application's role.
public enum IconPack:String,CaseIterable,Sendable {
    case whiteSur="WhiteSur",mojave="McMojave-circle",tela="Tela-circle"
    public var title:String {
        switch self {
        case .whiteSur:return "WhiteSur"
        case .mojave:return "McMojave Circle"
        case .tela:return "Tela Circle"
        }
    }
    public func asset(_ role:IconRole)->String {"set-"+rawValue+"-"+role.rawValue}
}

public enum IconRole:String,CaseIterable,Sendable {
    case finder,launcher,terminal,pictures,textedit,math,settings,weather,widgets,about,details,iconpreview
    case folder,downloads,desktop,documents,music,videos,picturesFolder="pictures-folder",file,trash
    public var title:String {
        switch self {
        case .finder:return "Finder"
        case .launcher:return "Applications"
        case .terminal:return "Terminal"
        case .pictures:return "Pictures"
        case .textedit:return "TextEdit"
        case .math:return "Calculator"
        case .settings:return "Settings"
        case .weather:return "Weather"
        case .widgets:return "Widgets"
        case .about:return "About"
        case .details:return "System Report"
        case .iconpreview:return "Icon Preview"
        case .folder:return "Folder"
        case .downloads:return "Downloads"
        case .desktop:return "Desktop"
        case .documents:return "Documents"
        case .music:return "Music"
        case .videos:return "Videos"
        case .picturesFolder:return "Pictures"
        case .file:return "Document"
        case .trash:return "Trash"
        }
    }
    public static let apps=Array(allCases.prefix(12)),files=Array(allCases.dropFirst(12))
}

public struct IconSelection:Equatable,Sendable {
    public var pack:IconPack?
    public var overrides=[IconRole:IconPack]()
    public init(_ values:[String:String]=[:]) {
        pack=values["iconTheme"].flatMap(IconPack.init(rawValue:))
        for role in IconRole.allCases {
            overrides[role]=values["icon."+role.rawValue].flatMap(IconPack.init(rawValue:))
        }
    }
    public var preferences:[String:String] {
        var values=[String:String]()
        values["iconTheme"]=pack?.rawValue
        for (key,value) in overrides {values["icon."+key.rawValue]=value.rawValue}
        return values
    }
    public func theme(_ role:IconRole,system:IconPack)->IconPack {overrides[role] ?? pack ?? system}
    public func assets(system:IconPack)->[String:String] {
        Dictionary(uniqueKeysWithValues:IconRole.allCases.map {($0.rawValue,theme($0,system:system).asset($0))})
    }
}

public struct IconPreviewLayout {
    public let window:Box,sidebar:Box,grid:Box,inspector:Box,footer:Box
    public init(_ b:Box) {
        window=b
        let left=min(210,max(176,b.w/4)),width=b.w-left
        sidebar=b.child(0,0,left,b.h)
        footer=b.child(left,b.h-56,width,56)
        inspector=b.child(left+16,b.h-133,width-32,76)
        grid=b.child(left+16,62,width-32,b.h-203)
    }
    public func cell(_ index:Int)->Box {
        let x=index%4,y=index/4
        return grid.child(x*grid.w/4,y*grid.h/3,(x+1)*grid.w/4-x*grid.w/4,(y+1)*grid.h/3-y*grid.h/3)
    }
}
