import PacificNativeKit

/// Other apps have windows of their own around this program. See front_service.py. Without a login session of Native,
/// the desktop around it arranges them, and the service ignores what is said here.
private var room = -1
private var summoned=false

/// Keeps the Dock's place free. Called with every picture; only a change is sent.
func frontTick() {
    let work=DesktopLayout.workArea(full,dock:dockSize,hidden:autoHide)
    let needed=max(0,full.bottom-work.bottom)
    // Not while the size is being dragged: the window server reads all its settings again each time.
    if needed != room && !pointerDown && sendSetting("front","room \(needed);") {room=needed}
    guard summoned && overlay != "spotlight" && overlay != "apps" && !asking && !capturing else {return}
    summoned=false
    // Left without a choice: the app that had the keyboard before comes back.
    if overlay.isEmpty && pending==nil {_=sendSetting("front","back;")}
}
/// ⌘Space while another app was in front. Native has the keyboard now.
func receiveFront() {
    guard let row=readRows("/run/front/status").first,row.count==3 else {return}
    if row[0]=="switcher" {
        guard !alerting && pending==nil else {return}
        switchApps(false);summoned=row[1]=="app"
        // ⌘ may have been let go before Native had the keyboard.
        if terminal_modifiers()&8==0 {commandReleased(false)}
        return
    }
    if row[0]=="logout" || row[0]=="leave" {
        if row[0]=="leave" {leaveAtOnce()} else {askToLeave()}
        summoned=row[1]=="app";return
    }
    // The desktop's own keys for screenshots, with any app in front.
    if row[0].hasPrefix("shot") || row[0].hasPrefix("clip"),let number=Int(row[0].suffix(1)) {
        guard !leavingNow else {return}
        summoned=row[1]=="app"
        captureKey(number,clipboard:row[0].hasPrefix("clip"));return
    }
    guard row[0]=="spotlight" else {return}
    // One that was left open behind an app is shown again. In front of everything, the key closes it.
    if row[1]=="app" && overlay=="spotlight" {clearInput();dirty()} else {onInput(5,32,0)}
    summoned=overlay=="spotlight"
}
/// Something was chosen, so Native or the chosen app stays in front.
func frontChosen() {summoned=false}
