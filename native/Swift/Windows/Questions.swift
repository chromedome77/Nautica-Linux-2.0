// Questions and alerts, for a window or for the whole desktop.
import PacificNativeKit
import FoundationEssentials
import Glibc

private var questionGeneration:UInt64=0

/// A question stays with the window it is about, as a sheet on a Mac: only that window waits, everything else goes on.
/// One about the whole computer has no window. It stands in the middle of the screen and comes first.
struct Question {
    private let generation:UInt64 = {questionGeneration+=1;return questionGeneration}()
    func scope(_ window:String)->ControlScope {ControlScope(window,"question",generation:generation)}
    let position=SheetPosition()
    let title:String,icon:String,buttons:[String]
    var detail:String
    /// The first button is the one that Return presses, and the last one is for Escape.
    let tick:String?
    var ticked=false
    let destroys:Bool
    var cautious=false,originalIcon=false
    var form:NameSheet?=nil
    var drawBadge:((Box)->Void)?=nil
    let answer:(Int,Bool)->Void
}
struct NameSheet {
    let title:String,detail:String,action:String
    var entry:NameEntry,label="",secure=false,extra:(name:String,run:()->Void)?=nil
    let commit:(String)->String?
}
/// By window, and "" for the computer. The desktop has no window either.
var questions=[String:Question]()
private var facingKey:String? {questions[""] != nil ? "":questions[page] != nil ? page:nil}
/// The question that the keyboard answers.
var facing:Question? {facingKey.flatMap{questions[$0]}}
var asking:Bool {facingKey != nil}
/// Nothing else can be used until this is answered.
var alerting:Bool {questions[""] != nil}
var inputSheet:NameSheet? {
    get {facing?.form}
    set {if let key=facingKey,let form=newValue {questions[key]!.form=form}}
}
/// `over` is the window that asks, by default the one in front. The icon is that of its app.
func ask(_ title:String,_ detail:String,over:String?=nil,icon:String?=nil,_ buttons:[String],destroys:Bool=false,cautious:Bool=false,originalIcon:Bool=false,tick:String?=nil,drawBadge:((Box)->Void)?=nil,_ answer:@escaping (Int,Bool)->Void) {
    let window=over ?? page
    overlay="";leaveControls()
    questions[window]=Question(title:title,icon:icon ?? (window.isEmpty ? "files":appID(window)),buttons:buttons,detail:detail,tick:tick,destroys:destroys,cautious:cautious,originalIcon:originalIcon,drawBadge:drawBadge,answer:answer)
    dirty()
}
func showPrompt(_ title:String,_ detail:String,_ action:String,_ initial:String,over:String?=nil,label:String="",secure:Bool=false,room:Int=NameEntry.limit,
                extra:(name:String,run:()->Void)?=nil,_ commit:@escaping (String)->String?) {
    overlay="";leaveControls()
    var entry=NameEntry(initial);entry.room=room
    questions[over ?? page]=Question(title:title,icon:"",buttons:[],detail:detail,tick:nil,destroys:false,
        form:NameSheet(title:title,detail:detail,action:action,entry:entry,label:label,secure:secure,extra:extra,commit:commit),answer:{_,_ in})
    dirty()
}
private func take()->Question? {
    guard let key=facingKey else {return nil}
    dirty()
    leaveControls()
    return questions.removeValue(forKey:key)
}
private func reply(_ index:Int) {
    guard let window=facingKey,let asked=take() else {return}
    if index==asked.buttons.count-1 {cancelQuit(appID(window))}
    asked.answer(index,asked.ticked)
}
private func cancelForm() {if let window=facingKey {cancelQuit(appID(window));_=take()}}
private func acceptForm() {
    guard let key=facingKey,var asked=take(),let form=asked.form else {return}
    if let problem=form.commit(form.entry.value) {
        asked.form!.entry.fail(problem)
        questions[key]=asked;beep()
    }
}
func questionKey(_ key:Int32,_ code:Int32=0,command:Bool=false) {
    guard let window=facingKey,let asked=questions[window] else {return}
    if var form=asked.form {
        if !editingField(asked.scope(window)),key != 0xff1b && key != 0xff0d && !(command && key==46) {return}
        if form.secure && command && (key==99 || key==120) {return}
        var held=command && key==118 ? pasteboard:""
        let step=form.entry.press(key,code,command:command,shift:shift_pressed() != 0,clipboard:&held)
        if command && (key==99 || key==120) && !held.isEmpty {pasteboard=held}
        inputSheet=form;dirty()
        if step == .accept {acceptForm()} else if step == .cancel {cancelForm()}
    } else if key==0xff0d {reply(asked.destroys || asked.cautious ? asked.buttons.count-1:0)}
    else if key==0xff1b || (command && key==46) {reply(asked.buttons.count-1)}
    else if key==32 && !command && asked.tick != nil {stop_key_repeat();questions[window]!.ticked.toggle();dirty()}
}
/// ⌘ and a key while a sheet waits: its own window does nothing, but other apps and windows stay in reach.
func questionPasses(_ key:Int32)->Bool {
    !alerting && [0xff09,0xfe20,96,126,104,109,32].contains(key)
}
private func measured(_ text:String,_ size:Int,_ face:QuestionFace)->Int {gpu.measure(text,size,face:face == .bold ? .bold:face == .medium ? .medium:.regular)}
func alertPanel(_ b:Box) {
    sheet(b,11)
}
/// Drawn right after its window, so that windows in front of it cover the sheet too. The window can still be moved,
/// resized and minimized, as on a Mac, and does nothing else.
func windowQuestion(_ id:String,from firstHit:Int) {
    guard let asked=questions[id],let b=windowBox(id) else {return}
    let edges=hits[firstHit...].filter{!$0.edges.isEmpty},whole=isTiled(id)
    hits.removeSubrange(firstHit...)
    textAreas.removeAll{$0.window==id}
    gpu.rect(b,0,whole ? 0:Metric.windowRadius,dark ? 0.3:0.16)
    button(b){beep()}
    if compactFrames {
        let bar=frameAppearance.titleBar(b)
        if !whole {button(bar.title){drag=(id,pointerX-b.x,pointerY-b.y)}}
        if id != "about" {button(bar.minimize!){closePage(id,true)}}
    } else {
        if !whole {button(Box(b.x,b.y,b.w,isSticky(id) ? StickyNote.strip:Metric.titleHeight)){drag=(id,pointerX-b.x,pointerY-b.y)}}
        if !isSticky(id) {button(DesktopLayout.lightTarget(DesktopLayout.light(b,appID(id),1))){closePage(id,true)}}
    }
    hits+=edges
    questionBox(asked,id)
}
func alertView() {
    guard let asked=questions[""] else {return}
    hits.removeAll(keepingCapacity:true)
    questionBox(asked,"")
}
private func questionBox(_ asked:Question,_ window:String) {
    let home=window.isEmpty ? nil:windowBox(window)
    let scope=asked.scope(window)
    if let form=asked.form {formBox(form,scope,home,asked.position);return}
    let l=QuestionLayout(title:asked.title,detail:asked.detail,tick:asked.tick,buttons:asked.buttons,over:home,in:full,top:Metric.barHeight,position:{asked.position.frame($0,over:home)},measure:measured)
    alertPanel(l.panel);button(l.panel){}
    asked.position.handle(l.panel,l.badge.bottom+9-l.panel.y,over:home)
    let badge=l.badge
    if let draw=asked.drawBadge {draw(badge)}
    else if asked.icon=="logo" {gpu.icon("logo-frame-large",badge.cx,badge.cy,64,ink);gpu.icon("logo-letter-large",badge.cx,badge.cy,64,ink)}
    else if asked.originalIcon {gpu.picture(app(asked.icon).icon,badge.cx,badge.cy,64)}
    else {gpu.icon(app(asked.icon).icon,badge.cx,badge.cy,64)}
    for t in l.title {gpu.text(t.text,t.x,t.y,13,ink,center:true,face:.bold)}
    for t in l.detail {gpu.text(t.text,t.x,t.y,11,ink,center:true)}
    if let tick=l.tick {
        controlButton(tick.row,ControlID(scope,"tick"),.checkBox,asked.tick!,checked:asked.ticked){
            questions[window]?.ticked.toggle()
        }
        card(tick.box,4,asked.ticked ? tint:colors.field.rgb,asked.ticked ? tint:colors.keyline.rgb)
        if asked.ticked {symbol("check",tick.box.cx,tick.box.cy,12,0xffffff)}
        gpu.text(asked.tick!,tick.box.right+6,tick.row.cy,tick.size,ink)
    }
    for (i,r) in l.buttons.enumerated() {
        alertButton(r,ControlID(scope,"choice."+String(i)),asked.buttons[i],main:i==0 && !asked.destroys,
                    red:(i==0 && asked.destroys) || asked.buttons[i]=="Don’t Save"){reply(i)}
    }
}
private func alertButton(_ r:Box,_ id:ControlID,_ name:String,main:Bool=false,red:Bool=false,_ action:@escaping ()->Void) {
    let over=r.intersection(gpu.clip).has(pointerX,pointerY)
    if main {gpu.rect(r,titleTheme?.primary ?? tint,6);if over {gpu.rect(r,0xffffff,6,0.08)}}
    else {gpu.rect(r,ink,6,over ? 0.17:0.13)}
    controlButton(r,id,.button,name,action)
    gpu.controlLabel(name,r,13,main ? 0xffffff:red ? (dark ? 0xfc6e67:0xc72b26):ink)
}
private func formBox(_ form:NameSheet,_ scope:ControlScope,_ home:Box?,_ position:SheetPosition) {
    let l=QuestionLayout(form:form.title,detail:form.detail,label:form.label,action:form.action,extra:form.extra?.name,over:home,in:full,top:Metric.barHeight,position:{position.frame($0,over:home)},measure:measured)
    alertPanel(l.panel);button(l.panel){}
    position.handle(l.panel,l.field.y-l.panel.y-3,over:home)
    for t in l.title {gpu.text(t.text,t.x,t.y,13,ink,face:.bold)}
    for t in l.detail {gpu.text(t.text,t.x,t.y,11,muted)}
    gpu.text(form.label,l.label.x,l.label.y,13,ink)
    let field=l.field,mine=facingKey==scope.window && editingField(scope),entry=form.entry
    card(field,6,colors.field.rgb,mine ? tint:colors.keyline.rgb)
    var display=entry
    if form.secure {
        display=NameEntry(String(repeating:"•",count:entry.value.count))
        display.move(entry.anchor);display.move(entry.caret,extend:true)
    }
    let from=drawEntry(display,field.inset(5),13,active:mine)
    if mine {promptArea=field}
    let label=form.secure ? "Password":form.label.isEmpty ? "Name":form.label
    controlButton(field,ControlID(scope,"entry"),form.secure ? .passwordField:.textField,label){inputSheet?.entry.move(gpu.column(display.value,pointerX-field.x-8+from,13),extend:shift_pressed() != 0)}
    gpu.text(entry.error,l.error.x,l.error.y,11,0xff5548,limit:386)
    alertButton(l.buttons[0],ControlID(scope,"accept"),form.action,main:true,acceptForm)
    alertButton(l.buttons[1],ControlID(scope,"cancel"),"Cancel",cancelForm)
    if let extra=form.extra {alertButton(l.buttons[2],ControlID(scope,"extra"),extra.name,red:extra.name=="Delete"){if take() != nil {extra.run()}}}
}
