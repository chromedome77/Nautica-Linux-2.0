import Glibc
import Dispatch
import FoundationEssentials
import PacificNativeKit

let volume=NativeVolume("/run/native-data")
var artKeys=[String]()
/// Where the person's own pictures are. The others come with the system and can't be removed here.
var artPlaces=[Int:String]()
/// Pictures keep their numbers while Native runs, so one that went to the Trash is only left out.
var removedArt=Set<String>()
var shownArt:[Int] {artwork.indices.filter{artPlaces[$0].map{!removedArt.contains($0)} ?? true}}
let dockSizes=32...96,brightnessRange=15...100
let accentNames=["blue","purple","pink","red","orange","yellow","green","slate"]
private let inputRanges=["terminalFont":9...28,"keyRate":5...60,"keyDelay":150...1000,"clickDelay":200...800]
private let toggles=["dockPreviews","noReopen","logoStill","noSelfRepair","aiNoFacts","aiForgets","aiPrivate","aiNetworkResearch","aiInvestigate","aiBriefing","aiNoWeekly","aiMuteSecurity","hideRecents","quickText","leftHanded","naturalScroll","contrast","reduceTransparency","noIndicators","monday","dayFirst","captureNotice","notification_text","notification_buttons","date_notifications","clock_24h","clock_day","clock_date","clock_ampm","clock_seconds","desktop_icons","desktop_folders_first","do_not_disturb","night","tone","lowPower","reduceMotion","tintedDrag","stage","hidePathBar","hideStatusBar","noTagTint","rightLabel","noPreview","background","itemInfo","captureNoThumb","captureForget"]

// Save explicit changes only. An inherited value stays linked to Hybrid until
// this user changes that setting inside Nautica OS Native.
final class Preferences {
    private let queue=DispatchQueue(label:"Pacific.preferences",qos:.utility)
    private var last=[String:String]()
    private let resultLock=DispatchSemaphore(value:1)
    private var failed=false
    private var database:PacificPreferences?
    let book=try! PreferenceCatalog(Data(contentsOf:URL(fileURLWithPath:"icons/PreferenceDefaults.plist")))
    private var inheritance=[String:String]()
    private var pending=[String:String](),deletions=Set<String>()
    private var scheduled=false
    private let arraySeparators:[String:Character]=["desktopPapers":",","pins":",","reopen":",","loginApps":",","modules":",","hiddenPanes":",","hidden":",","collapsed":",","favorites":"|","sidebarItems":"|","searches":"|","servers":"|","icon.favorites":",","weatherPlaces":","]
    private func domain(_ key:String)->String {
        if let name=book.owners[key] {return name}
        let name:String
        if key.hasPrefix("icon.") || key.hasPrefix("frame.") {return "org.pacific.appearance"}
        if key.hasPrefix("placement.") {return "org.pacific.windowmanager"}
        if key.hasPrefix("bar.") {return "org.pacific.menubar"}
        switch key {
        case "titleBarTheme","windowControls","iconTheme","dark","accent","paper","desktopPapers","contrast","reduceTransparency":name="appearance"
        case "stage","reduceMotion","tintedDrag","desktopCount":name="windowmanager"
        case _ where HotCorners.keys.contains(key):name="windowmanager"
        case "clock_day","clock_date","clock_24h","clock_ampm","clock_seconds","bar_background","hidden","modules","dayFirst":name="menubar"
        case "pins","dock_size","dock_hide","dock_magnify","stack","dockEdge","dockFolders","dockDesign","dockPreviews","noIndicators":name="dock"
        case "night","tone","warmth","brightness":name="display"
        case "terminalProfiles","terminalFont","terminalNodes","wireFolder","wireRounds","galleyView","keyDelay","keyRate","clickDelay","leftHanded","naturalScroll":name="input"
        case "lowPower","lockAfter","lockLook":name="power"
        case "notification_size","notification_seconds","notification_corner","notification_text","notification_buttons","date_notifications","do_not_disturb","focusUntil":name="notifications"
        case "quickText":name="launcher"
        case "hiddenPanes","aiMode","aiCharts","aiNetworkResearch","loginApps","reopen","noReopen","lastReview","lastPatch","noSelfRepair","calculator","aiModel","aiNoFacts","aiForgets":name="services"
        case "hideRecents","otherFiles":name="privacy"
        case "celsius","weatherPlaces":name="weather"
        case "soundEffects","soundFeedback","soundNotices","alertSound","alertVolume":name="sound"
        case "characters_recent","characters_tone":name="input"
        case _ where activityChoices.contains(key):name="activity"
        case "camera_formats","camera_destination","camera_size":name="camera"
        case "desktopWidgets","desktop_icons","desktop_icon_size","desktop_sort","desktop_folders_first","monday","captureFolder","captureDelay","captureNotice","captureNoThumb","captureForget","captureMode","logo","logoStill":name="desktop"
        default:name="finder"
        }
        return "org.pacific."+name
    }
    private func typed(_ key:String,_ value:String)->PropertyValue {
        if let value=book.fields[key]?.parse(value) {return value}
        if toggles.contains(key) || ["dark","dock_hide","dock_magnify","bar_background","preview","celsius","soundEffects","soundFeedback","soundNotices"].contains(key) {
            return .boolean(value=="1")
        }
        if let sep=arraySeparators[key] {return .array(value.split(separator:sep).map{.string(String($0))})}
        if key.hasPrefix("opened:") || inputRanges[key] != nil || ["iconSize","alertVolume","camera_size","desktop_icon_size","dock_size","finderView","warmth","brightness","spacing","labelFont","sidebar","inspector","lastColumn","captureDelay","lockAfter","notification_seconds"].contains(key),let n=Int(value) {return .integer(n)}
        return .string(value)
    }
    private func untyped(_ key:String,_ value:PropertyValue)->String? {
        if let field=book.fields[key] {return field.choices.contains(value) ? PreferenceField.text(value):nil}
        let raw:String
        switch value {
        case .boolean(let b):raw=b ? "1":"0"
        case .integer(let n):raw=String(n)
        case .string(let s):raw=s
        case .array(let a):
            guard let separator=arraySeparators[key] else {return nil}
            raw=a.compactMap{if case .string(let s)=$0 {return s};return nil}.joined(separator:String(separator))
        default:return nil
        }
        return typed(key,raw)==value ? raw:nil
    }
    private func savedSettings()->[String:String] {
        let legacy=parse(volume.load("Preferences.txt"))
        var saved=[String:String]()
        do {
            let db=try PacificPreferences(root:"/run/native-data")
            database=db
            let desktop="org.pacific.desktop"
            if try db.values(desktop)["migrated"] != .boolean(true) {
                for (name,pairs) in Dictionary(grouping:legacy,by:{domain($0.key)}) {
                    try db.update(name){values in
                        for (key,value) in pairs where values[key]==nil {values[key]=typed(key,value)}
                    }
                }
                try db.update(desktop){$0["migrated"] = .boolean(true)}
            }
            let global=try db.values("org.pacific.global")
            let linked=Set(inherited.keys).union(global.keys)
            for name in PacificPreferences.domains {
                do {
                    try book.seed(db,name,inheriting:linked)
                    for (key,value) in try db.values(name) where name=="org.pacific.global" || domain(key)==name {
                        if let s=untyped(key,value) {saved[key]=s}
                    }
                } catch {failed=true}
            }
            return saved
        } catch {failed=true;return legacy}
    }

    private func parse(_ raw:String?) -> [String:String] {
        var values=[String:String]()
        for line in (raw ?? "").split(separator:"\n") {
            let pair=line.split(separator:"\t",maxSplits:1,omittingEmptySubsequences:false)
            if pair.count==2 {values[String(pair[0])]=String(pair[1])}
        }
        return values
    }
    private(set) var inherited=[String:String](),inheritedHidden=Set<String>()
    func restore() {
        prefs["captureNotice"]="1"
        inherited=prefs
        inheritedHidden=hidden
        // The cube took the place of an older set of marks. Icons that were chosen from it carry on as the same finish.
        let saved=savedSettings().reduce(into:[String:String]()){$0[$1.key]=$1.key.hasPrefix("icon.") ? $1.value.split(separator:"apple-",omittingEmptySubsequences:false).joined(separator:"cube-"):$1.value}
        for (key,field) in book.fields {
            let base=inherited[key].flatMap(field.parse) ?? field.value
            inheritance[key]=PreferenceField.text(base)
            prefs[key]=saved[key].flatMap(field.parse).map(PreferenceField.text) ?? inheritance[key]
        }
        for (key,value) in saved where key.hasPrefix("frame.") && key.utf8.count<128 && value.utf8.count<=(key.hasPrefix("frame.icon.") ? 4096:512) {prefs[key]=value}
        for (key,value) in saved where key.hasPrefix("bar.") && key.utf8.count<128 && value.utf8.count<=4096 {prefs[key]=value}
        if let until=Int(saved["focusUntil"] ?? ""),(0...4102444800).contains(until) {prefs["focusUntil"]=String(until)}
        for (key,value) in saved where key.hasPrefix("placement.") && key.utf8.count<128 && value.utf8.count<96 {prefs[key]=value}
        terminalProfiles=TerminalProfiles(saved["terminalProfiles"])
        prefs["terminalProfiles"]=saved["terminalProfiles"]
        for key in nodeSettings {if let value=saved[key],value.utf8.count<=65536 {prefs[key]=value}}
        desktopWidgets=DesktopWidgets(saved["desktopWidgets"] ?? "")
        desktopPapers=DesktopWallpapers(keys:artKeys,count:Int(saved["desktopCount"] ?? "") ?? 2,inherited:number("active",2),saved:saved)
        chooseTitleTheme(saved["titleBarTheme"])
        if let controls=saved["windowControls"] {windowControls=WindowControls(saved:controls)}
        savedIcons=IconSelection.desktop(saved)
        favoriteIcons=Set((saved["icon.favorites"] ?? "").split(separator:",").map(String.init)).intersection(IconRole.library)
        sounds=SoundSettings(prefs.merging(saved){_,latest in latest})
        iconLooks=IconLook.read(saved)
        systemIcons=IconPack(rawValue:prefs["systemIconTheme"] ?? "") ?? .whiteSur
        refreshIconStyle()
        if let value=saved["lastReview"],value.count<=40 {prefs["lastReview"]=value}
        if let value=saved["lastPatch"],Int(value) != nil,value.count<=12 {prefs["lastPatch"]=value}
        for (key,range) in inputRanges {
            if let n=Int(saved[key] ?? ""),range.contains(n){prefs[key]=String(n)}
        }
        if let dest=saved["captureFolder"],["Screenshots","Desktop","Pictures","Documents"].contains(dest){prefs["captureFolder"]=dest}
        if let delay=saved["captureDelay"],["0","5","10"].contains(delay){prefs["captureDelay"]=delay}
        if let mode=saved["captureMode"],CaptureMode(rawValue:mode) != nil {prefs["captureMode"]=mode}
        for key in ["aiMode","aiCharts"] {if let value=saved[key],["quick","normal","deep","auto","always","off"].contains(value){prefs[key]=value}}
        if let id=saved["aiModel"],answererIDs.contains(id) {prefs["aiModel"]=id}
        if let text=saved["calculator"] {restoreCalculator(text)}
        if let mark=saved["logo"] {prefs["logo"]=mark;if !logoSaved {prefs["logo"]=nil}}
        if let minutes=saved["lockAfter"].flatMap(lockDelay) {prefs["lockAfter"]=String(minutes)}
        if let look=saved["lockLook"],validLockLook(look) {prefs["lockLook"]=look}
        if let list=saved["reopen"],!list.isEmpty,list.utf8.count<=2048 {prefs["reopen"]=list}
        loginApps=Set((saved["loginApps"] ?? "").split(separator:",").map(String.init)).intersection(loginIDs)
        for key in NotificationLayout.choices.keys {
            if let value=saved[key],NotificationLayout.choices[key]?.contains(where:{$0.0==value})==true {prefs[key]=value}
        }
        if let warmth=Int(saved["warmth"] ?? ""),(0...100).contains(warmth) {prefs["warmth"]=String(warmth)}
        if let level=Int(saved["brightness"] ?? ""),(15...100).contains(level) {prefs["brightness"]=String(level)}
        if let enabled=saved["modules"] {visibleModules=Set(enabled.split(separator:",").compactMap{Widget(rawValue:String($0))})}
        else if powerLevel != nil {visibleModules.insert(.battery)}
        if let mode=saved["otherFiles"],OtherPlace.modes.contains(mode) {prefs["otherFiles"]=mode}
        if let id=saved["folderManager"],id.hasSuffix(".desktop"),id.utf8.count<=255,!id.contains("\t") {prefs["folderManager"]=id}
        if let list=saved["hiddenPanes"],list.utf8.count<=4096 {prefs["hiddenPanes"]=list}
        if let list=saved["openOutside"],list.utf8.count<=2048 {prefs["openOutside"]=list}
        for key in HotCorners.keys {if let value=saved[key],CornerAction(rawValue:value) != nil {prefs[key]=value}}
        weatherCelsius=on("celsius")
        restoreWeather(saved["weatherPlaces"])
        for key in toggles+["dark","dock_hide","dock_magnify","bar_background"] {
            if let s=saved[key],s=="0" || s=="1" {prefs[key]=s}
        }
        if let size=saved["dock_size"],let n=Int(size),(32...96).contains(n) {prefs["dock_size"]=size}
        if let name=saved["accent"],accentNames.contains(name) {prefs["accent"]=name}
        if let size=Int(saved["iconSize"] ?? ""),(32...124).contains(size) {iconSize=size}
        if let size=Int(saved["camera_size"] ?? ""),(92...210).contains(size) {prefs["camera_size"]=String(size)}
        if let choice=saved["camera_formats"],["both","raw","jpeg"].contains(choice) {prefs["camera_formats"]=choice}
        if let place=saved["camera_destination"],["dated","flat"].contains(place) {prefs["camera_destination"]=place}
        for key in activityChoices+characterChoices {if let value=saved[key],value.utf8.count<=4096 {prefs[key]=value}}
        if let size=Int(saved["desktop_icon_size"] ?? ""),(32...128).contains(size) {prefs["desktop_icon_size"]=String(size)}
        finderView=FinderView(rawValue:Int(saved["finderView"] ?? saved["list"] ?? "") ?? 0) ?? .icons
        if let sort=saved["desktop_sort"],desktopSortFields.contains(sort) {prefs["desktop_sort"]=sort}
        if let sort=saved["fileSort"],sortFields.contains(sort) {fileSort=sort}
        if let group=saved["groupBy"],["None","Kind","Tags","Application"].contains(group) {fileGroup=group}
        if let value=Int(saved["spacing"] ?? ""),(0...36).contains(value) {fileSpacing=value}
        if let value=Int(saved["labelFont"] ?? ""),(10...18).contains(value) {fileFont=value}
        if let value=Int(saved["sidebar"] ?? ""),(148...258).contains(value) {finderWidth=value}
        if let value=Int(saved["inspector"] ?? ""),(160...360).contains(value) {inspectorWidth=value}
        if let value=Int(saved["lastColumn"] ?? ""),(1...8000).contains(value) {lastColumnWidth=value}
        favoriteServers=Array((saved["servers"] ?? "").split(separator:"|").map(String.init).filter(serverAddress).prefix(4))
        collapsed=Set((saved["collapsed"] ?? "").split(separator:",").compactMap{Int($0)}.filter{(0...2).contains($0)})
        // Older versions kept only what came after ten fixed rows.
        func older(_ key:String)->[String] {(saved[key] ?? "").split(separator:"|").map(String.init)}
        favorites=Favorites(saved["sidebarItems"],older:older("favorites")+older("searches").map{"Search "+$0}){$0.hasPrefix("Search ") || canBeFavorite($0)}
        showPreview=saved["preview"]=="1"
        toolbar=FolderToolbar(saved["toolbar"])
        dockEdge=DockEdge.preferred(saved["dockEdge"])
        restoreDockDesign(saved["dockDesign"])
        restoreDockFolders(saved["dockFolders"],legacy:saved["stack"])
        for (key,value) in saved where !value.isEmpty {
            if key.hasPrefix("tag:") {
                let tags=FolderTags(value)
                if !tags.names.isEmpty {itemTags[String(key.dropFirst(4))]=tags}
            }
            if key.hasPrefix("mark:"),FolderTags.symbols.contains(value) {folderSymbols[String(key.dropFirst(5))]=value}
            if key.hasPrefix("tagicon:"),FolderTags.icons.contains(value),tagColors.contains(where:{"tagicon:"+$0.0==key}) {tagIcons[String(key.dropFirst(8))]=value}
            if key.hasPrefix("opener:"),value=="builtin" || (value.hasSuffix(".desktop") && value.utf8.count<=255 && !value.contains("\t") && !value.contains("/")) {
                documentOpeners[String(key.dropFirst(7))]=value
            }
            if key.hasPrefix("comment:") {comments[String(key.dropFirst(8))]=String(value.prefix(215))}
            if key.hasPrefix("origin:"),value.contains("/") {trashOrigins[String(key.dropFirst(7))]=value}
            if key.hasPrefix("opened:"),let seconds=Int(value) {lastOpened[String(key.dropFirst(7))]=seconds}
        }
        if let row=saved["hidden"] {hidden=Set(row.split(separator:",").map(String.init)).intersection(barOrder)}
        if let row=saved["pins"] {
            // Host catalogues arrive after restore. Keep their stable IDs in place while unavailable.
            let allowed=Set(apps.map(\.id)+["launcher"]).union(exceptionIDs)
            var seen=Set<String>()
            let sequence=row.split(separator:",").map(String.init).filter {
                (allowed.contains($0) || cataloguedPin($0)) && seen.insert($0).inserted
            }
            if sequence.contains("files") && sequence.contains("launcher") {pins=sequence}
        }
    }
    private func snapshot()->[String:String] {
        var result=savedIcons.desktopPreferences.merging(IconLook.preferences(iconLooks)){a,_ in a}.merging(sounds.preferences){a,_ in a}
        for key in book.fields.keys where result[key]==nil {result[key]=prefs[key]}
        if !favoriteIcons.isEmpty {result["icon.favorites"]=favoriteIcons.sorted().joined(separator:",")}
        for key in toggles+["camera_size","camera_formats","camera_destination","desktop_icon_size","desktop_sort","accent"] {result[key]=prefs[key] ?? ""}
        for key in Array(inputRanges.keys)+["captureDelay","captureFolder","captureMode","lockAfter","lockLook","logo","aiModel","aiMode","aiCharts","otherFiles","openOutside","hiddenPanes","folderManager","calculator"]+activityChoices+characterChoices {result[key]=prefs[key]}
        result["terminalProfiles"]=prefs["terminalProfiles"]
        for key in nodeSettings {result[key]=prefs[key]}
        result["lastReview"]=prefs["lastReview"]
        result["lastPatch"]=prefs["lastPatch"]
        result["reopen"]=prefs["reopen"]
        result["loginApps"]=loginApps.sorted().joined(separator:",")
        result["spacing"]=String(fileSpacing)
        result["labelFont"]=String(fileFont)
        result["sidebar"]=String(finderWidth)
        result["inspector"]=String(inspectorWidth)
        result["lastColumn"]=lastColumnWidth.map(String.init)
        result["preview"]=showPreview ? "1":"0"
        result["toolbar"]=toolbar.saved
        result["collapsed"]=collapsed.sorted().map(String.init).joined(separator:",")
        result["searches"]=favorites.searches.joined(separator:"|")   // this and "favorites" for going back to an older version
        result["servers"]=favoriteServers.joined(separator:"|")
        result["favorites"]=favorites.folders.joined(separator:"|")
        result["sidebarItems"]=favorites.saved
        result["desktopWidgets"]=desktopWidgets.saved
        result["focusUntil"]=prefs["focusUntil"]
        result["dockDesign"]=dockDesign.saved
        result["dockEdge"]=dockEdge.rawValue
        result["dockFolders"]=savedDockFolders
        result["stack"]=downloadsStyle.rawValue
        result["groupBy"]=fileGroup
        for (k,v) in itemTags {result["tag:"+k]=v.saved}
        for (k,v) in folderSymbols {result["mark:"+k]=v}
        for (k,v) in tagIcons {result["tagicon:"+k]=v}
        for (k,v) in documentOpeners {result["opener:"+k]=v}
        for (k,v) in comments {result["comment:"+k]=v}
        for (k,v) in trashOrigins {result["origin:"+k]=v}
        for (k,v) in lastOpened {result["opened:"+k]=String(v)}
        result["modules"]=visibleModules.map{$0.rawValue}.sorted().joined(separator:",")
        result["celsius"]=weatherCelsius ? "1":"0"
        result["weatherPlaces"]=weatherEnabled ? chosenPlaces.map(String.init).joined(separator:","):""
        for key in Array(NotificationLayout.choices.keys)+HotCorners.keys {result[key]=prefs[key]}
        result["warmth"]=prefs["warmth"] ?? "75"
        result["brightness"]=prefs["brightness"] ?? "100"
        for (key,value) in prefs where key.hasPrefix("frame.") {result[key]=value}
        result["titleBarTheme"]=titleTheme?.id ?? "Standard"
        result["windowControls"]=windowControls.rawValue
        result["dark"]=dark ? "1":"0"
        result["dock_hide"]=autoHide ? "1":"0"
        result["dock_magnify"]=magnify ? "1":"0"
        result["dock_size"]=String(dockSize)
        result["iconSize"]=String(iconSize)
        result["bar_background"]=barBackground ? "1":"0"
        result["pins"]=pins.joined(separator:",")
        for (key,value) in prefs where key.hasPrefix("bar.") {result[key]=value}
        for (key,value) in prefs where key.hasPrefix("placement.") {result[key]=value}
        result["desktopCount"]=String(desktopCount)
        result["hidden"]=hidden.sorted().joined(separator:",")
        result["finderView"]=String(finderView.rawValue)
        result["fileSort"]=fileSort
        for (key,value) in desktopPapers.saved {result[key]=value}
        return result
    }
    // Explicit library edits finish on the preferences queue before the sheet confirms them.
    func themeLibrary<T>(_ domain:String,decode:(PropertyValue)->T?,_ edit:((inout PacificPreferences.Values)throws->Void)?=nil)throws->[String:T] {
        try queue.sync {
            guard let database else {throw PreferenceError.unavailable}
            if let edit {try database.update(domain,edit)}
            else {try database.reload(domain)}
            return try database.values(domain).compactMapValues(decode)
        }
    }
    func barLibrary(_ edit:((inout PacificPreferences.Values)throws->Void)?=nil)throws->[String:BarTheme] {
        try themeLibrary("org.pacific.bar-themes",decode:BarTheme.init(record:),edit)
    }
    func desktopLibrary(_ edit:((inout PacificPreferences.Values)throws->Void)?=nil)throws->[String:DesktopTheme] {
        try themeLibrary("org.pacific.desktop-themes",decode:DesktopTheme.init(record:),edit)
    }
    private var inspected="",inspecting=false,saved:PacificPreferences.Values?
    func readSaved(_ name:String) {
        resultLock.wait()
        if inspecting {resultLock.signal();return}
        inspecting=true
        resultLock.signal()
        queue.async { [self] in
            let values:PacificPreferences.Values?
            do {
                try database?.reload(name)
                values=try database?.values(name)
            } catch {values=nil}
            resultLock.wait()
            inspected=name;saved=values;inspecting=false
            resultLock.signal()
            pixels_ready()
        }
    }
    func inspect(_ name:String)->(String,[(String,String,String,String)]) {
        resultLock.wait()
        let current=inspected,values=saved
        resultLock.signal()
        guard current==name else {return ("Reading…",[])}
        guard let values=values else {return ("Couldn’t read saved values",[])}
        var rows=[(String,String,String,String)]()
        for key in last.keys.sorted() where book.fields[key]==nil && !key.contains(":") && (domain(key)==name || name=="org.pacific.global" && values[key] != nil) {
            let kind:String,value:String
            switch values[key] ?? typed(key,last[key]!) {
            case .boolean(let v):kind="Boolean";value=v ? "YES":"NO"
            case .integer(let n):kind="Integer";value=String(n)
            case .real(let n):kind="Real";value=String(n)
            case .array(let a):kind="Array";value="\(a.count) items"
            case .string(let v):
                kind="String"
                value=["paper","camera_destination","captureFolder","calculator","characters_recent","lastReview","otherFiles"].contains(key) ||
                    v.contains("/") || v.contains("@") || v.utf8.count>64 ? "Private":v
            default:kind="Other";value="Private"
            }
            rows.append((key,kind,value,values[key]==nil ? "Inherited":"Saved"))
        }
        return (rows.isEmpty ? "No public settings in this domain":"",rows)
    }
    func start() {last=snapshot()}
    func beginEditing(_ name:String)throws->PreferenceDraft {
        changed()
        return try queue.sync {
            guard let db=database,book.sections[name] != nil else {throw PreferenceError.unavailable}
            flush()
            guard pending.isEmpty,deletions.isEmpty else {throw PreferenceError.unavailable}
            try db.reload(name)
            let old=try db.values(name)
            return PreferenceDraft(name:name,old:old)
        }
    }
    func current(_ row:PreferenceField)->PropertyValue {
        last[row.key].flatMap(row.parse) ?? row.value
    }
    func commit(_ draft:PreferenceDraft)throws {
        let changes=draft.changes
        guard !changes.isEmpty else {return}
        changed()
        try queue.sync {
            guard let db=database else {throw PreferenceError.unavailable}
            flush()
            guard pending.isEmpty,deletions.isEmpty else {throw PreferenceError.unavailable}
            try book.commit(db,draft.name,changes,expecting:draft.old)
        }
        apply(changes)
        readSaved(draft.name)
    }
    private func apply(_ changes:PacificPreferences.Values) {
        for (key,value) in changes {prefs[key]=PreferenceField.text(value)}
        if changes["clock_seconds"] != nil {refreshSecondClock()}
        if changes["naturalScroll"] != nil || changes["leftHanded"] != nil {configureInput()}
        if changes["celsius"] != nil {weatherCelsius=on("celsius")}
        if changes.keys.contains(where:{$0.hasPrefix("sound")}) {
            sounds=SoundSettings(sounds.preferences.merging(changes.mapValues(PreferenceField.text)){_,v in v})
        }
        if changes["reportSeconds"] != nil {rescheduleReport()}
        let values=snapshot()
        for key in changes.keys {last[key]=values[key]}
        dirty()
    }
    func reloadFile(_ file:String) {
        guard file.hasSuffix(".plist") else {return}
        let name=String(file.dropLast(6))
        if separateNotes && name==StickyNote.domain {invalidateNoteWidget();dirty();return}
        guard let rows=book.sections[name] else {return}
        queue.async { [self] in
            do {
                guard let db=database else {return}
                let before=try db.values(name)
                try db.reload(name)
                let after=try db.values(name)
                var changes=PacificPreferences.Values()
                for row in rows where before[row.key] != after[row.key] && pending[row.key]==nil && !deletions.contains(row.key) {
                    let value=try db.value(row.key,in:name) ?? inheritance[row.key].flatMap(row.parse) ?? row.value
                    guard row.choices.contains(value) else {continue}
                    changes[row.key]=value
                }
                resultLock.wait()
                if inspected==name {saved=after}
                reloaded.merge(changes){_,v in v}
                resultLock.signal()
                if !changes.isEmpty {pixels_ready()}
            } catch {
                resultLock.wait();failed=true;resultLock.signal();pixels_ready()
            }
        }
    }
    private var reloaded=PacificPreferences.Values()
    func changed() {
        let values=snapshot()
        if last.isEmpty || last==values {return}
        let changes=values.filter{last[$0.key] != $0.value}
        let removed=last.keys.filter{values[$0]==nil}
        last=values
        queue.async { [self] in
            for key in removed {pending[key]=nil;deletions.insert(key)}
            for (key,value) in changes {deletions.remove(key);pending[key]=value}
            if !scheduled {
                scheduled=true
                queue.asyncAfter(deadline:.now()+0.2){[self] in flush()}
            }
        }
    }
    private func flush() {
        scheduled=false
        let keys=Set(pending.keys).union(deletions)
        for (name,fields) in Dictionary(grouping:keys,by:domain) {
            do {
                guard let db=database else {throw PreferenceError.unavailable}
                try db.update(name){dict in
                    for key in fields {dict[key]=pending[key].map{typed(key,$0)}}
                }
                for key in fields {pending[key]=nil;deletions.remove(key)}
            } catch {
                resultLock.wait();failed=true;resultLock.signal()
                pixels_ready()
            }
        }
    }
    func check() {
        resultLock.wait()
        let changes=reloaded;reloaded.removeAll()
        let error=failed;failed=false
        let unsaved=notesFailed;notesFailed=false
        resultLock.signal()
        if !changes.isEmpty {apply(changes)}
        if unsaved {complain("Couldn’t save Stickies. Copy your last changes before you log out.")}
        if error {complain("Couldn’t save Native preferences. Check the data folder.")}
    }
    // Notes share this queue and descriptor, so their writes never compete for the directory lock.
    // Only notes that changed are written. Another session keeps its own.
    private var notes=[String:PropertyValue?](),notesScheduled=false,attempts=0
    private var notesFailed=false
    private let grant=NoteGrant()
    func exportNote(_ name:String,_ text:String)->Bool {
        if noteProcess {return queue.sync {grant.export(name,text)}}
        return volume.save(text,at:"Documents/"+name)
    }
    func commitNotes()->Bool {queue.sync {writeNotes()}}

    func loadNotes()->PacificPreferences.Values? {
        queue.sync {
            if noteProcess {return try? grant.load()}
            guard let db=database else {return nil}
            try? db.reload(StickyNote.domain)
            return try? db.values(StickyNote.domain)
        }
    }
    func saveNotes(_ changes:[String:PropertyValue?]) {
        queue.async { [self] in
            for (key,value) in changes {notes.updateValue(value,forKey:key)}
            attempts=0
            scheduleNotes(0.5)
        }
    }
    private func scheduleNotes(_ delay:Double) {
        if notesScheduled {return}
        notesScheduled=true
        queue.asyncAfter(deadline:.now()+delay) { [self] in
            notesScheduled=false
            if writeNotes() {return}
            attempts+=1
            if attempts<4 {scheduleNotes(1);return}
            resultLock.wait();notesFailed=true;resultLock.signal()
            pixels_ready()
        }
    }
    private func writeNotes()->Bool {
        if notes.isEmpty {return true}
        var saved=false
        defer { _=sendRecord("health",saved ? "notes saved":"notes failed") }
        do {
            if noteProcess {try grant.save(notes);notes=[:];saved=true;return true}
            guard let db=database else {throw PreferenceError.unavailable}
            try db.update(StickyNote.domain){values in
                for (key,value) in notes {values[key]=value}
            }
            notes=[:];saved=true
            return true
        } catch {return false}
    }
    func finish() {
        queue.sync {
            flush()
            for _ in 0..<5 {
                if writeNotes() {return}
                usleep(40000)
            }
        }
    }
}
let nativePrefs=Preferences()
