import PacificNativeKit
import FoundationEssentials
import Glibc

private var playlist=[String](),song="",playback="stopped",levels=[Int]()
private var durationMS=0,positionMS=0,videoFrame=0,loadedFrame=0,loudness=80
private var presentation=PlayerTransition()
private var shuffle=false,loopMode=0,visual=0,mutedPlayer=false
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
    presentation.video=false;playback="stopped"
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
        // A seek and a paused first frame can both publish a zero frame number.
        if row.last=="video" || videoFrame>0 {presentation.video=true}
        else if row.last=="audio" || row.count>4 {presentation.video=false}
        levels=row.dropFirst(4).compactMap{Int($0)}
        return
    }
    gpu.dropVideo();videoFrame=0;loadedFrame=0;levels=[]
    if playback=="ended",(stack+stashed).contains("player") {
        advanceTrack(1,automatic:true)
        if playback=="waiting" {return}
    }
    else if playback=="imported",row.count==2 {refreshPlayer();song=row[1];positionMS=0;durationMS=0}
    else if playback=="missingDownloader" {complain("Import requires the optional Arch package yt-dlp. Open the link in your browser to watch online.")}
    presentation.video=false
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
        MenuItem("Visualizer",enabled:!presentation.video,children:displays.enumerated().map{i,title in MenuItem(title,checked:visual==i){visual=i}})])
}
func playerHeader()->WindowHeader {
    WindowHeader(title:song.isEmpty ? "Player":shortTrack(song),tools:[
        TitleTool("pk-previous","Previous",enabled:!playlist.isEmpty){_ in advanceTrack(-1)},
        TitleTool(playback=="playing" ? "pk-pause":"pk-play","Play or pause",enabled:!playlist.isEmpty){_ in togglePlay()},
        TitleTool("pk-next","Next",enabled:!playlist.isEmpty){_ in advanceTrack(1)},
        TitleTool("pk-ellipsis","More"){playerOptions($0)}])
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

private func playerViewport(_ layout:PlayerLayout) {
    let r=layout.stage
    let movie=Float(layout.video),audio=1-movie
    gpu.rect(r,0x07080b,11)
    if audio>0 {
        gpu.gradient(r,11,Color(0x214369),Color(0x262651),Color(0x131a30))
        gpu.rect(r,0x07080b,11,movie)
        let title=song.isEmpty ? "Player":shortTrack(song)
        let detail=["waiting":"Opening…","playing":"Playing","paused":"Paused","ended":"Finished","imported":"Imported",
                    "importing":"Importing…","failed":"Can’t play or import this item.","error":"Player is unavailable."][playback] ?? "Add files to Music or Videos"
        let baseline=r.bottom-133,space=baseline-r.y-71
        let center=r.y+space/2+16
        if levels.isEmpty || visual==2 {
            gpu.icon("player",r.cx,center,min(74,space),0xffffff,audio)
        } else {
            let w=max(3,min(13,(r.w-68)/levels.count)),height=max(24,min(space-6,184))
            for (i,level) in levels.enumerated() {
                let x=r.cx-levels.count*w/2+i*w
                let h=max(4,Int(Double(height)*sqrt(Double(min(100,max(0,level)))/100)*Double(audio)))
                let y=visual==1 ? center-h/2:center+height/2-h
                let color=blend(0x62e5fa,0xad91ff,Double(i)/Double(levels.count))
                gpu.rect(Box(x,y,w-3,h),color,min(4,h/2),audio)
            }
        }
        gpu.text(gpu.fitted(title,r.w-36,20,face:.semibold),r.cx,baseline-27,20,0xffffff,true,center:true,alpha:audio)
        gpu.text(gpu.fitted(detail,r.w-32,13),r.cx,baseline,13,0xbacde7,center:true,alpha:audio)
    }
    guard movie>0 && presentation.video else {return}
    if videoFrame>0,videoFrame != loadedFrame,let data=try? Data(contentsOf:URL(filePath:"/run/player/video"+String(videoFrame%3))),data.count==960*540*3 {
        data.withUnsafeBytes{buffer in if let address=buffer.baseAddress {gpu.video(address)}}
        loadedFrame=videoFrame
    }
    let w=min(r.w,r.h*16/9),h=w*9/16
    if loadedFrame>0 {
        let screen=Box(r.cx-w/2,r.cy-h/2,w,h)
        gpu.movie(screen,alpha:movie)
    } else {
        gpu.text(playback=="paused" ? "Paused":"Opening…",r.cx,r.cy,13,0xffffff,center:true,alpha:movie)
    }
}

private func playerTrack(_ bar:Box,_ value:Int,_ limit:Int,_ color:Int,_ enabled:Bool,_ change:@escaping (Int)->Void) {
    let amount=max(0,min(bar.w,bar.w*value/max(1,limit)))
    gpu.rect(bar,color,2,0.24);gpu.rect(bar.child(0,0,amount,4),color,2)
    if enabled {
        gpu.rect(Box(bar.x+amount-5,bar.cy-5,10,10),color,5)
        slider(bar.child(0,-8,bar.w,20)){change($0*limit/bar.w)}
    }
}

private func playerButton(_ r:Box,_ icon:String,_ size:Int,_ color:Int,enabled:Bool=true,active:Bool=false,_ run:@escaping ()->Void) {
    let over=enabled && button(r,run)
    if over || active {gpu.rect(r,active ? tint:color,7,active ? 0.17:0.09)}
    gpu.icon("pk-"+icon,r.cx,r.cy,size,active ? tint:color,enabled ? 1:0.4)
}

private func transport(_ body:Box,_ layout:PlayerLayout) {
    if let target=seekTo,frame_time()>=seekAfter {seekTo=nil;loadedFrame=0;control("seek\t"+String(target))}
    let pos=seekTo ?? positionMS,bar=layout.seek
    let stage=bar.cy<layout.stage.bottom,fg=layout.play.cy<layout.stage.bottom ? 0xffffff:ink
    let clock=stage ? 0xc2d3ed:muted
    gpu.text(mediaTime(pos),bar.x-49,bar.cy,12,clock)
    trailing(mediaTime(durationMS),bar.right+49,bar.cy,46,12,clock)
    playerTrack(bar,pos,durationMS,stage ? 0x79caff:tint,playing && durationMS>0,seek)

    let playBox=layout.play,enabled = !playlist.isEmpty && playback != "importing"
    let over=enabled && button(playBox,togglePlay)
    let blue=colors.accent("blue")
    gpu.rect(playBox,blue,playBox.w/2,enabled ? 1:0.44)
    if over {gpu.rect(playBox,0xffffff,playBox.w/2,0.12)}
    let paused=playback != "playing"
    symbol(paused ? "play-solid":"pause",playBox.cx+(paused ? 1:0),playBox.cy,playBox.w/2,0xffffff)
    let prev=Box(playBox.cx-layout.spacing-18,playBox.cy-17,36,34)
    playerButton(prev,"previous",23,fg,enabled:enabled){advanceTrack(-1)}
    playerButton(prev.offset(2*layout.spacing,0),"next",23,fg,enabled:enabled){advanceTrack(1)}
    if layout.video>0.77 {
        for delta in [-1,1] {
            let hit=Box(playBox.cx+delta*103-24,playBox.cy-15,48,30)
            let hover=playing && durationMS>0 && button(hit){seek((seekTo ?? positionMS)+delta*10000)}
            if hover {gpu.rect(hit,ink,6,0.08)}
            gpu.text(delta<0 ? "−10s":"+10s",hit.cx,hit.cy,12,ink,center:true,face:.medium)
        }
    }
    let y=body.bottom-24
    let stop=Box(body.x,y-16,32,32),canStop = !song.isEmpty || playback=="importing"
    if canStop && button(stop,stopPlayer) {gpu.rect(stop,ink,7,0.08)}
    gpu.rect(stop.inset(10),ink,2,canStop ? 1:0.4)
    playerButton(Box(body.x+38,y-16,32,32),mutedPlayer || loudness==0 ? "speaker-off":"speaker-3",19,ink){
        mutedPlayer.toggle();control("volume\t"+String(mutedPlayer ? 0:loudness))
    }
    playerTrack(Box(body.x+79,y-2,72,4),mutedPlayer ? 0:loudness,100,tint,true){
        loudness=$0;mutedPlayer=false;control("volume\t"+String(loudness))
    }
    if layout.video<0.23 {
        let options=Box(body.cx-128,y-14,78,28)
        smallButton(options,shuffle ? "Shuffle ✓":"Shuffle"){shuffle.toggle()}
        smallButton(options.offset(84,0).child(0,0,94,28),["Repeat Off","Repeat All","Repeat One"][loopMode]){loopMode=(loopMode+1)%3}
        smallButton(options.offset(184,0),displays[visual]){visual=(visual+1)%3}
    } else if layout.video>0.77 {
        playerButton(Box(body.right-116,y-16,34,32),"fine-look-full",19,ink,active:isFull("player")){toggleFull("player")}
    }
    let more=Box(body.right-34,y-16,34,32),queue=more.offset(-40,0)
    playerButton(queue,"list",19,ink,active:layout.list.w>0 && presentation.list){
        if layout.list.w>0 {presentation.list.toggle()}
        else {titlePopup(queue,playlist.isEmpty ? [MenuItem("No media yet",enabled:false){}]:playlist.indices.map{i in
            MenuItem(shortTrack(playlist[i]),checked:playlist[i]==song){play(i)}
        })}
    }
    playerButton(more,"ellipsis",20,ink){playerOptions(more)}
}

func playerWindow(_ b:Box) {
    let title=presentation.video && !song.isEmpty ? shortTrack(song):"Player"
    gpu.text(gpu.fitted(title,b.w-168,15,face:.semibold),b.cx,b.y+24,15,ink,true,center:true)
    let body=b.child(13,53,b.w-26,b.h-66),now=frame_time()
    let (layout,moving)=presentation.layout(body,at:now,still:on("reduceMotion") || on("lowPower"))
    if moving {pulse_at(now+0.016)}
    playerViewport(layout)
    if layout.list.w>0 && layout.list.x<body.right {
        gpu.clipped(body){playerList(layout.list)}
    }
    transport(body,layout)
}
