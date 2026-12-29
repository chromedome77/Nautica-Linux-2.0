import AppKit
import Foundation
import PacificApp
import Dispatch

struct Machine: Decodable {
    let id,name,kind,state,media:String
    let ram,cpus:Int
    let net,arc,attached:Bool
    var off:Bool { state=="Off" }
    var disk:Bool { kind=="disk" }
}
struct Report: Decodable {
    let machines:[Machine]
    let gpu,session,qemu,selected,note:String
    let kvm,ready:Bool
}
struct Failure: Decodable, LocalizedError {
    let error:String
    var errorDescription:String? {error}
}
func runManager(_ action:String,_ argument:String)throws->Report {
    let task=Process(),output=Pipe()
    task.executableURL=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath()
        .deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Helpers/machines")
    task.standardOutput=output;task.arguments=[action,argument]
    try task.run()
    let data=output.fileHandleForReading.readDataToEndOfFile()
    task.waitUntilExit()
    if let failure=try? JSONDecoder().decode(Failure.self,from:data) {throw failure}
    guard task.terminationStatus==0 else {throw Failure(error:"VM helper stopped. Reconnect to check the guest.")}
    return try JSONDecoder().decode(Report.self,from:data)
}
struct Library: WindowCommands {
    enum Action: Hashable {case add,refresh,lab}
    let board:Board
    var commands:[AppCommand<Action>] {
        [AppCommand(.add,"New or Import…",shortcut:"o"),AppCommand(.refresh,"Refresh",shortcut:"r"),AppCommand(.lab,"Firmware Lab",shortcut:"l")]
    }
    @MainActor static func dispatch(_ action:Action,in window:WindowSession<Library>) {
        let board=window.model.board
        switch action {
        case .add:board.add()
        case .refresh:board.request()
        case .lab:board.lab()
        }
    }
}
@main struct Manager: PacificWindowApplication {
    static let identity=AppIdentity("Nautica VM Manager",identifier:"local.app.NauticaVMManager",developer:"User 0101 + Codex",version:"1.2.0",build:3)
    static var credits:String {"User 0101 + Codex\nBased on virt-manager by Red Hat, Daniel P. Berrangé and contributors\nPowered by libvirt and QEMU / KVM"}
    static let allowsNewWindows=false,quitsOnLastClose=true
    static let minimumSize=CGSize(width:760,height:516)
    static var windowSize:CGSize {
        let size=NSScreen.main?.frame.size ?? CGSize(width:1240,height:800)
        return CGSize(width:max(760,min(size.width-48,1030)),height:max(516,min(size.height-150,690)))
    }
    static func makeModel()->Library { Library(board:Board(frame:NSRect(origin:.zero,size:windowSize))) }
    static func makeContentView(_ window:WindowSession<Library>)->NSView { window.model.board }
    static func refresh(_ view:NSView,in window:WindowSession<Library>) { view.needsDisplay=true }
    static func opened(_ window:WindowSession<Library>) {
        let board=window.model.board
        board.window?.makeFirstResponder(board)
        board.poll()
    }
    static func closing(_ window:WindowSession<Library>) { window.model.board.closeBoard() }
}

@MainActor final class Board:NSView {
    override var isFlipped:Bool {true}
    struct Hit {let id:String,rect:CGRect,invoke:()->Void}
    var hits:[Hit]=[]
    var focus="",pressed="",hover=""
    private var queued:(String,String)?
    var layout:Layout { Layout(bounds.size) }
    var canAct:Bool { busy.isEmpty || busy=="list" && queued==nil }
    override var acceptsFirstResponder:Bool {true}
    lazy var chip:NSImage?={
        let root=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent()
        return NSImage(contentsOf:root.appendingPathComponent("Resources/Chip@2x.png"))
    }()
    var info:Report?,chosen="",message="",problem="",busy="",closed=false,offset=0,lastCapacity=0
    var machine:Machine? {info?.machines.first{$0.id==chosen} ?? info?.machines.first}
    func closeBoard(){closed=true;hits=[]}
    func poll(){
        guard !closed else{return}
        request(quiet:true)
        DispatchQueue.main.asyncAfter(deadline:.now()+4){[weak self] in self?.poll()}
    }
    func request(_ action:String="list",argument:String?=nil,quiet:Bool=false){
        let arg=argument ?? machine?.id ?? ""
        guard busy.isEmpty else {
            if busy=="list" && action != "list" && queued==nil {queued=(action,arg)}
            return
        }
        busy=action
        if !quiet {
            message=action=="import" ? "Preparing a private disk copy…":"Checking the local session…"
            problem="";needsDisplay=true
        }
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result{try runManager(action,arg)}
            DispatchQueue.main.async { [self] in
                guard !closed else{return}
                busy=""
                let next=queued;queued=nil
                switch result {
                case .success(let value):
                    let reconnecting=info==nil
                    info=value
                    if action=="import" || !value.machines.contains(where:{$0.id==chosen}) {
                        chosen=value.selected.isEmpty ? machine?.id ?? "":value.selected
                        if let i=value.machines.firstIndex(where:{$0.id==chosen}) {offset=layout.reveal(i,offset:offset,count:value.machines.count)}
                    }
                    if !quiet || !value.note.isEmpty || action=="list" && reconnecting {
                        message=value.note;problem=""
                    }
                    if action=="list",machine?.off==true,message.hasPrefix("Shutdown") {message="Guest shut down."}
                case .failure(let error):
                    problem=error.localizedDescription
                    if action=="list" {info=nil}
                }
                if let (op,id)=next,info != nil && (op=="import" || id==machine?.id){request(op,argument:id)}
                needsDisplay=true
            }
        }
    }
    func lab(){
        defer {needsDisplay=true}
        let start=(ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())+"/Projects/NauticaOS/Previews/Firmware-Lab/Start"
        guard FileManager.default.isExecutableFile(atPath:start) else {
            problem="Firmware Lab is missing from NauticaOS/Previews.";return
        }
        let task=Process()
        task.executableURL=URL(fileURLWithPath:start)
        task.standardOutput=FileHandle.nullDevice;task.standardError=FileHandle.nullDevice
        do {
            try task.run()
            problem="";message="Firmware Lab opens in your browser."
            task.terminationHandler={ [weak self] process in
                DispatchQueue.main.async {
                    if process.terminationStatus != 0 {self?.problem="Check the lab log and default browser."}
                    self?.needsDisplay=true
                }
            }
        } catch {problem=error.localizedDescription}
    }
    func add(){
        guard canAct else{return}
        let panel=NSOpenPanel()
        panel.title="Choose a trusted ISO, QCOW2, IMG or RAW file"
        panel.canChooseFiles=true;panel.canChooseDirectories=false
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let alert=NSAlert()
        let installer=url.pathExtension.lowercased()=="iso"
        alert.messageText=installer ? "Create a virtual machine?":"Import a private copy?"
        alert.informativeText=installer ? "Create a 48 GB sparse disk and boot this ISO read-only. Eject it after installation.":"Use a trusted, powered-off image. Conversion needs free space for a separate disk. The source stays unchanged."
        alert.addButton(withTitle: installer ? "Create":"Import");alert.addButton(withTitle:"Cancel")
        if alert.runModal() == .alertFirstButtonReturn {request("import",argument:url.path)}
    }
    func code(){
        let path=(ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())+"/Projects/NauticaOS/Previews/Hardware-7.3.11-nautica/guest-code"
        let alert=NSAlert()
        alert.messageText="Nautica guest login"
        alert.informativeText=(try? String(contentsOfFile:path,encoding:.utf8)) ?? "Guest code is missing."
        alert.addButton(withTitle:"Done");_ = alert.runModal()
    }
    func choose(_ index:Int){
        guard let list=info?.machines,list.indices.contains(index),canAct else{return}
        chosen=list[index].id
        offset=layout.reveal(index,offset:offset,count:list.count)
        message="";problem="";needsDisplay=true
    }
    private func under(_ e:NSEvent)->Hit? {
        let point=convert(e.locationInWindow,from:nil)
        return hits.last{$0.rect.contains(point)}
    }
    override func mouseDown(with e:NSEvent){
        focus="";pressed=under(e)?.id ?? "";needsDisplay=true
    }
    override func mouseUp(with e:NSEvent){
        let target=under(e)
        let activate=target?.id==pressed
        pressed="";needsDisplay=true
        if activate {target?.invoke()}
    }
    override func mouseMoved(with e:NSEvent){
        let id=under(e)?.id ?? ""
        if id != hover {hover=id;needsDisplay=true}
    }
    override func mouseExited(with e:NSEvent){hover="";needsDisplay=true}
    override func keyDown(with e:NSEvent){
        guard !hits.isEmpty else{return super.keyDown(with:e)}
        switch e.keyCode {
        case 0xff52,0xff54:
            guard let i=info?.machines.firstIndex(where:{$0.id==chosen}) else{return}
            choose(i+(e.keyCode==0xff52 ? -1:1));focus=chosen
        case 0xff09,0xfe20:
            let back=e.modifierFlags.contains(.shift)
            let i=hits.firstIndex(where:{$0.id==focus}) ?? (back ? 0:-1)
            focus=hits[(i+(back ? -1:1)+hits.count)%hits.count].id
        case 0xff0d,0xff8d,32:
            hits.first(where:{$0.id==focus})?.invoke()
        case 0xff1b:focus="";pressed=""
        default:super.keyDown(with:e);return
        }
        needsDisplay=true
    }
    override func scrollWheel(with e:NSEvent){
        let p=convert(e.locationInWindow,from:nil)
        guard layout.list.contains(p),e.scrollingDeltaY != 0 else{return}
        offset=layout.start(offset+(e.scrollingDeltaY<0 ? 1:-1),count:info?.machines.count ?? 0)
        focus="";needsDisplay=true
    }
    override func draw(_ rect:NSRect){paint()}
}
