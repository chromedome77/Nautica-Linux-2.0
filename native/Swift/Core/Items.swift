// Everything that can be opened by name, and which app a window belongs to.
import PacificNativeKit
import FoundationEssentials
import Glibc

struct App {
    let id,name,icon,words:String
    let fallback:String?
    init(_ id:String,_ name:String,_ icon:String,words:String="",fallback:String?=nil) {
        self.fallback=fallback
        self.id=id; self.name=name; self.icon=icon; self.words=words
    }
}
private let launcherFolders = [developerFolder,utilityFolder,outsideFolder].map {
    App("match:group:"+$0,NativeVolume.name($0),"folder")
}
var matches:[App] {
    let base=results()
    guard overlay != "spotlight" else {return spotlightResults(base)}
    if query.isEmpty {
        // Keep built-in shortcuts such as Terminal alongside the Finder folders.
        return launcherFolders+base.filter{!opensOutside($0.id) || applicationFolder($0.id)=="Applications"}
    }
    return base+launcherFolders.filter{$0.name.lowercased().contains(query.lowercased())}
}
func results()->[App] {
    // A name that starts with what was typed comes first, then one that contains it, then the keywords of the launcher.
    let q=query.lowercased()
    return apps.compactMap { a -> (Int,String,App)? in
        let name=a.name.lowercased()
        if a.id=="textedit",["textedit","text editor","code editor"].contains(where:{$0.hasPrefix(q)}) {return (0,name,a)}
        let alias=["assistant":"pacific ai","care":"pacific care","about":"about pacific os"][a.id]
        let rank=q.isEmpty || name.hasPrefix(q) || alias==q ? 0:name.contains(q) ? 1:a.words.contains(q) ? 2:3
        return rank<3 ? (rank,name,a):nil
    }.sorted{($0.0,$0.1)<($1.0,$1.1)}.map{$0.2}
}
func app(_ id:String)->App { id==HydraReader.id ? App(id,"Hydra Activity","terminal"):id=="networkanalysis" ? App(id,"Network Analysis","settings"):(id=="aibrief" || id=="aifigure") ? App(id,"Nautica AI","assistant"):isOutsideWindow(id) ? outsideApp(id):apps.first(where:{$0.id==appID(id)}) ?? App(id,id,"folder") }
func appID(_ id:String)->String {isEditor(id) ? "textedit":isSticky(id) ? "stickies":isTerminal(id) ? "terminal":isFinder(id) ? "files":id}
