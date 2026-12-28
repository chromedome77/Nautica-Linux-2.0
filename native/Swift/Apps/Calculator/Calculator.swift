import PacificNativeKit
import FoundationEssentials
import Glibc

private final class Row {
    let text:TextBuffer,color:Int
    var hidden=false
    init(_ s:String,_ color:Int) {text=TextBuffer(s);text.move(text.chars.count);self.color=color}
}
private struct Saved:Codable {var mode=0,spatial=false,radians=false,rows=[String](),hidden=[Int](),note="",sums=true}
private let inks=[0x0a84ff,0xff453a,0x32b44e,0xff9500,0xaf52de,0x00a5c0,0xe0489b,0x8e8e93]
private var calc=Calculator(),mode=0,second=false
private var rows=[Row](),note=TextBuffer(),question=TextBuffer(),spatial=false,withSums=true
private var view2=GraphView(),view3=GraphView(),answer="",answerProblem=false,since=0.0,replaced:[Row]?,saved="",notice=""
private var focus="ask",canvas=Box(0,0,0,0),grabbed:(Int,Int)?,noteTop=0

var calculatorKind:String {mode>=2 ? "math.graph":mode==1 ? "math.science":"math"}
var calculatorGraph:Bool {mode>=2}
/// From Spotlight: goes on with this number.
func calculatorTakes(_ number:String) {if mode>=2 {setMode(0)};calc.set(number)}
private func setMode(_ m:Int) {
    guard m != mode else {return}
    let old=DesktopLayout.window(calculatorKind,in:full).w
    if mode>=2 && m>=2 {
        mode=m;beginMode();keep();dirty();return
    }
    _=restoreTile("math");leaveFull("math")
    mode=m;beginMode();customSize["math"]=nil;expanded.remove("math")
    if var f=frames["math"],placed.contains("math") {f.x+=(old-DesktopLayout.window(calculatorKind,in:full).w)/2;frames["math"]=f}
    keep();dirty()
}
private func keep() {
    let s=Saved(mode:mode,spatial:spatial,radians:!calc.degrees,rows:rows.map{$0.text.text},hidden:rows.indices.filter{rows[$0].hidden},note:note.text,sums:withSums)
    if let d=try? JSONEncoder().encode(s),d.count<=16384 {prefs["calculator"]=String(decoding:d,as:UTF8.self)}
}
func restoreCalculator(_ text:String) {
    guard text.utf8.count<=16384,let s=try? JSONDecoder().decode(Saved.self,from:Data(text.utf8)) else {return}
    prefs["calculator"]=text
    mode=max(0,min(modes.count-1,s.mode));spatial=s.spatial;calc.degrees = !s.radians;withSums=s.sums
    rows=s.rows.prefix(24).enumerated().map{Row($1,inks[$0%inks.count])}
    for i in s.hidden where rows.indices.contains(i) {rows[i].hidden=true}
    note=TextBuffer(s.note);beginMode()
}

// MARK: What the formulas say
private var readKey="",readPlots=[Result<Plot,FormulaError>]()
private func plots()->[Result<Plot,FormulaError>] {
    let lines=rows.map{$0.text.text},key=lines.joined(separator:"\n")
    // Always in radians: over degrees sin x is a flat line, whatever the keys of Scientific are set to.
    // No line and one empty line have the same key.
    if key != readKey || readPlots.count != lines.count {readKey=key;readPlots=Plot.read(lines)}
    return readPlots
}
private func drawn(_ dimension:Int)->[(Plot,Int)] {
    zip(rows,plots()).compactMap{row,p in
        guard !row.hidden,case .success(let plot)=p,plot.dimension==dimension else {return nil}
        return (plot,row.color)
    }
}
/// After a change: when everything belongs to the other view, that one shows.
private func settle() {
    saved=""
    if drawn(spatial ? 3:2).isEmpty && !drawn(spatial ? 2:3).isEmpty {spatial.toggle()}
    keep();dirty()
}
private func addRow(_ s:String="") {
    guard rows.count<24 else {beep();return}
    replaced=nil
    let used=rows.map{$0.color}
    rows.append(Row(s,inks.min{a,b in used.filter{$0==a}.count<used.filter{$0==b}.count}!));focus="f\(rows.count-1)"
}
private func buffer(_ id:String)->TextBuffer? {
    if id=="guess" {return guess}
    if id=="expression" {return expression}
    if id.hasPrefix("v"),let i=Int(id.dropFirst()),values.indices.contains(i) {return values[i]}
    if id=="ask" {return question};if id=="note" {return note}
    guard let i=Int(id.dropFirst()),rows.indices.contains(i) else {return nil}
    return rows[i].text
}

// MARK: Nautica AI
private var tutor=MathTutor(),answerMode=0,replyBox=Box(0,0,0,0),replyTop=0,replyMax=0
private var revision=0,previous="",graphTab=0
private let histories=(0..<3).map{_ in MathHistory()}
private var mathHistory:MathHistory {histories[mode-2]}
private func restorePlot(_ values:[String]) {
    guard !values.isEmpty,values != rows.map({$0.text.text}) else {return}
    let old=rows.map{$0.text.text}
    replaced=rows
    rows=values.enumerated().map{Row($1,inks[$0%inks.count])}
    resetResponse();focus="ask";settle()
    mathHistory.record("","",before:old,after:values,searchable:false)
}
private func resetResponse() {
    answer="";answerProblem=false;replyTop=0;previous="";revision+=1
}
private func beginMode() {
    if mode==3 {selectedLine=0;tapeTop=0}
    focus=mode==3 ? "expression":"ask"
    resetResponse();grabbed=nil;questionView=nil
}
private func ask() {
    let wish=question.text
    guard since==0,wish.contains(where:{!$0.isWhitespace}) else {return}
    let stamp=revision,graph=mode==2,known=rows.map{$0.text.text}
    func finish(_ response:MathTutor.Reply?,_ error:String="") {
        since=0;dirty()
        guard stamp==revision,(!graph || rows.map{$0.text.text}==known) else {return}
        replyTop=0;answerMode=mode
        guard let r=response else {
            if !tutor.paused {
                answerProblem=true
                answer=error.isEmpty ? "I couldn’t read that answer. Can you rephrase the math question?":error
            }
            return
        }
        answer=tutor.receive(r);answerProblem=r.status != .math
        defer {
            if !tutor.paused && (!answer.isEmpty || r.formulas != nil) {
                let current=graph ? rows.map{$0.text.text}:mode==4 ? questionView?.formulas ?? []:[]
                let topic=mode==4 && questionView==nil ? lesson.rawValue:"Calculation"
                mathHistory.record(wish,answer,before:graph ? known:[],after:current,topic:topic,searchable:!answerProblem)
                if graph && graphTab != 1 {graphTab=current==known ? 1:0}
            }
        }
        if mode==4,r.status == .math {
            do {try showStudy(r.study(),wish)}
            catch {
                showStudy(.answer,wish)
                answerProblem=true
                answer="I couldn’t draw that problem. "+((error as? FormulaError)?.text ?? "Check the inputs.")+"\n"+answer
            }
        }
        if question.text==wish {question=TextBuffer()}
        if r.status != .unrelated && !tutor.paused {
            previous="Last question: "+String(wish.prefix(200))+"\nLast reply: "+String(answer.prefix(240))
        }
        guard graph,r.status == .math,let f=r.formulas,!f.isEmpty,f != known else {return}
        guard f.count<=12,f.allSatisfy({!$0.isEmpty && $0.utf8.count<=300}),
              Plot.read(f).allSatisfy({if case .success=$0 {return true};return false}) else {
            answer="I couldn’t plot those formulas. Could you specify the variables and equation?"
            answerProblem=true;return
        }
        replaced=rows
        rows=f.enumerated().map{Row($1,inks[$0%inks.count])}
        if let x=r.x,x.count==2,x[1]-x[0]>1e-6,x[1]-x[0]<1e9 {
            var v=GraphView();v.x=(x[0]+x[1])/2;v.reach=(x[1]-x[0])/2
            view2=v;v.yaw=view3.yaw;v.pitch=view3.pitch;view3=v
        }
        settle()
        // Provider replies arrive outside the input events that normally flush preferences.
        nativePrefs.changed()
    }
    if let r=tutor.local(wish,graph:graph,degrees:calc.degrees) {finish(r);return}
    if mode==4,let r=tutor.studyQuestion(wish) {finish(r);return}
    var context=""
    if graph {
        context="Formulas now:\n"+known.joined(separator:"\n")+"\nShown now: x from \(Formula.text(view2.x-view2.reach,digits:4)) to \(Formula.text(view2.x+view2.reach,digits:4))"
    } else if mode==4 {
        if let view=questionView {
            context="Current question: "+String(view.title.prefix(200))+"\n"+view.formulas.joined(separator:"\n")
        } else {
            context=worksheet+"\n"+(work.map{($0.steps+[$0.result]).joined(separator:" ")} ?? studyError)
        }
    } else if let line=tapeLine {context="Selected calculation: "+line.sum+" = "+line.result}
    if !previous.isEmpty {context+="\n"+previous}
    if mode==4 && context.utf8.count>2400 {
        context="Long worksheet omitted. Ask for any missing inputs."
    }
    if answererID=="none" {
        if mode==4,questionView==nil,let w=work,["why","explain","show steps","explain this"].contains(wish.lowercased()) {
            finish(.init(.math,w.steps.joined(separator:" "),lesson:"current"));return
        }
        if tutor.paused {question=TextBuffer();dirty();return}
        finish(nil,"Choose a provider in Settings → Nautica AI for tutoring. Calculations and study examples run locally.");return
    }
    let problem=askModel(context+"\nRequest: "+wish,task:graph ? "graph":mode==4 ? "study":"tutor") {text,error in
        finish(error.isEmpty ? MathTutor.Reply.read(text):nil,error)
    }
    if problem.isEmpty {since=frame_time()} else {finish(nil,problem)}
    dirty()
}
private func scrollReply(_ step:Int) {replyTop=max(0,min(replyMax,replyTop+step));dirty()}
@discardableResult private func drawReply(_ b:Box,compact:Bool=false)->Int {
    replyBox=b
    let share=mode==2 ? "formulas":mode==4 ? "example":"selected calculation"
    let description=answererOnline ? "\(answererName) online receives your question, last exchange and \(share).":answererID=="none" ? "Enter an expression, or select a tutor in Settings → Nautica AI.":"\(answererName) answers on this computer."
    let status=tutor.paused ? "Paused until a math question arrives.":since>0 ? answererName+" is thinking…":answer.isEmpty ? description:answer
    let capacity=max(1,b.h/16)
    let t=TextBuffer(status),parts=mathLines(t,b.w-22)
    replyMax=max(0,parts.count-capacity);replyTop=min(replyTop,replyMax)
    let size=compact ? 12:13
    for (i,r) in parts.dropFirst(replyTop).prefix(capacity).enumerated() {
        gpu.text(String(t.chars[r]),b.x,b.y+8+i*16,size,answer.isEmpty || answerProblem ? muted:ink,limit:b.w-20)
    }
    if replyMax>0 {
        smallButton(Box(b.right-19,b.y,19,16),"↑",enabled:replyTop>0){scrollReply(-1)}
        smallButton(Box(b.right-19,b.y+capacity*16-16,19,16),"↓",enabled:replyTop<replyMax){scrollReply(1)}
    }
    return min(capacity,parts.count)*16
}
private func tutorPanel(_ b:Box,reply:Box?=nil) {
    gpu.rect(b.child(0,0,b.w,1),stroke)
    mathHistory.webButton(b.child(b.w-186,11,112,32))
    let input=b.child(0,11,b.w-195,32)
    card(input,7,colors.pane.rgb,focus=="ask" ? tint:stroke)
    gpu.icon("assistant",input.x+17,input.cy,19)
    let hint=answererOnline ? "Send your question, last exchange and current "+(mode==4 ? "example":"entry")+" online…":mode==4 ? "Ask a question or enter an equation, e.g. solve 3x + 4 = 19…":"Ask about the selected result or another math topic…"
    editable("ask",input.child(33,3,input.w-40,26),hint)
    smallButton(b.child(b.w-65,11,65,32),answererOnline ? "Online":"Ask",enabled:since==0 && !question.chars.isEmpty,primary:focus=="ask",ask)
    let area=reply ?? b.child(2,51,b.w-4,b.h-53)
    if mathHistory.hasChat && !tutor.paused && since==0 && !answerProblem && area.h>=45 {
        replyBox=Box(0,0,0,0)
        mathHistory.draw(area,chat:true)
    } else {mathHistory.hide();drawReply(area)}
}

// MARK: The note as a PDF
private func export() {
    var now=time_t(time(nil)),local=tm(),day=[CChar](repeating:0,count:64)
    localtime_r(&now,&local);strftime(&day,64,"%Y-%m-%d %H.%M",&local)
    FinderSheet.present(name:"Calculation "+String(cString:day)+".pdf",title:"Save Note as PDF",
                        format:"PDF Document",ending:".pdf",accepts:NativeVolume.paper) { path,_ in
        let name=NativeVolume.name(path),title=String(name.dropLast(4))
        guard NativeVolume.valid(name) else {return "Choose a valid document name."}
        strftime(&day,64,"%A, %e %B %Y, %H:%M",&local)
        let (paper,missing)=pdf(title,String(cString:day))
        guard volume.savePaper(paper,at:path) else {return "Can’t save here. Try a different name."}
        refreshNativeFiles()
        saved=path;notice=missing ? "Saved. Some signs aren’t in the PDF’s fonts and became “?”.":"Saved in "+NativeVolume.name(NativeVolume.parent(path))+"."
        hear(.done)
        return nil
    }
}
private func pdf(_ title:String,_ day:String)->([UInt8],Bool) {
    var p=Paper()
    p.text(title,20,bold:true);p.space(2);p.text(day,10,rgb:0x76787d);p.space(8);p.rule()
    func heading(_ s:String) {p.space(8);p.together(60);p.text(s,14,bold:true);p.space(5)}
    if note.text.contains(where:{!$0.isWhitespace}) {p.text(note.text);p.space(6)}
    if withSums && !calc.history.isEmpty {
        heading("Calculations")
        for l in calc.history {p.text(l.sum,11,trailing:"= "+l.result);p.space(3)}
    }
    for (dimension,name) in [(2,"2D Graph"),(3,"3D Graph")] {
        let list=drawn(dimension)
        guard !list.isEmpty else {continue}
        heading(name)
        for (row,plot) in zip(rows,plots()) {
            guard !row.hidden,case .success(let q)=plot,q.dimension==dimension || q.dimension==0 else {continue}
            p.text(row.text.text,11,dot:q.dimension==0 ? nil:row.color,trailing:q.dimension==2 ? q.constant.map{"= "+Formula.text($0)} ?? "":"");p.space(2)
        }
        p.space(8)
        let w=680.0,h=500.0
        p.sketch(dimension==2 ? view2.flat(list,w,h,.print):view3.seen(view3.scene(list),w,h,.print),w,h)
    }
    if !answer.isEmpty && !answerProblem && answerMode==2 {p.space(4);p.text("Nautica AI: "+answer,10,rgb:0x55585e)}
    return (p.file(title:title),p.missing)
}

// MARK: Keys
private let science:[[(String,String,String,String)]]=[     // sign, key, and both with 2nd
    [("(","(","",""),(")",")","",""),("mc","mc","",""),("m+","m+","",""),("m−","m−","",""),("mr","mr","","")],
    [("2nd","2nd","",""),("x²","²","",""),("x³","³","",""),("xʸ","^","",""),("eˣ","e^","",""),("10ˣ","10^","2ˣ","2^")],
    [("1/x","⁻¹","",""),("√x","√(","",""),("∛x","∛(","",""),("ʸ√x","ʸ√","",""),("ln","ln(","",""),("log₁₀","log(","log₂","log2(")],
    [("x!","!","",""),("sin","sin(","sin⁻¹","sin⁻¹("),("cos","cos(","cos⁻¹","cos⁻¹("),("tan","tan(","tan⁻¹","tan⁻¹("),("e","e","",""),("EE","E","","")],
    [("Rand","Rand","",""),("sinh","sinh(","sinh⁻¹","sinh⁻¹("),("cosh","cosh(","cosh⁻¹","cosh⁻¹("),("tanh","tanh(","tanh⁻¹","tanh⁻¹("),("π","π","",""),("Rad","deg","","")]]
func calculate(_ key:String) {
    if key=="2nd" {second.toggle()}
    else if key=="deg" {calc.degrees.toggle();keep()}
    else {
        calc.press(key)
        if second && key.contains("⁻¹(") {second=false}
    }
    dirty()
}
private func field()->TextBuffer? {buffer(focus)}
private func changed() {
    if focus=="guess" {feedback="";dirty();return}
    if focus=="ask" {dirty();return}
    if mode>=3 {tapeError="";if mode==4 {sourceQuestion="";resetResponse()};dirty();return}
    if focus.hasPrefix("f") {replaced=nil;resetResponse();settle()} else {keep();dirty()}
}
/// True when the key was for Calculator.
func calculatorKey(_ key:Int32,_ code:Int32)->Bool {
    guard page=="math",overlay.isEmpty,pending==nil else {return false}
    if mode<2 {
        switch key {
        case 0xff1b,0xffff:calculate("AC")
        case 0xff08:calculate("⌫")
        case 0xff0d:calculate("=")
        default:
            guard let c=Unicode.Scalar(Int(code)).map(String.init),c != "\0" else {return false}
            if "0123456789.+-*/=%".contains(c) {calculate(c=="," ? ".":c)}
            else if "!^()".contains(c) {calculate(c)}
            else if mode==1,let k=["p":"π","e":"e","s":"sin(","c":"cos(","t":"tan(","l":"ln(","r":"√(","E":"E"][c] {calculate(k)}
        }
        return true
    }
    if key==0xff09 || key==0xfe20 {
        let all=tabOrder,i=all.firstIndex(of:focus) ?? 0
        focus=all[(i+(key==0xfe20 || shift_pressed() != 0 ? all.count-1:1))%all.count]
        if let t=field() {t.move(0);t.move(t.chars.count,extend:true)}
        dirty();return true
    }
    guard let t=field() else {return key != 0xff1b}
    let extend=shift_pressed() != 0
    switch key {
    case 0xff1b:focus=""
    case 0xff0d:
        if focus=="ask" {ask()}
        else if focus=="expression" {appendExpression()}
        else if focus=="guess" {checkGuess()}
        else if mode==4 {focus="ask"}
        else if focus=="note" {t.insert("\n");changed()}
        else if let i=Int(focus.dropFirst()) {if i+1<rows.count {focus="f\(i+1)"} else if !t.chars.isEmpty {addRow()}}
    case 0xff08:if t.chars.isEmpty,focus.hasPrefix("f"),let i=Int(focus.dropFirst()) {remove(i)} else {t.delete();changed()}
    case 0xffff:t.delete(false);changed()
    case 0xff51:t.move(!extend && !t.selection.isEmpty ? t.selection.lowerBound:max(0,t.caret-1),extend:extend)
    case 0xff53:t.move(!extend && !t.selection.isEmpty ? t.selection.upperBound:min(t.chars.count,t.caret+1),extend:extend)
    case 0xff50:t.move(0,extend:extend)
    case 0xff57:t.move(t.chars.count,extend:extend)
    case 0xff52,0xff54:
        let step=key==0xff52 ? -1:1
        if focus=="note" {
            let l=mathLines(t,noteWidth),i=l.lastIndex{$0.lowerBound<=t.caret} ?? 0
            if l.indices.contains(i+step) {t.move(min(l[i+step].upperBound,l[i+step].lowerBound+t.caret-l[i].lowerBound),extend:extend)} else {t.move(step<0 ? 0:t.chars.count,extend:extend)}
        } else if let i=Int(focus.dropFirst()),rows.indices.contains(i+step) {focus="f\(i+step)"}
    default:
        guard code>=32,code != 127,let c=Unicode.Scalar(Int(code)) else {return true}
        type(String(c))
    }
    dirty();return true
}
private func type(_ s:String) {
    guard let t=field() else {return}
    let one=focus=="note" ? s:s.split(whereSeparator:\.isNewline).joined(separator:" ")
    guard t.text.utf8.count+one.utf8.count<=(focus=="note" ? 8000:focus=="ask" ? 1000:mode>=3 ? 600:300) else {beep();return}
    t.insert(one);changed()
}
private func remove(_ i:Int) {
    guard rows.indices.contains(i) else {return}
    replaced=nil;rows.remove(at:i);focus=rows.isEmpty ? "ask":"f\(max(0,i-1))";settle()
}
func calculatorShortcut(_ key:Int32,_ shift:Bool)->Bool {
    guard page=="math",overlay.isEmpty else {return false}
    switch key {
    case 49...53:setMode(Int(key)-49)
    case 115,83:export()
    case 99,120:
        if mode<2 {pasteboard=calc.value}
        else if let t=field(),!t.selection.isEmpty {pasteboard=t.selected;if key==120 {t.insert("");changed()}}
        else if mode==3,let l=tapeLine {pasteboard=l.number ?? l.result}
    case 118:
        if mode>=2 {type(pasteboard)} else {pasteNumber()}
    case 97:if let t=mode>=2 ? field():nil {t.move(0);t.move(t.chars.count,extend:true)}
    case 122,90:if let t=mode>=2 ? field():nil {if shift || key==90 {t.redo()} else {t.undo()};changed()}
    case 43,61:guard mode==2 else {return false};zoomGraph(0.8)
    case 45:guard mode==2 else {return false};zoomGraph(1.25)
    case 48:guard mode==2 else {return false};resetGraph()
    default:return false
    }
    dirty();return true
}
private func pasted()->String? {let n=pasteboard.filter{$0 != "," && !$0.isWhitespace};return Double(n).flatMap{$0.isFinite ? Formula.text($0,digits:15):nil}}
private func pasteNumber() {if let n=pasted() {calc.set(n)} else {beep()}}
func calculatorContext()->[MenuItem] {
    [MenuItem(mode>=2 ? "Copy":"Copy Result","⌘C"){_=calculatorShortcut(99,false)},MenuItem("Paste","⌘V",enabled:mode>=2 ? !pasteboard.isEmpty:pasted() != nil){_=calculatorShortcut(118,false)},
     .divider,mode==2 ? MenuItem("Reset View","⌘0"){resetGraph()}:mode>=3 ? MenuItem("Show Tape","⌘4"){setMode(3)}:MenuItem("Clear"){calculate("AC")},MenuItem("Save Note as PDF…","⌘S",action:export)]
}
func calculatorOverlay(_ name:String)->Bool {
    guard page=="math" else {return false}
    switch name {
    case "File":drawMenu(name,[MenuItem("Save Note as PDF…","⌘S",action:export),.divider,MenuItem("Clear Calculations",enabled:!calc.history.isEmpty){clearTape()},.divider,MenuItem("Close","⌘W"){closePage("math")}])
    case "Edit":drawMenu(name,Array(calculatorContext().prefix(2)))
    case "View":
        let choices=modes.enumerated().map{i,t in MenuItem(t,"⌘\(i+1)",checked:mode==i){setMode(i)}}
        drawMenu(name,choices+[MenuItem.divider]+(mode==2 ? [MenuItem("2D",checked:!spatial){spatial=false;keep()},MenuItem("3D",checked:spatial){spatial=true;keep()},.divider,MenuItem("Zoom In","⌘+"){zoomGraph(0.8)},MenuItem("Zoom Out","⌘-"){zoomGraph(1.25)},MenuItem("Reset View","⌘0"){resetGraph()}]
            :[MenuItem("Degrees",checked:calc.degrees){calc.degrees=true;keep()},MenuItem("Radians",checked:!calc.degrees){calc.degrees=false;keep()}]))
    default:return false
    }
    return true
}

// MARK: The drawing
private func zoomGraph(_ f:Double) {if spatial {view3.zoom(f)} else {view2.zoom(f)};dirty()}
private func resetGraph() {if spatial {view3=GraphView()} else {view2=GraphView()};dirty()}
func calculatorScroll(_ step:Int)->Bool {
    guard page=="math",mode>=2,overlay.isEmpty else {return false}
    if mathHistory.scroll(step) {return true}
    if replyBox.has(pointerX,pointerY) {scrollReply(step);return true}
    if mode>=3 {
        if mode==3 {tapeTop=max(0,tapeTop+step)} else {stepsTop=max(0,stepsTop+step)}
        dirty();return true
    }
    if canvas.has(pointerX,pointerY) {
        let f=step>0 ? 1.12:1/1.12
        if !spatial {
            // The place under the pointer stays where it is.
            let dx=Double(pointerX-canvas.cx),dy=Double(canvas.cy-pointerY),unit=2*view2.reach/Double(max(1,canvas.w)),old=view2.reach
            view2.zoom(f);let k=1-view2.reach/old
            view2.x+=dx*unit*k;view2.y+=dy*unit*k;dirty()
        } else {zoomGraph(f)}
    } else {noteTop=max(0,noteTop+step);dirty()}
    return true
}
/// True while the drawing is being moved or turned.
func calculatorMotion(_ x:Int,_ y:Int)->Bool {
    guard mode==2 else {return false}
    guard let g=grabbed else {
        if page=="math",!spatial,canvas.inset(-30).has(x,y) {dirty()}
        return false
    }
    let dx=Double(x-g.0),dy=Double(y-g.1)
    if spatial {view3.yaw-=dx*0.009;view3.pitch=max(-1.55,min(1.55,view3.pitch+dy*0.009))}
    else {let unit=2*view2.reach/Double(max(1,canvas.w));view2.x-=dx*unit;view2.y+=dy*unit}
    grabbed=(x,y);dirty();return true
}
func calculatorLift() {if grabbed != nil {grabbed=nil;dirty()}}
private var flatKey="",flatSketch=Sketch(),sceneKey="",scene=GraphView.Scene(),solidKey="",solidLabels=[Sketch.Label]()
private func graph(_ b:Box) {
    canvas=b
    button(b){focus="";grabbed=(pointerX,pointerY)}
    let list=drawn(spatial ? 3:2)
    let key=readKey+rows.map{$0.hidden ? "0":"1"}.joined()+"|\(rows.map{$0.color})"
    renderGraph(b,list,spatial,spatial ? view3:view2,key)
}
private func renderGraph(_ b:Box,_ list:[(Plot,Int)],_ spatial:Bool,_ view:GraphView,_ key:String) {
    let paper=colors.pane.rgb,look=GraphColors(paper:paper,grid:dark ? 0x3a3b3f:0xe1e3e8,axis:dark ? 0x85878e:0x8b8d94,text:dark ? 0xaeb0b6:0x5f6167)
    gpu.rect(b,paper)
    let w=Double(b.w),h=Double(b.h)
    let what=key+"|\(b.w)|\(b.h)|\(dark)"
    gpu.clipped(b) {
        func labels(_ all:[Sketch.Label]) {
            for l in all {
                let wide=gpu.measure(l.text,11),x=b.x+Int(l.x)-(l.align==0 ? wide/2:l.align>0 ? wide:0)
                gpu.text(l.text,x,b.y+Int(l.y),11,l.rgb)
            }
        }
        if spatial {
            let place="\(view.x)|\(view.y)|\(view.reach)"
            if sceneKey != what+place {sceneKey=what+place;scene=view.scene(list)}
            // Still, it is drawn with four samples for each pixel. While it turns, one is enough.
            let factor=grabbed != nil ? gpu.scale:gpu.scale*2,key=sceneKey+"\(view.yaw)|\(view.pitch)|\(factor)"
            if key != solidKey || !gpu.hasPlot {
                solidKey=key
                let s=view.seen(scene,w,h,look)
                gpu.loadPlot(s.pixels(b.w,b.h,factor:factor,paper:paper),b.w*factor,b.h*factor);solidLabels=s.labels
            }
            gpu.plot(b);labels(solidLabels)
        } else {
            let key=what+"\(view)"
            if key != flatKey {flatKey=key;flatSketch=view.flat(list,w,h,look)}
            let ox=Double(b.x),oy=Double(b.y)
            for l in flatSketch.lines {
                for (p,q) in zip(l.points,l.points.dropFirst()) {gpu.stroke(ox+p.x,oy+p.y,ox+q.x,oy+q.y,l.width,l.rgb)}
            }
            labels(flatSketch.labels);if mode==2 {trace(b,list)}
        }
        if list.isEmpty {
            let wrong=rows.contains{!$0.text.chars.isEmpty}
            gpu.text(wrong ? "Nothing to draw here yet":spatial ? "Enter z = sin(x) cos(y), or say what you want to see":"Enter y = sin(x), or say what you want to see",b.cx,b.y+44,13,muted,center:true)
        }
    }
}
/// The value of the nearest curve under the pointer.
private func trace(_ b:Box,_ list:[(Plot,Int)]) {
    guard grabbed==nil,page=="math",overlay.isEmpty,b.has(pointerX,pointerY),hitIsCanvas() else {return}
    let unit=2*view2.reach/Double(b.w),x=view2.x+Double(pointerX-b.cx)*unit
    var best:(Double,Double,Int)?
    for (p,rgb) in list {
        guard case .function(let f)=p.kind else {continue}
        let y=f(x),at=Double(b.y)+Double(b.h)/2-(y-view2.y)/unit,far=abs(at-Double(pointerY))
        if at.isFinite,far<28,far<abs((best?.0 ?? 1e9)-Double(pointerY)) {best=(at,y,rgb)}
    }
    guard let (at,y,rgb)=best else {return}
    gpu.dot(Double(pointerX),at,5.5,0xffffff);gpu.dot(Double(pointerX),at,4,rgb)
    let s="x "+Formula.text(x,digits:5)+"   y "+Formula.text(y,digits:6),wide=gpu.measure(s,12)+18
    let r=Box(min(b.right-wide-6,pointerX+12),max(b.y+6,Int(at)-34),wide,24)
    card(r,6,colors.key.rgb,colors.keyline.rgb);gpu.text(s,r.x+9,r.cy,12,ink)
}
private func hitIsCanvas()->Bool {!Box(canvas.right-210,canvas.y,210,46).has(pointerX,pointerY)}

// MARK: The window
private func segments(_ b:Box,_ names:[String],_ chosen:Int,_ pick:@escaping (Int)->Void) {
    gpu.paint(b,colors.fill,7)
    let widths=names.map{gpu.measure($0,12)},extra=b.w-widths.reduce(0,+)
    var x=b.x
    for (i,n) in names.enumerated() {
        let width=widths[i]+extra*(i+1)/names.count-extra*i/names.count
        let r=Box(x,b.y,width,b.h),over=button(r){pick(i)}
        x+=width
        if i==chosen {card(r.inset(2),5,colors.key.rgb,colors.keyline.rgb)} else if over {gpu.rect(r.inset(2),ink,5,0.06)}
        gpu.text(n,r.cx,r.cy,12,ink,center:true,face:i==chosen ? .medium:.regular)
    }
}
func mathLines(_ t:TextBuffer,_ w:Int)->[Range<Int>] {
    var out=[Range<Int>](),from=0,used=0,gap = -1
    for (i,c) in t.chars.enumerated() {
        if c.isNewline {out.append(from..<i);from=i+1;used=0;gap = -1;continue}
        let n=gpu.measure(String(c),13)
        if used+n>w,i>from {
            let cut=gap>from ? gap:i
            out.append(from..<cut);from=cut;gap = -1;used=gpu.measure(String(t.chars[cut..<i]),13)
        }
        used+=n;if c.isWhitespace {gap=i+1}
    }
    return out+[from..<t.chars.count]
}
private var noteWidth=230
/// Text that can be edited: one line that moves with the caret, or several.
private func editable(_ id:String,_ b:Box,_ hint:String,many:Bool=false) {
    guard let t=buffer(id) else {return}
    let active=focus==id && page=="math" && overlay.isEmpty
    gpu.clipped(b) {
        if t.chars.isEmpty {gpu.text(hint,b.x+1,b.y+(many ? 9:b.h/2),13,muted,limit:b.w)}
        let rows=many ? mathLines(t,b.w-4):[0..<t.chars.count],visible=max(1,b.h/18)
        var shift=0
        func width(_ a:Int,_ z:Int)->Int {gpu.measure(String(t.chars[a..<max(a,z)]),13)}
        if many {
            let at=rows.lastIndex{$0.lowerBound<=t.caret} ?? 0
            noteTop=min(noteTop,max(0,rows.count-visible))
            if active && noteSeen != t.caret {noteSeen=t.caret;noteTop=max(min(noteTop,at),at-visible+1)}
        } else if active {shift=max(0,width(0,t.caret)-b.w+6)}
        let top=many ? noteTop:0
        for (n,r) in rows.enumerated().dropFirst(top).prefix(visible+1) {
            let y=many ? b.y+(n-top)*18:b.y+(b.h-18)/2,x=b.x-shift
            if active && !t.selection.isEmpty {
                let a=max(r.lowerBound,t.selection.lowerBound),z=min(r.upperBound,t.selection.upperBound)
                if a<z {gpu.rect(Box(x+width(r.lowerBound,a),y,width(a,z),18),tint,2,0.35)}
            }
            if id.hasPrefix("f"),let i=Int(id.dropFirst()),let marks=mathHistory.marks(i,t.text) {
                markedFormula(t.chars,marks,r,x:x,y:y+9,size:13)
            } else {gpu.text(String(t.chars[r]),x,y+9,13,ink,limit:4000)}
            if active && t.caret>=r.lowerBound && t.caret<=r.upperBound && (n==rows.count-1 || t.caret<rows[n+1].lowerBound) {gpu.rect(Box(x+width(r.lowerBound,t.caret),y+1,1,16),tint)}
        }
        button(b) {
            focus=id
            let n=many ? min(rows.count-1,top+max(0,(pointerY-b.y)/18)):0,r=rows[n]
            var x=b.x-shift,i=r.lowerBound
            while i<r.upperBound {let w=gpu.measure(String(t.chars[i]),13);if x+w/2>pointerX {break};x+=w;i+=1}
            t.move(i,extend:shift_pressed() != 0)
        }
    }
}
private var noteSeen = -1
private let modes=["Basic","Scientific","Graph","Tape","Study"]
func calculatorHeader()->WindowHeader {
    WindowHeader(title:modes[mode],tools:[TitleTool("pk-ellipsis","Mode"){box in
        titlePopup(box,modes.enumerated().map{i,label in MenuItem(label,checked:i==mode){setMode(i)}})
    }])
}
func calculatorWindow(_ b:Box) {
    let width=min(365,b.w-(compactFrames ? 24:93))
    segments(Box(b.right-width-12,b.y+(compactFrames ? 5:9),width,25),modes,mode,setMode)
    if mode==3 {tapeWindow(b);return}
    if mode==4 {studyWindow(b);return}
    let b=compactFrames && mode<2 ? b.child(0,-36,b.w,b.h+36):b
    if mode==2 {graphWindow(b);return}
    let long=calc.display,room=b.w-32,size=gpu.measure(long,28)<=room ? 28:gpu.measure(long,20)<=room ? 20:15
    let shown=gpu.fittedEnd(long,room,size),past=gpu.fittedEnd(calc.past,room,13)
    gpu.text(past,b.right-gpu.measure(past,13)-16,b.y+(compactFrames ? 80:58),13,colors.wide_dim.rgb)
    gpu.text(shown,b.right-gpu.measure(shown,size)-16,b.y+(compactFrames ? 107:96),size,colors.wide_ink.rgb)
    controlLabel("display","Result "+shown,Box(b.x+16,b.y+(compactFrames ? 89:78),room,36))
    func key(_ r:Box,_ sign:String,_ press:String,_ color:Int,_ text:Int,_ size:Int) {
        gpu.rect(r,color,Metric.keyRadius)
        let spoken=["AC":"All Clear","±":"Change sign","%":"Percent","÷":"Divide","×":"Multiply","−":"Subtract","+":"Add","⌫":"Delete",".":"Decimal point","=":"Equals"][sign] ?? sign
        let over=windowTool(r,"key."+press,spoken,pressable:true){calculate(press)}
        if over {gpu.rect(r,0xffffff,Metric.keyRadius,0.16)}
        gpu.text(sign,r.cx,r.cy+1,size,text,center:true)
    }
    let pad=["AC","±","%","÷","7","8","9","×","4","5","6","−","1","2","3","+","⌫","0",".","="]
    let part=mode==1 ? Box(b.right-DesktopLayout.window("math",in:full).w*3/4,b.y,DesktopLayout.window("math",in:full).w*3/4,b.h):b
    for (i,k) in pad.enumerated() {key(DesktopLayout.key(part,i),k,k,i%4==3 ? 0xff9500:i<3 ? colors.wide_tool.rgb:colors.wide_digit.rgb,i%4==3 ? 0xffffff:colors.wide_ink.rgb,18)}
    guard mode==1 else {return}
    if calc.memory != 0 {gpu.text("M",b.x+16,b.y+96,13,colors.wide_dim.rgb)}
    gpu.text(calc.degrees ? "Deg":"Rad",b.x+(calc.memory != 0 ? 36:16),b.y+96,13,colors.wide_dim.rgb)
    let left=b.x+12,wide=part.x+8-left
    for (j,line) in science.enumerated() {
        for (i,k) in line.enumerated() {
            let x=left+wide*i/6,r=Box(x,b.y+129+51*j,left+wide*(i+1)/6-x-4,43),other=second && !k.2.isEmpty
            let sign=k.1=="deg" ? (calc.degrees ? "Rad":"Deg"):other ? k.2:k.0,lit=k.1=="2nd" && second
            key(r,sign,other ? k.3:k.1,lit ? colors.wide_ink.rgb:colors.wide_tool.rgb,lit ? colors.wide.rgb:colors.wide_ink.rgb,14)
        }
    }
}
private func graphWindow(_ b:Box) {
    let side=292,top=43,x=b.x+14,w=side-28
    gpu.text("Calculator",b.x+side/2+14,b.y+21,13,ink,true,center:true)
    gpu.rect(b.child(0,top,b.w,1),stroke);gpu.rect(b.child(side,top,1,b.h-top),stroke)
    graph(b.child(side+1,top+1,b.w-side-1,b.h-top-1))
    let tools=Box(canvas.right-200,canvas.y+10,190,26)
    segments(Box(tools.x,tools.y,88,26),["2D","3D"],spatial ? 1:0){spatial=$0==1;keep()}
    for (i,(s,run)) in [("+",{zoomGraph(0.8)}),("−",{zoomGraph(1.25)}),("⌂",resetGraph)].enumerated() {smallButton(Box(tools.x+98+i*31,tools.y,28,26),s,run)}
    // Words
    var y=b.y+top+12
    let box=Box(x,y,w,34)
    card(box,8,colors.pane.rgb,focus=="ask" && page=="math" ? tint:stroke)
    gpu.icon("assistant",box.x+17,box.cy,18)
    editable("ask",Box(box.x+32,box.y+4,w-32-54,26),"Describe a graph…")
    smallButton(Box(box.right-50,box.y+5,45,24),"Ask",enabled:since==0 && !question.chars.isEmpty,primary:true,ask)
    y+=40
    let height=min(4,max(2,(b.h-480)/16))*16
    let used=drawReply(Box(x+2,y,w-4,height),compact:true)
    y+=used
    if let old=replaced,since==0 {
        smallButton(Box(x,y+3,112,22),"Undo Change"){
            let known=rows.map{$0.text.text}
            rows=old;replaced=nil;resetResponse();focus="ask";settle()
            mathHistory.record("","",before:known,after:old.map{$0.text.text},searchable:false)
        }
    }
    mathHistory.webButton(Box(x+w-114,y+3,114,22)){graphTab=1}
    y+=36
    // Formulas
    let bottom=b.bottom-(graphTab==2 ? 250:210),results=plots()
    gpu.text("Formulas",x+2,y+8,12,ink,true)
    smallButton(Box(x+w-60,y-3,60,22),"+ Add"){addRow()}
    y+=26
    let room=max(1,(bottom-y)/38),at=Int(focus.hasPrefix("f") ? String(focus.dropFirst()):"0") ?? 0,first=max(0,min(rows.count-room,at-room+1))
    for i in rows.indices.dropFirst(first).prefix(room) {
        let row=rows[i],r=Box(x,y,w,32),id="f\(i)"
        card(r,7,colors.pane.rgb,focus==id && page=="math" ? tint:stroke)
        let dot=Box(r.x+9,r.y+9,14,14)
        gpu.rect(dot,row.color,7,row.hidden ? 0.25:1);button(dot.inset(-6)){row.hidden.toggle();settle()}
        var room=w-32-26
        if case .success(let p)=results[i],let v=p.constant,p.dimension != 0 {
            let s="= "+Formula.text(v,digits:8);room-=gpu.measure(s,12)+8;gpu.text(s,r.right-30-gpu.measure(s,12),r.cy,12,muted)
        } else if case .failure(let e)=results[i],!row.text.chars.isEmpty,focus != id {
            let s=gpu.fitted(e.text,120,11);room-=gpu.measure(s,11)+8;gpu.text(s,r.right-30-gpu.measure(s,11),r.cy,11,0xff453a)
        }
        editable(id,Box(r.x+32,r.y+4,max(40,room),24),"y = …")
        symbol("close",r.right-14,r.cy,11);button(Box(r.right-26,r.y,26,32)){remove(i)}
        y+=38
    }
    // The error of the line that is being typed has room of its own.
    if let i=Int(focus.dropFirst()),focus.hasPrefix("f"),results.indices.contains(i),case .failure(let e)=results[i],!rows[i].text.chars.isEmpty,y+16<bottom+8 {
        for l in wrapped(e.text,w-4,12).prefix(2) {gpu.text(l,x+2,y+6,12,muted);y+=16}
    }
    y+=4
    let chat=mathHistory.status.isEmpty ? "AI Chat":"AI Chat •"
    segments(Box(x,y,w,27),["Formula Tape",chat,"PDF Note"],graphTab){
        graphTab=$0
        if graphTab != 2 && focus=="note" {focus="ask"}
        dirty()
    }
    y+=33
    if graphTab != 2 {
        if graphTab==0 {MathHistory.legend(Box(x,y,w,22));y+=25}
        mathHistory.draw(Box(x,y,w,max(1,b.bottom-y-14)),chat:graphTab==1,restore:restorePlot)
        return
    }
    mathHistory.hide()
    y=b.bottom-206
    gpu.text("Note",x+2,y+8,12,ink,true)
    y+=20
    let sheet=Box(x,y,w,92)
    card(sheet,8,colors.pane.rgb,focus=="note" && page=="math" ? tint:stroke)
    noteWidth=w-16-4
    editable("note",sheet.inset(8),"Your own text for the PDF",many:true)
    y+=101
    let tick=Box(x+1,y,16,16),n=calc.history.count
    if withSums {gpu.rect(tick,tint,4);gpu.icon("pk-check",tick.cx,tick.cy,11,0xffffff)} else {card(tick,4,colors.pane.rgb,colors.keyline.rgb)}
    gpu.text("Include \(n) calculation\(n==1 ? "":"s")",x+24,tick.cy,13,ink)
    button(Box(x,y-3,w,22)){withSums.toggle();keep()}
    y+=27
    smallButton(Box(x,y,saved.isEmpty ? w:w-84,28),"Save Note as PDF…",primary:true,export)
    if !saved.isEmpty {smallButton(Box(x+w-76,y,76,28),"Open"){openForeign("local:"+saved)}}
    if !saved.isEmpty {gpu.text(gpu.fitted(notice,w,11),x+2,y+39,11,muted)}
}

// MARK: Tape and Study
private var expression=TextBuffer(),tapeTop=0,tapeError="",selectedLine=0,stepsTop=0
private var lesson=MathLesson.scores,guess=TextBuffer(),feedback="",practice=false
private func checkGuess() {
    guard let w=work,practice else {return}
    do {
        feedback=try w.check(guess.text) ? "Correct. Show the steps to compare methods.":"Try again. Check the sign and units, or show the steps for a hint."
    } catch {feedback=(error as? FormulaError)?.text ?? "Enter a number."}
    dirty()
}
private var sheets=[MathLesson:[TextBuffer]]()
private var values:[TextBuffer] {
    if let v=sheets[lesson] {return v}
    let v=lesson.lesson.inputs.map{TextBuffer($0.example)}
    sheets[lesson]=v;return v
}
private var tabOrder:[String] {
    if mode==3 {return ["expression","ask"]}
    if mode==4 {return questionView != nil ? ["ask"]:values.indices.map{"v\($0)"}+(practice && work?.value != nil ? ["guess"]:[])+["ask"]}
    return ["ask"]+rows.indices.map{"f\($0)"}+(graphTab==2 ? ["note"]:[])
}
private var tapeLine:Calculator.Line? {calc.history.reversed().dropFirst(selectedLine).first}
private func clearTape() {
    ask("Clear the calculation tape?","This removes all calculations from this session. Saved PDFs stay in place.",over:"math",["Clear Tape","Cancel"],destroys:true){i,_ in
        if i==0 {calc.forget();selectLine(0);tapeTop=0}
    }
}
private func selectLine(_ i:Int) {selectedLine=i;resetResponse();dirty()}
private func appendExpression() {
    guard !expression.chars.isEmpty else {return}
    do {
        try calc.appendExpression(expression.text)
        tapeTop=0;selectLine(0);expression=TextBuffer();tapeError="";focus="expression"
    } catch {tapeError=(error as? FormulaError)?.text ?? "Check the expression."}
    dirty()
}
private func tapeWindow(_ b:Box) {
    let top=b.y+44,left=b.x+20,w=b.w-40,count=calc.history.count
    gpu.text("Calculation Tape",b.x+(compactFrames ? 20:86),b.y+21,14,ink,true)
    gpu.rect(Box(b.x,top,b.w,1),stroke)
    let field=Box(left,top+14,w-122,34)
    card(field,7,colors.pane.rgb,focus=="expression" ? tint:stroke)
    editable("expression",field.inset(7),"Enter an expression, e.g. (12 + 18) / 2")
    smallButton(Box(field.right+8,field.y,114,34),"Calculate",enabled:!expression.chars.isEmpty,primary:focus=="expression",appendExpression)
    let caption="\(count) of 200 entries   ·   This session   ·   "+(calc.degrees ? "Degrees":"Radians")
    gpu.text(tapeError.isEmpty ? caption:tapeError,left+2,top+65,12,tapeError.isEmpty ? muted:0xe94844,limit:w)
    let foot=b.bottom-min(178,max(118,b.h/4)),bottom=foot-54,room=max(1,(bottom-top-82)/38)
    let list=Box(left,top+81,w,room*38+2)
    card(list,9,colors.pane.rgb,stroke)
    tapeTop=min(tapeTop,max(0,count-room))
    if count==0 {
        gpu.text("Your calculations will appear here",list.cx,list.cy-13,16,ink,true,center:true)
        gpu.text("Press = in Basic or Scientific, type above, or add an example from Study.",list.cx,list.cy+15,13,muted,center:true)
    }
    for (offset,line) in calc.history.reversed().dropFirst(tapeTop).prefix(room).enumerated() {
        let i=offset+tapeTop,row=list.child(3,offset*38+3,w-6,34)
        let hover=button(row){selectLine(i);focus="ask"}
        if selectedLine==i || hover {gpu.rect(row,tint,6,selectedLine==i ? 0.15:0.07)}
        gpu.text(String(count-i),row.x+11,row.cy,12,muted)
        let value=gpu.fitted(line.result,row.w/3,15),size=gpu.measure(value,15)+22
        gpu.text(gpu.fitted(line.sum,row.w-size-66,14),row.x+55,row.cy,14,ink)
        gpu.text(value,row.right-size,row.cy,15,ink,true)
    }
    if count>room {
        let h=max(12,list.h*room/count)
        gpu.rect(Box(list.right-7,list.y+(list.h-h)*tapeTop/(count-room),4,h),muted,2,0.6)
    }
    let y=foot-40
    smallButton(Box(left,y,92,27),"Copy",enabled:tapeLine != nil){if let l=tapeLine {pasteboard=l.sum+" = "+l.result}}
    smallButton(Box(left+101,y,116,27),"Use Result",enabled:tapeLine?.number != nil){
        if let v=tapeLine?.number {calc.set(v);setMode(0)}
    }
    smallButton(Box(left+w-218,y,111,27),"Save PDF…",enabled:count>0){withSums=true;export()}
    smallButton(Box(left+w-98,y,98,27),"Clear Tape",enabled:count>0,clearTape)
    tutorPanel(Box(left,foot,w,b.bottom-foot-9))
}
private var worksheet:String {
    let rows=zip(lesson.lesson.inputs,values).map{$0.title+" = "+$1.text}
    return lesson.rawValue+"   ·   "+rows.joined(separator:"   ·   ")
}
private var work:MathLesson.Work?,studyError="",workKey=""
private var sourceQuestion=""
private var questionView:(title:String,formulas:[String],plots:[Plot],view:GraphView)?
private var beforeQuestion:(selection:MathLesson,inputs:[TextBuffer]?,source:String)?
private func showStudy(_ target:MathTutor.Study,_ wish:String) {
    switch target {
    case .current:return
    case .answer:questionView=(wish,[],[],GraphView())
    case .graph(let formulas,let plots,let view):questionView=(wish,formulas,plots,view)
    case .worksheet(let item,let fields):
        beforeQuestion=(lesson,sheets[item],sourceQuestion)
        lesson=item;sheets[item]=fields.map{TextBuffer($0)}
        sourceQuestion=wish;questionView=nil;workKey=""
    }
    focus="ask";stepsTop=0;practice=false
}
private func selectLesson(_ item:MathLesson,reset:Bool=false) {
    questionView=nil;sourceQuestion="";beforeQuestion=nil
    lesson=item
    if reset {sheets[item]=nil}
    workKey="";focus="ask";stepsTop=0;practice=false;resetResponse();dirty()
}
private func updateInput(_ i:Int,_ number:Double) {
    guard number.isFinite else {return}
    let t=values[i];t.move(0);t.move(t.chars.count,extend:true);t.insert(Formula.text(number))
    focus="v\(i)";changed()
}
private func studyWindow(_ b:Box) {
    let top=b.y+43,side=185,x=b.x+side+18,w=b.right-x-18
    gpu.text("Math Templates",b.x+(compactFrames ? 18:86),b.y+21,14,ink,true)
    gpu.rect(Box(b.x,top,b.w,1),stroke)
    gpu.rect(Box(b.x+side,top,1,b.h-43),stroke)
    var section="",y=top+5
    let h=min(32,max(21,(b.h-43-12-6*22)/MathLesson.allCases.count))
    for item in MathLesson.allCases {
        let subject=item.lesson.subject
        if subject != section {
            gpu.text(subject,b.x+16,y+12,12,muted,true)
            section=subject;y+=22
        }
        let r=Box(b.x+8,y,side-16,h-1),active=questionView==nil && lesson==item
        let over=button(r){selectLesson(item)}
        if over || active {gpu.rect(r,tint,6,active ? 0.18:0.07)}
        gpu.text(item.rawValue,r.x+9,r.cy,13,ink,active)
        y+=h
    }
    if let view=questionView {
        gpu.text("Your question",x,top+26,19,ink,true)
        smallButton(Box(x+w-140,top+13,140,26),"Back to Worksheet"){questionView=nil;focus="ask";resetResponse();dirty()}
        let lines=wrapped(view.title,w,14).prefix(3)
        for (i,line) in lines.enumerated() {gpu.text(line,x,top+57+i*19,14,ink,limit:w)}
        let start=top+57+lines.count*19,foot=b.bottom-57
        var area=Box(x,start,w,foot-start-14)
        if !view.plots.isEmpty {
            let graph=area.child(0,0,w*3/5,area.h)
            let list=view.plots.enumerated().map{($1,inks[$0])}
            card(graph,10,colors.pane.rgb,stroke)
            renderGraph(graph.inset(5),list,view.plots.contains{$0.dimension==3},view.view,"study|"+view.formulas.joined(separator:"\n"))
            area=Box(graph.right+18,start,x+w-graph.right-18,graph.h)
            for (i,f) in view.formulas.enumerated() {
                gpu.dot(Double(area.x+5),Double(area.y+9),4,inks[i])
                gpu.text(f,area.x+18,area.y+9,13,ink,true,limit:area.w-18)
                area.y+=20;area.h-=20
            }
            area.y+=10;area.h-=10
        }
        tutorPanel(Box(x,foot,w,50),reply:area)
        return
    }
    let key=worksheet
    if key != workKey {
        workKey=key;stepsTop=0;guess=TextBuffer();feedback=""
        do {work=try lesson.evaluate(values.map{$0.text});studyError=""}
        catch {work=nil;studyError=(error as? FormulaError)?.text ?? "Check the input."}
    }
    let info=lesson.lesson
    gpu.text(lesson.rawValue,x,top+26,19,ink,true)
    if let old=beforeQuestion {
        let right=x+w-(work?.value != nil ? 316:200)
        smallButton(Box(right-65,top+13,65,26),"Undo"){
            sheets[lesson]=old.inputs;selectLesson(old.selection);sourceQuestion=old.source
        }
    }
    if work?.value != nil {
        smallButton(Box(x+w-306,top+13,106,26),practice ? "Show Steps":"Practice") {
            revision+=1;practice.toggle();focus=practice ? "guess":"ask";feedback="";guess=TextBuffer();dirty()
        }
    }
    smallButton(Box(x+w-190,top+13,75,26),"Reset"){selectLesson(lesson,reset:true)}
    smallButton(Box(x+w-106,top+13,106,26),"Add to Tape",enabled:work != nil){
        guard let v=work else {return}
        calc.record(worksheet,v.result,number:v.value);tapeTop=0;selectedLine=0;setMode(3)
    }
    gpu.text(sourceQuestion.isEmpty ? info.question:sourceQuestion,x,top+53,13,muted,limit:w)
    let count=info.inputs.count
    var left=x
    for (i,input) in info.inputs.enumerated() {
        let width=count==2 && info.inputs[0].step==nil && info.inputs[1].step != nil ? w*2/3:(w+10)/count
        let r=Box(left,top+87,i==count-1 ? x+w-left:width-10,31),id="v\(i)"
        gpu.text(input.title,left+1,r.y-12,12,ink,true)
        let box=r.child(0,0,r.w-(input.step==nil ? 0:61),31)
        card(box,6,colors.pane.rgb,focus==id ? tint:stroke)
        editable(id,box.inset(6),input.example)
        if let step=input.step {
            for j in 0...1 {
                smallButton(Box(box.right+5+29*j,r.y,27,31),j==0 ? "−":"+") {
                    let old=Double(values[i].text) ?? Double(input.example) ?? 0
                    updateInput(i,old+(j==0 ? -step:step))
                }
            }
        }
        left+=width
    }
    let foot=b.bottom-min(163,max(115,b.h/5)),area=Box(x,top+137,w,foot-top-153)
    if let result=work {
        let split=area.w/2
        let graph=area.child(0,0,split,area.h)
        studyPlot(graph,result,lesson){updateInput(1,$0)}
        let right=area.child(split+18,0,area.w-split-18,area.h)
        if practice,result.value != nil,let prompt=lesson.practice {
            gpu.text("Try it yourself",right.x,right.y+9,15,ink,true)
            var y=right.y+33
            for row in wrapped(prompt,right.w,13) {gpu.text(row,right.x,y,13,ink);y+=18}
            let input=Box(right.x,y+4,right.w-83,30)
            card(input,7,colors.pane.rgb,focus=="guess" ? tint:stroke)
            editable("guess",input.inset(6),"Your answer")
            smallButton(Box(input.right+7,input.y,76,30),"Check",enabled:!guess.chars.isEmpty,primary:focus=="guess",checkGuess)
            y=input.bottom+17
            let hint=feedback.isEmpty ? "Enter a number or expression. Answers within 0.1% are accepted.":feedback
            for row in wrapped(hint,right.w,13) {gpu.text(row,right.x,y,13,muted);y+=18}
            tutorPanel(Box(x,foot,w,b.bottom-foot-8))
            return
        }
        gpu.text(result.title,right.x,right.y+9,13,muted,true,limit:right.w)
        let size=gpu.measure(result.result,21)<=right.w ? 21:16
        gpu.text(result.result,right.x,right.y+36,size,ink,true,limit:right.w)
        let text=result.steps.enumerated().flatMap{i,s in wrapped(s,right.w-31,13).enumerated().map{($0.offset==0 ? String(i+1):"",$0.element)}}
        let visible=max(1,(right.h-(result.next==nil ? 57:91))/20)
        stepsTop=min(stepsTop,max(0,text.count-visible))
        for (i,line) in text.dropFirst(stepsTop).prefix(visible).enumerated() {
            let cy=right.y+67+20*i
            if !line.0.isEmpty {
                gpu.rect(Box(right.x,cy-9,18,18),tint,9,0.15)
                gpu.text(line.0,right.x+9,cy,11,ink,true,center:true)
            }
            gpu.text(line.1,right.x+25,cy,13,ink,limit:right.w-25)
        }
        if text.count>visible {
            let height=visible*20*visible/text.count
            gpu.rect(Box(right.right-3,right.y+57+(visible*20-height)*stepsTop/(text.count-visible),3,height),muted,2,0.5)
        }
        if let next=result.next {
            smallButton(Box(right.x,right.bottom-28,132,27),"Take Next Step"){updateInput(1,next)}
        }
    } else {
        card(area,9,colors.pane.rgb,stroke)
        gpu.text("Check the example",area.cx,area.cy-16,16,ink,true,center:true)
        for (i,l) in wrapped(studyError,area.w-42,13).enumerated() {gpu.text(l,area.cx,area.cy+12+i*18,13,muted,center:true)}
    }
    tutorPanel(Box(x,foot,w,b.bottom-foot-8))
}
