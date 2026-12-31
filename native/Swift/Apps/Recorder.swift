import Glibc
import PacificNativeKit

private var input="mic",state="offline",allowed=Set<String>(),note="",simulation=false
private var duration=0,revision = -1,startMS=0,endMS=0,unsaved=false,undoable=false
private var levels=[Int](),observed=[String](),monitorAvailable=false
private var testingInput:String?,peak=0
private var recordingAudio:Bool {state=="recording"}
private var idle:Bool {state=="idle"}
private var hasClip:Bool {idle && duration>0}
private var canPaste:Bool {idle && Pasteboard.general.availableType(from:[.wav,.ogg,.mp3,.flac,.audioClip]) != nil}
private var selection:String {"\(startMS) \(endMS)"}
private var trimmed:Bool {hasClip && (startMS>0 || endMS<duration)}
private func audio(_ command:String) {
    if !sendSetting("recorder",command+";") {state="offline";note="Voice Recorder is unavailable."}
    dirty()
}
func setupAudio() {receiveListeners();audio("status")}
func receiveAudio() {
    let rows=readRows("/run/recorder/status")
    guard let row=rows.first,row.count>=10,let ms=Int(row[4]),let id=Int(row[5]) else {
        state="offline";note="The audio service stopped.";dirty();return
    }
    if rows.count>2 {receiveVoice(rows[2])}
    state=row[0]
    peak=row.count>10 ? min(100,max(0,Int(row[10]) ?? 0)):0
    if state != "meter",testingInput != nil {
        testingInput=nil
        if !row[8].isEmpty {complain(row[8])}
    }
    if recordingAudio {input=row[1]}
    allowed=Set(["mic","system"].enumerated().compactMap{row[$0.offset+2]=="1" ? $0.element:nil})
    duration=ms
    if revision != id || recordingAudio {startMS=0;endMS=ms;revision=id}
    unsaved=row[6]=="1";simulation=row[7]=="1";note=row[8];undoable=row[9]=="1"
    levels=rows.dropFirst().first?.compactMap{Int($0)} ?? []
    if note.hasPrefix("Saved ") {refreshNativeFiles();refreshPlayer()}
    dirty()
}
func closeRecorder() {audio("stop")}
func receiveListeners() {
    let rows=readRows("/run/recorder/listeners")
    monitorAvailable=rows.first?.first=="ready"
    observed=rows.dropFirst().compactMap{$0.count==2 ? $0[0]+"  ·  "+$0[1]:nil}
    dirty()
}
var audioListeners:[String] {
    let own=state=="meter" ? "Sound Settings  ·  Microphone":"Voice Recorder  ·  "+(input=="mic" ? "Microphone":"System audio")
    return (recordingAudio || state=="meter") && !observed.contains(own) ? [own]+observed:observed
}
func checkInputMeter(_ identity:String?) {
    if let current=testingInput,current != identity {
        testingInput=nil
        audio("end-meter")
    }
}
func inputTest(_ unavailable:String?)->(String,Bool) {
    if state=="meter" {return ("Stop",true)}
    if state=="offline" {return ("Retry",true)}
    if !idle {return ("In use",false)}
    if testingInput != nil {return ("Starting…",false)}
    return (unavailable ?? "Test…",unavailable==nil)
}
func testInput(_ identity:String) {
    if state=="meter" {checkInputMeter(nil);return}
    if state=="offline" {setupAudio();return}
    let message="Sound Settings will use the selected microphone for up to 15 seconds. No audio is saved. This does not grant Voice Recorder access."
    ask("Test the selected microphone?",message,over:"settings",["Allow Once","Cancel"]){i,_ in
        guard i==0,idle,page=="settings",pane=="sound",let mic=soundDevice("source"),
              mic.identity==identity,!mic.muted,mic.level != 0 else {return}
        testingInput=identity
        audio("allow-meter")
    }
}
func inputMeter(_ r:Box) {
    let running=state=="meter"
    let label=running ? "Speak now":state=="offline" ? "Unavailable":"Input level"
    gpu.text(label,r.x+13,r.cy,13,ink)
    let w=min(220,r.w-140),x=r.right-23-w
    for i in 0..<16 {
        let lit=running && i*100<peak*16
        gpu.rect(Box(x+i*w/16,r.cy-6,(i+1)*w/16-i*w/16-2,12),lit ? (i>=14 ? 0xff9328:colors.accent("blue")):colors.track.rgb,2)
    }
}
func audioActivity(_ r:Box,_ now:[String],_ count:Int) {
    if button(r,{overlay="";settingsPage("privacy")}) {gpu.rect(r,ink,8,0.08)}
    for (i,name) in now.prefix(count).enumerated() {
        let y=r.y+12+i*23
        gpu.rect(Box(r.x+12,y-4,8,8),0xff9022,4)
        let more=(i==count-1 && now.count>count) ? "  +\(now.count-count)":""
        gpu.text(gpu.fitted(name,r.w-72,12)+more,r.x+29,y,12,ink,face:.medium)
    }
}
func audioPrivacy()->[PrefSection] {
    var rows=[PrefSection]()
    if !audioListeners.isEmpty {
        rows.append(("Recording Now",audioListeners.map{readout($0,"Active")}))
    }
    if !monitorAvailable {rows.append(("",[readout("Other recording activity","Unavailable")]))}
    for (id,label) in [("mic","Microphone"),("system","System Audio Recording")] {
        let access=allowed.contains(id)
        rows.append((label,[prefSwitch("Voice Recorder",access){audio("permission "+id+(access ? " off":" on"))}]+windowsAudioRows(id)))
    }
    rows.append(("Audio Access",[readout("Windows apps","Manage playback"){settingsPage("windows")},
        readout("Full-account apps","Use host permissions"){settingsPage("apps")}]))
    return rows
}

private func stamp(_ ms:Int)->String {
    let sec=ms/1000%60
    return "\(ms/60000):"+(sec<10 ? "0":"")+"\(sec).\(ms/100%10)"
}
private func replaceClip(_ proceed:@escaping ()->Void) {
    if unsaved {
        ask("Replace the unsaved recording?","Save it to Music first if you want to keep it.",over:"recorder",["Replace","Cancel"],destroys:true){i,_ in if i==0 {proceed()}}
    } else {proceed()}
}
private func beginRecording() {
    let source=input
    replaceClip {
        if allowed.contains(source) {audio("record "+source);return}
        let mic=source=="mic"
        let title=mic ? "Allow Voice Recorder to use the microphone?":"Allow Voice Recorder to record system audio?"
        let detail=mic ? "This records the selected input. You can turn off access in Privacy & Security.":"This includes other apps and notifications on the selected output. You can turn off access in Privacy & Security."
        ask(title,detail,over:"recorder",["Allow & Record","Cancel"]){i,_ in
            if i==0 {audio("allow-record "+source)}
        }
    }
}
private func pasteClip() {if canPaste {replaceClip{audio("paste")}}}
private func allClip() {startMS=0;endMS=duration;dirty()}
func recorderEditMenu()->[MenuItem] {
    [MenuItem("Undo Trim","⌘Z",enabled:hasClip && undoable){audio("undo")},.divider,
     MenuItem("Copy","⌘C",enabled:hasClip){audio("copy "+selection)},
     MenuItem("Paste","⌘V",enabled:canPaste){pasteClip()},
     MenuItem("Select All","⌘A",enabled:hasClip){allClip()},
     MenuItem("Trim to Selection",enabled:trimmed){audio("trim "+selection)},.divider,clipboardItem]
}
func recorderFileMenu()->[MenuItem] {
    [MenuItem("Save to Music","⌘S",enabled:hasClip){audio("save")},.divider,MenuItem("Close","⌘W"){closePage("recorder")}]
}
func recorderShortcut(_ key:Int32)->Bool {
    switch key {
    case 99:if hasClip {audio("copy "+selection)}
    case 118:pasteClip()
    case 97:if hasClip {allClip()}
    case 115:if hasClip {audio("save")}
    case 122:if hasClip && undoable {audio("undo")}
    default:return false
    }
    return true
}
private func waveform(_ r:Box) {
    let live=recordingAudio,track=r.inset(16),span=max(duration,1)
    let a=track.x+track.w*startMS/span,z=track.x+track.w*endMS/span
    let color=live ? 0xf98427:0x1683ff
    card(r,12,dark ? 0x14171c:0xf3f6fa,stroke)
    if !live && duration>0 {gpu.rect(Box(a,track.y,z-a,track.h),color,0,0.10)}
    gpu.rect(Box(track.x,r.cy,track.w,1),ink,0,0.14)
    for i in 0..<max(1,track.w/4) {
        let x=track.x+i*4
        let h=levels.isEmpty ? 1:max(1,levels[min(levels.count-1,i*4*levels.count/track.w)]*(track.h-10)/200)
        gpu.rect(Box(x,r.cy-h,2,h*2),live || (x>=a && x<z) ? color:muted,1)
    }
    if duration==0 && !live {
        let label=canPaste ? "Paste an audio clip or start recording":"Press Record to begin"
        gpu.rect(Box(r.cx-142,r.cy-17,284,34),dark ? 0x14171c:0xf3f6fa,8)
        gpu.text(label,r.cx,r.cy,14,muted,center:true,face:.medium)
    } else if !live {
        for x in [a,z] {
            gpu.rect(Box(x-1,track.y,2,track.h),color,1)
            gpu.rect(Box(x-5,r.cy-13,10,26),color,4)
            gpu.rect(Box(x-1,r.cy-6,2,12),0xffffff,1)
        }
        if hasClip {
            button(r) {
                let left=abs(pointerX-a)<=abs(pointerX-z)
                slide={x in
                    let value=max(0,min(span,(x-track.x)*span/track.w))
                    if left {startMS=max(0,min(endMS-1,value))}
                    else {endMS=min(span,max(startMS+1,value))}
                    dirty()
                }
                slide?(pointerX)
            }
        }
    }
}
func recorderWindow(_ b:Box) {
    gpu.text("Voice Recorder",b.cx,b.y+25,15,ink,true,center:true)
    gpu.rect(b.child(0,49,b.w,1),stroke)
    let pad=20
    let sources=b.child(pad,65,250,30)
    card(sources,8,colors.key.rgb,stroke)
    for (i,id) in ["mic","system"].enumerated() {
        let r=sources.child(2+i*123,2,123,26)
        if input==id {gpu.rect(r,dark ? 0x66686b:0xffffff,6)}
        gpu.text(i==0 ? "Microphone":"System Audio",r.cx,r.cy,13,input==id ? ink:muted,center:true,face:.medium)
        if idle {button(r){input=id;note="";dirty()}}
    }
    let badge=state=="playing" ? "Playing":recordingAudio ? "Recording":duration>0 ? (unsaved ? "Unsaved":"Saved"):"Ready"
    gpu.text(badge,b.right-182,b.y+80,12,recordingAudio ? 0xfa8e24:muted,face:.medium)
    gpu.text(stamp(duration),b.right-71,b.y+79,22,ink,true,center:true)
    let graph=b.child(pad,111,b.w-2*pad,b.h-262)
    waveform(graph)
    let y=graph.bottom+21
    let hint=hasClip ? stamp(startMS)+" – "+stamp(endMS)+(trimmed ? "   ·   Selection":"   ·   Drag the handles to trim"):"Stereo   ·   48 kHz   ·   Up to 5 minutes"
    gpu.text(hint,b.x+pad,y,12,muted)
    if trimmed {action(Box(b.right-126,y-12,106,24),"Select All"){allClip()}}
    else if hasClip && undoable {action(Box(b.right-126,y-12,106,24),"Undo Trim"){audio("undo")}}
    let row=b.bottom-100
    let buttons=[("Play",hasClip,{audio("play "+selection)}),("Trim",trimmed,{audio("trim "+selection)}),("Copy",hasClip,{audio("copy "+selection)}),("Paste",canPaste,{pasteClip()})]
    let gap=7,w=(b.w-2*pad-4*gap-112)/4
    for (i,item) in buttons.enumerated() {
        smallButton(Box(b.x+pad+i*(w+gap),row,w,30),item.0,enabled:item.1,item.2)
    }
    smallButton(Box(b.right-pad-112,row,112,30),"Save to Music",enabled:hasClip){audio("save")}
    gpu.rect(b.child(0,b.h-55,b.w,1),stroke)
    let info=note.isEmpty ? (simulation ? "Test session · generated audio only":input=="mic" ? "Uses the input selected in Sound":"Includes all sound from the selected output"):note
    gpu.text(gpu.fitted(info,b.w-175,12),b.x+pad,b.bottom-28,12,muted)
    let busy=recordingAudio || state=="playing"
    smallButton(Box(b.right-136,b.bottom-44,116,32),busy ? "Stop":"Record",enabled:idle || busy,primary:true){
        if busy {audio("stop")} else {beginRecording()}
    }
}
