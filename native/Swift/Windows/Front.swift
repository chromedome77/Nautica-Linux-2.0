import PacificNativeKit

/// Other apps have windows of their own around this program. See front_service.py. Without a login session of Native,
/// the desktop around it arranges them, and the service ignores what is said here.
private var room=""
private var sentFrame = ("",""),sentPointer=""
private var summoned=false
private var waitingForRelease=false

func frontReleased() {
    if waitingForRelease {dirty()}
}

/// Send only changes. The window server reloads its config on a frame change.
func frontTick() {
    let work=desktopWork
    let needed=(dockEdge == .bottom ? "":dockEdge == .left ? "L":"R")+String(max(0,full.w-work.w+full.bottom-work.bottom))
    let frame=(frameAppearance.decoration(contrast:on("contrast"),controls:windowControls),prefs["clickDelay"] ?? "460")
    // Native previews changes locally. Publish the final choices after the click or drag.
    let style=prefs["pointerStyle"] ?? "Classic"
    waitingForRelease=pointerDown && (frame != sentFrame || style != sentPointer || needed != room)
    if !pointerDown {
        if style != sentPointer && sendSetting("front","pointer \(style);") {sentPointer=style}
        if frame != sentFrame && sendSetting("front","frame \(frame.0) \(frame.1);") {sentFrame=frame}
        if needed != room && sendSetting("front","room \(needed);") {room=needed}
    }
    guard summoned && overlay != "spotlight" && overlay != "apps" && !asking && !capturing else {return}
    summoned=false
    // Left without a choice: the app that had the keyboard before comes back.
    if overlay.isEmpty && pending==nil {_=sendSetting("front","back;")}
}
/// ⌘Space while another app was in front. Native has the keyboard now.
func receiveFront() {
    guard let row=readRows("/run/front/status").first,row.count==3 else {return}
    if row[0]=="record" {recordingChanged(row[1]);return}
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
    // Only while another app is in front. Native's own keys for these never leave it.
    switch row[0] {
    case "deskleft","deskright","carryleft","carryright":
        stepDesktop(row[0].hasSuffix("left") ? -1:1,moving:row[0].hasPrefix("carry"));return
    case "hide":if let app=outsideFront?.owner {hideApp(app)};return
    case "hideothers":if let front=outsideFront {hideOthers();showOutside(front.owner)};return
    case "quit":if let app=outsideFront?.owner {quitApp(app)};return
    case "desktop":if pending==nil && !alerting {showDesktop()};return
    case "overview":
        guard !alerting && pending==nil && !leavingNow else {return}
        if overlay != "overview" {showOverview("overview",fromClient:true)};return
    default:break
    }
    guard row[0]=="spotlight" else {return}
    // One that was left open behind an app is shown again. In front of everything, the key closes it.
    if row[1]=="app" && overlay=="spotlight" {clearInput();spotlightScope(0)} else {onInput(5,32,0)}
    summoned=overlay=="spotlight"
}
/// Something was chosen, so Native or the chosen app stays in front.
func frontChosen() {summoned=false}
