/// Stable names shared by the desktop, Finder and Icon Studio. A preference can
/// select artwork from the package for a role, never a path or a command.
public enum IconPack:String,CaseIterable,Sendable {
    case whiteSur="WhiteSur",mojave="McMojave-circle",tela="Tela-circle"
    public var title:String {
        switch self {
        case .whiteSur:return "WhiteSur"
        case .mojave:return "McMojave Circle"
        case .tela:return "Tela Circle"
        }
    }
    /// Only for roles that are part of the sets.
    public func asset(_ role:IconRole)->String {"set-"+rawValue+"-"+role.rawValue}
}

public struct IconRole:RawRepresentable,Hashable,CaseIterable,Sendable {
    public let rawValue:String,title:String
    private init(_ key:String,_ name:String) {rawValue=key;title=name}
    public static func ==(a:Self,b:Self)->Bool {a.rawValue==b.rawValue}
    public func hash(into hasher:inout Hasher) {hasher.combine(rawValue)}
    public static let finder=Self("finder","Finder")
    public static let launcher=Self("launcher","Applications")
    public static let terminal=Self("terminal","Terminal")
    public static let pictures=Self("pictures","Pictures")
    public static let textedit=Self("textedit","Editor")
    public static let math=Self("math","Calculator")
    public static let settings=Self("settings","Settings")
    public static let weather=Self("weather","Weather")
    public static let widgets=Self("widgets","Widgets")
    public static let about=Self("about","About")
    public static let details=Self("details","System Report")
    public static let iconpreview=Self("iconpreview","Icon Studio")
    public static let folder=Self("folder","Folder")
    public static let downloads=Self("downloads","Downloads")
    public static let desktop=Self("desktop","Desktop")
    public static let documents=Self("documents","Documents")
    public static let music=Self("music","Music")
    public static let videos=Self("videos","Videos")
    public static let picturesFolder=Self("pictures-folder","Pictures")
    public static let file=Self("file","Document")
    public static let trash=Self("trash","Trash")
    public static let stickies=Self("stickies","Stickies")
    public static let imagecapture=Self("imagecapture","Image Capture")
    public static let preview=Self("preview","Preview")
    public static let player=Self("player","Player")
    public static let activity=Self("activity","Activity Monitor")
    public static let care=Self("care","Nautica Care")
    public static let assistant=Self("assistant","Nautica AI")
    public static let browser=Self("browser","Pacific Browser")
    public static let steam=Self("steam","Steam")
    public static let blender=Self("blender","Blender")
    public static let mpv=Self("mpv","mpv")
    public static let citrix=Self("citrix","Citrix Desk")
    public static let photosApp=Self("hybrid-photos","Photos")
    public static let imagecaptureApp=Self("hybrid-imagecapture","Image Capture (GTK)")
    public static let playerApp=Self("hybrid-player","Video Player")
    public static let calculatorApp=Self("hybrid-calculator","Full Calculator")
    public static let extensionFile=Self("extension","Extension")
    public static let disksApp=Self("hybrid-disks","Disk Utility")
    public static let keychainApp=Self("hybrid-keychain","Keychain Access")
    public static let consoleApp=Self("hybrid-console","Console")
    public static let screenshot=Self("screenshot","Screenshot")
    public static let recorder=Self("recorder","Recorder")
    public static let allCases:[Self]=[
        .finder,.launcher,.terminal,.pictures,.textedit,.math,.settings,.weather,
        .widgets,.about,.details,.iconpreview,.folder,.downloads,.desktop,.documents,
        .music,.videos,.picturesFolder,.file,.trash,.stickies,.imagecapture,.preview,
        .player,.activity,.care,.assistant,.browser,.steam,.blender,.mpv,
        .citrix,.photosApp,.imagecaptureApp,.playerApp,.calculatorApp,.extensionFile,.disksApp,.keychainApp,
        .consoleApp,.screenshot,.recorder]
    private static let builtins=Dictionary(uniqueKeysWithValues:allCases.map{($0.rawValue,$0)})
    public var installed:Bool {Self.builtins[rawValue]==nil}
    public init?(rawValue:String) {
        if let role=Self.builtins[rawValue] {self=role;return}
        self.init(launcher:rawValue,name:"Application")
    }
    // Only host-issued keys can reach the two directories of installed artwork.
    public init?(launcher:String,name:String) {
        let parts=launcher.split(separator:"-",omittingEmptySubsequences:false)
        guard (parts.count==2 && parts[0]=="shared") ||
              (parts.count==3 && parts[0]=="win" && (1...2).contains(parts[2].utf8.count) && parts[2].utf8.allSatisfy({(48...57).contains($0)})),
              parts[1].utf8.count==16,parts[1].utf8.allSatisfy({(48...57).contains($0) || (97...102).contains($0)}) else {return nil}
        self.init(launcher,name)
    }
    public static let files:[IconRole]=[.folder,.downloads,.desktop,.documents,.music,.videos,.picturesFolder,.file,.extensionFile,.trash]
    public static let apps:[IconRole]=allCases.filter{!files.contains($0)}
    public static func matching(_ query:String,files:Bool,installed:[IconRole]=[])->[IconRole] {
        let choices=files ? Self.files:apps+installed,words=query.lowercased().split(whereSeparator:{$0.isWhitespace})
        guard !words.isEmpty else {return choices}
        return choices.filter {role in
            let name=role.title.lowercased()
            return words.allSatisfy{name.contains($0)}
        }
    }
    /// The first 21 are drawn in every set.
    public static let inSets=Set(allCases.prefix(21))
    /// Finder has a face of its own. The sets replace it only if one was chosen for Finder itself.
    public var hasOwnArt:Bool {self == .finder || !IconRole.inSets.contains(self)}
    private var standardArtwork:[String] {
        (hasOwnArt ? [rawValue]:[])+(self == .finder ? ["finder-smile"]:[])+(IconRole.inSets.contains(self) ? IconPack.allCases.map{$0.asset(self)}:[])
    }
    private static let finderFaces:[(name:String,finish:String)]=[
        ("finder-blue","Blue"),("finder-monochrome","Black & White"),("finder-graphite","Graphite"),
        ("finder-outline","Outline"),("finder-glow","Blue Glow"),
        ("finder-diagonal-ink","Diagonal · Ink"),("finder-diagonal-cyan","Diagonal · Cyan"),
        ("finder-diagonal-mint","Diagonal · Mint"),("finder-diagonal-rose","Diagonal · Rose"),
        ("finder-diagonal-lilac","Diagonal · Lilac"),("finder-diagonal-gold","Diagonal · Gold"),
        ("finder-diagonal-blue","Diagonal · Blue"),("finder-diagonal-coral","Diagonal · Coral")]
    // Marks are available to any role. They don't create new apps or change the system menu.
    fileprivate static let cubeMarks:[(name:String,finish:String)]=[
        ("cube-black","Black"),("cube-inverse","White on Dark"),("cube-silver","Silver"),
        ("cube-outline","Outline"),("cube-sunset","Sunset")]
    private static let metalFolders:[(name:String,finish:String)]=[
        ("folder-metal-graphite","Graphite"),("folder-metal-silver","Brushed Silver"),
        ("folder-metal-midnight","Midnight Blue"),("folder-metal-pearl","Pearl White"),
        ("folder-metal-weave","Black Weave"),("folder-metal-violet","Frosted Violet"),
        ("folder-metal-copper","Copper")]
    /// Each of them exists in every colour that an extension can have.
    public static let extensionShapes:[(name:String,finish:String)]=[
        ("extension","Box with Triangle"),("extension-triangle","Right Triangle"),("extension-pointer","Pointing Right"),
        ("extension-square","Square"),("extension-circle","Circle")]
    public var artwork:[String] {
        switch self {
        case .extensionFile:return Self.extensionShapes.map{$0.name}
        case .downloads:return standardArtwork+LetterSet.allCases.map{ $0.download }
        case .folder:return Self.metalFolders.map{$0.name}+standardArtwork
        case .finder:return standardArtwork+Self.finderFaces.map{$0.name}
        default:return standardArtwork
        }
    }
    /// The inspector keeps the current choice visible, including a picture borrowed from another role.
    public func thumbnails(current:String)->[String] {
        let first=Array(artwork.prefix(5))
        return first.contains(current) || current.hasPrefix("mark:") || current.hasPrefix("letter:") || current.hasPrefix("stamp:") ? first:Array(first.prefix(4))+[current]
    }
    /// Every picture an icon can wear.
    public static let library:[String]=(metalFolders+finderFaces+cubeMarks+extensionShapes.dropFirst()).map{$0.name}+allCases.flatMap{$0.standardArtwork}+LetterSet.allCases.map{$0.download}
    private static let known=Set(library)
    public static func artwork(named name:String,for role:IconRole)->String? {
        if letterSource(name) != nil {return name}
        if name.hasPrefix("stamp:"),finderMark(String(name.dropFirst(6))) != nil {return name}
        if role == .finder,name.hasPrefix("mark:") {return finderMark(String(name.dropFirst(5)))}
        // Earlier versions stored the name of a set.
        if let pack=IconPack(rawValue:name) {return inSets.contains(role) ? pack.asset(role):nil}
        return known.contains(name) || ArtworkKind.icon.accepts(name) || IconRole(launcher:name,name:"") != nil ? name:nil
    }
    static func letterSource(_ name:String)->(LetterSet,IconRole)? {
        guard name.hasPrefix("letter:") else {return nil}
        let parts=name.split(separator:":",omittingEmptySubsequences:false)
        guard parts.count==3,let style=LetterSet(rawValue:String(parts[1])),let role=builtins[String(parts[2])] else {return nil}
        return (style,role)
    }
    public static func finderMark(_ text:String)->String? {
        guard text.utf8.count<=32,text.count==1,let first=text.unicodeScalars.first,
              !first.properties.isDefaultIgnorableCodePoint,!first.properties.isWhitespace,
              !["/","\\",";","="].contains(text),IconLook.clean(text)==text else {return nil}
        return "mark:"+text
    }
    public static func title(ofArtwork name:String)->String {
        if let set=LetterSet.downloads[name] {return "Downloads, "+set.rawValue}
        if let folder=metalFolders.first(where:{$0.name==name}) {return "Folder, "+folder.finish}
        if let face=finderFaces.first(where:{$0.name==name}) {return "Finder, "+face.finish}
        if let mark=cubeMarks.first(where:{$0.name==name}) {return "Cube, "+mark.finish}
        if let shape=extensionShapes.first(where:{$0.name==name}) {return "Extension, "+shape.finish}
        if name=="finder-smile" {return "Finder, Raised Eyebrow"}
        for pack in IconPack.allCases where name.hasPrefix("set-"+pack.rawValue+"-") {
            return (IconRole(rawValue:String(name.dropFirst(pack.rawValue.count+5)))?.title ?? "")+", "+pack.title
        }
        return IconRole(rawValue:name)?.title ?? ""
    }
}

public enum IconCollection:String,CaseIterable,Sendable {
    case all="All Icons",favorites="Favorites",finder="Finder",cube="Cube",apps="Apps",files="Folders & Files"

    private static let fileNames=Set(IconRole.files.flatMap{$0.artwork})
    private static let cubeNames=Set(IconRole.cubeMarks.map{$0.name})
    private static let finderNames=Set(IconRole.finder.artwork)
    private static let terms=Dictionary(uniqueKeysWithValues:IconRole.library.map {
        ($0,($0+" "+IconRole.title(ofArtwork:$0)).lowercased())
    })
    public func pictures(matching text:String="",favorites:Set<String>=[])->[String] {
        let words=text.lowercased().split(whereSeparator:{$0.isWhitespace}).map(String.init)
        return IconRole.library.filter { name in
            switch self {
            case .all:break
            case .favorites:if !favorites.contains(name) {return false}
            case .finder:if !Self.finderNames.contains(name) {return false}
            case .cube:if !Self.cubeNames.contains(name) {return false}
            case .apps:if Self.fileNames.contains(name) || Self.cubeNames.contains(name) {return false}
            case .files:if !Self.fileNames.contains(name) {return false}
            }
            return words.allSatisfy{Self.terms[name]?.contains($0)==true}
        }
    }
}

public enum IconShape:String,CaseIterable,Sendable {case original,rounded,circle,square}
public enum IconShadow:String,CaseIterable,Sendable {
    case none,soft,strong,inner
    public var title:String {rawValue.prefix(1).uppercased()+rawValue.dropFirst()}
}

/// What is done to the artwork. Drawn by the renderer, so no new picture is made.
public struct IconStyle:Equatable,Sendable {
    public static let sizes=60...110
    /// "none" and "accent" have no colour of their own.
    public static let colors:[(name:String,title:String,rgb:Int)]=[
        ("none","None",0),("accent","Accent",0),("white","White",0xfafafc),("silver","Silver",0xc9cbd1),("graphite","Graphite",0x3a3b42),("black","Black",0x121216),
        ("red","Red",0xf0443f),("orange","Orange",0xf78420),("yellow","Yellow",0xf6c02a),("green","Green",0x33b65b),("teal","Teal",0x1fa9b8),
        ("blue","Blue",0x1d7df2),("purple","Purple",0x8a55e6),("pink","Pink",0xec4a8f)]
    public var shape=IconShape.original,size=100,background="none",tint="none",shadow=IconShadow.none
    public init() {}
    public init(shape:IconShape,size:Int=100,background:String="none",tint:String="none",shadow:IconShadow = .none) {
        self.shape=shape;self.size=size;self.background=background;self.tint=tint;self.shadow=shadow
    }
    public init?(_ text:String) {
        let part=text.split(separator:",",omittingEmptySubsequences:false).map(String.init)
        guard part.count==5,let shape=IconShape(rawValue:part[0]),let size=Int(part[1]),IconStyle.sizes.contains(size),
              IconStyle.isColor(part[2]),IconStyle.isColor(part[3]),let shadow=IconShadow(rawValue:part[4]) else {return nil}
        self.init(shape:shape,size:size,background:part[2],tint:part[3],shadow:shadow)
    }
    public var text:String {[shape.rawValue,String(size),background,tint,shadow.rawValue].joined(separator:",")}
    static func isColor(_ name:String)->Bool {colors.contains{$0.name==name}}
    public static func rgb(_ name:String,accent:Int)->Int? {
        name=="none" ? nil:name=="accent" ? accent:colors.first{$0.name==name}?.rgb
    }
    /// Fit the circular mask inside a padded tile. Leave open shapes and transparent logos at their own size.
    public static func circleScale(_ side:Int,alpha:(Int,Int)->UInt8)->Float {
        guard side>=16 else {return 1}
        var radius=side*side
        for y in 0..<side {
            let dy=2*y+1-side
            for x in 0..<side {
                let dx=2*x+1-side,d=dx*dx+dy*dy
                if d<radius && alpha(x,y)<224 {
                    if d*100<side*side*64 {return 1}
                    radius=d
                }
            }
        }
        return Float(side)/(Float(radius).squareRoot()-2)
    }
    /// Whether the icon stands on a plate or is cut to one.
    public var hasPlate:Bool {shape != .original || background != "none"}
}

/// A style, and another one for the dark appearance if the person wants that.
public struct IconFinish:Equatable,Sendable {
    public var light=IconStyle(),dark:IconStyle?
    public init(_ light:IconStyle=IconStyle(),dark:IconStyle?=nil) {self.light=light;self.dark=dark}
    public init?(_ text:String) {
        let parts=text.split(separator:"|",omittingEmptySubsequences:false).map{IconStyle(String($0))}
        guard (1...2).contains(parts.count),!parts.contains(where:{$0==nil}) else {return nil}
        self.init(parts[0]!,dark:parts.count==2 ? parts[1]:nil)
    }
    public var text:String {light.text+(dark.map{"|"+$0.text} ?? "")}
    public func style(dark night:Bool)->IconStyle {night ? dark ?? light:light}
}
public struct IconFace:Equatable,Sendable {
    public var mark:LetterMark?
    public let asset:String,finish:IconFinish
    public init(asset:String,finish:IconFinish,mark:LetterMark?=nil) {
        self.asset=asset;self.finish=finish
        self.mark=mark ?? LetterSet.downloads[asset]?.mark(.downloads)
    }
}

public struct IconSelection:Equatable,Sendable {
    public var letters:LetterSet?
    public var pack:IconPack?
    /// Artwork chosen for one icon, by its name in the library.
    public var overrides=[IconRole:String]()
    /// The style of all apps, and of single icons.
    public var base=IconFinish(),finishes=[IconRole:IconFinish]()
    public init(_ values:[String:String]=[:]) {
        letters=values["icon.letters"].flatMap(LetterSet.init(rawValue:))
        pack=values["iconTheme"].flatMap(IconPack.init(rawValue:))
        base=values["icon.all.style"].flatMap{IconFinish($0)} ?? IconFinish()
        for (key,value) in values where key.hasPrefix("icon.") {
            if key.hasPrefix("icon.style."),let role=IconRole(rawValue:String(key.dropFirst(11))) {
                finishes[role]=IconFinish(value)
            } else if let role=IconRole(rawValue:String(key.dropFirst(5))) {
                overrides[role]=IconRole.artwork(named:value,for:role)
            }
        }
    }
    public static func desktop(_ values:[String:String]=[:])->Self {
        var icons=Self(values)
        if values["icon.letters"]==nil,icons.pack==nil,icons.base==IconFinish() {icons.letters = .deep}
        return icons
    }
    public var desktopPreferences:[String:String] {
        var values=preferences
        if letters==nil {values["icon.letters"]="System"}
        return values
    }
    public var preferences:[String:String] {
        var values=[String:String]()
        values["icon.letters"]=letters?.rawValue
        values["iconTheme"]=pack?.rawValue
        if base != IconFinish() {values["icon.all.style"]=base.text}
        for (key,value) in overrides {values["icon."+key.rawValue]=value}
        for (key,value) in finishes {values["icon.style."+key.rawValue]=value.text}
        return values
    }
    /// The artwork without a choice for this icon.
    public func usual(_ role:IconRole,system:IconPack)->String {
        if role == .downloads,let letters {return letters.download}
        return role.hasOwnArt ? role.rawValue:(pack ?? system).asset(role)
    }
    public func asset(_ role:IconRole,system:IconPack)->String {overrides[role] ?? usual(role,system:system)}
    public func finish(_ role:IconRole)->IconFinish {
        finishes[role] ?? (IconRole.files.contains(role) ? IconFinish():base)
    }
    /// Changes the style of some icons, or of all. Each keeps what the change doesn't touch.
    public mutating func restyle(_ roles:[IconRole],everyApp:Bool=false,_ change:(inout IconFinish)->Void) {
        if everyApp {change(&base)}
        for role in everyApp ? finishes.keys.filter({!IconRole.files.contains($0)}):roles {
            var now=finish(role)
            change(&now)
            finishes[role]=now==(IconRole.files.contains(role) ? IconFinish():base) ? nil:now
        }
    }
    public var finderSymbol:String? {
        guard let value=overrides[.finder],value.hasPrefix("mark:") else {return nil}
        return String(value.dropFirst(5))
    }
    public func face(_ role:IconRole,system:IconPack)->IconFace {
        let name=asset(role,system:system),finish=finish(role)
        if name.hasPrefix("mark:") || name.hasPrefix("stamp:") {
            return IconFace(asset:name,finish:finish,mark:(letters ?? .paper).mark(.finder,symbol:String(name.dropFirst(name.hasPrefix("stamp:") ? 6:5))))
        }
        if let (set,source)=IconRole.letterSource(name) {
            if let art=set.asset(source),[finish.light,finish.dark].compactMap({$0}).allSatisfy({$0.tint=="none" && $0.background=="none" && $0.shape == .original}) {
                return IconFace(asset:art,finish:finish)
            }
            return IconFace(asset:name,finish:finish,mark:set.mark(source))
        }
        if let letters,overrides[role]==nil,IconRole.apps.contains(role) {
            if let art=letters.asset(role),[finish.light,finish.dark].compactMap({$0}).allSatisfy({$0.tint=="none" && $0.background=="none" && $0.shape == .original}) {
                return IconFace(asset:art,finish:finish)
            }
            return IconFace(asset:name,finish:finish,mark:letters.mark(role))
        }
        return IconFace(asset:name,finish:finish)
    }
    public mutating func copyIcon(from source:IconRole,to target:IconRole,system:IconPack) {
        guard source != target else {return}
        let finish=finish(source)
        if source == .finder,let mark=finderSymbol {overrides[target]="stamp:"+mark}
        else if let letters,overrides[source]==nil,IconRole.apps.contains(source) {
            overrides[target]="letter:"+letters.rawValue+":"+source.rawValue
        } else {overrides[target]=asset(source,system:system)}
        finishes[target]=finish
    }
    public func fallback(process:String,name:String)->IconFace? {
        guard let letters else {return nil}
        return IconFace(asset:"portal",finish:base,mark:letters.processMark(process,name:name))
    }
    public func faces(system:IconPack)->[String:IconFace] {
        Dictionary(uniqueKeysWithValues:IconRole.allCases.map {($0.rawValue,face($0,system:system))})
    }
    public func isChanged(_ role:IconRole)->Bool {overrides[role] != nil || finishes[role] != nil}
    public mutating func reset(_ role:IconRole) {overrides[role]=nil;finishes[role]=nil}

    public static let styles:[(title:String,finish:IconFinish)]=[
        ("Original",IconFinish()),
        ("Round",IconFinish(IconStyle(shape:.circle,size:104,background:"white"))),
        ("Tinted",IconFinish(IconStyle(shape:.rounded,background:"white",tint:"accent"),dark:IconStyle(shape:.rounded,background:"graphite",tint:"accent"))),
        ("Graphite",IconFinish(IconStyle(shape:.rounded,background:"silver",tint:"graphite"),dark:IconStyle(shape:.rounded,background:"black",tint:"silver")))]
}

/// All choices under a name, as one line of the preferences.
public struct IconLook:Equatable,Sendable {
    public static let limit=24
    public let name:String,selection:IconSelection
    public init(_ name:String,_ selection:IconSelection) {self.name=IconLook.clean(name);self.selection=selection}
    public static func clean(_ name:String)->String {
        let kept=name.unicodeScalars.filter{$0.value>=32 && $0.value != 127 && !";=".unicodeScalars.contains($0) && !(0x80...0x9f).contains($0.value) && !(0x2028...0x202e).contains($0.value) && !(0x2066...0x2069).contains($0.value)}
        let words=String(String.UnicodeScalarView(kept)).split(separator:" ").joined(separator:" ")
        return String(words.prefix(32))
    }
    public init?(_ text:String) {
        guard text.utf8.count<=8192 else {return nil}
        let parts=text.split(separator:";",omittingEmptySubsequences:false).map(String.init)
        guard let name=parts.first,!name.isEmpty,IconLook.clean(name)==name else {return nil}
        var values=[String:String]()
        for part in parts.dropFirst() {
            let pair=part.split(separator:"=",maxSplits:1).map(String.init)
            if pair.count==2 {values[pair[0]]=pair[1]}
        }
        self.init(name,IconSelection(values))
    }
    public var text:String {([name]+selection.preferences.sorted{$0.key<$1.key}.map{$0.key+"="+$0.value}).joined(separator:";")}
    public static func read(_ values:[String:String])->[IconLook] {
        (0..<limit).compactMap{values["icon.look.\($0)"].flatMap{IconLook($0)}}
    }
    public static func preferences(_ looks:[IconLook])->[String:String] {
        Dictionary(uniqueKeysWithValues:looks.prefix(limit).enumerated().map{("icon.look.\($0.offset)",$0.element.text)})
    }
}

public struct IconStudioLayout {
    public static let least=(870,540)
    public let window:Box,sidebar:Box,list:Box,grid:Box,dock:Box,inspector:Box,page:Box,footer:Box
    public init(_ b:Box) {
        window=b
        let left=200,right=250,bar=52,foot=54,strip=88
        sidebar=b.child(0,0,left,b.h)
        list=b.child(0,58,left-1,b.h-58-176)
        inspector=b.child(b.w-right,0,right,b.h-foot)
        page=inspector.child(1,bar,right-1,inspector.h-bar)
        footer=b.child(left,b.h-foot,b.w-left,foot)
        dock=b.child(left,b.h-foot-strip,b.w-left-right,strip)
        grid=b.child(left,bar,b.w-left-right,b.h-bar-foot-strip)
    }
    public var tabs:Box {window.child(grid.right-window.x-214,13,200,26)}
    public var search:Box {Box(grid.x+14,tabs.y,tabs.x-grid.x-26,26)}
    private func flow(_ area:Box)->Flow {Flow(area.child(14,12,area.w-28,area.h-24),minimum:108,rowHeight:110,gap:4,spacing:4)}
    public var columns:Int {flow(grid).columns}
    public func cell(_ index:Int,scroll:Int=0)->Box {flow(grid).cell(index,scroll:scroll)}
    public func overflow(_ count:Int)->Int {flow(grid).overflow(count)}
    /// Two rows of discs.
    public static func swatch(_ index:Int,_ x:Int,_ y:Int)->Box {Box(x+index%7*32,y+index/7*29,24,24)}

    /// The pictures of every icon, over the window.
    public var library:Box {
        let w=min(732,window.w-60),h=min(492,window.h-48)
        return window.child((window.w-w)/2,(window.h-h)/2,w,h)
    }
    public var shelf:Box {library.child(20,96,library.w-40,library.h-150)}
    public static let picturePitch=110
    private var pictures:Flow {Flow(shelf.child(8,8,shelf.w-24,shelf.h-16),minimum:106,rowHeight:Self.picturePitch-4,gap:4,spacing:4)}
    public var libraryColumns:Int {pictures.columns}
    public func picture(_ index:Int,scroll:Int=0)->Box {pictures.cell(index,scroll:scroll)}
    public func libraryOverflow(_ count:Int)->Int {pictures.overflow(count)}
}
