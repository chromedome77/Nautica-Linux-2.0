import PacificNativeKit
import FoundationEssentials
import Glibc

private var playlist=[String](),song="",playback="stopped",levels=[Int]()
private var manualOrder=false,surround=false
private var durationMS=0,positionMS=0,videoFrame=0,loadedFrame=0,loudness=80
private var presentation=PlayerTransition()
private var shuffle=false,loopMode=0,visual=0,mutedPlayer=false
private var seekTo:Int?,seekAfter=0.0
private let displays=["Levels","Wave","Off"]
var playerActive:Bool {playing}
var widgetTrack:String {playing ? shortTrack(song):"Nothing playing"}
private var playing:Bool {playback=="playing" || playback=="paused"}
private var currentTrack:Int {playlist.firstIndex(of:song) ?? 0}
private func shortTrack(_ path:String)->String {String(path.split(separator:"/").last ?? "")}
func refreshPlayer(rescan:Bool=false) {
    if rescan {refreshSharedMedia()}
    var available=[String]()
    for folder in ["Music","Videos"] {
        available+=volume.tracks(in:folder).map{folder+"/"+$0}
        available+=sharedTracks(folder)
    }
    if !otherShown && OtherPlace.has(song) {stopPlayer()}
    // The two shared folders can arrive in either order.
    if !manualOrder || playlist.isEmpty {manualOrder=false;playlist=available;return}
    let known=Set(playlist),live=Set(available)
    playlist=playlist.filter{live.contains($0)}+available.filter{!known.contains($0)}
}
private func control(_ text:String) {
    if !sendRecord("player",text) {playback="error"}
}
private func playTrack(_ item:String) {if let n=playlist.firstIndex(of:item) {play(n)}}
private func play(_ index:Int) {
    guard playlist.indices.contains(index) else {return}
    song=playlist[index];playback="waiting";positionMS=0;durationMS=0;videoFrame=0;loadedFrame=0;seekTo=nil;levels=[]
    gpu.dropVideo()
    let kind=String(song.split(separator:".").last ?? "").lowercased()
    let route=["mp4","m4v","mov","mkv","webm"].contains(kind) && player_surface_open() != 0 ? "playVideo":"play"
    control("volume\t"+String(mutedPlayer ? 0:loudness)+"\u{1e}"+route+"\t"+song)
}
func playerAccepts(_ path:String)->Bool {
    let shared=OtherPlace.has(path)
    guard !shared || otherShown else {return false}
    let inner=shared ? OtherPlace.inner(path):path
    return ["Music","Videos"].contains(NativeVolume.parent(inner)) && NativeVolume.media(NativeVolume.name(inner))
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
    seekTo=max(0,min(durationMS-1,ms))
    if slide == nil {playerLift()}
    else {seekAfter=frame_time()+0.08;pulse_at(seekAfter)}
}
func playerLift() {
    guard let target=seekTo else {return}
    seekTo=nil
    guard playing else {return}
    loadedFrame=0
    positionMS=target
    control("seek\t"+String(target))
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
    if row.first=="stereoOnly" {
        surround=false
        complain("3D Surround needs NumPy and the libmysofa headphone profile. Stereo is still available.")
        return
    }
    playback=row.first ?? "failed"
    if playing && row.count>=4 {
        positionMS=Int(row[1]) ?? 0;durationMS=Int(row[2]) ?? 0;videoFrame=Int(row[3]) ?? 0
        // A seek and a paused first frame can both publish a zero frame number.
        if row.last=="surface" {
            presentation.video=true
            if videoFrame != loadedFrame,let ticket=UInt32(exactly:videoFrame),gpu.surface(ticket) {loadedFrame=videoFrame}
            videoFrame=loadedFrame
        }
        else if row.last=="video" || videoFrame>0 {presentation.video=true}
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
private func outputOptions()->[MenuItem] {
    ["Stereo","3D Surround (Headphones)"].enumerated().map { i,title in
        let enabled=i==1
        return MenuItem(title,checked:surround==enabled) {
            guard surround != enabled else {return}
            surround=enabled
            loadedFrame=0
            control("output\t"+(enabled ? "surround":"stereo"))
        }
    }
}
private func playerOptions(_ r:Box) {
    titlePopup(r,[
        MenuItem("Open Link in Browser…"){importMedia("web")},
        MenuItem("Import Audio…"){importMedia("audio")},MenuItem("Import Video…"){importMedia("video")},.divider,
        MenuItem("Open Music Folder"){navigate("Music")},MenuItem("Open Videos Folder"){navigate("Videos")},
        MenuItem("Refresh Library"){refreshPlayer(rescan:true)},.divider,
        MenuItem("Audio Output",children:outputOptions()),
        MenuItem("Shuffle",checked:shuffle){shuffle.toggle()},
        MenuItem("Repeat",children:["Off","All","One"].enumerated().map{i,title in MenuItem(title,checked:loopMode==i){loopMode=i}}),
        MenuItem("Visualizer",enabled:!presentation.video,children:displays.enumerated().map{i,title in MenuItem(title,checked:visual==i){visual=i}})])
}
func controlCenterPlayer(_ r:Box) {
    let title=Box(r.x,r.y,r.w-96,r.h)
    if button(title,{openPage("player")}) {gpu.rect(title,ink,10,0.06)}
    let size=min(r.h-12,44)
    let cover=Box(r.x+10,r.cy-size/2,size,size)
    gpu.rect(cover,ink,5,0.09)
    let badge=Box(cover.cx-10,cover.cy-10,20,20)
    gpu.rect(badge,presentation.video ? 0x6855d9:0xf23659,5)
    symbol(presentation.video ? "player-video":"music",badge.cx,badge.cy,15,0xffffff)
    let left=cover.right+10
    if playing {
        gpu.text(gpu.fitted(shortTrack(song),title.right-left-4,13,face:.semibold),left,r.cy-8,13,ink,face:.semibold)
        gpu.text(mediaTime(positionMS)+" / "+mediaTime(durationMS),left,r.cy+9,11,ink,limit:title.right-left-4,alpha:0.75)
    } else {
        gpu.text("Music",left,r.cy,13,ink,face:.semibold)
    }
    func transport(_ index:Int,_ icon:String,_ run:@escaping ()->Void) {
        let hit=Box(title.right+30*index,r.cy-16,30,32)
        let enabled=index==1 || !playlist.isEmpty
        if enabled && button(hit,run) {gpu.rect(hit,ink,8,0.09)}
        gpu.icon("pk-"+icon,hit.cx,hit.cy,18,ink,enabled ? 1:0.34)
    }
    if playing {transport(0,"player-previous"){advanceTrack(-1)}}
    transport(1,playback=="playing" ? "player-pause":"play-solid"){
        if playlist.isEmpty {refreshPlayer()}
        if playlist.isEmpty {openPage("player")} else {togglePlay()}
    }
    transport(2,"player-next"){advanceTrack(1)}
}
func playerHeader()->WindowHeader {
    WindowHeader(title:song.isEmpty ? "Player":shortTrack(song),tools:[
        TitleTool("pk-player-previous","Previous",enabled:!playlist.isEmpty){_ in advanceTrack(-1)},
        TitleTool(playback=="playing" ? "pk-player-pause":"pk-play-solid","Play or pause",enabled:!playlist.isEmpty){_ in togglePlay()},
        TitleTool("pk-player-next","Next",enabled:!playlist.isEmpty){_ in advanceTrack(1)},
        TitleTool("pk-player-more","More"){playerOptions($0)}])
}
private var movingTrack:String?
private func moveTrack(_ item:String,by delta:Int) {
    guard let i=playlist.firstIndex(of:item),delta != 0,playlist.indices.contains(i+delta) else {return}
    manualOrder=true
    playlist.remove(at:i);playlist.insert(item,at:i+delta)
}
private func playerList(_ b:Box) {
    gpu.paint(b,colors.pane,9)
    gpu.text("Playlist",b.x+12,b.y+16,13,ink,true)
    trailing(String(playlist.count),b.right-14,b.y+16,62,12)
    let count=max(1,(b.h-32)/30)
    maxScroll=max(0,playlist.count-count)
    let start=min(scroll,maxScroll)
    for i in playlist.indices.dropFirst(start).prefix(count) {
        let item=playlist[i],row=b.child(5,31+(i-start)*30,b.w-10,29)
        let active=song==item,over=button(row){
            beginDrag(move:{movingTrack=item},click:{playTrack(item)},drop:{
                movingTrack=nil
                guard b.has(pointerX,pointerY),let index=playlist.firstIndex(of:item) else {return}
                let target=min(playlist.count-1,max(0,start+(pointerY-b.y-31)/30))
                moveTrack(item,by:target-index)
            },cancel:{movingTrack=nil})
        }
        if movingTrack != nil && over {gpu.rect(Box(row.x,pointerY<row.cy ? row.y:row.bottom-2,row.w,2),tint,1)}
        if active || over {gpu.rect(row,active ? tint:ink,6,active ? 0.17:0.05)}
        let movie=NativeVolume.videoTypes.contains(ending(item))
        gpu.icon(active && playing ? "control-wave":movie ? "pk-player-video":"pk-music",row.x+16,row.cy,15,active ? tint:muted)
        gpu.text(gpu.fitted(shortTrack(item),row.w-64,13),row.x+31,row.cy,13,ink,active)
        let more=row.child(row.w-33,0,28,29)
        symbol("player-more",more.cx,more.cy,18,muted)
        button(more){
            titlePopup(more,[MenuItem("Play"){playTrack(item)},MenuItem("Move Up",enabled:i>0){moveTrack(item,by:-1)},
                MenuItem("Move Down",enabled:i+1<playlist.count){moveTrack(item,by:1)},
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
                    "importing":"Importing…","failed":"Can’t play or import this item.","error":"Player is unavailable."][playback] ?? (playlist.isEmpty ? "Add files to Music or Videos":"Select a track or press Play")
        let width=min(332,r.w*42/100),cx=r.right-width/2-18
        let textWidth=r.w-width-52
        if levels.isEmpty || visual==2 {
            gpu.icon("player",r.right-40,r.cy,42,0xffffff,audio*0.85)
        } else {
            let w=max(3,min(13,width/levels.count)),height=min(max(22,r.h-28),136)
            for (i,level) in levels.enumerated() {
                let x=cx-levels.count*w/2+i*w
                let h=max(4,Int(Double(height)*sqrt(Double(min(100,max(0,level)))/100)*Double(audio)))
                let y=visual==1 ? r.cy-h/2:r.cy+height/2-h
                let color=blend(0x62e5fa,0xad91ff,Double(i)/Double(levels.count))
                gpu.rect(Box(x,y,max(2,w-2),h),color,min(4,h/2),audio)
            }
        }
        gpu.text(gpu.fitted(title,textWidth,16,face:.semibold),r.x+17,r.cy-10,16,0xffffff,true,alpha:audio)
        gpu.text(gpu.fitted(detail,textWidth,12),r.x+17,r.cy+12,12,0xbacde7,alpha:audio)
    }
    guard movie>0 && presentation.video else {return}
    if videoFrame>0,videoFrame != loadedFrame,let data=try? Data(contentsOf:URL(filePath:"/run/player/video"+String(videoFrame%3)),options:.alwaysMapped),data.count==960*540*3 {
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
    let amount=max(0,min(bar.w,bar.w*value/max(1,limit))),hit=bar.inset(-8)
    let hover=enabled && hit.has(pointerX,pointerY)
    let h=hover ? 6:4
    let line=Box(bar.x,bar.cy-h/2,bar.w,h)
    gpu.rect(line,color,h/2,0.24)
    if amount>0 {gpu.rect(line.child(0,0,amount,h),color,h/2)}
    if enabled {
        let radius=hover ? 7:5
        gpu.rect(Box(bar.x+amount-radius,bar.cy-radius,2*radius,2*radius),color,radius)
        slider(hit){change(max(0,min(bar.w,$0-8))*limit/bar.w)}
    }
}

private func playerButton(_ box:Box,_ label:String,_ icon:String,_ size:Int,_ color:Int,
                          enabled:Bool=true,selected:Bool?=nil,_ run:@escaping ()->Void) {
    let over=windowTool(box,"player."+label,label,enabled:enabled,checked:selected,pressable:true,run)
    let active=selected==true
    let accent=colors.accent("blue")
    let fg=active ? accent:color
    if over {gpu.rect(box.inset(1),fg,box.h/2,pointerDown ? 0.2:0.1)}
    gpu.icon("pk-"+icon,box.cx,box.cy,size,fg,enabled ? 1:0.36)
    if active {gpu.rect(Box(box.cx-2,box.bottom-5,4,4),accent,2)}
}

private func transport(_ body:Box,_ layout:PlayerLayout) {
    if seekTo != nil,frame_time()>=seekAfter {playerLift()}
    let pos=seekTo ?? positionMS,bar=layout.seek
    gpu.text(mediaTime(pos),bar.x-46,bar.cy,12,muted)
    trailing(mediaTime(durationMS),bar.right+46,bar.cy,46,12,muted)
    playerTrack(bar,pos,durationMS,tint,playing && durationMS>0,seek)

    let playBox=layout.play,enabled = !playlist.isEmpty && playback != "importing"
    func side(_ dx:Int)->Box {Box(playBox.cx+dx-17,playBox.cy-17,34,34)}
    let audio=layout.video<0.23,video=layout.video>0.77
    if audio {
        playerButton(side(-89),"Shuffle","player-shuffle",18,muted,selected:shuffle){shuffle.toggle()}
    }
    playerButton(side(-layout.spacing),"Previous","player-previous",21,ink,enabled:enabled){advanceTrack(-1)}
    let paused=playback != "playing"
    let over=windowTool(playBox,"player.play",paused ? "Play":"Pause",enabled:enabled,pressable:true,togglePlay)
    let face=over && pointerDown ? playBox.inset(2):playBox
    gpu.rect(face,colors.accent("blue"),face.w/2,enabled ? 1:0.44)
    if over {gpu.rect(face,0xffffff,face.w/2,0.12)}
    gpu.icon(paused ? "pk-play-solid":"pk-player-pause",face.cx,face.cy,face.w/2,0xffffff,enabled ? 1:0.6)
    playerButton(side(layout.spacing),"Next","player-next",21,ink,enabled:enabled){advanceTrack(1)}
    if audio {
        playerButton(side(89),["Repeat off","Repeat all","Repeat one"][loopMode],loopMode==2 ? "player-repeat-one":"player-repeat",18,muted,selected:loopMode != 0){loopMode=(loopMode+1)%3}
    } else if video {
        for delta in [-1,1] {
            let hit=side(delta*86),canSeek=playing && durationMS>0
            playerButton(hit,delta<0 ? "Back 10 seconds":"Forward 10 seconds",delta<0 ? "player-rewind":"player-forward",22,ink,enabled:canSeek){seek((seekTo ?? positionMS)+delta*10000)}
            gpu.text("10",hit.cx,hit.cy+1,9,canSeek ? ink:muted,true,center:true)
        }
    }
    let y=playBox.cy
    let stop=Box(body.x,y-16,32,32),canStop = !song.isEmpty || playback=="importing"
    if windowTool(stop,"player.stop","Stop",enabled:canStop,pressable:true,stopPlayer) {gpu.rect(stop,ink,18,0.08)}
    gpu.rect(stop.inset(11),ink,3,canStop ? 1:0.36)
    playerButton(stop.offset(33,0),"Mute",mutedPlayer || loudness==0 ? "speaker-off":"speaker-3",18,ink,selected:mutedPlayer){
        mutedPlayer.toggle();control("volume\t"+String(mutedPlayer ? 0:loudness))
    }
    if body.w>=454 {
        playerTrack(Box(body.x+75,y-2,min(70,body.w/2-194),4),mutedPlayer ? 0:loudness,100,tint,true){
            loudness=$0;mutedPlayer=false;control("volume\t"+String(loudness))
        }
    }
    let more=Box(body.right-32,y-16,32,32),queue=more.offset(-34,0)
    let extra=queue.offset(-34,0)
    if audio && body.w>=574 {
        if windowTool(extra,"player.visual","Visualizer, "+displays[visual],{visual=(visual+1)%3}) {
            gpu.rect(extra,ink,16,0.08)
        }
        gpu.icon("control-wave",extra.cx,y,18,visual==2 ? muted:ink)
    } else if video && body.w>=454 {
        let full=isFull("player")
        playerButton(extra,full ? "Exit Full Screen":"Full Screen",full ? "player-shrink":"player-expand",17,ink){toggleFull("player")}
    }
    if body.w>=574 || (audio && body.w>=496) {
        let wide=body.w>=574
        let pick=Box((wide ? extra:queue).x-(wide ? 81:74),y-15,wide ? 76:72,30)
        let label=surround ? "3D Surround":"Stereo"
        let over=windowTool(pick,"player.output","Audio Output, "+label){titlePopup(pick,outputOptions())}
        let color=surround ? (dark ? 0x71baff:0x0055b5):ink
        gpu.rect(pick.inset(2),color,8,over ? 0.14:surround ? 0.10:0.055)
        gpu.text(surround ? "3D":"Stereo",pick.cx-8,y,12,color,center:true,face:.medium)
        symbol("down",pick.right-15,y,11,color)
    }
    playerButton(queue,"Playlist","player-queue",20,ink,selected:presentation.list){presentation.list.toggle()}
    playerButton(more,"More","player-more",21,ink){playerOptions(more)}
}

private var instantPlayer:Bool {on("reduceMotion") || on("lowPower")}
func playerFrame(_ box:Box,in work:Box,opening:Bool)->Box {
    presentation.frame(box,in:work,opening:opening,at:frame_time(),still:instantPlayer)
}

func playerWindow(_ b:Box) {
    let title=presentation.video && !song.isEmpty ? shortTrack(song):"Player"
    gpu.text(gpu.fitted(title,b.w-168,15,face:.semibold),b.cx,b.y+24,15,ink,true,center:true)
    let body=b.child(10,53,b.w-20,b.h-63),now=frame_time()
    let (layout,moving)=presentation.layout(body,at:now,still:instantPlayer)
    if moving {pulse_at(now+0.016)}
    playerViewport(layout)
    if layout.list.h>=42 {
        gpu.clipped(layout.list){playerList(layout.list)}
    }
    transport(body,layout)
}

extension WidgetSurface {
    func nowPlaying() {
        let active=sample || playing
        let duration=sample ? 216000:durationMS,position=sample ? 84000:positionMS
        let color=night ? 0xff78aa:0xd53569
        type("Now Playing",28,42,28,.bold)
        let tile=layout.rect(28,90,116,116)
        gpu.gradient(tile,size(24),Color(0xb755d4),Color(0xf45286),Color(0xf08752))
        symbol(!sample && presentation.video ? "player-video":"music",tile.cx,tile.cy,size(58),0xffffff)
        let title=sample ? "Coastal Walk":widgetTrack
        lineText(title,172,110,395,29,.semibold)
        if active {
            meter(172,151,400,8,Double(position)/Double(max(1,duration)),color)
            type(mediaTime(position),172,191,22,.medium,dim)
            type(mediaTime(duration),572,191,22,.medium,dim,2)
            for i in 0..<3 {
                let box=layout.rect(148+i*106,214,94,82)
                let name=i==0 ? "player-previous":i==2 ? "player-next":sample || playback=="playing" ? "player-pause":"play-solid"
                if !sample && control(box,{if i==1 {togglePlay()} else {advanceTrack(i-1)}}) {gpu.rect(box,fg,size(18),0.1)}
                symbol(name,box.cx,box.cy,size(i==1 ? 48:38),color)
            }
        } else {
            type("Choose a track in Player",172,168,24,.regular,dim)
            rule(239);footer("Open Player",272){openPage("player")}
        }
    }
}
