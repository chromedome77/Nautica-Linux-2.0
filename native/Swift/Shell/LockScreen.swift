import PacificNativeKit

private let quickDelays=[5,10,15,30,60]
private var lockState="host"
var canLock:Bool {lockState=="ready"}
var ownsSeat:Bool {lockState != "host"}

func lockDelay(_ text:String)->Int? {
    guard let minutes=Int(text), (1...1440).contains(minutes), text==String(minutes) else {return nil}
    return minutes
}
private func durationLabel(_ minutes:Int)->String {
    let h=minutes/60,m=minutes%60
    if h==0 {return "\(m) minute"+(m==1 ? "":"s")}
    if m==0 {return "\(h) hour"+(h==1 ? "":"s")}
    return "\(h) hr \(m) min"
}
func setupLock() {
    if let row=readRows("/run/lock/status").first,row.count==3,row[0]=="lock" {lockState=row[1]}
    if canLock,let minutes=prefs["lockAfter"].flatMap(lockDelay),let error=setLockTime(minutes) {complain(error)}
}
private func setLockTime(_ minutes:Int)->String? {
    guard sendSetting("lock","after \(minutes);") else {return "The time for the lock screen couldn’t be set."}
    prefs["lockAfter"]=String(minutes)
    return nil
}
func lockScreen() {
    if !canLock || !sendSetting("lock","now;") {complain("The screen couldn’t be locked. Log out to keep others away.")}
}
func lockRows()->[PrefRow] {
    if !canLock {
        return [readout("Lock Screen",lockState=="host" ? "By the desktop around this window":"Not available. Log out when you leave.")]
    }
    let minutes=number("lockAfter",10)
    let custom=prefAction("Lock after inactivity",durationLabel(minutes)+"…"){
        showPrompt("Lock after inactivity","Enter 1 to 1,440 minutes. For example, 180 minutes is 3 hours.","Save",String(minutes),over:"settings",label:"Minutes"){text in
            guard let value=lockDelay(text) else {return "Enter a whole number from 1 to 1,440."}
            return setLockTime(value)
        }
    }
    let quick=segmented("Quick choices",["5m","10m","15m","30m","1h"],quickDelays.firstIndex(of:minutes) ?? -1,default:1){index in
        if let error=setLockTime(quickDelays[index]) {complain(error)}
    }
    return [custom,quick,readout("Before sleep","Always"),
            prefAction("Lock Screen  ·  Control-Super-Q","Lock Now"){lockScreen()}]
}
