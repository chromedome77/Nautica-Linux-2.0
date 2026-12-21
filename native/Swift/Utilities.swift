import PacificNativeKit
import Glibc

private var tracks=[String](),song="",playback="stopped"
func refreshPlayer() {tracks=volume.tracks()}
private func control(_ text:String) {
    playback=sendSetting("player",text) ? "waiting":"failed"
}
private func play(_ index:Int) {
    guard tracks.indices.contains(index) else {return}
    song=tracks[index];control("play\t"+song)
}
func stopPlayer() {control("stop");song=""}
func receivePlayer() {
    playback=readRows("/run/player/status").first?.first ?? "failed"
    if playback=="error" {playback="failed"}
    if playback=="ended",(stack+stashed).contains("player"),let i=tracks.firstIndex(of:song),i+1<tracks.count {play(i+1)}
}
func playerWindow(_ b:Box) {
    gpu.text("Player",b.cx,b.y+24,15,ink,true,center:true)
    smallButton(b.child(b.w-96,11,82,26),"Refresh"){refreshPlayer()}
    let r=b.child(14,51,b.w-28,96)
    gpu.rect(r,tile,10)
    gpu.icon("player",r.x+44,r.cy,63)
    gpu.text(gpu.fitted(song.isEmpty ? "Music":song,r.w-100,15),r.x+90,r.y+29,15,ink,true)
    let info=["waiting":"Opening…","playing":"Playing","paused":"Paused","ended":"Finished",
              "failed":"Check the track, FFmpeg and sound output."][playback] ?? "Choose an audio track"
    gpu.text(info,r.x+90,r.y+58,13,muted)
    let list=b.child(14,161,b.w-28,b.h-224)
    gpu.paint(list,colors.pane,8)
    if tracks.isEmpty {
        gpu.text("Add audio files to the Native Music folder",list.cx,list.cy-14,15,ink,true,center:true)
        gpu.text("~/.local/share/pacific-native/Music",list.cx,list.cy+12,13,muted,center:true)
        gpu.text("MP3, FLAC, WAV, M4A, AAC, Ogg or Opus",list.cx,list.cy+33,12,muted,center:true)
    }
    let count=max(0,list.h/34)
    maxScroll=max(0,tracks.count-count)
    let start=min(scroll,maxScroll)
    for i in tracks.indices.dropFirst(start).prefix(count) {
        let row=list.child(4,3+(i-start)*34,list.w-10,31)
        let over=button(row){play(i)}
        if song==tracks[i] || over {gpu.rect(row,song==tracks[i] ? tint:hover,6,song==tracks[i] ? 0.18:1)}
        gpu.text(String(i+1),row.x+12,row.cy,12,muted)
        gpu.text(gpu.fitted(tracks[i],row.w-70,13),row.x+51,row.cy,13,ink)
    }
    scrollIndicator(list,start,maxScroll,inside:true){scroll=$0}
    let current=tracks.firstIndex(of:song) ?? 0
    smallButton(b.child(b.w/2-153,b.h-48,90,30),"Previous",enabled:current>0){play(current-1)}
    let running=["playing","paused"].contains(playback)
    smallButton(b.child(b.w/2-55,b.h-48,110,30),playback=="playing" ? "Pause":"Play",enabled:!tracks.isEmpty,primary:true){
        if running {control(playback=="playing" ? "pause":"resume")} else {play(current)}
    }
    smallButton(b.child(b.w/2+63,b.h-48,90,30),"Next",enabled:current+1<tracks.count){play(current+1)}
    smallButton(b.child(b.w-89,b.h-48,74,30),"Stop",enabled:running){stopPlayer()}
}

private var diagnostics=[(String,Bool)](),checkTime=""
func healthCheck() {
    var s=stat()
    let privateVolume=stat("/run/native-data",&s)==0 && s.st_uid==geteuid() && s.st_mode & 0o077==0
    let builtins=apps.filter{!$0.guest && !exceptionIDs.contains($0.id)}
    let assets=builtins.allSatisfy{access("icons/"+$0.icon+".png",R_OK)==0}
    let channels=["system","hardware","network","applications","player","activity"].allSatisfy{
        lstat("/run/"+$0+"/request",&s)==0 && s.st_mode & S_IFMT == S_IFIFO
    }
    diagnostics=[("Wayland display",getenv("WAYLAND_DISPLAY") != nil),
                 ("Private workspace",privateVolume && volume.available),
                 ("Native icons",assets),("Settings services",channels),
                 ("File access",access("/run/native-data/Documents",R_OK|W_OK)==0),
                 ("Audio tools",access("/usr/bin/ffmpeg",X_OK)==0 && access("/usr/bin/pacat",X_OK)==0)]
    checkTime=String(cString:clock_text("%H:%M:%S"))
}
func careWindow(_ b:Box) {
    gpu.text("Pacific Care",b.cx,b.y+24,15,ink,true,center:true)
    let passed=diagnostics.filter{$0.1}.count
    gpu.icon("care",b.x+58,b.y+83,58)
    gpu.text("\(passed) of \(diagnostics.count) desktop checks passed",b.x+107,b.y+73,17,ink,true)
    gpu.text("Last checked at "+checkTime,b.x+107,b.y+96,13,muted)
    smallButton(b.child(b.w-136,67,114,30),"Check Again",primary:true){healthCheck()}
    let pitch=min(49,max(21,(b.h-190)/6))
    let group=SettingsGroup(b.child(20,124,b.w-40,b.h-176),diagnostics.count,pitch:pitch,offset:0)
    group.draw()
    for (i,test) in diagnostics.enumerated() {
        let row=group.row(i)
        gpu.rect(row.child(15,row.h/2-5,10,10),test.1 ? 0x32ba64:0xff9629,5)
        gpu.text(test.0,row.x+37,row.cy,13,ink)
        gpu.text(test.1 ? "Passed":"Check",row.right-77,row.cy,13,muted)
    }
    let y=b.h-48
    smallButton(b.child(20,y,152,29),"Software Update…"){settingsPage("update")}
    smallButton(b.child(182,y,152,29),"Activity Monitor"){openPage("activity")}
    smallButton(b.child(b.w-210,y,190,29),"Reset Window Layout"){
        frames.removeAll();placed.removeAll();customSize.removeAll();expanded.removeAll()
        healthCheck();message="Window positions and sizes restored."
    }
}

private var consoleLines=[String](),line="",path="",commands=[String](),historyStep=0
func clearConsole() {consoleLines=[];line="";path="";commands=[];historyStep=0}
private func consoleRun() {
    let parts=line.split(separator:" ",maxSplits:1).map(String.init)
    guard let verb=parts.first else {return}
    let arg=parts.count>1 ? parts[1]:""
    let sub=path.isEmpty ? arg:path+"/"+arg
    commands=Array((commands+[line]).suffix(30));historyStep=commands.count
    consoleLines.append("› "+line);line=""
    switch verb {
    case "clear":consoleLines=[]
    case "pwd":consoleLines.append("/"+path)
    case "ls":
        if path.isEmpty {consoleLines+=NativeVolume.roots.map{$0+"/"}}
        else {consoleLines+=volume.list(path).prefix(80).map{$0.name+($0.directory ? "/":"")}}
    case "cd":
        if arg.isEmpty || arg=="/" {path=""}
        else if arg==".." {path=NativeVolume.parent(path)}
        else if path.isEmpty ? NativeVolume.roots.contains(arg):volume.list(path).contains(where:{$0.directory && $0.name==arg}) {path=sub}
        else {consoleLines.append("No such folder")}
    case "cat":
        if !path.isEmpty,NativeVolume.valid(arg),let text=volume.load(sub) {
            consoleLines+=text.prefix(8192).split(separator:"\n",omittingEmptySubsequences:false).prefix(100).map{String($0.prefix(200))}
        } else {consoleLines.append("Choose a text document in the current folder.")}
    case "whoami":consoleLines.append(user)
    case "date":consoleLines.append(String(cString:clock_text("%Y-%m-%d %H:%M:%S")))
    case "apps":consoleLines+=apps.filter{!$0.guest}.map{$0.name}.sorted()
    case "shell":select(App("shell","Isolated Bash","terminal"))
    case "exit":closePage("terminal")
    default:consoleLines.append("Commands    pwd   cd   ls   cat   whoami   date   apps   clear   shell   exit")
    }
    consoleLines=Array(consoleLines.suffix(200));scroll=0
}
func consoleKey(_ key:Int32,_ scalar:Int32) {
    if key==0xff1b {line=""}
    else if key==0xff08 {if !line.isEmpty {line.removeLast()}}
    else if key==0xff0d {consoleRun()}
    else if key==0xff52 || key==0xff54 {
        historyStep=min(commands.count,max(0,historyStep+(key==0xff52 ? -1:1)))
        line=historyStep==commands.count ? "":commands[historyStep]
    } else if scalar>=32,scalar != 127,line.count<160,let c=Unicode.Scalar(Int(scalar)) {line.unicodeScalars.append(c)}
    dirty()
}
func terminalWindow(_ b:Box) {
    gpu.text("Terminal",b.cx,b.y+24,15,ink,true,center:true)
    smallButton(b.child(b.w-147,10,132,28),"Isolated Bash…"){select(App("shell","Isolated Bash","terminal"))}
    let body=b.child(1,49,b.w-2,b.h-60)
    gpu.paint(body,colors.pane)
    let rows=max(1,(body.h-47)/20)
    let lines=["Pacific Native   /   Read-only console","Type help for commands or shell to open a temporary Linux terminal."]+consoleLines
    maxScroll=max(0,lines.count-rows)
    let end=lines.count-min(maxScroll,scroll)
    for (i,text) in lines.prefix(end).suffix(rows).enumerated() {
        gpu.text(gpu.fitted(text,b.w-38,13),body.x+16,body.y+18+i*20,13,i<2 && consoleLines.isEmpty ? muted:ink)
    }
    gpu.rect(body.child(14,body.h-33,body.w-28,1),stroke)
    let prompt="/"+path+"  ›  "+line
    gpu.text(gpu.fitted(prompt,b.w-46,14),body.x+16,body.bottom-13,14,ink)
    gpu.rect(Box(min(body.right-18,body.x+18+gpu.measure(prompt,14)),body.bottom-21,2,17),tint)
}
