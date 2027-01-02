import FoundationEssentials
import PacificNativeKit
import Glibc

let uiFix=UIFix()

final class UIFix {
    final class Snapshot {
        var texture:Float=0,w=0,h=0
        init(ref:String,path:String,context:String) {self.ref=ref;self.path=path;self.context=context}
        deinit {if texture != 0 {gpu.forgetWebPage(texture)}}
        let ref,path,context:String
        var image:String {"/run/insights/"+ref+"-0.jpg"}
    }
    let loader=PhotoLoader()
    var split=500,zoom=false,panX=0,panY=0
    let version="1.0.0 (Build 1)",developer="User 0101 + Codex"
    var details:String {"Version "+version+"\n"+developer+"\nReview UI changes with Codex and compare captures."}
    let scopes=["Micro","Macro"]
    var before:Snapshot?,after:Snapshot?,proposal:FixProposal?
    var current=0,scope=0,offset=0,limit=0
    var turns=[FixTurn]() {didSet {wrappedWidth=0}}
    var draft=Editor(),waiting=false,notice=""
    var wrappedWidth=0,wrapped=[(String,Bool)]()
    var prompt:String {draft.buffer.text}
    var ready:Bool {before != nil && prompt.contains{!$0.isWhitespace}}
    var hasSketch:Bool {proposal?.elements.isEmpty==false}
    var snapshots:[Snapshot] {[before,after].compactMap{$0}}
    var busy:Bool {waiting || insightBusy || asking}
    var brief:String {
        var lines=["UI Fix · "+scopes[scope]]
        for (i,shot) in snapshots.enumerated() {lines.append((i==0 ? "Before — ":"After — ")+shot.context+" · "+shot.path)}
        for turn in turns {lines+=["Request — "+turn.request,"Proposal — "+turn.answer]}
        if ready {lines.append("Draft — "+prompt)}
        if let proposal {lines.append("Estimate — "+proposal.estimate)}
        return lines.joined(separator:"\n\n")
    }
    func copyBrief() {pasteboard=brief;notice="Copied the brief and local image paths.";dirty()}
    func replace(_ second:Bool,_ action:@escaping ()->Void) {
        guard !busy else {return}
        if !second && (!turns.isEmpty || after != nil) {
            ask("Start another review?","This clears the conversation and comparison. Your screenshots stay in Screenshots.",icon:"uifix",["Start New","Cancel"],destroys:true){n,_ in if n==0 {action()}}
        } else {action()}
    }
    func select(_ second:Bool=false) {
        replace(second) {
            selectForReview {path,area in
                let owner=stack.reversed().first{$0 != "uifix" && windowBox($0)?.has(area.cx,area.cy)==true}
                let title=owner.map{$0=="settings" ? settingsTitle:app($0).name} ?? "Desktop"
                self.load(path,second,title+"  ·  \(area.w) × \(area.h) pt")
            }
        }
    }
    func open(_ second:Bool) {
        replace(second) {
            FinderSheet.present(in:"Screenshots",title:second ? "Choose After":"Choose Before",format:"Screenshots and images",includeBinary:true,accepts:NativeVolume.image){path,_ in
                self.load(path,second,"Imported image")
                return nil
            }
        }
    }
    func load(_ path:String,_ second:Bool,_ context:String) {
        var q=InsightRequest("attach")
        q.paths=[path];q.remember=false
        notice=""
        insight(q){result in
            guard result.images==1,let ref=result.ref else {complain("Choose a single PNG or JPEG image.");return}
            let shot=Snapshot(ref:ref,path:path,context:context)
            self.loader.request(shot.image,1152)
            self.split=500;self.zoom=false;self.panX=0;self.panY=0
            if second {self.after=shot;self.current=3}
            else {
                if !self.turns.isEmpty || self.after != nil {self.draft=Editor()}
                self.before=shot;self.after=nil;self.proposal=nil;self.turns=[];self.current=0
            }
            self.offset=0;dirty()
        }
    }
    func send() {
        guard !waiting,ready,let before else {return}
        guard !on("aiPrivate") else {complain("Private mode is on. Codex image review needs online access.");return}
        let question=prompt,images=snapshots.map{$0.ref}
        let context=FixPrompt(scope:scopes[scope],selection:before.context,request:question)
        guard let text=context.packet(turns) else {complain("Shorten this request to fit in one message.");return}
        let pictures=images.count==1 ? "the Before image":"both the Before and After images"
        ask("Send to Codex?","Share "+pictures+", the selection description, your request and recent discussion online for a read-only review. Check for sensitive content first.",icon:"uifix",["Send","Cancel"]){n,_ in
            guard n==0,self.prompt==question,images==self.snapshots.map({$0.ref}),!on("aiPrivate") else {return}
            let issue=discussUI(text,images:images){response,error in
                self.waiting=false
                guard error.isEmpty else {self.notice=error;dirty();return}
                guard let plan=FixProposal.parse(response) else {
                    self.notice="Incomplete proposal. Your draft is ready to retry.";dirty();return
                }
                self.turns.append(FixTurn(request:question,answer:plan.answer))
                if self.turns.count>30 {self.turns.removeFirst()}
                self.proposal=plan
                self.current=self.hasSketch ? 1:(self.after==nil ? 0:2)
                self.offset=0;self.draft=Editor();self.notice="";dirty()
            }
            self.notice=issue;self.waiting=issue.isEmpty;dirty()
        }
    }
    func stop(){if waiting {stopUIDiscussion()}}
    func scroll(_ lines:Int){offset=max(0,min(limit,offset-lines));dirty()}
    func key(_ key:Int32,_ code:Int32) {
        switch key {
        case 0xff51 where current==3 && prompt.isEmpty,0xff53 where current==3 && prompt.isEmpty:
            split=max(0,min(1000,split+(key==0xff51 ? -25:25)))
        case 0xff1b:if waiting {stop()} else {notice=""}
        case 0xff55,0xff56:scroll(key==0xff55 ? -7:7)
        case 0xff0d where shift_pressed()==0,0xff8d where shift_pressed()==0:if ready {send()} else if before==nil {select()}
        default:if !waiting {draft.key(key,code)}
        }
        dirty()
    }
    @discardableResult func shortcut(_ key:Int32)->Bool {
        switch key {
        case 110:select()
        case 111:open(shift_pressed() != 0 && before != nil)
        case 97,99,118,120,121,122:
            if !waiting,let verb=[97:"Select All",99:"Copy",118:"Paste",120:"Cut",121:"Redo",122:shift_pressed()==0 ? "Undo":"Redo"][Int(key)] {draft.edit(verb)}
        default:return false
        }
        dirty();return true
    }
    var fileMenu:[MenuItem] {[
        MenuItem("Select Area…","⌘N",enabled:!busy){self.select()},
        MenuItem("Open Before…","⌘O",enabled:!busy){self.open(false)},
        MenuItem("Capture After…",enabled:!busy && before != nil){self.select(true)},
        MenuItem("Open After…","⇧⌘O",enabled:!busy && before != nil){self.open(true)},
        .divider,MenuItem("Close","⌘W"){closePage("uifix")}]}
    var editMenu:[MenuItem] {[
        MenuItem("Undo","⌘Z"){self.shortcut(122)},MenuItem("Redo","⇧⌘Z"){self.shortcut(121)},.divider,
        MenuItem("Cut","⌘X"){self.shortcut(120)},MenuItem("Copy","⌘C"){self.shortcut(99)},
        MenuItem("Paste","⌘V"){self.shortcut(118)},MenuItem("Select All","⌘A"){self.shortcut(97)},.divider,
        MenuItem("Copy Brief",enabled:before != nil){self.copyBrief()}]}
}
