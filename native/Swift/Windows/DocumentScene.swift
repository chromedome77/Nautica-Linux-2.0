import Glibc
import FoundationEssentials
import PacificNativeKit

let noteProcess=CommandLine.arguments.dropFirst().first=="--stickies-window"
let separateNotes=getenv("PACIFIC_SEPARATE_STICKIES") != nil

let noteMenuTitles=["Stickies","File","Edit","Font","Color","Window","Help"]
var noteMenuActive=false
private var lastActivation:Bool?
func updateSceneFocus(_ active:Bool) {
    if active != lastActivation && sendRecord("notes",active ? "active":"inactive") {lastActivation=active}
}
func receiveNoteScene() {
    let action=readRows("/run/notes/status").first?.first
    noteMenuActive=action=="active"
    if action=="settings" {settingsPage("keyboard")}
    if action=="search" && overlay.isEmpty {popup("spotlight")}
    dirty()
}

// Only display choices cross the launch boundary. The broker supplies storage independently.
func requestNotes(_ new:Bool)->Bool {
    guard separateNotes else {return false}
    dismissOverlay()
    clearInput()
    let fields=["systemFont","systemFontWeight","systemFontSize","dark","contrast","reduceMotion","reduceTransparency","accent","dock_hide","dockEdge","dock_size","keyRate","keyDelay","clickDelay","bar.menus","bar.pitch","bar.padding","naturalScroll","leftHanded"]
    var theme=prefs.filter{fields.contains($0.key)}
    theme["titleBarTheme"]=titleTheme?.id ?? "Standard"
    theme["dark"]=dark ? "1":"0"
    let data=(try? JSONEncoder().encode(theme))?.base64EncodedString() ?? ""
    if !sendRecord("notes",(new ? "new;":"open;")+data) {complain("Stickies couldn’t start. Your notes are unchanged.")}
    dirty()
    return true
}

// One ordered, bounded request at a time on the inherited, private store connection.
final class NoteGrant {
    private var values:PacificPreferences.Values?
    private var failed=false
    private func exchange(_ opcode:UInt8,_ body:Data=Data()) throws ->Data {
        guard !failed,body.count<=PacificPreferences.limit+256 else {throw PreferenceError.unavailable}
        var size=UInt32(body.count+1).littleEndian
        var request=withUnsafeBytes(of:&size){Data($0)}
        request.append(opcode);request.append(body)
        func transmit(_ data:inout Data,read:Bool)throws {
            try data.withUnsafeMutableBytes { (bytes:UnsafeMutableRawBufferPointer) in
                var n=0
                while n<bytes.count {
                    let p=bytes.baseAddress!+n
                    let count=read ? recv(1,p,bytes.count-n,0):send(1,p,bytes.count-n,Int32(MSG_NOSIGNAL))
                    if count<0 && errno==EINTR {continue}
                    guard count>0 else {failed=true;throw PreferenceError.unavailable}
                    n+=count
                }
            }
        }
        try transmit(&request,read:false)
        var head=Data(count:4)
        try transmit(&head,read:true)
        let count=Int(head.withUnsafeBytes{$0.loadUnaligned(as:UInt32.self)}.littleEndian)
        guard (1...PacificPreferences.limit+1).contains(count) else {failed=true;throw PreferenceError.invalidValue}
        var reply=Data(count:count)
        try transmit(&reply,read:true)
        guard reply.first==43 else {throw PreferenceError.unavailable}
        return Data(reply.dropFirst())
    }
    func load()throws->PacificPreferences.Values {
        let data=try exchange(82)
        let initial=data.isEmpty ? [:]:try PacificPreferences.decode(data)
        values=initial
        return initial
    }
    func save(_ changes:[String:PropertyValue?])throws {
        guard var next=values else {throw PreferenceError.unavailable}
        for (key,value) in changes {next[key]=value}
        if next != values {
            _=try exchange(87,PacificPreferences.encode(next))
            values=next
        }
    }
    func export(_ name:String,_ text:String)->Bool {
        (try? exchange(69,Data((name+"\0"+text).utf8))) != nil
    }
}

func runNoteScene() {
    apps=[App("stickies","Stickies","stickies")]
    if let string=getenv("PACIFIC_SCENE"),let data=Data(base64Encoded:String(cString:string)),
       let theme=try? JSONDecoder().decode([String:String].self,from:data) {prefs=theme}
    dark=prefs["dark"] != "0"
    chooseTitleTheme(prefs["titleBarTheme"])
    autoHide=on("dock_hide")
    dockSize=min(96,max(32,Int(prefs["dock_size"] ?? "") ?? 52))
    configureInput()
    if CommandLine.arguments.contains("--new-note") {newSticky()} else {openStickies()}
    while wait_for_events() != 0 {draw()}
    collectStickies()
    nativePrefs.finish()
}

func sceneInput(_ type:Int32,_ key:Int32)->Bool {
    if type==9 {quitStickies();return true}
    if type==6 {
        if key==110 {newSticky()} else {openStickies()}
        return true
    }
    if type != 5 {return false}
    if key==113 {if !asking {quitStickies()};return true}
    if key==104 {panel_state(1);return true}
    if key==32 || key==44 {
        _=sendRecord("notes",key==32 ? "search":"settings")
        panel_state(1);return true
    }
    return false
}
