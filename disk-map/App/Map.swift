import AppKit
import Foundation
import PacificApp
import Dispatch

struct Item:Decodable {
    let name:String,dir,link:Bool,mtime,bytes,files,gaps:Int,sizes:[Int]
}
struct Report:Decodable {
    let now,skipped:Int,types,errors,excluded:[String],rows,images:[Item]
}
struct Location:Equatable {
    let root:String
    var outside=false,within=""
    var path:String{within.isEmpty ? root:(root as NSString).appendingPathComponent(within)}
    var title:String{outside && within.isEmpty ? "Outside Nautica":(path as NSString).lastPathComponent.isEmpty ? "/":(path as NSString).lastPathComponent}
}
struct Visit {
    var place:Location, report:Report? = nil
    var images=false,sort=0,age=0,query="",offset=0,selected = -1
}
let home=NSHomeDirectory(),projects=home+"/Projects"
let helper=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Helpers/diskmap")
func amount(_ bytes:Int)->String{
    var n=Double(bytes)
    for u in ["B","KiB","MiB","GiB","TiB","PiB"]{
        if n<1024{return u=="B" ? "\(bytes) B":String(format:"%.2f ",n)+u}
        n/=1024
    }
    return String(format:"%.2f EiB",n)
}
func pretty(_ path:String)->String{
    if path==home{return "~"}
    return path.hasPrefix(home+"/") ? "~"+path.dropFirst(home.count):path
}
struct Model:WindowCommands {
    enum Action:Hashable {case back,refresh,open,find,images,info}
    let board:Board
    var commands:[AppCommand<Action>] {[
        AppCommand(.back,"Back",shortcut:"["),AppCommand(.open,"Choose Folder…",shortcut:"o"),
        AppCommand(.refresh,"Rescan",shortcut:"r"),AppCommand(.find,"Find",shortcut:"f"),
        AppCommand(.images,"Toggle Disk Images",shortcut:"i"),AppCommand(.info,"Scan Details",shortcut:"d")]}
    @MainActor static func dispatch(_ action:Action,in window:WindowSession<Model>){
        let b=window.model.board
        switch action{
        case .back:b.back()
        case .open:b.choose()
        case .refresh:b.scan()
        case .find:b.window?.makeFirstResponder(b.search)
        case .images:b.mode(!b.state.images)
        case .info:b.details()
        }
    }
}
@main struct DiskMap:PacificWindowApplication {
    static let identity=AppIdentity("Disk Map",identifier:"local.nautica.DiskMap",developer:"User 0101 + Codex",version:"1.0.0",build:1)
    static let credits="User 0101 + Codex\nBuilt with PacificApp, Swift and Rust"
    static let allowsNewWindows=false,quitsOnLastClose=true
    static let minimumSize=CGSize(width:780,height:510)
    static var windowSize:CGSize{
        let s=NSScreen.main?.frame.size ?? CGSize(width:1280,height:880)
        return CGSize(width:max(780,min(s.width-78,1060)),height:max(510,min(s.height-138,726)))
    }
    static func makeModel()->Model {Model(board:Board(frame:NSRect(origin:.zero,size:windowSize)))}
    static func makeContentView(_ window:WindowSession<Model>)->NSView {window.model.board}
    static func refresh(_ view:NSView,in window:WindowSession<Model>){view.needsDisplay=true}
    static func opened(_ window:WindowSession<Model>){window.model.board.start()}
    static func closing(_ window:WindowSession<Model>){window.model.board.close()}
}

@MainActor final class Board:NSView,NSTextFieldDelegate {
    override var isFlipped:Bool{true}
    override var acceptsFirstResponder:Bool{true}
    struct Hit{let id:String,rect:CGRect,invoke:()->Void}
    let search=NSSearchField(frame:.zero)
    var hits=[Hit](),focus="",pressed="",hover="",problem=""
    var state=Visit(place:Location(root:home)),history=[Visit](),task:Process?,started=Date()
    var rows=[Item](),totals=[Int](repeating:0,count:6),files=0
    var capacity:Int{max(1,Int((bounds.height-302)/44))}
    var hasProjects:Bool{FileManager.default.fileExists(atPath:projects)}
    var hasOS:Bool{FileManager.default.fileExists(atPath:projects+"/NauticaOS")}
    func start(){
        search.placeholderString="Find in results";search.delegate=self
        addSubview(search);layout();window?.makeFirstResponder(self)
        if CommandLine.arguments.count==2,CommandLine.arguments[1].hasPrefix("/"){
            state.place=Location(root:CommandLine.arguments[1])
        }else if hasProjects{state.place=Location(root:projects,outside:hasOS)}
        scan()
    }
    override func layout(){
        let w=min(232,bounds.width-652)
        search.frame=CGRect(x:bounds.width-26-w,y:181,width:w,height:32)
    }
    func stop(){
        if let p=task{task=nil;if p.isRunning{p.terminate()};problem="Scan stopped";needsDisplay=true}
    }
    func close(){stop();hits=[]}
    func go(_ dest:Location){
        if dest==state.place{scan();return}
        stop()
        if state.report != nil{history.append(state);if history.count>10{history.removeFirst()}}
        state=Visit(place:dest);search.stringValue="";filter();scan()
    }
    func back(){
        guard let last=history.popLast() else{return}
        stop();problem="";state=last;search.stringValue=state.query;filter(reset:false)
    }
    func choose(){
        let p=NSOpenPanel();p.canChooseFiles=false;p.canChooseDirectories=true;p.title="Scan Folder"
        if p.runModal() == .OK,let u=p.url{go(Location(root:u.path))}
    }
    func scan(){
        stop();problem="";started=Date()
        let p=Process(),pipe=Pipe(),dest=state.place
        p.executableURL=helper
        p.arguments=["--catalog","--json","--within",dest.within]+(dest.outside ? ["--outside"]:[])+["--",dest.root]
        p.standardOutput=pipe;p.standardError=pipe
        do{try p.run()}catch{problem=error.localizedDescription;needsDisplay=true;return}
        task=p;tick(p)
        DispatchQueue.global(qos:.utility).async{
            let data=pipe.fileHandleForReading.readDataToEndOfFile()
            p.waitUntilExit()
            let report=try? JSONDecoder().decode(Report.self,from:data)
            DispatchQueue.main.async{[weak self] in
                guard let self,self.task === p else{return}
                self.task=nil
                if let report{self.state.report=report;self.filter(reset:false)}
                else{self.problem=p.terminationStatus==0 ? "Couldn’t read the scan result.":String(decoding:data.prefix(220),as:UTF8.self);self.needsDisplay=true}
            }
        }
    }
    func tick(_ p:Process){
        guard task === p else{return}
        needsDisplay=true
        DispatchQueue.main.asyncAfter(deadline:.now()+0.3){[weak self] in self?.tick(p)}
    }
    func mode(_ images:Bool){
        guard state.images != images else{return}
        state.images=images;state.sort=images ? 1:0;search.stringValue="";filter()
    }
    func filter(reset:Bool=true){
        focus="";state.query=search.stringValue
        if reset{state.offset=0;state.selected = -1}
        totals=Array(repeating:0,count:6);files=0;rows=[]
        defer{needsDisplay=true}
        guard let r=state.report else{return}
        for item in state.images ? r.images:r.rows{
            if !state.query.isEmpty && !item.name.localizedCaseInsensitiveContains(state.query){continue}
            if item.mtime==0 && state.age != 0{continue}
            let recent=r.now-item.mtime<604800
            if (state.age==1 && !recent) || (state.age==2 && recent){continue}
            files+=item.files
            for i in totals.indices{totals[i]+=item.sizes[i]}
            rows.append(item)
        }
        let sort=state.sort
        rows.sort{a,b in
            if sort==0 && a.bytes != b.bytes{return a.bytes>b.bytes}
            if sort==1 && a.mtime != b.mtime{return a.mtime<b.mtime}
            if sort==2 && a.mtime != b.mtime{return a.mtime>b.mtime}
            return a.name<b.name
        }
        state.offset=min(state.offset,max(0,rows.count-capacity));state.selected=min(state.selected,rows.count-1)
    }
    func controlTextDidChange(_ note:Notification){filter()}
    func alert(_ title:String,_ message:String){
        let a=NSAlert();a.messageText=title;a.informativeText=message;a.addButton(withTitle:"OK");_ = a.runModal()
    }
    func details(){
        guard let r=state.report else{return}
        var lines=[pretty(state.place.path),"Allocated blocks on one filesystem. Hard links count once. Shared blocks may overlap. Folder age uses the newest modification."]
        lines.append(totals.indices.filter{totals[$0]>0}.map{r.types[$0]+"  "+amount(totals[$0])}.joined(separator:"   ·   "))
        if !r.excluded.isEmpty{lines.append("Excluded\n"+r.excluded.joined(separator:"\n"))}
        if r.skipped>0{lines.append("\(r.skipped) skipped · partial total\n"+r.errors.prefix(5).joined(separator:"\n"))}
        if r.skipped>5{lines.append("More paths available with diskmap --json.")}
        alert("Scan details",lines.joined(separator:"\n\n"))
    }
    func inspect(_ i:Int){
        guard rows.indices.contains(i) else{return}
        let r=rows[i];state.selected=i
        if r.dir && !r.name.contains("�"){
            var dst=state.place
            dst.within=dst.within.isEmpty ? r.name:dst.within+"/"+r.name
            go(dst)
        }else{
            let f=DateFormatter();f.dateFormat="MMM d, yyyy · HH:mm"
            let base=state.images ? state.place.root:state.place.path
            var lines=[pretty((base as NSString).appendingPathComponent(r.name)),amount(r.bytes)+" on disk","Modified "+f.string(from:Date(timeIntervalSince1970:Double(r.mtime)))]
            if r.link{lines.append("Symbolic link. Target excluded.")}
            if state.images{lines.append("Modification time can’t confirm last use. This image may be a base for other disks.")}
            alert((r.name as NSString).lastPathComponent,lines.joined(separator:"\n\n"))
        }
    }
    func hit(_ e:NSEvent)->Hit?{let p=convert(e.locationInWindow,from:nil);return hits.last{$0.rect.contains(p)}}
    override func mouseDown(with e:NSEvent){window?.makeFirstResponder(self);focus="";pressed=hit(e)?.id ?? "";needsDisplay=true}
    override func mouseUp(with e:NSEvent){let target=hit(e);if target?.id==pressed{target?.invoke()};pressed="";needsDisplay=true}
    override func mouseMoved(with e:NSEvent){let id=hit(e)?.id ?? "";if hover != id{hover=id;needsDisplay=true}}
    override func mouseExited(with e:NSEvent){hover="";needsDisplay=true}
    override func scrollWheel(with e:NSEvent){
        guard e.scrollingDeltaY != 0 else{return}
        state.offset=max(0,min(rows.count-capacity,state.offset+(e.scrollingDeltaY<0 ? 2:-2)))
        focus="";needsDisplay=true
    }
    override func keyDown(with e:NSEvent){
        switch e.keyCode{
        case 0xff52,0xff54,0xff55,0xff56,0xff50,0xff57:
            let step=[0xff52,0xff54].contains(e.keyCode) ? 1:capacity
            let next=state.selected+([0xff52,0xff55].contains(e.keyCode) ? -step:step)
            state.selected=max(0,min(rows.count-1,e.keyCode==0xff50 ? 0:e.keyCode==0xff57 ? rows.count-1:next))
            state.offset=max(state.selected-capacity+1,min(state.selected,state.offset));focus=""
        case 0xff09,0xfe20:
            guard !hits.isEmpty else{return}
            let back=e.modifierFlags.contains(.shift),i=hits.firstIndex{$0.id==focus} ?? (back ? 0:-1)
            focus=hits[(i+(back ? -1:1)+hits.count)%hits.count].id
        case 0xff0d,0xff8d,32,0xff53:
            if let h=hits.first(where:{$0.id==focus}){h.invoke()}else{inspect(state.selected)}
        case 0xff08,0xff51:back()
        case 0xff1b:if task != nil{stop()}else{search.stringValue="";filter()}
        default:super.keyDown(with:e);return
        }
        needsDisplay=true
    }
    override func draw(_ rect:NSRect){paint()}
}
