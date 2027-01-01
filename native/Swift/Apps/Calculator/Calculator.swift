import PacificNativeKit
import FoundationEssentials

private final class Row {
    let text:TextBuffer,color:Int
    var hidden=false
    init(_ s:String,_ color:Int) {text=TextBuffer(s);text.move(text.chars.count);self.color=color}
}
/// `note` belonged to the PDF note, which is gone. What someone wrote there is carried along, not thrown away.
private struct Saved:Codable {
    var mode=0,spatial=false,radians=false,rows=[String](),hidden=[Int](),note:String?,history:[Calculator.Line]?,showHistory:Bool?
}
private let inks=[0x0a84ff,0xff453a,0x32b44e,0xff9500,0xaf52de,0x00a5c0,0xe0489b,0x8e8e93]
private let modes=["Basic","Scientific","Graph"],rowLimit=24
private var calc=Calculator(),mode=0,second=false,showHistory=false,oldNote:String?
private var rows=[Row](),spatial=false,focus="",rowsTop=0,rowSeen=""
private var view2=GraphView(),view3=GraphView(),canvas=Box(0,0,0,0),grabbed:(Int,Int)?

var calculatorKind:String {["math","math.science","math.graph"][mode]+(showHistory && mode<2 ? ".history":"")}
var calculatorGraph:Bool {mode==2}
/// From Spotlight: goes on with this number.
func calculatorTakes(_ number:String) {if mode==2 {setMode(0)};calc.set(number)}
private func setMode(_ m:Int) {
    guard m != mode else {return}
    let old=DesktopLayout.window(calculatorKind,in:full).w
    _=restoreTile("math");leaveFull("math")
    mode=m;enter();customSize["math"]=nil;expanded.remove("math")
    if var f=frames["math"],placed.contains("math") {f.x+=(old-DesktopLayout.window(calculatorKind,in:full).w)/2;frames["math"]=f}
    keep();dirty()
}
private func enter() {
    grabbed=nil
    if mode==2 && rows.isEmpty {addRow()}
    focus=mode==2 ? "f0":""
}
private func keep() {
    var s=Saved(mode:mode,spatial:spatial,radians:!calc.degrees,rows:rows.map{$0.text.text},hidden:rows.indices.filter{rows[$0].hidden},
                note:oldNote,history:calc.history.suffix(100),showHistory:showHistory)
    while let d=try? JSONEncoder().encode(s) {
        if d.count<=16384 {prefs["calculator"]=String(decoding:d,as:UTF8.self);return}
        // Formulas matter more than old results.
        guard let h=s.history,!h.isEmpty else {return}
        s.history=h.suffix(h.count/2)
    }
}
func restoreCalculator(_ text:String) {
    guard text.utf8.count<=16384,let s=try? JSONDecoder().decode(Saved.self,from:Data(text.utf8)) else {return}
    prefs["calculator"]=text
    mode=modes.indices.contains(s.mode) ? s.mode:0;spatial=s.spatial;calc.degrees = !s.radians
    oldNote=s.note?.isEmpty==false ? s.note:nil;showHistory=s.showHistory ?? false
    calc.restore(s.history ?? [])
    rows=s.rows.prefix(rowLimit).enumerated().map{Row($1,inks[$0%inks.count])}
    for i in s.hidden where rows.indices.contains(i) {rows[i].hidden=true}
    enter()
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
/// After a change the view follows the formula that is being edited, or the only one that there is something to see of.
private func settle() {
    if let i=row,!rows[i].hidden,case .success(let p)=plots()[i],p.dimension>1 {spatial=p.dimension==3}
    else if drawn(spatial ? 3:2).isEmpty && !drawn(spatial ? 2:3).isEmpty {spatial.toggle()}
    keep();dirty()
}
private func addRow(_ s:String="") {
    guard rows.count<rowLimit else {beep();return}
    let used=rows.map{$0.color}
    rows.append(Row(s,inks.min{a,b in used.filter{$0==a}.count<used.filter{$0==b}.count}!));focus="f\(rows.count-1)"
}
private func remove(_ i:Int) {
    guard rows.indices.contains(i) else {return}
    rows.remove(at:i);if rows.isEmpty {addRow()}
    focus="f\(max(0,min(i,rows.count-1)))";settle()
}
private var row:Int? {focus.hasPrefix("f") ? Int(focus.dropFirst()).flatMap{rows.indices.contains($0) ? $0:nil}:nil}
private func field()->TextBuffer? {row.map{rows[$0].text}}

// MARK: History
private func toggleHistory() {showHistory.toggle();keep();dirty()}
private func clearHistory() {
    ask("Clear the history?","This removes all past calculations.",over:"math",["Clear History","Cancel"],destroys:true){i,_ in
        if i==0 {calc.forget();keep()}
    }
}
private func clearFormulas() {
    ask("Remove all formulas?","This empties the graph.",over:"math",["Remove All","Cancel"],destroys:true){i,_ in
        if i==0 {rows=[];addRow();rowsTop=0;settle()}
    }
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
        let count=calc.history.last
        calc.press(key)
        if second && key.contains("⁻¹(") {second=false}
        if key=="=" && calc.history.last != count {historyTop=0;keep()}
    }
    dirty()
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
            if "0123456789.+-*/=%!^()".contains(c) {calculate(c)}
            else if mode==1,let k=["p":"π","e":"e","s":"sin(","c":"cos(","t":"tan(","l":"ln(","r":"√(","E":"E"][c] {calculate(k)}
        }
        return true
    }
    if key==0xff09 || key==0xfe20 {
        let back=key==0xfe20 || shift_pressed() != 0,n=rows.count
        focus="f\(row.map{($0+(back ? n-1:1))%n} ?? 0)"
        if let t=field() {t.move(0);t.move(t.chars.count,extend:true)}
        dirty();return true
    }
    guard let i=row,let t=field() else {return key != 0xff1b}
    let extend=shift_pressed() != 0
    switch key {
    case 0xff1b:focus=""
    case 0xff0d:if i+1<rows.count {focus="f\(i+1)"} else if !t.chars.isEmpty {addRow()}
    case 0xff08:if t.chars.isEmpty {remove(i);focus="f\(max(0,i-1))"} else {t.delete();settle()}
    case 0xffff:t.delete(false);settle()
    case 0xff51:t.move(!extend && !t.selection.isEmpty ? t.selection.lowerBound:max(0,t.caret-1),extend:extend)
    case 0xff53:t.move(!extend && !t.selection.isEmpty ? t.selection.upperBound:min(t.chars.count,t.caret+1),extend:extend)
    case 0xff50:t.move(0,extend:extend)
    case 0xff57:t.move(t.chars.count,extend:extend)
    case 0xff52:if i>0 {focus="f\(i-1)"}
    case 0xff54:if i+1<rows.count {focus="f\(i+1)"}
    default:
        guard code>=32,code != 127,let c=Unicode.Scalar(Int(code)) else {return true}
        type(String(c))
    }
    dirty();return true
}
private func type(_ s:String) {
    guard let t=field() else {return}
    let one=s.split(whereSeparator:\.isNewline).joined(separator:" ")
    guard t.text.utf8.count+one.utf8.count<=300 else {beep();return}
    t.insert(one);settle()
}
func calculatorShortcut(_ key:Int32,_ shift:Bool)->Bool {
    guard page=="math",overlay.isEmpty else {return false}
    switch key {
    case 49...51:setMode(Int(key)-49)
    case 99,120:
        if mode<2 {pasteboard=calc.value}
        else if let t=field(),!t.selection.isEmpty {pasteboard=t.selected;if key==120 {t.insert("");settle()}}
    case 118:if mode==2 {type(pasteboard)} else if let n=pasted() {calc.set(n)} else {beep()}
    case 97:if mode==2,let t=field() {t.move(0);t.move(t.chars.count,extend:true)}
    case 122,90:if mode==2,let t=field() {if shift || key==90 {t.redo()} else {t.undo()};settle()}
    case 43,61:guard mode==2 else {return false};zoomGraph(0.8)
    case 45:guard mode==2 else {return false};zoomGraph(1.25)
    case 48:guard mode==2 else {return false};resetGraph()
    default:return false
    }
    dirty();return true
}
private func pasted()->String? {let n=pasteboard.filter{$0 != "," && !$0.isWhitespace};return Double(n).flatMap{$0.isFinite ? Formula.text($0,digits:15):nil}}
private func editing()->[MenuItem] {
    [MenuItem(mode==2 ? "Copy":"Copy Result","⌘C"){_=calculatorShortcut(99,false)},
     MenuItem("Paste","⌘V",enabled:mode==2 ? !pasteboard.isEmpty:pasted() != nil){_=calculatorShortcut(118,false)}]
}
func calculatorContext()->[MenuItem] {
    if mode<2,let line=historyRows.first(where:{$0.0.has(pointerX,pointerY)})?.1 {
        return [MenuItem("Use Result",enabled:line.number != nil){if let n=line.number {calc.recall(n);dirty()}},
                MenuItem("Copy Result"){pasteboard=line.number ?? line.result},
                MenuItem("Copy Calculation"){pasteboard=line.sum+" = "+line.result},.divider,
                MenuItem("Clear History…",action:clearHistory)]
    }
    return editing()+[.divider,mode==2 ? MenuItem("Reset View","⌘0"){resetGraph()}:MenuItem("Clear"){calculate("AC")}]
}
func calculatorOverlay(_ name:String)->Bool {
    guard page=="math" else {return false}
    switch name {
    case "File":drawMenu(name,[mode==2 ? MenuItem("Remove All Formulas…",enabled:rows.contains{!$0.text.chars.isEmpty},action:clearFormulas)
                                      :MenuItem("Clear History…",enabled:!calc.history.isEmpty,action:clearHistory),.divider,MenuItem("Close","⌘W"){closePage("math")}])
    case "Edit":drawMenu(name,editing())
    case "View":
        let choices=modes.enumerated().map{i,t in MenuItem(t,"⌘\(i+1)",checked:mode==i){setMode(i)}}
        drawMenu(name,choices+[.divider]+(mode==2 ? [MenuItem("2D",checked:!spatial){spatial=false;keep()},MenuItem("3D",checked:spatial){spatial=true;keep()},.divider,MenuItem("Zoom In","⌘+"){zoomGraph(0.8)},MenuItem("Zoom Out","⌘-"){zoomGraph(1.25)},MenuItem("Reset View","⌘0"){resetGraph()}]
            :[MenuItem("Show History",checked:showHistory,action:toggleHistory),.divider,
              MenuItem("Degrees",checked:calc.degrees){calc.degrees=true;keep()},MenuItem("Radians",checked:!calc.degrees){calc.degrees=false;keep()}]))
    default:return false
    }
    return true
}

// MARK: The drawing
private func zoomGraph(_ f:Double) {if spatial {view3.zoom(f)} else {view2.zoom(f)};dirty()}
private func resetGraph() {if spatial {view3=GraphView()} else {view2=GraphView()};dirty()}
func calculatorScroll(_ step:Int)->Bool {
    guard page=="math",overlay.isEmpty else {return false}
    if mode<2 {
        guard showHistory else {return false}
        historyTop=max(0,historyTop+step);dirty();return true
    }
    guard canvas.has(pointerX,pointerY) else {rowsTop=max(0,rowsTop+step);dirty();return true}
    let f=step>0 ? 1.12:1/1.12
    if spatial {zoomGraph(f);return true}
    // The place under the pointer stays where it is.
    let dx=Double(pointerX-canvas.cx),dy=Double(canvas.cy-pointerY),unit=2*view2.reach/Double(max(1,canvas.w)),old=view2.reach
    view2.zoom(f);let k=1-view2.reach/old
    view2.x+=dx*unit*k;view2.y+=dy*unit*k;dirty()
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
    let view=spatial ? view3:view2
    let paper=colors.pane.rgb,look=GraphColors(paper:paper,grid:dark ? 0x3a3b3f:0xe1e3e8,axis:dark ? 0x85878e:0x8b8d94,text:dark ? 0xaeb0b6:0x5f6167)
    gpu.rect(b,paper)
    let w=Double(b.w),h=Double(b.h)
    let what=readKey+rows.map{$0.hidden ? "0":"1"}.joined()+"|\(rows.map{$0.color})|\(b.w)|\(b.h)|\(dark)"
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
            labels(flatSketch.labels);trace(b,list)
        }
        if list.isEmpty {
            let wrong=rows.contains{!$0.text.chars.isEmpty && !$0.hidden}
            gpu.text(wrong ? "Nothing to draw here yet":"Enter a formula to draw it",b.cx,b.y+64,13,muted,center:true)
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
/// One line that moves with its caret.
private func editable(_ i:Int,_ b:Box,_ hint:String) {
    let t=rows[i].text,id="f\(i)",active=focus==id && page=="math" && overlay.isEmpty
    func width(_ a:Int,_ z:Int)->Int {gpu.measure(String(t.chars[a..<max(a,z)]),13)}
    let shift=active ? max(0,width(0,t.caret)-b.w+6):0,x=b.x-shift,y=b.y+(b.h-18)/2
    gpu.clipped(b) {
        if t.chars.isEmpty {gpu.text(hint,b.x+1,b.cy,13,muted,limit:b.w)}
        if active && !t.selection.isEmpty {gpu.rect(Box(x+width(0,t.selection.lowerBound),y,width(t.selection.lowerBound,t.selection.upperBound),18),tint,2,0.35)}
        gpu.text(t.text,x,b.cy,13,ink,limit:4000)
        if active {gpu.rect(Box(x+width(0,t.caret),y+1,1,16),tint)}
        button(b) {
            focus=id
            var x=x,i=0
            while i<t.chars.count {let w=gpu.measure(String(t.chars[i]),13);if x+w/2>pointerX {break};x+=w;i+=1}
            t.move(i,extend:shift_pressed() != 0)
        }
    }
}
func calculatorHeader()->WindowHeader {
    WindowHeader(title:modes[mode],tools:[TitleTool("pk-ellipsis","Mode"){box in
        titlePopup(box,modes.enumerated().map{i,label in MenuItem(label,checked:i==mode){setMode(i)}})
    }])
}
func calculatorWindow(_ b:Box) {
    let side=showHistory && mode<2 ? DesktopLayout.calculatorHistory:0
    // On a screen too narrow for both, the keys stay and the history waits.
    let fits=DesktopLayout.window(calculatorKind,in:full).w-side>=DesktopLayout.window(mode==1 ? "math.science":"math",in:full).w
    let main=fits ? b.child(0,0,b.w-side,b.h):b,y=b.y+(compactFrames ? 5:9)
    var right=main.right-12
    if mode<2 {
        let r=Box(right-28,y,28,26)
        if windowTool(r,"history",showHistory ? "Hide History":"Show History",checked:showHistory,{toggleHistory()}) || showHistory {gpu.rect(r,ink,6,showHistory ? 0.14:0.07)}
        symbol("recent",r.cx,r.cy,16,ink);right-=36
    }
    let width=min(segmentsWidth(modes),right-main.x-(compactFrames ? 12:81))
    segmentedControl(Box(right-width,y,width,26),modes,mode,key:"mode",setMode)
    if mode==2 {graphWindow(b);return}
    if side>0 && fits {historyPanel(Box(main.right,b.y,side,b.h))} else {historyRows=[]}
    keypad(compactFrames ? main.child(0,-36,main.w,main.h+36):main)
}
private var historyTop=0,historyRows=[(Box,Calculator.Line)]()
private func historyPanel(_ b:Box) {
    gpu.rect(b.child(0,0,1,b.h),stroke)
    gpu.text("History",b.x+16,b.y+22,13,ink,true)
    historyRows=[]
    let count=calc.history.count
    guard count>0 else {
        gpu.text("No calculations yet",b.cx,b.cy,13,muted,center:true);return
    }
    smallButton(Box(b.right-64,b.y+10,52,24),"Clear",id:ControlID(windowScope(drawing),"clear"),clearHistory)
    let pitch=48,list=b.child(8,44,b.w-16,b.h-52),room=max(1,list.h/pitch)
    historyTop=min(historyTop,max(0,count-room))
    for (n,line) in calc.history.reversed().dropFirst(historyTop).prefix(room).enumerated() {
        let r=list.child(0,n*pitch,list.w,pitch-4)
        historyRows.append((r,line))
        if windowTool(r,"history.\(count-historyTop-n)",line.sum+" = "+line.result,enabled:line.number != nil,{if let n=line.number {calc.recall(n);dirty()}}) {gpu.rect(r,ink,6,0.07)}
        let sum=gpu.fitted(line.sum,r.w-16,12),result=gpu.fitted(line.result,r.w-16,16)
        gpu.text(sum,r.right-8-gpu.measure(sum,12),r.y+12,12,muted)
        gpu.text(result,r.right-8-gpu.measure(result,16),r.y+30,16,ink)
    }
    scrollMark(list,historyTop,room,count)
}
private func scrollMark(_ list:Box,_ top:Int,_ room:Int,_ count:Int) {
    guard count>room else {return}
    let h=max(16,list.h*room/count)
    gpu.rect(Box(list.right+2,list.y+(list.h-h)*top/(count-room),4,h),muted,2,0.6)
}
private func keypad(_ b:Box) {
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
private let examples=["y = sin(x)","x^2 + y^2 = 25","r = 4cos(3θ)","z = sin(x) cos(y)"]
private func graphWindow(_ b:Box) {
    let side=292,top=43,x=b.x+14,w=side-28
    gpu.rect(b.child(0,top,b.w,1),stroke);gpu.rect(b.child(side,top,1,b.h-top),stroke)
    graph(b.child(side+1,top+1,b.w-side-1,b.h-top-1))
    let tools=Box(canvas.right-200,canvas.y+10,190,26)
    segmentedControl(Box(tools.x,tools.y,88,26),["2D","3D"],spatial ? 1:0){spatial=$0==1;keep();dirty()}
    for (i,(s,run)) in [("+",{zoomGraph(0.8)}),("−",{zoomGraph(1.25)}),("⌂",resetGraph)].enumerated() {smallButton(Box(tools.x+98+i*31,tools.y,28,26),s,id:ControlID(windowScope(drawing),"zoom"+s),run)}
    var y=b.y+top+14
    gpu.text("Formulas",x+2,y+11,13,ink,true)
    smallButton(Box(x+w-60,y,60,24),"+ Add",enabled:rows.count<rowLimit,id:ControlID(windowScope(drawing),"add")){if let i=rows.firstIndex(where:{$0.text.chars.isEmpty}) {focus="f\(i)"} else {addRow()};keep()}
    y+=34
    let results=plots(),foot=b.bottom-30,blank=rows.allSatisfy{$0.text.chars.isEmpty}
    // Room for two lines about the formula that is being typed.
    let room=max(1,(foot-36-y)/38)
    if rowSeen != focus {rowSeen=focus;if let i=row {rowsTop=max(min(rowsTop,i),i-room+1)}}
    rowsTop=max(0,min(rowsTop,rows.count-room))
    scrollMark(Box(x,y,w,room*38-6),rowsTop,room,rows.count)
    for i in rows.indices.dropFirst(rowsTop).prefix(room) {
        let row=rows[i],r=Box(x,y,w,32),id="f\(i)"
        card(r,7,colors.pane.rgb,focus==id && page=="math" ? tint:stroke)
        let dot=Box(r.x+9,r.y+9,14,14)
        gpu.rect(dot,row.color,7,row.hidden ? 0.25:1)
        windowTool(dot.inset(-6),"show.\(i)",row.hidden ? "Show Formula":"Hide Formula",checked:!row.hidden){row.hidden.toggle();settle()}
        var room=w-32-26
        if case .success(let p)=results[i],let v=p.constant,p.dimension != 0 {
            let s="= "+Formula.text(v,digits:8);room-=gpu.measure(s,12)+8;gpu.text(s,r.right-30-gpu.measure(s,12),r.cy,12,muted)
        } else if case .failure(let e)=results[i],!row.text.chars.isEmpty,focus != id {
            let s=gpu.fitted(e.text,120,11);room-=gpu.measure(s,11)+8;gpu.text(s,r.right-30-gpu.measure(s,11),r.cy,11,0xff453a)
        }
        editable(i,Box(r.x+32,r.y+4,max(40,room),24),"y = …")
        if rows.count>1 || !row.text.chars.isEmpty {
            symbol("close",r.right-14,r.cy,11);windowTool(Box(r.right-26,r.y,26,32),"remove.\(i)","Remove Formula"){remove(i)}
        }
        y+=38
    }
    if blank {
        y+=10;gpu.text("Examples",x+2,y+8,12,muted,true);y+=22
        for s in examples where y+28<foot {
            let r=Box(x,y,w,28)
            if windowTool(r,"example."+s,s,{rows=[Row(s,inks[0])];focus="f0";settle()}) {gpu.rect(r,ink,6,0.07)}
            gpu.text(s,r.x+10,r.cy,13,tint);y+=30
        }
    } else if let i=row,case .failure(let e)=results[i],!rows[i].text.chars.isEmpty {
        for l in wrapped(e.text,w-4,12).prefix(2) {gpu.text(l,x+2,y+6,12,muted);y+=16}
    }
    gpu.text("Angles are in radians.",x+2,foot+14,11,muted)
}
