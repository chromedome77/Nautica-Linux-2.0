import PacificNativeKit

enum TerminalLaunch:Int,CaseIterable {
    case chatGPT=1,claude,service,model

    var title:String {
        switch self {
        case .chatGPT:return "ChatGPT"
        case .claude:return "Claude"
        case .service:return "Ollama Service"
        case .model:return "Select Model"
        }
    }
    static var items:[MenuItem] {
        allCases.map { key in
            MenuItem(key.title,"⌘\(key.rawValue)"){key.open()}
        }
    }

    func open(_ anchor:Box?=nil) {
        guard isTerminal(page) else {return}
        leaveControls()
        switch self {
        case .chatGPT:newTerminal("codex",tab:true)
        case .claude:newTerminal("claude",tab:true)
        case .service:newTerminal("nautica-ollama",tab:true)
        case .model:
            guard let frame=windowBox(page) else {return}
            let client=clientWindow(page,frame)
            let box=anchor ?? client.child(client.w-42,Metric.titleHeight,1,TerminalTabs.height-3)
            Self.owner=page
            titlePopup(box,[Self.loading],trailing:true)
            if terminal_list_models()==0 {Self.receiveModels()}
        }
    }

    private static var owner=""
    private static let loading=MenuItem("Checking Ollama…",enabled:false)
    static func receiveModels() {
        guard page==owner,overlay=="titleActions",titleMenuItems.first?.title==loading.title else {return}
        let names=String(cString:terminal_models()).split(separator:"\n")
        let choices=names.dropFirst().filter { name in
            name.first != "-" && name.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber || "_./:+-".contains($0))}
        }.map { name in
            MenuItem(String(name)){if isTerminal(page) {newTerminal("nautica-ollama '\(name)'",tab:true)}}
        }
        if choices.isEmpty {
            let empty=names.first=="models"
            titleMenuItems=[MenuItem(empty ? "No local models installed":"Ollama is unavailable",enabled:false),
                            MenuItem(empty ? "Browse Ollama Models…":"Start Ollama Service"){
                                if empty {newTerminal("ollama launch",tab:true)} else {service.open()}
                            }]
        } else {titleMenuItems=choices}
        dirty()
    }

    // Reserve the same strip for hit testing, painting and reordering. Keep + on the right edge.
    static func draw(_ strip:Box)->Box {
        let wide=strip.w>=520
        let widths=[68,56,104,108]
        let reserve=wide ? widths.reduce(0,+)+16:62
        let bar=strip.child(0,0,strip.w-reserve,strip.h)
        var x=bar.right-30
        func show(_ title:String,_ w:Int,_ menu:Bool,_ action:@escaping (Box)->Void) {
            let box=Box(x,strip.cy-11,w,22)
            smallButton(box,title,menu:menu ? .down:nil,primary:menu,
                        id:ControlID(windowScope(drawing),"terminal."+title)){action(box)}
            x+=w+4
        }
        if wide {
            for (key,w) in zip(allCases,widths) {show(key.title,w,key == .model){key.open($0)}}
        } else {
            show("AI",54,true){titlePopup($0,items,trailing:true)}
        }
        return bar
    }
}
