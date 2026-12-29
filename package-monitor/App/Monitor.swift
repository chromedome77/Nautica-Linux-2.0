import Foundation
import AppKit
import PacificApp
import Dispatch

struct Alert:Decodable {
    let id,title:String
    let kev,possible,fixed:Bool
}
struct Change:Decodable {let at:Double,version,source,repo:String,digest:String?}
struct Package:Decodable {
    let name,scope,version,before,base,desc,packager,repo,source,digest,change,archive,files,signature:String
    let level,bytes:Int,build,buildChecked:Bool,missing:[String]
    let verifiedAt:Double?
    let users,reasons,news:[String],alerts:[Alert],history:[Change]
    var key:String {scope+"/"+name}
    var pending:Bool {scope=="Pending"}
    var config:Bool {scope=="Config"}
    var added:Bool {pending && before.isEmpty}
    var priority:Int {level*10+(added ? 3:0)+(alerts.contains{$0.kev && !$0.possible && !$0.fixed} ? 5:0)}
    var label:String {level>1 ? "Alert":added ? "New":level>0 ? "Review":alerts.isEmpty ? "":alerts.allSatisfy{$0.fixed} ? "Fix":"CVE"}
    var versions:String {before.isEmpty ? version:before+"  →  "+version}
    func matches(_ q:String)->Bool {
        q.isEmpty || [name,base,desc,repo,packager,source,version].contains{$0.localizedCaseInsensitiveContains(q)} ||
        alerts.contains{$0.id.localizedCaseInsensitiveContains(q)}
    }
}
struct Feeds:Decodable {let arch:Bool,kev:String,news:[String]}
struct Report:Decodable {
    let at:Double,rows:[Package],source:String,lock,plan,tools,files,full:Bool,feeds:Feeds
    var gaps:[String] {
        var g=[String]()
        if !plan {g.append("upgrade plan")}
        if source != "Arch mirror" {g.append("fresh index")}
        if !feeds.arch {g.append("Arch CVEs")}
        if feeds.kev.isEmpty {g.append("CISA KEV")}
        if feeds.news.isEmpty {g.append("Arch news")}
        if !files {g.append("file scan")}
        return g
    }
}
func stamp(_ seconds:Double)->String {
    let f=DateFormatter();f.dateFormat="MMM d, HH:mm"
    return f.string(from:Date(timeIntervalSince1970:seconds))
}
let contents=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
struct Failure:LocalizedError {let errorDescription:String?}
func review(_ scan:Bool,_ verify:Bool)throws->Report {
    let p=Process(),pipe=Pipe(),err=Pipe()
    p.executableURL=contents.appendingPathComponent("Helpers/package-review")
    p.arguments=[verify ? "--verify":scan ? "--scan":"--show"];p.standardOutput=pipe;p.standardError=err
    try p.run()
    let output=pipe.fileHandleForReading.readDataToEndOfFile()
    p.waitUntilExit()
    guard p.terminationStatus==0 else{
        let note=String(decoding:err.fileHandleForReading.readDataToEndOfFile().prefix(180),as:UTF8.self)
        throw Failure(errorDescription:note.isEmpty ? "Package check stopped. Try again.":note)
    }
    return try JSONDecoder().decode(Report.self,from:output)
}
struct ReviewModel:WindowCommands {
    enum Action:Hashable {case check,find,coverage}
    let board:Board
    var commands:[AppCommand<Action>] { [AppCommand(.check,"Check Now",shortcut:"r"),AppCommand(.find,"Find Package",shortcut:"f"),AppCommand(.coverage,"Check Coverage",shortcut:"i")] }
    @MainActor static func dispatch(_ action:Action,in window:WindowSession<ReviewModel>){
        let b=window.model.board;guard b.sheet==nil else{return}
        switch action{
        case .check:b.load(true)
        case .find:b.window?.makeFirstResponder(b.search)
        case .coverage:b.coverage()
        }
    }
}
@main struct Monitor:PacificWindowApplication {
    static let identity=AppIdentity("Package Monitor",identifier:"local.nautica.PackageMonitor",developer:"User 0101 + Codex",version:"1.0.0",build:1)
    static let credits="User 0101 + Codex\nArch Linux, CISA KEV, pacman, GnuPG and SQLite"
    static let allowsNewWindows=false,quitsOnLastClose=true
    static let minimumSize=CGSize(width:770,height:500)
    static var windowSize:CGSize{
        let s=NSScreen.main?.frame.size ?? CGSize(width:1280,height:880)
        return CGSize(width:max(770,min(s.width-76,1080)),height:max(500,min(s.height-135,735)))
    }
    static func makeModel()->ReviewModel {ReviewModel(board:Board(frame:NSRect(origin:.zero,size:windowSize)))}
    static func makeContentView(_ window:WindowSession<ReviewModel>)->NSView {window.model.board}
    static func refresh(_ view:NSView,in window:WindowSession<ReviewModel>){view.needsDisplay=true}
    static func opened(_ window:WindowSession<ReviewModel>){window.model.board.start()}
    static func closing(_ window:WindowSession<ReviewModel>){window.model.board.close()}
}
@MainActor final class Board:NSView,NSTextFieldDelegate{
    override var isFlipped:Bool{true}
    override var acceptsFirstResponder:Bool{true}
    struct Hit {let id:String,rect:CGRect,invoke:()->Void}
    let search=NSSearchField(frame:.zero)
    var hits=[Hit](),focus="",hover="",pressed="",busy=false,closed=false,problem=""
    var report:Report?,groups=[[Package]](repeating:[],count:6),shown=[Package]()
    var group=0,section=0,selected=0,offset=0,scroll:CGFloat=0,maxScroll:CGFloat=0
    var column:CGFloat {max(288,min(392,floor(bounds.width*0.371)))}
    var capacity:Int {max(1,Int((bounds.height-267)/53))}
    var active:Package? {shown.indices.contains(selected) ? shown[selected]:nil}
    var scanStart=Date(),installing=false
    var schedule:Bool {
        FileManager.default.fileExists(atPath:NSHomeDirectory()+"/.config/systemd/user/timers.target.wants/nautica-package-monitor.timer")
    }
    func start(){
        search.placeholderString="Find package or CVE";search.delegate=self
        addSubview(search);layout();window?.makeFirstResponder(self)
        load(false)
    }
    override func layout(){let w=bounds.width;let width=min(260,w-600);search.frame=CGRect(x:w-width-22,y:88,width:width,height:32)}
    func close(){closed=true;hits=[]}
    func load(_ scan:Bool,_ verify:Bool=false){
        guard !closed && !busy else{return}
        busy=true;problem="";needsDisplay=true;scanStart=Date()
        if scan{tick()}
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result{try review(scan,verify)}
            DispatchQueue.main.async { [weak self] in
                guard let self,!closed else{return}
                busy=false
                switch result{
                case .failure(let error):problem=error.localizedDescription
                case .success(let r):
                    let key=active?.key
                    report=r
                    let list=r.rows.sorted{$0.priority != $1.priority ? $0.priority>$1.priority:$0.name<$1.name}
                    groups=[list.filter{$0.pending},list.filter{$0.scope=="Installed"},list.filter{$0.level>0},list.filter{!$0.alerts.isEmpty},list.filter{!$0.history.isEmpty},list.filter{$0.config}]
                    if key==nil && groups[0].isEmpty {group=1}
                    filter(keeping:key)
                }
                needsDisplay=true
            }
        }
    }
    func tick(){guard busy && !closed else{return};needsDisplay=true
        DispatchQueue.main.asyncAfter(deadline:.now()+1){[weak self] in self?.tick()}
    }
    func filter(keeping key:String?=nil){
        shown=groups[group].filter{$0.matches(search.stringValue)}
        offset=0;select(shown.firstIndex{$0.key==key} ?? 0)
        needsDisplay=true
    }
    func select(_ i:Int){
        selected=max(0,min(shown.count-1,i))
        if selected<offset {offset=selected}
        if selected>=offset+capacity{offset=selected-capacity+1}
        scroll=0;needsDisplay=true
    }
    func switchGroup(_ i:Int){group=i;section=0;search.stringValue="";filter()}
    func controlTextDidChange(_ note:Notification){filter()}
    struct Sheet {let title,body,button:String;let proceed:(()->Void)?}
    var sheet:Sheet?
    func present(_ title:String,_ body:String,_ button:String="Done",_ proceed:(()->Void)?=nil){
        sheet=Sheet(title:title,body:body,button:button,proceed:proceed)
        search.isHidden=true;window?.makeFirstResponder(self);focus=proceed==nil ? button:"Cancel"
        hover="";pressed="";hits=[];needsDisplay=true
    }
    func dismiss(){sheet=nil;search.isHidden=false;focus="";hover="";pressed="";hits=[];needsDisplay=true}
    func verify(){
        present("Verify pending archives?","Fetch missing files from the Arch mirror into temporary storage for plans up to 256 MiB. This reveals package requests to the mirror.\n\nThe monitor checks the hash, signature and package identity, then removes its temporary files. Nothing is installed.","Verify"){[weak self] in self?.load(true,true)}
    }
    func coverage(){
        guard let r=report else{return}
        let missing=r.gaps.isEmpty ? "All sources responded. Advisory coverage can still be incomplete.":"Unavailable · "+r.gaps.joined(separator:", ")
        let unreadable=r.rows.filter{$0.files.contains("unreadable") && !$0.files.contains("· 0 unreadable")}.count
        let files="Packages with unreadable files · "+String(unreadable)
        let when=schedule ? "Mondays at 10:00 local time":"Weekly timer not installed"
        let source=r.source+"   ·   "+stamp(r.at)+"\nCISA KEV   ·   "+(r.feeds.kev.isEmpty ? "Unavailable":r.feeds.kev)
        let warning=r.lock ? "Pacman was busy. Run the checks again.":"Check Now inspects cached archives. Verify Archives can fetch missing files. No check proves a package is safe."
        present("Check coverage",missing+"\n\n"+source+"\n"+files+"\n"+when+"\n\n"+warning,"Arch News"){[weak self] in self?.open("https://archlinux.org/news/")}
    }
    func open(_ target:String){if let url=URL(string:target),url.scheme=="https"{NSWorkspace.shared.open(url)}}
    func hit(_ e:NSEvent)->Hit?{let p=convert(e.locationInWindow,from:nil);return hits.last{$0.rect.contains(p)}}
    override func mouseDown(with e:NSEvent){window?.makeFirstResponder(self);focus="";pressed=hit(e)?.id ?? "";needsDisplay=true}
    override func mouseUp(with e:NSEvent){let target=hit(e);if target?.id==pressed{target?.invoke()};pressed="";needsDisplay=true}
    override func mouseMoved(with e:NSEvent){let id=hit(e)?.id ?? "";if hover != id{hover=id;needsDisplay=true}}
    override func mouseExited(with e:NSEvent){hover="";needsDisplay=true}
    override func scrollWheel(with e:NSEvent){
        guard sheet==nil,e.scrollingDeltaY != 0 else{return}
        let step=e.scrollingDeltaY<0 ? 1 : -1
        if convert(e.locationInWindow,from:nil).x<column+26{offset=max(0,min(shown.count-capacity,offset+step*2))}
        else{scroll=min(maxScroll,max(0,scroll+CGFloat(step)*55))}
        focus="";needsDisplay=true
    }
    override func keyDown(with e:NSEvent){
        if sheet != nil{
            if e.keyCode==0xff1b{dismiss();return}
            if ![0xff09,0xfe20,0xff0d,0xff8d,32].contains(e.keyCode){return}
        }
        switch e.keyCode{
        case 0xff52,0xff54:select(selected+(e.keyCode==0xff52 ? -1:1));focus="row-\(selected)"
        case 0xff51,0xff53:section=(section+(e.keyCode==0xff51 ? 3:1))%4;scroll=0
        case 0xff55,0xff56:select(selected+(e.keyCode==0xff55 ? -capacity:capacity))
        case 0xff50:select(0)
        case 0xff57:select(shown.count-1)
        case 0xff09,0xfe20:
            guard !hits.isEmpty else{return}
            let back=e.modifierFlags.contains(.shift),i=hits.firstIndex{$0.id==focus} ?? (back ? 0:-1)
            focus=hits[(i+(back ? -1:1)+hits.count)%hits.count].id
        case 0xff0d,0xff8d,32:hits.first{$0.id==focus}?.invoke()
        case 0xff1b:focus="";pressed="";search.stringValue="";filter()
        default:super.keyDown(with:e);return
        }
        needsDisplay=true
    }
    override func draw(_ rect:NSRect){paint()}
}
