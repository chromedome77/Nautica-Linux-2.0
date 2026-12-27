import Glibc
import PacificNativeKit

/// Logging out, asked and done as on a Mac: a question that counts down, then every app closes, so that one with unsaved work
/// can hold it up, and then the screen fades to black. The login screen begins there.
private enum Stage {case none,asking(until:Double),closing(since:Double),fading(since:Double)}
private var stage=Stage.none
private let countdown=60.0,patience=1.6,fadeTime=0.7
private var again=[String]()

func askToLeave() {
    guard case .none=stage,!alerting else {return}
    stage = .asking(until:frame_time()+countdown)
    ask("Are you sure you want to quit all applications and log out now?",remaining(countdown),over:"",icon:"logo",["Log Out","Cancel"],
        tick:"Reopen windows when logging back in") {index,ticked in
        stage = .none
        if index==0 {frontChosen();beginLeaving(ticked)}
    }
    questions[""]?.ticked = !on("noReopen")
}
private func remaining(_ seconds:Double)->String {
    let n=max(0,Int(seconds.rounded(.up)))
    return "If you do nothing, you will be logged out automatically in \(n) second\(n==1 ? "":"s")."
}
private func beginLeaving(_ reopen:Bool) {
    prefs["noReopen"]=reopen ? nil:"1"
    // Each app once, and the one in front last. Documents and notes keep themselves.
    var apps=[String]()
    for id in stack.map(appID)+outsideWindows.map(\.owner) where !["textedit","stickies","about"].contains(id) && !isOutsideWindow(id) {
        apps.removeAll{$0==id};apps.append(id)
    }
    again=reopen ? apps:[]
    exitAfterSaving(closeOthers)
}
/// ⌥⇧⌘Q asks nothing. Unsaved documents still do.
func leaveAtOnce() {
    guard case .none=stage,!alerting else {return}
    beginLeaving(!on("noReopen"))
}
/// In a window on another desktop, the other windows belong to that desktop and stay.
private func closeOthers() {
    guard ownsSeat && !outsideWindows.isEmpty else {fade();return}
    stage = .closing(since:frame_time())
    for w in outsideWindows {_=sendSetting("front","close \(w.number);")}
    dirty()
}
private func fade() {
    prefs["reopen"]=again.isEmpty ? nil:again.joined(separator:",")
    // Written within the time the fade takes.
    nativePrefs.changed()
    overlay="";message="";stage = .fading(since:frame_time());dirty()
}
/// Nothing else is answered once the screen goes dark.
var leavingNow:Bool {if case .fading=stage {return true};return false}

/// Drawn above everything else.
func leaveView() {
    let now=frame_time()
    switch stage {
    case .none:return
    case .asking(let until):
        guard questions[""]?.icon=="logo" else {stage = .none;return}
        questions[""]?.detail=remaining(until-now)
        if until<=now {questionKey(0xff0d)} else {pulse_at(now+0.2)}
    case .closing(let since):
        if outsideWindows.isEmpty {fade();return}
        if now-since<patience {pulse_at(since+patience);return}
        // Most likely it asks whether to save. That question has to stay in reach, so this one goes to the corner.
        stillOpen(outsideWindows.last!)
    case .fading(let since):
        let part=on("reduceMotion") ? 1:min(1,(now-since)/fadeTime)
        hits.removeAll(keepingCapacity:true)
        gpu.rect(Box(0,0,width,height),0,0,Float(part*part*(3-2*part)))
        if part<1 || now-since<0.5 {dirty();return}
        leave()
    }
}
private func stillOpen(_ w:OutsideWindow) {
    let b=Box(width-270,Metric.barHeight+10,260,152)
    alertPanel(b)
    gpu.text(gpu.fitted("“"+w.name+"” is still open",228,13,face:.bold),b.cx,b.y+26,13,ink,center:true,face:.bold)
    gpu.text("It may be asking about unsaved work.",b.cx,b.y+50,11,ink,center:true)
    gpu.text("When it has closed, logging out continues.",b.cx,b.y+65,11,ink,center:true)
    for (i,name) in ["Cancel","Log Out Anyway"].enumerated() {
        let r=b.child(16,82+i*32,228,28)
        let over=button(r){if i==0 {stage = .none;dirty()} else {fade()}}
        gpu.rect(r,ink,6,over ? 0.17:0.13)
        gpu.text(name,r.cx,r.cy,13,i==0 ? ink:(dark ? 0xfc6e67:0xc72b26),center:true,face:.medium)
    }
}

// MARK: The next sign-in

private var toOpen=[String](),openUntil=0.0
/// The list is forgotten here, so a desktop that starts again after a fault opens nothing twice.
func reopenApps() {
    guard let list=prefs["reopen"] else {return}
    prefs["reopen"]=nil
    let known=Set(pins+apps.map(\.id)+exceptionIDs)
    let wanted=list.split(separator:",").map(String.init).filter{known.contains($0) && $0 != "launcher"}
    for id in wanted where !isException(id) {openPage(id)}
    toOpen=wanted.filter(isException);openUntil=frame_time()+30
}
/// Other programs wait until the host has said which ones may start.
func reopenTick() {
    guard !toOpen.isEmpty else {return}
    if frame_time()>openUntil {toOpen=[];return}
    toOpen.removeAll{id in
        guard exceptionAllowed(id) else {return false}
        openException(app(id));return true
    }
    if !toOpen.isEmpty {pulse_at(frame_time()+1)}
}
