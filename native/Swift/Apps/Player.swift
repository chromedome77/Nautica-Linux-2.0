import PacificNativeKit
import FoundationEssentials
import Glibc

private var playlist=[String](),song="",playback="stopped",levels=[Int]()
private var durationMS=0,positionMS=0,videoFrame=0,loadedFrame=0,loudness=80
private var showList=true,shuffle=false,loopMode=0,visual=0,mutedPlayer=false
private var seekTo:Int?,seekAfter=0.0
private let displays=["Levels","Wave","Off"]
private var playing:Bool {playback=="playing" || playback=="paused"}
private var currentTrack:Int {playlist.firstIndex(of:song) ?? 0}
private func shortTrack(_ path:String)->String {String(path.split(separator:"/").last ?? "")}
func refreshPlayer() {
    let available=volume.tracks(in:"Music").map{"Music/"+$0}+volume.tracks(in:"Videos").map{"Videos/"+$0}
    let known=Set(playlist),live=Set(available)
    playlist=playlist.filter{live.contains($0)}+available.filter{!known.contains($0)}
}
private func control(_ text:String) {
    if !sendRecord("player",text) {playback="failed"}
}
private func play(_ index:Int) {
    guard playlist.indices.contains(index) else {return}
    song=playlist[index];playback="waiting";positionMS=0;durationMS=0;videoFrame=0;loadedFrame=0;seekTo=nil;levels=[]
    gpu.dropVideo()
    control("volume\t"+String(mutedPlayer ? 0:loudness));control("play\t"+song)
}
func playerAccepts(_ path:String)->Bool {
    ["Music","Videos"].contains(NativeVolume.parent(path)) && NativeVolume.media(NativeVolume.name(path))
}
func playInPlayer(_ key:String) {
    openPage("player")
    if let i=playlist.firstIndex(of:key) {play(i)} else {complain("Player couldn’t read this item.")}
}
func stopPlayer() {
    control("stop");song="";seekTo=nil;durationMS=0;positionMS=0;videoFrame=0;loadedFrame=0;levels=[];gpu.dropVideo()
}
private func advanceTrack(_ delta:Int,automatic:Bool=false) {
    guard !playlist.isEmpty else {return}
    let i=currentTrack
    if automatic && loopMode==2 {play(i);return}
    if shuffle && playlist.count>1 {play((i+Int.random(in:1..<playlist.count))%playlist.count);return}
    if playlist.indices.contains(i+delta) {play(i+delta)}
    else if !automatic || loopMode==1 {play(delta>0 ? 0:playlist.count-1)}
}
private func togglePlay() {
    if playing {control(playback=="playing" ? "pause":"resume")} else {play(currentTrack)}
}
private func seek(_ ms:Int) {
    guard playing,durationMS>0 else {return}
    seekTo=max(0,min(durationMS-1,ms));seekAfter=frame_time()+0.14;pulse_at(seekAfter)
}
func playerKey(_ key:Int32)->Bool {
    switch key {
    case 32:togglePlay()
    case 0xff51:seek((seekTo ?? positionMS)-10000)
    case 0xff53:seek((seekTo ?? positionMS)+10000)
    case 0xff52,0xff54:loudness=max(0,min(100,loudness+(key==0xff52 ? 5:-5)));mutedPlayer=false;control("volume\t"+String(loudness))
    default:return false
    }
    dirty();return true
}
func receivePlayer() {
    let row=readRows("/run/player/status").first ?? []
    playback=row.first ?? "failed"
    if playing && row.count>=4 {
        positionMS=Int(row[1]) ?? 0;durationMS=Int(row[2]) ?? 0;videoFrame=Int(row[3]) ?? 0
        levels=row.dropFirst(4).compactMap{Int($0)}
        return
    }
    gpu.dropVideo();videoFrame=0;loadedFrame=0;levels=[]
    if playback=="ended",(stack+stashed).contains("player") {advanceTrack(1,automatic:true)}
    else if playback=="imported",row.count==2 {refreshPlayer();song=row[1];positionMS=0;durationMS=0}
    else if playback=="missingDownloader" {complain("Import requires the optional Arch package yt-dlp. Open the link in your browser to watch online.")}
}
private func mediaTime(_ ms:Int)->String {
    let t=ms/1000
    return String(t/60)+":"+(t%60<10 ? "0":"")+String(t%60)
}
private func importMedia(_ kind:String) {
    let web=kind=="web"
    showPrompt(web ? "Open Link":"Import "+(kind=="audio" ? "Audio":"Video"),web ? "Open a secure link in your browser.":"Paste a public YouTube or Vimeo URL for media you own or have permission to download.",web ? "Open":"Review","",over:"player",label:"HTTPS link"){link in
        guard link.hasPrefix("https://"),!link.contains(where:{$0.isWhitespace}),link.utf8.count<=2048 else {return "Enter an HTTPS link."}
        if web {applicationRequest("link",link);return nil}
        ask("Import this item?","Only continue if you have download rights. One public item up to 256 MB will be saved in "+(kind=="audio" ? "Music.":"Videos.")+" Requires yt-dlp.",over:"player",["Import","Cancel"]){answer,_ in
            if answer==0 {stopPlayer();control("import\t"+kind+"\t"+link)}
        }
        return nil
    }
}
private func playerOptions(_ r:Box) {
    titlePopup(r,[
        MenuItem("Open Link in Browser…"){importMedia("web")},
        MenuItem("Import Audio…"){importMedia("audio")},MenuItem("Import Video…"){importMedia("video")},.divider,
        MenuItem("Open Music Folder"){navigate("Music")},MenuItem("Open Videos Folder"){navigate("Videos")},
        MenuItem("Refresh Library"){refreshPlayer()},.divider,
        MenuItem("Shuffle",checked:shuffle){shuffle.toggle()},
        MenuItem("Repeat",children:["Off","All","One"].enumerated().map{i,title in MenuItem(title,checked:loopMode==i){loopMode=i}}),
        MenuItem("Visualizer",children:displays.enumerated().map{i,title in MenuItem(title,checked:visual==i){visual=i}})])
}
func playerHeader()->WindowHeader {
    WindowHeader(title:song.isEmpty ? "Player":shortTrack(song),tools:[
        TitleTool("pk-previous","Previous",enabled:!playlist.isEmpty){_ in advanceTrack(-1)},
        TitleTool(playback=="playing" ? "pk-pause":"pk-play","Play or pause",enabled:!playlist.isEmpty){_ in togglePlay()},
        TitleTool("pk-next","Next",enabled:!playlist.isEmpty){_ in advanceTrack(1)},
        TitleTool("pk-ellipsis","More"){playerOptions($0)}])
}
private func playerViewport(_ r:Box) {
    gpu.rect(r,0x101422,9)
    if videoFrame>0 {
        if videoFrame != loadedFrame,let data=try? Data(contentsOf:URL(filePath:"/run/player/video"+String(videoFrame%3))),data.count==960*540*3 {
            data.withUnsafeBytes{buffer in if let address=buffer.baseAddress {gpu.video(address)}}
            loadedFrame=videoFrame
        }
        let w=min(r.w,r.h*16/9),h=w*9/16
        gpu.movie(Box(r.cx-w/2,r.cy-h/2,w,h))
        return
    }
    let title=song.isEmpty ? "Player":shortTrack(song)
    let detail=["waiting":"Opening…","playing":"Playing","paused":"Paused","ended":"Finished","imported":"Imported",
                "importing":"Importing…","failed":"Can’t play or import this item.","error":"Player is unavailable."][playback] ?? "Add files to Music or Videos"
    if levels.isEmpty || visual==2 {gpu.icon("player",r.cx,r.cy-32,54)}
    else {
        let w=max(2,(r.w-50)/levels.count)
        for (i,level) in levels.enumerated(){
            let x=r.cx-levels.count*w/2+i*w
            let h=max(3,min(100,level*3)*(r.h-106)/100)
            let y=visual==1 ? r.cy-25-h/2:r.cy+r.h/4-24-h/2
            gpu.rect(Box(x,y,max(2,w-3),visual==1 ? h:max(3,h/2)),i%2==0 ? 0x62cfed:0x769cff,3)
        }
    }
    gpu.text(gpu.fitted(title,r.w-28,16),r.cx,r.bottom-52,16,0xffffff,true,center:true)
    gpu.text(gpu.fitted(detail,r.w-28,13),r.cx,r.bottom-27,13,0xb2c9db,center:true)
}
private var movingTrack:String?
private func playerList(_ b:Box) {
    gpu.paint(b,colors.pane,9)
    gpu.text("Playlist",b.x+12,b.y+20,14,ink,true)
    trailing(String(playlist.count),b.right-14,b.y+20,62)
    let count=max(1,(b.h-45)/36)
    maxScroll=max(0,playlist.count-count)
    let start=min(scroll,maxScroll)
    for i in playlist.indices.dropFirst(start).prefix(count) {
        let item=playlist[i],row=b.child(5,40+(i-start)*36,b.w-10,34)
        let active=song==item,over=button(row){
            beginDrag(move:{movingTrack=item},click:{play(i)},drop:{
                movingTrack=nil
                guard b.has(pointerX,pointerY),let index=playlist.firstIndex(of:item) else {return}
                let target=min(playlist.count-1,max(0,start+(pointerY-b.y-40)/36))
                playlist.remove(at:index);playlist.insert(item,at:target)
            },cancel:{movingTrack=nil})
        }
        if movingTrack != nil && over {gpu.rect(Box(row.x,pointerY<row.cy ? row.y:row.bottom-2,row.w,2),tint,1)}
        if active || over {gpu.rect(row,active ? tint:ink,6,active ? 0.17:0.05)}
        gpu.text(gpu.fitted(shortTrack(item),row.w-48,13),row.x+9,row.cy,13,ink,active)
        let more=row.child(row.w-33,2,28,30)
        gpu.text("•••",more.cx,more.cy,12,muted,center:true)
        button(more){
            titlePopup(more,[MenuItem("Play"){play(i)},MenuItem("Move Up",enabled:i>0){if playlist.indices.contains(i) {playlist.swapAt(i,i-1)}},
                MenuItem("Move Down",enabled:i+1<playlist.count){if playlist.indices.contains(i+1) {playlist.swapAt(i,i+1)}},
                MenuItem("Remove from Playlist"){if let idx=playlist.firstIndex(of:item) {if song==item {stopPlayer()};playlist.remove(at:idx)}}])
        }
    }
    if playlist.isEmpty {gpu.text("No media yet",b.cx,b.cy,13,muted,center:true)}
    scrollIndicator(b,start,maxScroll,inside:true){scroll=$0}
}
func playerWindow(_ b:Box) {
    gpu.text("Player",b.cx,b.y+24,15,ink,true,center:true)
    let inner=b.child(13,53,b.w-26,b.h-66),controls=inner.bottom-64
    let side=showList && inner.w>=640 ? min(274,inner.w/3):0
    let view=inner.child(0,0,inner.w-side-(side>0 ? 10:0),inner.h-117)
    playerViewport(view)
    if side>0 {playerList(Box(inner.right-side,inner.y,side,view.h))}
    let more=Box(inner.right-94,controls-41,94,26)
    smallButton(more,"Add / More"){playerOptions(more)}
    if inner.w>=640 {smallButton(Box(more.x-103,more.y,96,26),showList ? "Hide List":"Show List"){showList.toggle()}}
    else {smallButton(Box(more.x-103,more.y,96,26),"Playlist"){titlePopup(more,playlist.indices.map{i in MenuItem(shortTrack(playlist[i]),checked:playlist[i]==song){play(i)}})}}
    smallButton(Box(inner.x,more.y,77,26),shuffle ? "Shuffle ✓":"Shuffle"){shuffle.toggle()}
    smallButton(Box(inner.x+84,more.y,95,26),["Repeat Off","Repeat All","Repeat One"][loopMode]){loopMode=(loopMode+1)%3}
    smallButton(Box(inner.x+186,more.y,95,26),displays[visual]){visual=(visual+1)%3}
    if let target=seekTo,frame_time()>=seekAfter {seekTo=nil;loadedFrame=0;control("seek\t"+String(target))}
    let pos=seekTo ?? positionMS
    let bar=Box(inner.x+59,controls+2,inner.w-118,4)
    gpu.text(mediaTime(pos),inner.x+4,bar.cy,12,muted)
    trailing(mediaTime(durationMS),inner.right-4,bar.cy,55,12)
    func track(_ b:Box,_ value:Int,_ limit:Int) {
        let amount=max(0,min(b.w,b.w*value/max(1,limit)))
        gpu.rect(b,muted,2,0.33);gpu.rect(b.child(0,0,amount,4),tint,2)
        gpu.rect(Box(b.x+amount-5,b.cy-5,10,10),tint,5)
    }
    track(bar,pos,durationMS)
    slider(Box(bar.x,bar.y-8,bar.w,20)){seek($0*durationMS/bar.w)}
    let y=controls+26
    smallButton(Box(inner.x,y,60,30),"Stop",enabled:!song.isEmpty || playback=="importing"){stopPlayer()}
    let x=inner.cx-157,enabled = !playlist.isEmpty && playback != "importing"
    smallButton(Box(x,y,80,30),"Previous",enabled:enabled){advanceTrack(-1)}
    smallButton(Box(x+87,y,96,30),playback=="playing" ? "Pause":"Play",enabled:enabled,primary:true){togglePlay()}
    smallButton(Box(x+190,y,72,30),"Next",enabled:enabled){advanceTrack(1)}
    let vol=Box(inner.right-79,y+13,76,4)
    smallButton(Box(vol.x-77,y,66,30),mutedPlayer ? "Unmute":"Mute"){
        mutedPlayer.toggle();control("volume\t"+String(mutedPlayer ? 0:loudness))
    }
    track(vol,mutedPlayer ? 0:loudness,100)
    slider(Box(vol.x,y,vol.w,30)){loudness=$0*100/vol.w;mutedPlayer=false;control("volume\t"+String(loudness))}
}
