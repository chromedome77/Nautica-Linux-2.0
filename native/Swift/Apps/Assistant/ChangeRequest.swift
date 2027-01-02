import PacificNativeKit
import Glibc

/// What Nautica AI proposes. host/ai/change_requests.nai checked it against the lists. Values from here on are the desktop's own.
struct ChangeRequest:Decodable {
    let kind,id:String,field,value,life:String?
}
/// The owner of a setting or permission describes the change in its own words and applies it. The card never uses the model's.
struct ChangePlan {
    let title,icon:String
    var from="",to="",note=""
    var button="Approve"
    /// Why it can't be applied now.
    var problem=""
    /// Broad app access: the administrator's dialog follows the click.
    var secure=false
    var apply:()->Bool={false}
    /// Reads the value back from its owner.
    var holds:()->Bool={true}
    /// Settings are read back at once. App access answers through receiveApplications.
    var waits=false
    var undo:ChangeRequest?
}

/// A setting that lives outside PreferenceDefaults.plist. The question to Nautica AI carries them all, with what they are now.
struct LiveValue:Encodable {let id,title,now:String;var values:[String]?,low,high:Int?}
func liveValues()->[LiveValue] {
    liveSettings.sorted{$0.key<$1.key}.map{key,s in
        LiveValue(id:key,title:s.title,now:s.read(),values:s.range==nil ? s.names ?? ["0","1"]:nil,low:s.range?.lowerBound,high:s.range?.upperBound)
    }
}
private struct LiveSetting {
    let title:String,read:()->String,write:(String)->Void
    var range:ClosedRange<Int>?=nil,names:[String]?=nil
    func label(_ v:String)->String {range != nil ? v:names != nil ? v.prefix(1).uppercased()+v.dropFirst():v=="1" ? "On":"Off"}
    func accepts(_ v:String)->Bool {range.map{r in Int(v).map(r.contains) ?? false} ?? names?.contains(v) ?? ["0","1"].contains(v)}
}
private let liveSettings:[String:LiveSetting]=[
    "dark":LiveSetting(title:"Dark appearance",read:{dark ? "1":"0"},write:{dark=$0=="1"}),
    "accent":LiveSetting(title:"Accent color",read:{prefs["accent"].flatMap{accentNames.contains($0) ? $0:nil} ?? accentNames[0]},write:{prefs["accent"]=$0},names:accentNames),
    "brightness":LiveSetting(title:"Display brightness",read:{String(min(brightnessRange.upperBound,max(brightnessRange.lowerBound,number("brightness",100))))},write:{prefs["brightness"]=$0},range:brightnessRange),
    "dock_size":LiveSetting(title:"Dock size",read:{String(dockSize)},write:{dockSize=Int($0) ?? dockSize},range:dockSizes),
    "dock_hide":LiveSetting(title:"Hide the Dock automatically",read:{autoHide ? "1":"0"},write:{autoHide=$0=="1"}),
    "dock_magnify":LiveSetting(title:"Dock magnification",read:{magnify ? "1":"0"},write:{magnify=$0=="1"}),
    "stage":LiveSetting(title:"Stage Manager",read:{on("stage") ? "1":"0"},write:{if ($0=="1") != on("stage") {widgetAction(.stage)}}),
]
private func settingPlan(_ key:String,_ value:String)->ChangePlan? {
    var plan:ChangePlan
    let now:String
    if let live=liveSettings[key] {
        guard live.accepts(value) else {return nil}
        now=live.read()
        plan=ChangePlan(title:live.title,icon:"settings",from:live.label(now),to:live.label(value))
        plan.apply={live.write(value);nativePrefs.changed();return true}
        plan.holds={live.read()==value}
    } else {
        guard let field=nativePrefs.book.fields[key],let domain=nativePrefs.book.owners[key],let next=field.parse(value) else {return nil}
        let old=nativePrefs.current(field)
        now=PreferenceField.text(old)
        plan=ChangePlan(title:field.title,icon:"settings",from:field.label(old),to:field.label(next),note:field.note ?? "")
        plan.apply={
            do {
                if key=="do_not_disturb" {prefs["focusUntil"]=nil}
                var draft=try nativePrefs.beginEditing(domain)
                draft.values[key]=next
                try nativePrefs.commit(draft)
                return true
            } catch {return false}
        }
        plan.holds={prefs[key]==value}
    }
    if now==value {plan.problem="It is already set this way."}
    plan.undo=ChangeRequest(kind:"setting",id:key,field:nil,value:now,life:nil)
    return plan
}
private func planned(_ r:ChangeRequest)->ChangePlan? {
    switch r.kind {
    case "setting":return r.value.flatMap{settingPlan(r.id,$0)}
    case "page":
        guard let row=panes.first(where:{$0.count>1 && $0[0]==r.id}) else {return nil}
        return ChangePlan(title:row[1]+" settings",icon:"settings",note:"You make this change there yourself.",button:"Open",apply:{settingsPage(r.id);return true})
    case "terminal":
        guard let folder=r.field,let job=r.value else {return nil}
        return ChangePlan(title:(r.id=="claude" ? "Claude":"Codex")+" in a terminal, reading "+folder,icon:"terminal",note:job,button:"Open",apply:{openHelper(r.id,job,folder)})
    case "app":
        guard let field=r.field,let value=r.value else {return nil}
        return field=="access" ? accessPlan(r.id,value):permissionPlan(r.id,field,value,r.life ?? "once")
    default:return nil
    }
}

final class ChangeCard {
    private enum State {case waiting,applying,password,done,declined,failed(String)}
    private static var latest=0
    let number:Int
    private let request:ChangeRequest,opened:Bool
    private var state=State.waiting,plan:ChangePlan?,since=0.0
    static let rows=8
    init(_ request:ChangeRequest) {
        Self.latest+=1
        number=Self.latest;self.request=request;opened=request.kind=="page" || request.kind=="terminal"
    }
    private var working:Bool {if case .applying=state {return true};if case .password=state {return true};return false}
    private func approve() {
        guard case .waiting=state,!workingChange,let next=planned(request),next.problem.isEmpty else {return}
        plan=next;since=frame_time()
        if next.waits {changing=self;state = .applying}
        if next.secure {
            guard sendSecure(request,number) else {finish("The app service is busy. Ask again in a moment.");return}
        } else if !next.apply() {finish(next.waits ? "The app service is busy. Ask again in a moment.":"The change wasn’t saved. Ask again to retry.");return}
        else if !next.waits {finish(next.holds() ? nil:"The desktop kept the earlier value.")}
        dirty()
    }
    private func finish(_ problem:String?) {
        state=problem.map{.failed($0)} ?? .done
        if changing===self {changing=nil}
        dirty()
    }
    /// The answer of the app service. True when it was about this change, so that no second message appears.
    func receive(_ status:String,_ data:[[String]])->Bool {
        guard let plan,working else {return false}
        let row=data.first ?? []
        if status=="approvalWaiting",row.count==2,row[1]==String(number) {state = .password;since=frame_time();dirty();return true}
        if status=="approval" {
            guard row.count==3,row[1]==String(number) else {return false}
            switch row[2] {
            case "allowed":finish(plan.holds() ? nil:"The app kept its earlier access.")
            case "declined":state = .declined;changing=nil;dirty()
            case "changed":finish("The app changed while you were deciding. Its access stays as it was.")
            case "busy":finish("Another approval is still open.")
            default:finish("Pacific Admin couldn’t ask for your password. Sign out and in again, or use App Permissions.")
            }
            return true
        }
        // Refreshes of the app list arrive at any time. Only the answer to this request ends it.
        guard case .applying=state,(plan.secure ? ["denied","error"]:["changed","revoked","denied","error"]).contains(status) else {return false}
        finish(status=="changed" || status=="revoked" ? (plan.holds() ? nil:"The app kept its earlier access."):"The app or its access changed. Ask again to retry.")
        return true
    }
    func tick() {
        // People may take their time with the dialog. A lost answer must not block later approvals for good.
        if case .applying=state,frame_time()-since>13 {finish("No answer from the app service. Check App Permissions.")}
        if case .password=state,frame_time()-since>900 {finish("No answer to the password window. Check App Permissions.")}
    }
    private func undo() {
        guard case .done=state,!workingChange,let back=plan?.undo else {return}
        let reverse=ChangeCard(back)
        reverse.approve()
        if case .failed(let why)=reverse.state {complain(why);return}
        if case .waiting=reverse.state {complain(reverse.plan?.problem ?? planned(back)?.problem ?? "This can’t be undone here. Use System Settings.");return}
        // One card carries on, so the answer of the service lands where the person looks.
        undone=reverse;dirty()
    }
    private var undone:ChangeCard?

    func draw(_ whole:Box,latest:Bool) {
        let b=whole.child(0,0,min(whole.w,560),whole.h)
        let live:ChangePlan?
        if case .waiting=state {live=planned(request)} else {live=plan}
        guard let shown=live else {
            card(b,10,panel,colors.s_line.rgb)
            gpu.text("This change isn’t available on this computer.",b.x+14,b.y+22,13,muted,limit:b.w-28)
            return
        }
        var heading="Waiting for your approval",color=tint,problem=shown.problem
        var active=false
        let good=dark ? 0x6fd694:0x1d7038,bad=dark ? 0xff8c82:0xb3211b
        switch state {
        case .waiting:
            active=latest
            if !latest {heading="Not answered";color=muted}
            else if !problem.isEmpty {heading="Nothing to approve";color=muted;active=false}
            else if opened {heading="Ready to open"}
        case .applying:heading="Applying…"
        case .password:heading="Waiting for your password";problem="Answer the Pacific Admin window to continue."
        case .done:heading=opened ? "Opened":"Changed";color=good
        case .declined:heading="Declined. Nothing was changed.";color=muted
        case .failed(let why):heading="Not changed";color=bad;problem=why
        }
        if let undone {
            switch undone.state {
            case .done:heading="Undone";color=muted
            case .failed(let why):heading="Couldn’t undo";color=bad;problem=why
            default:heading="Undoing…"
            }
        }
        card(b,10,panel,active ? tint:colors.s_line.rgb)
        gpu.rect(Box(b.x+14,b.y+13,8,8),color,4)
        gpu.text(heading,b.x+29,b.y+17,12,color,limit:b.w-44,face:.semibold)
        gpu.icon(shown.icon,b.x+28,b.y+48,28)
        gpu.text(gpu.fitted(shown.title,b.w-68,14,face:.semibold),b.x+52,b.y+(shown.to.isEmpty ? 48:40),14,ink,face:.semibold)
        if !shown.to.isEmpty {gpu.text(gpu.fitted(shown.from+"  →  "+shown.to,b.w-68,13),b.x+52,b.y+59,13,ink)}
        for (i,line) in assistantWrap(problem.isEmpty ? shown.note:problem,b.w-28).prefix(2).enumerated() {
            gpu.text(line,b.x+14,b.y+84+i*17,12,muted,limit:b.w-28)
        }
        let y=b.bottom-34
        // Input drops clicks whose scope is not the window's own, so the card's number goes into the key.
        func id(_ part:String)->ControlID {ControlID(ControlScope(drawing,"window"),"change.\(number)."+part)}
        if active {
            let label=shown.secure ? "Approve with Password…":shown.button
            let w=gpu.measure(label,13,face:.medium)+28
            smallButton(Box(b.right-w-12,y,w,26),label,enabled:!workingChange && !chatWorking,primary:true,id:id("approve")){self.approve()}
            smallButton(Box(b.right-w-96,y,76,26),"Decline",enabled:!chatWorking,id:id("decline")){self.state = .declined;dirty()}
        } else if case .done=state,undone==nil,shown.undo != nil {
            smallButton(Box(b.right-88,y,76,26),"Undo",enabled:!workingChange,id:id("undo")){self.undo()}
        }
    }
}
/// The one change that waits for the app service or for the password.
private var changing:ChangeCard?
private var workingChange:Bool {changing != nil}
func changeTick() {
    if let changing {changing.tick();pulse_at(frame_time()+1)}
}
func changeAnswered(_ status:String,_ data:[[String]])->Bool {changing?.receive(status,data) ?? false}
private func sendSecure(_ r:ChangeRequest,_ number:Int)->Bool {
    guard let mode=r.value,let stamp=accessStamp(r.id) else {return false}
    return requestAppChange("approve",[String(number),r.id,stamp,mode].joined(separator:"\t"))
}
