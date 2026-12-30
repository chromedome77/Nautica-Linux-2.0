import Glibc
import PacificNativeKit

/// Logging out, asked and done as on a Mac: a question that counts down, then every app closes, so that one with unsaved work
/// can hold it up, and then the screen fades to black. The login screen begins there.
private enum Stage {case none,asking(until:Double),closing(since:Double),fading(since:Double),ending(since:Double)}
private var stage=Stage.none
private let countdown=60.0,patience=1.6,fadeTime=0.7
private var again=[String]()
private var ending=Ending.logout

func askToLeave(_ wish:Ending = .logout) {
    guard case .none=stage,!alerting else {return}
    ending=wish
    stage = .asking(until:frame_time()+countdown)
    ask(wish.question,remaining(countdown),over:"",icon:"logo",[wish.button,"Cancel"],
        tick:safeMode==nil ? "Reopen windows when logging back in":nil) {index,ticked in
        stage = .none
        if index==0 {frontChosen();beginLeaving(ticked)}
    }
    questions[""]?.ticked = !on("noReopen")
}
/// The greeter still authenticates the next account. Choosing a name never starts a logout countdown.
func askToSwitchUser(_ login:String) {
    guard ownsSeat,case .none=stage,!alerting else {return}
    ask("Log out to switch users?","Your apps will close. Choose “"+login+"” on the login screen to sign in.",
        over:"",icon:"logo",["Log Out","Cancel"],destroys:true,tick:safeMode==nil ? "Reopen windows when logging back in":nil) {index,reopen in
        guard index==0 else {return}
        ending = .logout
        frontChosen();beginLeaving(reopen)
    }
    questions[""]?.ticked = !on("noReopen")
}
private func remaining(_ seconds:Double)->String {
    let n=max(0,Int(seconds.rounded(.up)))
    return "If you do nothing, \(ending.outcome) automatically in \(n) second\(n==1 ? "":"s")."
}
private func beginLeaving(_ reopen:Bool) {
    if safeMode != nil {exitAfterSaving(closeOthers);return}
    prefs["noReopen"]=reopen ? nil:"1"
    // Each app once, and the one in front last. Documents and notes keep themselves.
    var apps=[String]()
    for id in stack.map(appID)+outsideWindows.map(\.owner) where !["textedit","stickies","about"].contains(id) && !isOutsideWindow(id) {
        apps.removeAll{$0==id};apps.append(id)
    }
    again=reopen ? apps:[]
    exitAfterSaving(closeOthers)
}
/// ⌥⇧⌘Q asks nothing. A failed draft write can still prevent logout.
func leaveAtOnce() {
    guard case .none=stage,!alerting else {return}
    ending = .logout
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
    if safeMode==nil {prefs["reopen"]=again.isEmpty ? nil:again.joined(separator:",")}
    // Written within the time the fade takes.
    nativePrefs.changed()
    overlay="";message="";stage = .fading(since:frame_time());dirty()
}
/// Nothing else is answered once the screen goes dark.
var leavingNow:Bool {
    switch stage {
    case .fading,.ending:return true
    default:return false
    }
}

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
        if ending == .logout {leave();return}
        // The screen stays black until the system ends this session. If it refuses, the desktop comes back and says so.
        if ending.send() {stage = .ending(since:now);pulse_at(now+0.1)} else {stayHere()}
    case .ending(let since):
        hits.removeAll(keepingCapacity:true)
        gpu.rect(Box(0,0,width,height),0,0,1)
        if ending.failed || now-since>30 {stayHere()} else {pulse_at(now+0.1)}
    }
}
private func stayHere() {
    stage = .none;prefs["reopen"]=nil
    complain(ending.refusal)
    dirty()
}
private func stillOpen(_ w:OutsideWindow) {
    let b=Box(width-270,Metric.barHeight+10,260,152)
    alertPanel(b)
    gpu.text(gpu.fitted("“"+w.name+"” is still open",228,13,face:.bold),b.cx,b.y+26,13,ink,center:true,face:.bold)
    gpu.text("It may be asking about unsaved work.",b.cx,b.y+50,11,ink,center:true)
    gpu.text("When it has closed, \(ending.progress) continues.",b.cx,b.y+65,11,ink,center:true)
    for (i,name) in ["Cancel",ending.button+" Anyway"].enumerated() {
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
