import AppKit
import Foundation
import Dispatch

let folder=URL(fileURLWithPath:CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().appendingPathComponent("Resources")
let home=URL(fileURLWithPath:ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory())
let catalog=home.appendingPathComponent(".local/share/tidepool/recipes.json")

@main struct Start {
    static func render() throws {
        let args=CommandLine.arguments
        guard args.count==5,let seconds=Float(args[3]),seconds.isFinite,seconds>=0,args[4].lowercased().hasSuffix(".png") else {
            throw Hint("Use Tidepool --render 'prompt' seconds preview.png")
        }
        let edit=try Edit.parse(args[2],from:Recipe(),saved:Library(catalog).entries)
        guard edit.save==nil else{throw Hint("Previews are read-only. Use the window to save a scene.")}
        var r=edit.state;r.advance(seconds)
        let run=Run(r)
        guard let coast=coastCreate(folder.path) else{throw Hint("Could not start the renderer.")}
        defer {coastFree(coast)}
        let array=r.assets.map(\.prop)
        coastProps(coast,array,Int32(array.count))
        let output=URL(fileURLWithPath:args[4])
        let tmp=output.deletingLastPathComponent().appendingPathComponent("."+UUID().uuidString+".png")
        defer {try? FileManager.default.removeItem(at:tmp)}
        guard coastPreview(coast,run.frame(r,min(seconds,run.duration)),tmp.path)==1 else{throw Hint("Could not render this frame.")}
        try FileManager.default.moveItem(at:tmp,to:output)
        print(r.box.title+" · "+output.path)
    }
    @MainActor static func main() {
        if CommandLine.arguments.dropFirst().first=="--render" {
            do{try render()}catch {
                let reason=(error as? Hint)?.text ?? error.localizedDescription
                FileHandle.standardError.write(Data((reason+"\n").utf8));exit(1)
            }
            return
        }
        setenv("PACIFIC_APP_NAME","Tidepool",1)
        let app=App()
        NSApplication.shared.delegate=app
        withExtendedLifetime(app){NSApplication.shared.run()}
    }
}
@MainActor final class App:NSObject,NSApplicationDelegate {
    var window:NSWindow!
    func applicationDidFinishLaunching(_ note:Notification){
        let rect=NSRect(x:0,y:0,width:1180,height:726)
        window=NSWindow(contentRect:rect,styleMask:[.titled,.resizable,.miniaturizable,.closable],backing:.buffered,defer:false)
        window.title="Tidepool"
        window.contentMinSize=NSSize(width:930,height:635)
        let lab=Lab(frame:rect)
        window.contentView=lab
        lab.start()
        window.center();window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(lab)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
}

@MainActor final class Lab:NSView,NSTextFieldDelegate {
    override var isFlipped:Bool {true}
    override var acceptsFirstResponder:Bool {true}
    let coast=coastCreate(folder.path)
    let prompt=NSTextField(frame:.zero)
    var library=Library(catalog),state=Recipe(),run=Run(Recipe()),history=[Recipe]()
    var time:Float=0,playing=false,notice="",warning=false,panel=0,chosen=0,offset=0
    var timer:DispatchSourceTimer?,previous=0.0
    var hover:CGPoint?,toolRects=[CGRect]()
    var hits=[(CGRect,(CGPoint)->Void)](),actions=[()->Void]()
    var dragging:((CGPoint)->Void)?,last=CGPoint.zero,measure=false,line:(CGPoint,CGPoint)?
    var canvas:CGRect {CGRect(x:0,y:56,width:bounds.width-280,height:bounds.height-56-148)}
    var device:String {if let coast{return String(cString:coastDevice(coast))};return "Graphics unavailable"}
    var items:[(String,Recipe)] {Edit.presets+library.entries.sorted{$0.key<$1.key}.map{($0.key,$0.value)}}
    func start(){
        _hovered={ [weak self] p in
            guard let self else{return}
            @MainActor func inside(_ pt:CGPoint?)->Int? {pt.flatMap{q in self.toolRects.firstIndex{$0.contains(q)}}}
            let old=inside(self.hover);self.hover=p
            if old != inside(p){self.needsDisplay=true}
        }
        addSubview(prompt);prompt.delegate=self
        menus();placeholder()
        if CommandLine.arguments.count>2 && CommandLine.arguments[1]=="--prompt" {submit(CommandLine.arguments.dropFirst(2).joined(separator:" "))}
        _pinched={ [weak self] phase,p,scale,turn in
            guard let self,phase==1,self.canvas.contains(p) else{return}
            self.state.lens.dolly(1/Float(max(0.1,scale)))
            self.state.lens.roll=(self.state.lens.roll+Float(turn)*180 / .pi).truncatingRemainder(dividingBy:360)
            self.line=nil;self.needsDisplay=true
        }
    }
    var weatherTimer:DispatchSourceTimer?
    func updateWeather(){
        if !state.animated {weatherTimer?.cancel();weatherTimer=nil;return}
        if weatherTimer != nil {return}
        let ticker=DispatchSource.makeTimerSource(queue:.main)
        var last=ProcessInfo.processInfo.systemUptime
        ticker.schedule(deadline:.now(),repeating:.milliseconds(33),leeway:.milliseconds(3))
        ticker.setEventHandler{[weak self] in
            let now=ProcessInfo.processInfo.systemUptime
            defer{last=now}
            guard let self,self.window?.isVisible==true else{return}
            self.state.advance(Float(min(now-last,0.2)))
            self.needsDisplay=true
        }
        weatherTimer=ticker;ticker.resume()
    }
    func placeholder(){prompt.placeholderString="Try “"+state.box.examples[0]+"” or “save as my scene”"}
    override func layout(){
        prompt.frame=CGRect(x:47,y:bounds.height-83,width:bounds.width-130,height:35)
        line=nil
    }
    func message(_ text:String,error:Bool=false){notice=text;warning=error;needsDisplay=true}
    func remember(){
        if history.last != state {history.append(state);if history.count>60{history.removeFirst()}}
    }
    func put(_ r:Recipe,rewind:Bool=true,record:Bool=true) {
        guard r.valid else{message("Outside the scene limits. Reduce speed or increase gravity.",error:true);return}
        if record{remember()}
        if r.box != state.box {panel=0;measure=false;offset=0}
        if state.lens != r.lens || rewind {line=nil}
        state=r
        if !state.coastal && panel==6 {panel=0}
        updateWeather()
        if r.lens.view != 1 {measure=false}
        if rewind {pause();time=0;run=Run(r)}
        let array=r.assets.map(\.prop)
        if let coast {coastProps(coast,array,Int32(array.count))}
        chosen=max(0,min(chosen,array.count-1))
        placeholder();message("")
    }
    func undo(){
        guard let prev=history.popLast() else{message("No earlier changes.");return}
        put(prev,record:false)
    }
    func submit(_ input:String){
        if input.lowercased()=="undo" {undo();return}
        do{
            let change=try Edit.parse(input,from:state,saved:library.entries)
            if let key=change.save {try library.store(key,change.state)}
            let r=change.state
            let changed=r.box != state.box || r.box.tools.contains{r[$0] != state[$0]}
            if r != state || change.reset {put(r,rewind:change.reset || changed)}
            if let go=change.play {go ? play():pause()}
            message(change.save.map{"Saved “\($0)” to Library."} ?? (change.note.isEmpty ? input:change.note))
            prompt.stringValue=""
            if change.save != nil {panel=2;menus()}
        }catch let hint as Hint {message(hint.text,error:true)}
        catch {message("Could not save this library. \(error.localizedDescription)",error:true)}
    }
    func controlTextDidEndEditing(_ n:Notification){submit(prompt.stringValue)}
    func pause(){playing=false;timer?.cancel();timer=nil;needsDisplay=true}
    func play(){
        if playing{return}
        if time>=run.duration {time=0}
        playing=true;previous=ProcessInfo.processInfo.systemUptime
        let timer=DispatchSource.makeTimerSource(queue:.main)
        timer.schedule(deadline:.now(),repeating:.milliseconds(17),leeway:.milliseconds(1))
        timer.setEventHandler{[weak self] in
            guard let self, self.playing else{return}
            let now=ProcessInfo.processInfo.systemUptime
            if self.window?.isVisible==true {
                self.time=min(self.run.duration,self.time+Float(min(0.18,now-self.previous))*(self.state.slow ? 0.25:1))
                self.needsDisplay=true
                if self.time>=self.run.duration {self.pause()}
            }
            self.previous=now
        }
        self.timer=timer;timer.resume()
    }
    func toggle(){if playing {pause()} else{play()}}
    func step(){pause();time=min(run.duration,time+1/60)}
    func homeView(_ i:Int){remember();state.lens=Lens();state.lens.view=i;updateWeather();if i==1 && panel==6{panel=0};measure=false;line=nil;needsDisplay=true}
    func quality(_ ultra:Bool){
        var next=state;next.ultra=ultra
        if next != state {put(next,rewind:false)}
        message(ultra ? "Ultra Real · 3D coastline" : "Classic · 3D coastline")
    }
    func ruler(){
        if measure {measure=false;line=nil;message("");return}
        homeView(1);measure=true;message("Drag between two points in side view to measure.")
    }
    func add(_ asset:Asset){
        var r=state;r.place(asset);put(r,rewind:false);chosen=max(0,state.assets.count-1);panel=1
    }
    func copyCurve(){
        guard state.box == .ramps else {message("Open Ramps to copy a parabola.");return}
        let pb=NSPasteboard.general;pb.clearContents()
        if pb.setString(state.equation,forType:.string){message("Copied. Paste into Calculator → Study. The origin is the launch point.")}
    }
    override func mouseDown(with e:NSEvent){
        let p=convert(e.locationInWindow,from:nil)
        dragging=nil
        if let hit=hits.last(where:{$0.0.contains(p)}) {hit.1(p);needsDisplay=true;return}
        guard canvas.contains(p) else{return}
        last=p
        if measure {
            line=(p,p)
            dragging={ [weak self] q in guard let self,self.canvas.contains(q) else{return};self.line=(p,q)}
        }else{
            remember()
            let pan=e.modifierFlags.contains(.shift),roll=e.modifierFlags.contains(.option)
            dragging={ [weak self] q in
                guard let self else{return}
                let dx=Float(2*(q.x-self.last.x)/self.canvas.height),dy=Float(2*(q.y-self.last.y)/self.canvas.height)
                if pan {self.state.lens.pan(dx,dy)}
                else if roll {self.state.lens.roll=(self.state.lens.roll+90*dx).truncatingRemainder(dividingBy:360)}
                else{self.state.lens.orbit(dx,dy)}
                self.last=q
            }
        }
    }
    override func mouseDragged(with e:NSEvent){dragging?(convert(e.locationInWindow,from:nil));needsDisplay=true}
    override func mouseUp(with e:NSEvent){dragging=nil}
    override func scrollWheel(with e:NSEvent){
        let p=convert(e.locationInWindow,from:nil)
        if canvas.contains(p){
            if e.modifierFlags.contains(.shift){state.lens.fov=(state.lens.fov-Float(e.scrollingDeltaY)*2).limited(18,85)}
            else {state.lens.dolly(exp(-Float(e.scrollingDeltaY)*0.09))}
            line=nil
        }else if panel==2 {offset=max(0,min(max(0,items.count-1),offset+(e.scrollingDeltaY>0 ? -1:1)))}
        needsDisplay=true
    }
    override func keyDown(with e:NSEvent) {
        switch e.charactersIgnoringModifiers?.lowercased(){
        case " ":toggle()
        case "0":homeView(0)
        case "1":homeView(1)
        case "2":homeView(2)
        case "3":homeView(3)
        case "r":ruler()
        case "u":quality(!state.ultra)
        case ".":step()
        case "+","=":state.lens.dolly(0.85)
        case "-":state.lens.dolly(1.18)
        case "w":state.lens.pan(0,0.1)
        case "s":state.lens.pan(0,-0.1)
        case "a":state.lens.pan(0.1,0)
        case "d":state.lens.pan(-0.1,0)
        case "\u{1b}":panel=0;measure=false
        default:super.keyDown(with:e);return
        }
        line=nil;needsDisplay=true
    }
    var firstFrame=true
    override func draw(_ dirtyRect:CGRect){
        paint()
        if firstFrame && coast != nil {
            firstFrame=false
            FileHandle.standardError.write(Data("Tidepool · first frame drawn\n".utf8))
        }
    }
    func invoke(_ item:NSMenuItem){if actions.indices.contains(item.tag){actions[item.tag]()};needsDisplay=true}
    func about(){panel=5;needsDisplay=true}
    func menus(){
        let bar=NSMenu();actions=[]
        func menu(_ title:String)->NSMenu {
            let item=NSMenuItem(),m=NSMenu(title:title);item.title=title;item.submenu=m;bar.addItem(item);return m
        }
        func entry(_ m:NSMenu,_ label:String,_ key:String="",_ act:@escaping()->Void) {
            let i=m.addItem(withTitle:label,action:Selector(Lab.invoke),keyEquivalent:key)
            i.target=self;i.tag=actions.count;actions.append(act)
        }
        let main=menu("Tidepool")
        entry(main,"About Tidepool"){self.about()}
        entry(main,"Quit Tidepool","q"){NSApp.terminate(nil)}
        let boxes=menu("Play Boxes")
        for box in Box.allCases{entry(boxes,box.title,String(box.rawValue+1)){self.put(self.state.switching(to:box))}}
        let edit=menu("Edit")
        entry(edit,"Undo World Change","z"){self.undo()}
        for (t,k) in [("Cut","x"),("Copy","c"),("Paste","v"),("Select All","a")]{
            edit.addItem(withTitle:t,action:Selector(t=="Select All" ? "selectAll:":t.lowercased()+":"),keyEquivalent:k)
        }
        entry(edit,"Copy Flight to Calculator"){self.copyCurve()}
        let assets=menu("Assets")
        for a in Asset.allCases{entry(assets,"Add "+a.name){self.add(a)}}
        for (name,recipe) in library.entries.sorted(by:{$0.key<$1.key}) where !recipe.assets.isEmpty {
            entry(assets,"Insert kit “"+name+"”"){self.importGroup(name)}
        }
        entry(assets,"Clear Added Objects"){self.submit("clear objects")}
        let library=menu("Library")
        entry(library,"Save As…","s"){self.saveAs()}
        for (name,r) in items {entry(library,name){self.put(r);self.panel=0}}
        let camera=menu("Camera")
        for (i,label) in ["Reset 3D View","2D Side","Overhead","Follow"].enumerated(){entry(camera,label){self.homeView(i)}}
        entry(camera,"Ultra Real Coast"){self.quality(true)}
        entry(camera,"Sky & Wind"){self.quality(true);self.panel=6}
        entry(camera,"Classic Coast"){self.quality(false)}
        for scene in Edit.viewpoints{entry(camera,scene.0){self.submit(scene.0)}}
        entry(camera,"Measure","r"){self.ruler()}
        let help=menu("Help");entry(help,"Prompts & Controls","/"){self.panel=3}
        NSApp.mainMenu=bar
    }
    func importGroup(_ name:String){
        let old=state.assets.count;submit("add kit "+name)
        if state.assets.count>old {chosen=old;panel=1}
    }
    func saveAs(){prompt.stringValue="save as ";window?._focus(prompt);message("Type a name after “save as” and press Return.")}
}
