import PacificNativeKit

/// The ways to end: only this session, or the whole computer. The words for each, and the wish to the host, see power_service.nsys.
enum Ending:String {
    case logout,restart,shutdown,sleep
    private static var number=0
    init?(row:String) {
        switch row {
        case "Sleep":self = .sleep
        case "Restart…":self = .restart
        case "Shut Down…":self = .shutdown
        default:return nil
        }
    }
    var button:String {self == .restart ? "Restart":self == .shutdown ? "Shut Down":"Log Out"}
    var question:String {
        self == .logout ? "Are you sure you want to quit all applications and log out now?":
            "Are you sure you want to \(self == .restart ? "restart":"shut down") your computer now?"
    }
    var outcome:String {self == .logout ? "you will be logged out":"the computer will \(self == .restart ? "restart":"shut down")"}
    var progress:String {self == .restart ? "restarting":self == .shutdown ? "shutting down":"logging out"}
    var refusal:String {
        "The computer couldn’t \(self == .sleep ? "sleep":self == .restart ? "restart":"shut down"). Another person may be signed in, or a program is holding it up."
    }
    private var row:[String] {readRows("/run/ending/status").first ?? []}
    /// What the system allows right now. The computer only sleeps when its screen can be locked first.
    var possible:Bool {
        guard let i=["sleep","restart","shutdown"].firstIndex(of:rawValue) else {return true}
        let row=row
        return row.count==5 && row[0]=="power" && row[i+1]=="yes" && (self != .sleep || canLock)
    }
    func send()->Bool {
        Self.number+=1
        return sendSetting("ending","\(rawValue) \(Self.number)")
    }
    var failed:Bool {row.last=="\(rawValue) \(Self.number) failed" || row.first=="error"}
}
private var sleepAsked:Double?
/// The screen locks by itself before the computer sleeps, see lock_service.ndesk.
func sleepNow() {
    if Ending.sleep.send() {sleepAsked=frame_time();pulse_at(frame_time()+0.5)} else {complain(Ending.sleep.refusal)}
}
func sleepTick() {
    guard let since=sleepAsked else {return}
    if Ending.sleep.failed {sleepAsked=nil;complain(Ending.sleep.refusal);return}
    if frame_time()-since<12 {pulse_at(frame_time()+0.5)} else {sleepAsked=nil}
}
