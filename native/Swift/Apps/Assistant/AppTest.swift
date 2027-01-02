import PacificNativeKit

struct TestProgress:Decodable {
    let ticket,status:String
    let click,x,y:Int?
}

// Positive IDs belong to Native panes, negative ones to the login window server.
final class AppTest {
    let id:Int,name:String
    private let window:String?
    private var ticket="",active=false,progress:TestProgress?,next=0.0
    private var ready=false,until=0.0
    init(_ id:Int,_ name:String,window:String?=nil) {
        self.id=id;self.name=name;self.window=window
    }
    static func choices(_ choose:@escaping (AppTest)->Void)->[MenuItem] {
        var list=[MenuItem("Choose an open window",enabled:false),.divider]
        for w in stack.reversed() where ![HydraReader.id,"assistant","terminal","aifigure","aibrief"].contains(appID(w)) && !isFull(w) && questions[w]==nil {
            let appName=app(appID(w)).name,title=windowTitle(w)
            let name=gpu.fitted(appName+(title==appName ? "":" · "+title),260,13)
            let test=AppTest(paneIDs.number(w),name,window:w)
            list.append(MenuItem(name){choose(test)})
        }
        for w in outsideWindows.reversed() where !w.minimized && !w.fullscreen && parkedOutside(w.number)==nil {
            let name=gpu.fitted(w.name+(w.title.isEmpty || w.title==w.name ? "":" · "+w.title),260,13)
            list.append(MenuItem(name){choose(AppTest(-w.number,name))})
        }
        return list
    }
    private func show() {
        if let w=window {
            guard stack.contains(w),paneIDs.window(id)==w else {return}
            focus(w)
        } else {tellOutside("show",[-id])}
        until=frame_time()+2;dirty()
    }
    private func tell(_ command:String) {
        if !sendRecord("pilot","test "+ticket+" "+command) {stopAppTest()}
    }
    func receive(_ update:TestProgress) {
        guard ticket.isEmpty else {
            if ticket==update.ticket {progress=update;dirty()}
            return
        }
        ticket=update.ticket
        guard ticket.count==16,ticket.allSatisfy(\.isHexDigit),page=="assistant",!asking,!on("aiPrivate"),desktopAccess else {stopAppTest();return}
        ask("Test "+name+" with Codex?","Your question and repeated pictures of the visible window area go online. Hide sensitive content. Nautica AI can move the pointer and scroll. Review each click. Use Stop in the menu bar to end the test.",over:"",icon:"assistant",["Allow Test","Cancel"],cautious:true){[weak self] n,_ in
            guard let self,appTest===self else {return}
            guard n==0,desktopAccess,!on("aiPrivate"),sendRecord("pilot","allow "+self.ticket) else {stopAppTest();return}
            self.active=true;self.show()
        }
    }
    func finish() {
        if !ticket.isEmpty {
            if !active && questions[""]?.title=="Test "+name+" with Codex?" {questions[""]=nil}
            _=sendRecord("pilot","test "+ticket+" stop")
        }
        if active && (page==window || (id<0 && outsideFront?.number == -id)) && !asking && overlay.isEmpty {openPage("assistant")}
        dirty()
    }
    func tick() {
        guard active else {return}
        let now=frame_time()
        pulse_at(now+0.15)
        guard desktopAccess,!on("aiPrivate"),overlay.isEmpty,!asking,pending==nil,!capturing,activeFileSheet==nil,
              !leavingNow,!showingOverview,message.isEmpty else {stopAppTest();return}
        let rect:Box
        if let w=window {
            guard page==w,outsideFront==nil,stack.last==w,paneIDs.window(id)==w,let b=windowBox(w),!isFull(w) else {stopAppTest();return}
            rect=b
        } else {
            guard outsideWindows.contains(where:{$0.number == -id && !$0.minimized && !$0.fullscreen}) else {stopAppTest();return}
            guard outsideFront?.number == -id else {
                if now>until || ready {stopAppTest()}
                return
            }
            rect=full
        }
        if now>=next {
            ready=true;next=now+0.2
            tell("ready \(width) \(height) \(rect.x) \(rect.y) \(rect.w) \(rect.h)")
        }
    }
    func draw() {
        guard active else {return}
        let b=Box(0,0,width,30)
        gpu.rect(b,panel);button(b){}
        for edge in [Box(0,0,width,3),Box(0,height-3,width,3),Box(0,3,3,height-6),Box(width-3,3,3,height-6)] {gpu.rect(edge,0x007aff)}
        gpu.icon("assistant",18,15,20)
        let step=progress?.click
        let status=progress?.status ?? "Checking window…"
        gpu.text(gpu.fitted("Nautica AI  ·  "+status,width-(step==nil ? 120:228),13),36,15,13,ink,true)
        if let step,let x=progress?.x,let y=progress?.y {
            if id<0 {
                // The compositor omits outlines. Publish just the four sides so the control stays visible.
                for edge in [Box(x-15,y-15,30,4),Box(x-15,y+11,30,4),Box(x-15,y-11,4,22),Box(x+11,y-11,4,22)] {
                    gpu.rect(edge,0xffffff);gpu.rect(edge.inset(1),0x007aff)
                    paneBoxes.append(Pane(id:0,box:edge,radius:0))
                }
            } else {
                for r in 10...13 {gpu.outline(Box(x-r,y-r,2*r,2*r),r,r==10 || r==13 ? 0xffffff:0x007aff,1)}
            }
            smallButton(Box(width-181,3,102,24),"Click Once",primary:true){
                guard self.progress?.click==step else {return}
                self.progress=nil;self.ready=false
                if self.id<0 {self.show()}
                self.tell("click \(step)")
            }
        }
        smallButton(Box(width-71,3,62,24),"Stop",primary:step==nil){stopAppTest()}
    }
}
