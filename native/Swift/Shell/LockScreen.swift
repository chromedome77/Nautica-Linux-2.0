import PacificNativeKit

/// The host locks the screen, so it also works when this program doesn't. See lock_service.py.
let lockMinutes=[5,10,15,30,60]
private var lockState="host"
var canLock:Bool {lockState=="ready"}
/// A login session, and not a window on another desktop.
var ownsSeat:Bool {lockState != "host"}

func setupLock() {
    if let row=readRows("/run/lock/status").first,row.count==3,row[0]=="lock" {lockState=row[1]}
    if canLock && prefs["lockAfter"] != nil {sendLockTime()}
}
private func sendLockTime() {
    if !sendSetting("lock","after "+String(number("lockAfter",10))+";") {complain("The time for the lock screen couldn’t be set.")}
}
func lockScreen() {
    if !canLock || !sendSetting("lock","now;") {complain("The screen couldn’t be locked. Log out to keep others away.")}
}
func lockRows()->[PrefRow] {
    if !canLock {
        return [readout("Lock Screen",lockState=="host" ? "By the desktop around this window":"Not available. Log out when you leave.")]
    }
    let index=lockMinutes.firstIndex(of:number("lockAfter",10)) ?? 1
    return [segmented("Lock after minutes without use",lockMinutes.map(String.init),index,default:lockMinutes.firstIndex(of:10)){prefs["lockAfter"]=String(lockMinutes[$0]);sendLockTime()},
            readout("Before sleep","Always"),
            prefAction("Lock Screen  ·  Control-Super-Q","Lock Now"){lockScreen()}]
}
