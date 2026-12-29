import AppKit
import Foundation
import Dispatch
import PacificApp

struct Workspace: WindowCommands {
    enum Action: Hashable { case show(Page), open, refresh }
    let board: Board
    var available = true
    var active = Page.changes
    var commands: [AppCommand<Action>] {
        Page.allCases.enumerated().map { i, page in
            AppCommand(.show(page), page.rawValue, shortcut: Character(String(i+1)), enabled: available)
        } + [
            AppCommand(.open, "Open Folder…", shortcut: "o", enabled: available),
            AppCommand(.refresh, active == .cloud ? "Sync all" : "Refresh", shortcut: "r", enabled: available)
        ]
    }
    @MainActor static func dispatch(_ action: Action, in window: WindowSession<Workspace>) {
        let board = window.model.board
        switch action {
        case .show(let page): board.go(page)
        case .open:
            if let path = board.folder("Open a trusted Git project") { board.open(path) }
        case .refresh: board.refresh()
        }
    }
}

@main struct Manager: PacificWindowApplication {
    static let identity = AppIdentity("GitHub Manager", identifier: "local.app.GitHubManager",
                                      developer: "User 0101 + Codex / Claude", version: "1.2.0", build: 4)
    static let allowsNewWindows = false
    static let quitsOnLastClose = true
    static let minimumSize = CGSize(width: 810, height: 535)
    static var windowSize: CGSize {
        let screen = NSScreen.main?.frame.size ?? NSSize(width:1200,height:800)
        return CGSize(width:max(810,min(1020,screen.width-24)),height:max(535,min(676,screen.height-76)))
    }
    static func makeModel() -> Workspace {
        if let h = getenv("HOME") { setenv("CFFIXED_USER_HOME", h, 0) }
        return Workspace(board: Board(frame: NSRect(origin: .zero, size: windowSize)))
    }
    static func makeContentView(_ window: WindowSession<Workspace>) -> NSView {
        let board = window.model.board
        board.attach(window)
        refresh(board, in: window)
        return board
    }
    static func refresh(_ view: NSView, in window: WindowSession<Workspace>) {
        window.model.board.updateNavigation(window)
    }
    static func opened(_ window: WindowSession<Workspace>) { window.model.board.start() }
    static func closing(_ window: WindowSession<Workspace>) { window.model.board.hits.removeAll() }
}

@MainActor final class Board:NSView,NSTextFieldDelegate {
    override var isFlipped:Bool {true}
    override func draw(_ rect:NSRect) {paint(rect)}
    let search=NSSearchField(frame:.zero), input=NSTextField(frame:.zero)
    let verification=NSTextField(frame:.zero)
    weak var session: WindowSession<Workspace>?
    private var navigation = [Workspace.Action: NSButton]()
    var managed: Row? { didSet { syncNavigation() } }
    var operation="",visibility=""
    var hits:[(CGRect,()->Void)]=[]
    var page=Page.changes, rows=[Row](), repo:Repository?, branch="", recent=[String]()
    var busy=false { didSet { syncNavigation() } }
    var warning="", notice="", offset=0, preview="", selected="", model="", question="", commit=""
    var list:[Row] {
        rows.filter{(visibility.isEmpty || visibility==$0.mark) && (search.stringValue.isEmpty || ($0.label+" "+$0.detail+" "+$0.mark).localizedCaseInsensitiveContains(search.stringValue))}
    }
    static var pins:URL {
        let home=ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        return URL(fileURLWithPath:home).appendingPathComponent(".config/nautica-github/projects.json")
    }
    static func tabRect(_ i: Int) -> CGRect { CGRect(x: 12, y: 119+i*39, width: 202, height: 35) }

    var openRect: CGRect { CGRect(x: 20, y: bounds.height-50, width: 186, height: 31) }
    var refreshRect: CGRect { CGRect(x: bounds.width-113, y: 26, width: 85, height: 31) }

    func attach(_ window: WindowSession<Workspace>) {
        session = window
        for command in window.commands {
            let button = NSButton(frame: .zero)
            button.isBordered = false
            navigation[command.id] = button
            addSubview(button)
        }
    }

    func updateNavigation(_ window: WindowSession<Workspace>) {
        for command in window.commands {
            guard let button = navigation[command.id] else { continue }
            window.connect(button, to: command.id)
            button.setAccessibilityLabel(command.title)
            button.setAccessibilityHelp(command.id == .show(window.model.active) ? "Current section" : nil)
        }
    }

    private func syncNavigation() {
        let available = !busy && managed == nil
        guard let session, available != session.model.available || page != session.model.active else { return }
        session.update { $0.available = available; $0.active = page }
    }

    func start() {
        search.setAccessibilityLabel("Filter this view")
        verification.setAccessibilityLabel("Confirm owner and repository")
        search.placeholderString="Filter this view"; search.delegate=self
        verification.placeholderString="owner/repository";verification.delegate=self
        addSubview(search);addSubview(input);addSubview(verification)
        if let data=try? Data(contentsOf:Self.pins),let paths=try? JSONDecoder().decode([String].self,from:data) { recent=paths }
        if CommandLine.arguments.count==3 && CommandLine.arguments[1]=="--folder" { open(CommandLine.arguments[2]) }
        else {go(.cloud)}
    }
    override func layout() {
        for (i, page) in Page.allCases.enumerated() { navigation[.show(page)]?.frame = Self.tabRect(i) }
        navigation[.open]?.frame = openRect
        navigation[.refresh]?.frame = refreshRect
        verification.frame=CGRect(x:274,y:348,width:bounds.width-322,height:32)
        search.frame=CGRect(x:bounds.width-300,y:26,width:175,height:30)
        input.frame=CGRect(x:254,y:bounds.height-81,width:bounds.width-443,height:32)
    }
    func controlTextDidChange(_ note: Notification) {if managed==nil {offset=0};needsDisplay=true}
    override func mouseDown(with e:NSEvent) {
        let point=convert(e.locationInWindow,from:nil)
        if !busy, let hit=hits.last(where:{$0.0.contains(point)}) {hit.1();needsDisplay=true}
    }
    override func scrollWheel(with e:NSEvent) {
        if managed != nil {return}
        let count=preview.isEmpty ? list.count : lines.count
        let per=preview.isEmpty ? pageSize : lineCount
        offset=max(0,min(max(0,count-per),offset+(e.scrollingDeltaY<0 ? 2 : -2)));needsDisplay=true
    }
    @discardableResult func confirm(_ title:String,_ message:String,_ action:String)->Bool {
        let alert=NSAlert()
        alert.messageText=title;alert.informativeText=message
        alert.addButton(withTitle:action);alert.addButton(withTitle:"Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
    func folder(_ title:String)->String? {
        let panel=NSOpenPanel();panel.title=title;panel.canChooseFiles=false;panel.canChooseDirectories=true
        return panel.runModal() == .OK ? panel.url?.path:nil
    }
    func job<T>(_ title:String,_ work:@escaping ()throws->T,_ done:@escaping(T)->Void) {
        guard !busy else{return}
        busy=true;notice=title;warning="";needsDisplay=true
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result{try work()}
            DispatchQueue.main.async { [self] in
                guard session?.closed == false else { return }
                busy=false; notice=""
                switch result {
                case .success(let value):done(value)
                case .failure(let error):
                    warning=error.localizedDescription.replacingOccurrences(of:"\n",with:" ")
                }
                needsDisplay=true
            }
        }
    }
    func open(_ path:String) {
        let r=Repository(folder:path)
        job("Checking project…",{try r.git(["rev-parse","--show-toplevel"]).trimmingCharacters(in:.newlines)}) { [self] path in
            guard !path.isEmpty else{return}
            repo=Repository(folder:path);recent.removeAll{$0==path};recent.insert(path,at:0)
            recent=Array(recent.prefix(5))
            try? FileManager.default.createDirectory(at:Self.pins.deletingLastPathComponent(),withIntermediateDirectories:true)
            try? JSONEncoder().encode(recent).write(to:Self.pins,options:.atomic)
            commit="";input.stringValue="";go(.changes)
        }
    }
    func go(_ tab:Page) {
        if page == .changes {commit=input.stringValue}
        if page == .assistant {question=input.stringValue}
        visibility="";page=tab;search.stringValue="";input.stringValue=tab == .changes ? commit : tab == .assistant ? question : ""
        input.setAccessibilityLabel(tab == .assistant ? "Git question" : "Commit message")
        input.placeholderString=tab == .assistant ? "Ask a Git question. Only this text is shared." : "Describe the staged changes"
        refresh()
    }
    func refresh(_ note:String="") {
        manage(nil);preview="";selected="";offset=0;warning="";rows=[];notice=note;needsDisplay=true
        let tab=page
        guard repo != nil || tab == .cloud || tab == .assistant else{return}
        let r=repo ?? .empty
        job(tab == .cloud ? "Syncing all repositories…":"Refreshing "+tab.rawValue.lowercased()+"…",{
            let name=tab == .cloud || tab == .assistant ? "" : try r.branch()
            do {return (name,try r.load(tab))}
            catch {
                if tab == .cloud && !note.isEmpty {throw Failure(text:note+". Sync again to reload the list.")}
                throw error
            }
        }) { [self] name,result in
            if !name.isEmpty {branch=name}
            rows=result;notice=tab == .cloud && note.isEmpty ? "Synced \(result.count) repositories on GitHub":note
        }
    }
    func modify(_ args:[String],_ message:String,clean:Bool=false) {
        guard let r=repo else{return}
        job("Working…",{
            if clean, !(try r.changes()).isEmpty {throw Failure(text:"Commit or put away your changes first.")}
            return try r.git(args)
        }){[self] _ in refresh(message)}
    }
    func inspect(_ row:Row) {
        switch page {
        case .cloud:manage(row)
        case .changes,.history:
            guard let r=repo else{return}
            let history=page == .history
            job("Reading patch…",{
                if history {return try r.git(["show","--no-ext-diff","--no-textconv","--stat","-p",row.key])}
                if row.mark=="??" {return "New file. Stage the file to review its patch before committing."}
                let flags=["diff","--no-ext-diff","--no-textconv"]
                return try r.git(flags+["--cached","--",row.key])+r.git(flags+["--",row.key])
            }){[self] text in selected=row.label;preview=text.isEmpty ? "No text diff available.":text;offset=0}
        case .branches:
            if row.mark != "Current" && confirm("Switch to "+row.key+"?","Only a clean working tree can switch branches.","Switch") {modify(["switch","--",row.key],"Branch switched",clean:true)}
        case .assistant:
            if confirm("Test "+row.label+"?","Send a sample question to this provider. This leaves out your project and message. You can use it for this session after the test.","Test Connection") {
                job("Testing…",{try Repository.empty.ask(row.key,"",test:true)}) { [self] _ in
                    if confirm("Connection works","Only questions typed here will be sent to "+row.label+". Project files stay on your computer.","Use This AI") {model=row.key;notice="Connected to "+row.label}
                }
            }
        default:
            if let url=URL(string:row.key),url.scheme=="https",url.host=="github.com" {NSWorkspace.shared.open(url)}
        }
    }
    func manage(_ row:Row?,_ action:String="") {
        managed=row;operation=action;verification.stringValue="";warning="";notice=""
        verification.isHidden=action.isEmpty
        if !action.isEmpty {window?.makeFirstResponder(verification)}
        needsDisplay=true
    }
    func cloudAction(_ action:String) {
        guard let cloud=managed?.cloud,cloud.permits(action) else{return}
        let typed=verification.stringValue
        if action != "download" {
            guard action==operation,typed==cloud.full_name else {warning="Enter the complete owner/name exactly.";return}
        }
        manage(managed)
        job(action=="download" ? "Downloading ZIP…":"Checking repository and applying change…",{
            try cloud.apply(action,typed)
        }) { [self] message in
            if action=="download" {notice=message}
            else {refresh(message)}
        }
    }
    func clone(_ row:Row) {
        guard row.label.range(of:"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$",options:.regularExpression) != nil,
              let dir=folder("Choose where to clone "+row.label) else{return}
        let dest=URL(fileURLWithPath:dir).appendingPathComponent(String(row.label.split(separator:"/").last!)).path
        if FileManager.default.fileExists(atPath:dest) {warning="That folder already exists.";return}
        job("Cloning…",{try Repository.empty.run("gh",["repo","clone",row.label,dest])}) { [self] _ in open(dest) }
    }
    func publish() {
        guard let r=repo else{return}
        job("Checking push destination…",{try r.git(["remote","get-url","--push","origin"]).trimmingCharacters(in:.newlines)}) { [self] url in
            let target=url.contains("://") && url.contains("@") ? "origin (credentials hidden)" : url
            if confirm("Push "+branch+"?","Send committed changes to "+target+" on the branch "+branch+".","Push") {
                let name=branch
                job("Pushing…",{
                    guard try r.branch()==name,name != "Detached HEAD" else{throw Failure(text:"Refresh and select a branch.")}
                    return try r.git(["push","--set-upstream","origin","refs/heads/"+name+":refs/heads/"+name])
                }){[self] _ in refresh("Pushed to origin")}
            }
        }
    }
    func submit() {
        let text=input.stringValue.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !text.isEmpty else {warning="Enter a message first.";return}
        if page == .assistant {
            let id=model
            guard !id.isEmpty else{warning="Choose and test a provider first.";return}
            if confirm("Send to "+id+"?",text,"Send") {
                job("Waiting for a reply…",{try Repository.empty.ask(id,text,test:false)}){[self] result in
                    selected=id;preview=result;offset=0
                }
            }
        } else if let r=repo {
            job("Checking staged files…",{try r.git(["diff","--cached","--name-only"])}) { [self] files in
                guard !files.isEmpty else {warning="Stage a file first.";return}
                if confirm("Commit all staged files?",text+"\n\n"+String(files.prefix(520)),"Commit") {
                    job("Committing…",{try r.git(["commit","-m",text])}){[self] _ in
                        input.stringValue="";commit="";refresh("Committed locally")
                    }
                }
            }
        }
    }
}
