import PacificNativeKit
import FoundationEssentials
import Glibc

private var playlist=[String](),song="",playback="stopped",levels=[Int]()
private let library=PlayerLibrary("/run/native-data")
private let rooms=readRows("icons/rooms.tsv").filter{$0.count>2 && !$0[0].hasPrefix("#")}.map{(key:$0[0],title:$0[1])}
private var room:(key:String,title:String)? {rooms.first{$0.key==library.settings.room}}
private var outputCommand:String {"output\t"+(room?.key ?? "stereo")}
private var showMovies=false,showArt=false,hasVideo=false
private var artStatus="",peaks=[0,0],panelIndex=0,controlsChanged=false
private var loudness:Int {
    get {library.settings.volume}
    set {library.settings.volume=newValue;saveSettings()}
}
private var visual:Int {
    get {library.settings.visual}
    set {library.settings.visual=newValue;saveSettings()}
}
private func saveSettings() {
    controlsChanged=slide != nil
    if !controlsChanged {
        do {try library.save()} catch {complain("Player couldn’t save these settings. They’ll last for this session.")}
    }
}
private func editQueue(_ edit:(inout PlayerQueue)->Void)->Bool {
    let previous=library.queue
    edit(&library.queue)
    do {try library.save(playlist:true);return true}
    catch {
        library.queue=previous
        complain("Couldn’t save the playlist. Check free space or reopen your session if another session changed it.")
        return false
    }
}
private var mixCommand:String {"mix\t"+library.settings.mix.map(String.init).joined(separator:"\t")}
private var durationMS=0,positionMS=0,videoFrame=0,loadedFrame=0
private var presentation=PlayerTransition()
private var shuffle=false,loopMode=0,mutedPlayer=false
private var seekTo:Int?,seekAfter=0.0
private let displays=["Levels","Wave","Dots","Off"]
var playerActive:Bool {playing || playback=="waiting"}
var widgetTrack:String {playerActive ? shortTrack(song):"Nothing playing"}
private var playing:Bool {playback=="playing" || playback=="paused"}
private var showsPause:Bool {playerActive && playback != "paused"}
private var currentTrack:Int {playlist.firstIndex(of:song) ?? 0}
private func shortTrack(_ path:String)->String {library.queue.links[path] ?? String(path.split(separator:"/").last ?? "")}
func refreshPlayer(rescan:Bool=false) {
    if rescan {refreshSharedMedia()}
    var available=[String]()
    for folder in ["Music","Videos"] {
        available+=volume.tracks(in:folder).map{folder+"/"+$0}
        available+=sharedTracks(folder)
    }
    if !otherShown && OtherPlace.has(song) {stopPlayer()}
    playlist=library.queue.visible(available)
}
private func control(_ text:String) {
    if !sendRecord("player",text) {playback="error"}
}
private func playTrack(_ item:String) {if let n=playlist.firstIndex(of:item) {play(n)}}
private func play(_ index:Int) {
    guard playlist.indices.contains(index) else {return}
    let item=playlist[index]
    if library.queue.links[item] != nil {
        guard let url=YouTubeMusic.track(item) else {return}
        stopPlayer();song=item
        applicationRequest("link",url)
        return
    }
    showArt=false;artStatus="";hasVideo=false;peaks=[0,0]
    song=item;playback="waiting";positionMS=0;durationMS=0;videoFrame=0;loadedFrame=0;seekTo=nil;levels=[]
    gpu.dropVideo()
    let kind=String(song.split(separator:".").last ?? "").lowercased()
    let route=["mp4","m4v","mov","mkv","webm"].contains(kind) && player_surface_open() != 0 ? "playVideo":"play"
    control(mixCommand+"\u{1e}"+outputCommand+"\u{1e}volume\t"+String(mutedPlayer ? 0:loudness)+"\u{1e}"+route+"\t"+song)
}
func playerAccepts(_ path:String)->Bool {
    let shared=OtherPlace.has(path)
    guard !shared || otherShown else {return false}
    let inner=shared ? OtherPlace.inner(path):path
    return ["Music","Videos"].contains(NativeVolume.parent(inner)) && NativeVolume.media(NativeVolume.name(inner))
}
func playInPlayer(_ key:String) {
    openPage("player")
    if library.queue.removed.contains(key),editQueue({$0.removed.remove(key)}) {refreshPlayer()}
    if let i=playlist.firstIndex(of:key) {play(i)} else {complain("Player couldn’t read this item.")}
}
func stopPlayer() {
    presentation.video=false;playback="stopped";showMovies=false;hasVideo=false;showArt=false;artStatus="";peaks=[0,0]
    control("stop");song="";seekTo=nil;durationMS=0;positionMS=0;videoFrame=0;loadedFrame=0;levels=[];gpu.dropVideo()
}
private func advanceTrack(_ delta:Int,automatic:Bool=false) {
    guard !playlist.isEmpty else {return}
    let i=currentTrack
    if automatic && loopMode==2 {play(i);return}
    // A local song ending must never launch a browser.
    let candidates=playlist.indices.filter{!automatic || library.queue.links[playlist[$0]]==nil}
    if shuffle,let next=candidates.filter({$0 != i}).randomElement() {play(next);return}
    if let next=delta>0 ? candidates.first(where:{$0>i}):candidates.last(where:{$0<i}) {play(next)}
    else if !automatic || loopMode==1,let first=delta>0 ? candidates.first:candidates.last {play(first)}
}
private func togglePlay() {
    if playerActive {control(showsPause ? "pause":"resume")} else {play(currentTrack)}
}
private func seek(_ ms:Int) {
    guard playing,durationMS>0 else {return}
    seekTo=max(0,min(durationMS-1,ms))
    if slide == nil {playerLift()}
    else if hasVideo {seekAfter=frame_time()+0.08;pulse_at(seekAfter)}
}
func playerLift() {
    if controlsChanged && slide==nil {saveSettings()}
    guard let target=seekTo else {return}
    seekTo=nil
    guard playing else {return}
    if hasVideo {loadedFrame=0}
    positionMS=target
    control("seek\t"+String(target)+(showArt && loadedFrame==0 ? "\u{1e}cover":""))
}
private var pictureAction:String {
    hasVideo ? (showMovies ? "Hide Video":"Show Video"):(showArt ? "Hide Cover":"Show Cover")
}
private func togglePicture() {
    guard playing else {return}
    if hasVideo {showMovies.toggle();presentation.video=showMovies}
    else {
        showArt.toggle();artStatus=""
        if showArt && loadedFrame==0 {artStatus="Looking for cover art…";control("cover")}
        presentation.video=showArt && loadedFrame>0
    }
    dirty()
}
func playerKey(_ key:Int32,_ code:Int32)->Bool {
    if playerSearchKey(key,code,command:false) {return true}
    if key==0xff1b && presentation.search {closeMusicSearch();return true}
    switch key {
    case 32:togglePlay()
    case 118:togglePicture()
    case 109:openPanel(1)
    case 116:openPanel(2)
    case 121:searchMusic()
    case 0xff1b where panelIndex != 0:openPanel(0)
    case 0xff51:seek((seekTo ?? positionMS)-10000)
    case 0xff53:seek((seekTo ?? positionMS)+10000)
    case 0xff52,0xff54:loudness=max(0,min(100,loudness+(key==0xff52 ? 5:-5)));mutedPlayer=false;control("volume\t"+String(loudness))
    default:return false
    }
    dirty();return true
}
func receivePlayer() {
    let row=readRows("/run/player/status").first ?? []
    if row.first=="noMixer" {complain("The Player mixer is unavailable in this installation.");return}
    if row.first=="stereoOnly" {
        library.settings.room=nil
        complain("3D Surround needs NumPy and the libmysofa headphone profile. Stereo is still available.")
        return
    }
    if (song.isEmpty || library.queue.links[song] != nil) && ["playing","paused","ended"].contains(row.first ?? "") {return}
    playback=row.first ?? "failed"
    if playing && row.count>=4 {
        positionMS=Int(row[1]) ?? 0;durationMS=Int(row[2]) ?? 0;videoFrame=Int(row[3]) ?? 0
        // A seek and a paused first frame can both publish a zero frame number.
        if row.last=="surface" {
            hasVideo=true
            if videoFrame != loadedFrame,let ticket=UInt32(exactly:videoFrame),gpu.surface(ticket) {loadedFrame=videoFrame}
            videoFrame=loadedFrame
        }
        else {hasVideo=row.last=="video" || videoFrame>0}
        if showArt && !hasVideo && loadedFrame==0 {
            if row.contains("cover"),loadPicture("/run/player/cover") {loadedFrame=1;artStatus=""}
            if row.contains("noArt") {artStatus="No embedded cover art";showArt=false}
        }
        presentation.video=hasVideo ? showMovies:showArt && loadedFrame>0
        if let lr=row.first(where:{$0.hasPrefix("LR")}) {
            let values=lr.dropFirst(2).split(separator:",").compactMap{Int($0)}
            if values.count==2 {peaks=values.map{min(100,max(0,$0))}}
        }
        levels=row.dropFirst(4).compactMap{Int($0)}
        return
    }
    gpu.dropVideo();videoFrame=0;loadedFrame=0;levels=[];hasVideo=false;showArt=false;artStatus="";peaks=[0,0]
    if playback=="ended",(stack+stashed).contains("player") {
        advanceTrack(1,automatic:true)
        if playback=="waiting" {return}
    }
    else if playback=="imported",row.count==2 {
        if library.queue.removed.contains(row[1]) {_=editQueue{$0.removed.remove(row[1])}}
        refreshPlayer();song=row[1];positionMS=0;durationMS=0
    }
    else if playback=="missingDownloader" {complain("Import requires the optional Arch package yt-dlp. Open the link in your browser to watch online.")}
    presentation.video=false
}
private func mediaTime(_ ms:Int)->String {
    let t=ms/1000
    return String(t/60)+":"+(t%60<10 ? "0":"")+String(t%60)
}
private var musicQuery=NameEntry("")
private let music=PlayerSearch()
func receiveMusic() {if presentation.results {music.receive()}}
private func saveResult(_ item:MusicResult) {
    let url=item.url
    if library.queue.links[url]==nil && !editQueue({q in
        q.arrange(playlist);q.order.append(url);q.links[url]=item.title
    }) {return}
    refreshPlayer();scroll=playlist.firstIndex(of:url) ?? 0
}
func searchMusic() {
    panelIndex=0;presentation.search=true
    leaveControls();focusField="playerSearch";musicQuery.selected=true;dirty()
}
func closeMusicSearch() {
    if presentation.results {music.clear();presentation.results=false}
    presentation.search=false
    if focusField=="playerSearch" {focusField=""}
    musicQuery=NameEntry("");dirty()
}
private func toggleMusicSearch() {
    if presentation.search {closeMusicSearch()} else {searchMusic()}
}
private func submitMusicSearch() {
    guard let query=YouTubeMusic.search(musicQuery.value) else {beep();return}
    presentation.results=true;music.submit(query);focusField="playerSearch"
}
func playerSearchKey(_ key:Int32,_ code:Int32,command:Bool)->Bool {
    guard presentation.search,focusField=="playerSearch" else {return false}
    if command && ![46,97,99,118,120,0xff08,0xff51,0xff53].contains(key) {return false}
    if presentation.results && (key==0xff52 || key==0xff54) {music.step(key==0xff52 ? -1:1);dirty();return true}
    if key==0xff09 || key==0xfe20 {focusField="";_=controlKey(0xffc4);return true}
    var text=command && key==118 ? pasteboard:""
    let before=musicQuery.value
    let step=musicQuery.press(key,code,command:command,shift:shift_pressed() != 0,clipboard:&text)
    if command && (key==99 || key==120) && !text.isEmpty {pasteboard=text}
    if before != musicQuery.value && presentation.results {music.clear();presentation.results=false}
    if step == .cancel {closeMusicSearch()}
    if step == .accept {submitMusicSearch()}
    dirty();return true
}
private var searchField:Box?
private func musicSearchBar(_ clip:Box) {
    let b=Box(clip.x,min(clip.y,clip.bottom-48),clip.w,48)
    let field=b.child(119,10,b.w-250,28),go=b.child(b.w-122,10,82,28),close=b.child(b.w-34,10,28,28)
    let active=page=="player" && focusField=="playerSearch" && overlay.isEmpty && !asking
    let blue=colors.accent("blue")
    gpu.clipped(clip) {
        gpu.paint(clip,colors.pane,library.settings.rounded ? 10:2)
        gpu.text("YouTube Music",b.x+12,b.cy,13,ink,face:.semibold)
        card(field,7,colors.field.rgb,active ? blue:colors.keyline.rgb)
        if active {gpu.outline(field.inset(-1),8,blue,0.45)}
        symbol("search",field.x+15,field.cy,15,muted)
        let area=field.child(25,1,field.w-32,26)
        if musicQuery.value.isEmpty {gpu.text("Song, artist or album",area.x+4,area.cy,13,muted,limit:area.w-5)}
        let from=drawEntry(musicQuery,area,13,active:active)
        let valid=YouTubeMusic.search(musicQuery.value) != nil
        let live=presentation.search && clip.h>=40
        if live {
            searchField=field
            controlButton(field,ControlID(windowScope("player"),"entry"),.textField,"Search YouTube Music"){
                focusField="playerSearch"
                func move(_ x:Int,_ extend:Bool) {musicQuery.move(gpu.column(musicQuery.value,x-area.x-3+from,13),extend:extend)}
                move(pointerX,shift_pressed() != 0);slide={move($0,true)}
            }
            hits[hits.count-1].pointer="text"
        }
        let over=live && windowTool(go,"player.search","Search YouTube",enabled:valid,submitMusicSearch)
        gpu.rect(go,blue,7,valid ? 1:0.45)
        if over {gpu.rect(go,0,7,0.1)}
        gpu.text("Search",go.cx,go.cy,12,0xffffff,center:true,face:.semibold)
        if live && windowTool(close,"player.closeSearch","Close search",closeMusicSearch) {gpu.rect(close.inset(3),ink,11,0.09)}
        symbol("close",close.cx,close.cy,16,muted)
        if presentation.results && clip.h>48 {
            music.draw(clip.child(0,48,clip.w,clip.h-48),saved:library.queue.links,add:saveResult)
        }
    }
}
private func labelSong(_ url:String) {
    let old=library.queue.links[url]
    showPrompt(old==nil ? "Add to Playlist":"Rename Link","YouTube Music opens in your browser. Player keeps the title and link on this device.",old==nil ? "Add":"Save",old ?? "",over:"player",label:"Song title"){text in
        let name=text.split(whereSeparator:\.isWhitespace).joined(separator:" ")
        guard !name.isEmpty,name.utf8.count<=220 else {return "Enter a short title."}
        guard editQueue({q in
            if old==nil {q.arrange(playlist);q.order.append(url)}
            q.links[url]=name
        }) else {return nil}
        refreshPlayer();openPanel(0)
        scroll=playlist.firstIndex(of:url) ?? 0
        return nil
    }
}
func pastePlayerLink() {
    guard let url=YouTubeMusic.track(pasteboard) else {addLink();return}
    if library.queue.links[url] != nil {
        openPanel(0);scroll=playlist.firstIndex(of:url) ?? 0
        complain("This song is already in the playlist.")
    } else {labelSong(url)}
}
private func addLink() {
    showPrompt("Add YouTube Music Link","Paste a YouTube Music or YouTube song link. You can name it on the next screen.","Next","",over:"player",label:"HTTPS link"){text in
        guard let url=YouTubeMusic.track(text) else {return "Paste a link to one song or video."}
        guard library.queue.links[url]==nil else {return "This song is already in the playlist."}
        labelSong(url);return nil
    }
}
private func openPanel(_ index:Int) {
    if presentation.search {closeMusicSearch()}
    panelIndex=index;presentation.list=true;scroll=0;dirty()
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
    func choice(_ title:String,_ key:String?)->MenuItem {
        MenuItem(title,checked:room?.key==key) {
            guard room?.key != key else {return}
            library.settings.room=key;saveSettings()
            if hasVideo {loadedFrame=0}
            control(outputCommand)
        }
    }
    return [choice("Stereo",nil),.divider,MenuItem("3D Surround for Headphones",enabled:false)]+rooms.map{choice($0.title,$0.key)}
}
private func togglePlaylist() {
    let visible=presentation.list
    if presentation.search {closeMusicSearch()}
    presentation.list = !visible
}
private var visualChoices:[MenuItem] {
    displays.enumerated().map{i,title in MenuItem(title,checked:visual==i){visual=i}}
}
private var pictureItem:MenuItem {MenuItem(pictureAction,"V",enabled:playing,action:togglePicture)}
private var libraryItems:[MenuItem] {
    [MenuItem("Search YouTube Music…","⌘F",action:searchMusic),MenuItem("Add YouTube Music Link…",action:addLink)]
}
func playerContext(_ x:Int,_ y:Int) {
    func show(_ items:[MenuItem]) {overlay="";titlePopup(Box(x,y,1,1),items)}
    if let field=searchField,field.has(x,y) {
        focusField="playerSearch"
        func edit(_ label:String,_ hint:String,_ key:Int32,_ enabled:Bool)->MenuItem {
            MenuItem(label,hint,enabled:enabled){_=playerSearchKey(key,0,command:true)}
        }
        let some = !musicQuery.range.isEmpty
        show([edit("Cut","⌘X",120,some),edit("Copy","⌘C",99,some),edit("Paste","⌘V",118,!pasteboard.isEmpty),
              edit("Select All","⌘A",97,!musicQuery.value.isEmpty)])
        return
    }
    if presentation.results,lastLayout?.search.has(x,y)==true,let result=music.result(x,y) {
        show([MenuItem("Add to Playlist",enabled:library.queue.links[result.url]==nil){saveResult(result)},
              MenuItem("Copy Link"){pasteboard=result.url},MenuItem("Copy Title"){pasteboard=result.title}]);return
    }
    if let (_,item)=trackAreas.last(where:{$0.0.has(x,y)}) {show(trackActions(item));return}
    if lastLayout?.list.has(x,y)==true && panelIndex==0 {
        show(libraryItems+[.divider,MenuItem("Refresh Library"){refreshPlayer(rescan:true)},MenuItem("Open Music Folder"){navigate("Music")}])
        return
    }
    let playItem=MenuItem(showsPause ? "Pause":"Play","Space",enabled:!playlist.isEmpty && playback != "importing",action:togglePlay)
    let themes=MenuItem("Themes","T"){openPanel(2)}
    if lastLayout?.stage.has(x,y)==true {
        if presentation.video {
            show([pictureItem,MenuItem(isFull("player") ? "Exit Full Screen":"Full Screen"){toggleFull("player")},.divider,playItem])
        } else {
            show([playItem,pictureItem,.divider,MenuItem("Visualizer",children:visualChoices),themes])
        }
        return
    }
    show([playItem,MenuItem("Previous Track",enabled:!playlist.isEmpty){advanceTrack(-1)},
          MenuItem("Next Track",enabled:!playlist.isEmpty){advanceTrack(1)},.divider,
          MenuItem(mutedPlayer ? "Unmute":"Mute",action:toggleMute),MenuItem("Audio Output",children:outputOptions()),
          MenuItem("Mixer","M"){openPanel(1)},.divider,
          MenuItem(presentation.list ? "Hide Playlist":"Show Playlist",action:togglePlaylist),themes]+libraryItems)
}
private func playerOptions(_ r:Box) {
    titlePopup(r,libraryItems+[.divider,
        pictureItem,MenuItem("Mixer","M"){openPanel(1)},MenuItem("Themes","T"){openPanel(2)},.divider,
        MenuItem("Open Link in Browser…"){importMedia("web")},
        MenuItem("Import Audio…"){importMedia("audio")},MenuItem("Import Video…"){importMedia("video")},.divider,
        MenuItem("Open Music Folder"){navigate("Music")},MenuItem("Open Videos Folder"){navigate("Videos")},
        MenuItem("Refresh Library"){refreshPlayer(rescan:true)},
        MenuItem("Restore Removed Tracks",enabled:!library.queue.removed.isEmpty){
            if editQueue({$0.removed.removeAll()}) {refreshPlayer(rescan:true)}
        },.divider,
        MenuItem("Audio Output",children:outputOptions()),
        MenuItem("Shuffle",checked:shuffle){shuffle.toggle()},
        MenuItem("Repeat",children:["Off","All","One"].enumerated().map{i,title in MenuItem(title,checked:loopMode==i){loopMode=i}}),
        MenuItem("Visualizer",enabled:!presentation.video,children:visualChoices)])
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
    if playerActive {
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
    if playerActive {transport(0,"player-previous"){advanceTrack(-1)}}
    transport(1,showsPause ? "player-pause":"play-solid"){
        if playlist.isEmpty {refreshPlayer()}
        if playlist.isEmpty {openPage("player")} else {togglePlay()}
    }
    transport(2,"player-next"){advanceTrack(1)}
}
func playerHeader()->WindowHeader {
    WindowHeader(title:song.isEmpty ? "Player":shortTrack(song),tools:[
        TitleTool("pk-player-previous","Previous",enabled:!playlist.isEmpty){_ in advanceTrack(-1)},
        TitleTool(showsPause ? "pk-player-pause":"pk-play-solid","Play or pause",enabled:!playlist.isEmpty){_ in togglePlay()},
        TitleTool("pk-player-next","Next",enabled:!playlist.isEmpty){_ in advanceTrack(1)},
        TitleTool("pk-search","Search YouTube Music",selected:presentation.search,pressable:true){_ in toggleMusicSearch()},
        TitleTool("pk-player-video",pictureAction,enabled:playing,selected:presentation.video){_ in togglePicture()},
        TitleTool("pk-player-more","More"){playerOptions($0)}])
}
private var movingTrack:String?
private func moveTrack(_ item:String,by delta:Int) {
    guard let i=playlist.firstIndex(of:item),delta != 0,playlist.indices.contains(i+delta) else {return}
    var next=playlist
    next.remove(at:i);next.insert(item,at:i+delta)
    if editQueue({$0.arrange(next)}) {playlist=next}
}
private var playerAccent:Int {
    let c=library.settings.palette[2]
    let light=MenuColors.luminance(c)>0.25
    return blend(c,dark ? 0xffffff:0x000000,dark ? (light ? 0.18:0.56):(light ? 0.47:0.16))
}
private func playerPill(_ box:Box,_ label:String,active:Bool=false,icon:String?=nil,key:String?=nil,_ action:@escaping ()->Void) {
    let over=windowTool(box,"player."+(key ?? label),label,checked:active,pressable:true,action)
    let color=active ? (dark ? 0x86c5ff:0x0053ad):ink
    gpu.rect(box,active ? colors.accent("blue"):ink,7,active ? 0.17:over ? 0.12:0.055)
    if let icon {symbol(icon,box.x+14,box.cy,14,color)}
    gpu.text(label,box.cx+(icon==nil ? 0:9),box.cy,12,color,center:true,face:active ? .semibold:.medium)
}
private func playerPane(_ b:Box,_ count:String) {
    gpu.paint(b,colors.pane,library.settings.rounded ? 10:2)
    gpu.rect(b,library.settings.palette[0],library.settings.rounded ? 10:2,dark ? 0.13:0.045)
    var x=b.x+6
    for (i,label) in [count,"Mixer","Themes"].enumerated() {
        let w=max(56,gpu.measure(label,12,face:.semibold)+(b.w<550 ? 12:20))
        playerPill(Box(x,b.y+4,w,24),label,active:i==panelIndex){openPanel(i)}
        x+=w+4
    }
    if panelIndex==0 {
        playerPill(b.child(b.w-233,4,134,24),"YouTube Music",active:presentation.search,icon:"search",toggleMusicSearch)
        playerPill(b.child(b.w-94,4,88,24),"Add Link",icon:"plus",addLink)
        return
    }
    maxScroll=0
    let height=min(b.h-34,192)
    let area=b.child(12,33+max(0,(b.h-34-height)/2),b.w-24,height)
    if panelIndex==1 {
        playerPill(b.child(b.w-171,4,86,24),mutedPlayer ? "Unmute":"Mute",active:mutedPlayer,toggleMute)
        playerPill(b.child(b.w-80,4,74,24),"Reset EQ"){
            library.settings.mix=[0,0,0,0];control(mixCommand);saveSettings()
        }
        if height>=99 {playerMixer(area)}
    } else {
        if let saved=library.settings.custom {
            playerPill(b.child(b.w-277,4,77,24),"Custom",active:saved==library.settings.palette){library.settings.palette=saved;saveSettings()}
        }
        playerPill(b.child(b.w-195,4,109,24),library.settings.rounded ? "Rounded":"Square"){
            library.settings.rounded.toggle();saveSettings()
        }
        playerPill(b.child(b.w-81,4,75,24),"Reset"){
            library.settings.palette=PlayerSettings.themes[0].1;library.settings.rounded=true;visual=0
        }
        if height>=99 {playerThemes(area)}
    }
    if height<99 {gpu.text("Make the window taller to see all controls.",b.cx,b.y+50,12,muted,center:true)}
}
private func toggleMute() {
    mutedPlayer.toggle();control("volume\t"+String(mutedPlayer ? 0:loudness))
}
private func playerMixer(_ b:Box) {
    let col=(b.w-28)/2,dy=b.h/3
    func strip(_ index:Int,_ title:String,_ value:Int,_ limit:Int,_ reading:String,_ change:@escaping (Int)->Void) {
        let x=index<3 ? b.x:b.right-col,y=b.y+dy/2+(index%3)*dy
        let line=Box(x+66,y-2,col-118,4)
        gpu.text(title,x,y,12,ink,face:.medium)
        if index>0 {gpu.rect(Box(line.cx,y-7,1,14),muted,0,0.55)}
        playerTrack(line,value,limit,playerAccent,true,change)
        let field=Box(x+col-44,y-12,44,24)
        let over=windowTool(field,"player.value.\(index)",title+", "+reading){
            let offset=index==0 ? 0:limit/2
            showPrompt(title,"Enter a value from "+String(-offset)+" to "+String(limit-offset)+".","Apply",String(value-offset),over:"player",label:title){s in
                guard let n=Int(s),(-offset...limit-offset).contains(n) else {return "Choose a value in range."}
                change(n+offset);return nil
            }
        }
        gpu.rect(field,ink,5,over ? 0.12:0.045)
        gpu.text(reading,field.cx,y,11,ink,center:true,face:.medium)
    }
    strip(0,"Master",loudness,100,"\(loudness)%"){loudness=$0;mutedPlayer=false;control("volume\t"+String(loudness))}
    let pan=library.settings.mix[0]
    func mix(_ i:Int,_ n:Int) {
        library.settings.mix[i]=n;control(mixCommand);saveSettings()
    }
    strip(1,"Balance",pan+100,200,pan==0 ? "C":(pan<0 ? "L":"R")+String(abs(pan))){mix(0,$0-100)}
    for (i,name) in ["Bass","Mid","Treble"].enumerated() {
        let db=library.settings.mix[i+1]
        strip(i+3,name,db+12,24,(db>0 ? "+":"")+String(db)+" dB"){mix(i+1,$0-12)}
    }
    for i in 0...1 {
        let y=b.y+dy*2+dy/2-6+i*12
        gpu.text(i==0 ? "L":"R",b.x,y,10,muted,true)
        let count=max(1,(col-18)/6)
        for j in 0..<count {
            let lit=playback=="playing" && !mutedPlayer && j*100<peaks[i]*count
            let c=j*100>=count*93 ? 0xf35a51:j*100>=count*76 ? 0xeab443:0x2dbd85
            gpu.rect(Box(b.x+17+j*6,y-3,5,6),lit ? c:muted,1,lit ? 1:0.18)
        }
    }
}
private func playerThemes(_ b:Box) {
    let themes=PlayerSettings.themes,dy=b.h/3,w=(b.w+6)/themes.count
    let palette=library.settings.palette
    for (i,theme) in themes.enumerated() {
        let box=b.child(i*w,dy/2-13,w-6,26)
        let active=palette==theme.1
        let over=windowTool(box,"player.theme.\(i)",theme.0,checked:active,pressable:true){
            library.settings.palette=theme.1;saveSettings()
        }
        gpu.gradient(box,6,Color(theme.1[0]),Color(blend(theme.1[0],theme.1[1],0.5)),Color(theme.1[1]))
        let fg=MenuColors.luminance(theme.1[0])>0.179 ? 0x101010:0xffffff
        gpu.text(theme.0,box.cx,box.cy,12,fg,center:true,face:.medium)
        if over || active {gpu.outline(box.inset(-2),8,active ? colors.accent("blue"):muted)}
    }
    let step=b.w/4
    for (i,label) in ["Backdrop","Gradient","Meter start","Meter end"].enumerated() {
        let box=b.child(i*step,dy+dy/2-13,step-5,26)
        if windowTool(box,"player.color.\(i)",label,{choosePlayerColor(i,palette[i])}) {gpu.rect(box,ink,6,0.08)}
        let well=box.child(6,4,18,18)
        gpu.rect(well,palette[i],5);gpu.outline(well,5,ink,0.22)
        gpu.text(label,well.right+7,box.cy,12,ink)
    }
    gpu.text("Visualizer",b.x+4,b.y+2*dy+dy/2,12,muted)
    let size=(b.w-86)/displays.count
    for (i,name) in displays.enumerated() {
        playerPill(b.child(86+size*i,2*dy+dy/2-12,size-5,24),name,active:visual==i){visual=i}
    }
}
func setPlayerColor(_ i:Int,_ color:Int) {
    library.settings.palette[i]=color;library.settings.custom=library.settings.palette;saveSettings()
}

private var trackAreas=[(Box,String)](),lastLayout:PlayerLayout?
private func trackActions(_ item:String)->[MenuItem] {
    guard let i=playlist.firstIndex(of:item) else {return []}
    let online=library.queue.links[item] != nil
    var actions=[MenuItem(online ? "Open in YouTube Music":"Play"){playTrack(item)}]
    if online {actions += [MenuItem("Copy Link"){pasteboard=item},MenuItem("Rename Link…"){labelSong(item)}]}
    else {actions.append(MenuItem("Copy Track Name"){pasteboard=shortTrack(item)})}
    actions += [MenuItem("Move Up",enabled:i>0){moveTrack(item,by:-1)},
        MenuItem("Move Down",enabled:i+1<playlist.count){moveTrack(item,by:1)},
        MenuItem("Remove from Playlist"){
            if editQueue({$0.remove(item)}) {if song==item {stopPlayer()};playlist.removeAll{$0==item}}
        }]
    return actions
}
private func playerList(_ b:Box) {
    let countLabel="Playlist  "+String(playlist.count)
    playerPane(b,countLabel)
    if panelIndex != 0 {return}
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
        trackAreas.append((row.intersection(b),item))
        if movingTrack != nil && over {gpu.rect(Box(row.x,pointerY<row.cy ? row.y:row.bottom-2,row.w,2),tint,1)}
        if active || over {gpu.rect(row,active ? tint:ink,6,active ? 0.17:0.05)}
        let online=library.queue.links[item] != nil
        let movie=NativeVolume.videoTypes.contains(ending(item))
        gpu.icon(active && playing ? "control-wave":(online || movie) ? "pk-player-video":"pk-music",row.x+16,row.cy,15,active ? tint:muted)
        gpu.text(gpu.fitted(shortTrack(item),row.w-(online ? 182:64),13),row.x+31,row.cy,13,ink,active)
        if online {gpu.text("YouTube Music ↗",row.right-144,row.cy,12,muted)}
        let more=row.child(row.w-33,0,28,29)
        symbol("player-more",more.cx,more.cy,18,muted)
        windowTool(more,"player.row.\(i)","Options for "+shortTrack(item)){
            titlePopup(more,trackActions(item))
        }
    }
    if playlist.isEmpty && b.h>=60 {
        gpu.text("Add a YouTube Music link or put files in Music or Videos",b.cx,b.cy+14,13,muted,center:true)
    }
    scrollIndicator(b,start,maxScroll,inside:true){scroll=$0}
}

private func loadPicture(_ path:String)->Bool {
    guard let data=try? Data(contentsOf:URL(filePath:path),options:.alwaysMapped),data.count==960*540*3 else {return false}
    data.withUnsafeBytes{buffer in if let address=buffer.baseAddress {gpu.video(address)}}
    return true
}
private func playerViewport(_ layout:PlayerLayout) {
    let r=layout.stage
    let movie=Float(layout.video),audio=1-movie
    let palette=library.settings.palette,corner=library.settings.rounded ? 11:2
    gpu.rect(r,0x07080b,corner)
    if audio>0 {
        gpu.gradient(r,corner,Color(palette[0]),Color(blend(palette[0],palette[1],0.48)),Color(palette[1]))
        let fg=MenuColors.luminance(blend(palette[0],palette[1],0.27))>0.179 ? 0x080c15:0xffffff
        gpu.rect(r,0x07080b,corner,movie)
        let title=song.isEmpty ? "Player":shortTrack(song)
        let detail:String
        if library.queue.links[song] != nil {detail="YouTube Music · Opens in browser"}
        else if !artStatus.isEmpty {detail=artStatus}
        else if hasVideo {detail=playback=="paused" ? "Paused · Press V to show video":"Video hidden · Press V to show"}
        else {detail=["waiting":"Opening…","playing":"Playing","paused":"Paused","ended":"Finished","imported":"Imported",
                    "importing":"Importing…","failed":"Can’t play or import this item.","error":"Player is unavailable."][playback] ?? (playlist.isEmpty ? "Add files to Music or Videos":"Select a track or press Play")}
        let width=min(332,r.w*42/100),cx=r.right-width/2-18
        let textWidth=r.w-width-52
        if levels.isEmpty || visual==3 {
            gpu.icon("player",r.right-40,r.cy,42,0xffffff,audio*0.85)
        } else {
            let w=max(3,min(13,width/levels.count)),height=min(max(22,r.h-28),136)
            for (i,level) in levels.enumerated() {
                let x=cx-levels.count*w/2+i*w
                let h=max(4,Int(Double(height)*sqrt(Double(min(100,max(0,level)))/100)*Double(audio)))
                let y=visual==1 ? r.cy-h/2:r.cy+height/2-h
                let color=blend(palette[2],palette[3],Double(i)/Double(max(1,levels.count-1)))
                if visual==2 {
                    let side=w-1,rows=max(1,min((height+1)/w,(h+w/2)/w))
                    for row in 0..<rows {gpu.rect(Box(x,r.cy+height/2-side-row*w,side,side),color,1,audio)}
                } else {gpu.rect(Box(x,y,max(2,w-2),h),color,corner==2 ? 0:min(4,h/2),audio)}
            }
        }
        gpu.text(gpu.fitted(title,textWidth,16,face:.semibold),r.x+17,r.cy-10,16,fg,true,alpha:audio)
        gpu.text(gpu.fitted(detail,textWidth,12),r.x+17,r.cy+12,12,fg,alpha:audio*0.82)
    }
    guard movie>0 && presentation.video else {return}
    if videoFrame>0,videoFrame != loadedFrame,loadPicture("/run/player/video"+String(videoFrame%3)) {loadedFrame=videoFrame}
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
        slider(hit){change((max(0,min(bar.w,$0-8))*limit+bar.w/2)/bar.w)}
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
    if hasVideo,seekTo != nil,frame_time()>=seekAfter {playerLift()}
    let pos=seekTo ?? positionMS,bar=layout.seek
    gpu.text(mediaTime(pos),bar.x-46,bar.cy,12,muted)
    trailing(mediaTime(durationMS),bar.right+46,bar.cy,46,12,muted)
    playerTrack(bar,pos,durationMS,playerAccent,playing && durationMS>0,seek)

    let playBox=layout.play,enabled = !playlist.isEmpty && playback != "importing"
    func side(_ dx:Int)->Box {Box(playBox.cx+dx-17,playBox.cy-17,34,34)}
    let audio=layout.video<0.23,video=layout.video>0.77
    if audio {
        playerButton(side(-89),"Shuffle","player-shuffle",18,muted,selected:shuffle){shuffle.toggle()}
    }
    playerButton(side(-layout.spacing),"Previous","player-previous",21,ink,enabled:enabled){advanceTrack(-1)}
    let paused = !showsPause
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
    playerButton(stop.offset(33,0),"Mute",mutedPlayer || loudness==0 ? "speaker-off":"speaker-3",18,ink,selected:mutedPlayer,toggleMute)
    if body.w>=454 {
        playerTrack(Box(body.x+75,y-2,min(70,body.w/2-194),4),mutedPlayer ? 0:loudness,100,playerAccent,true){
            loudness=$0;mutedPlayer=false;control("volume\t"+String(loudness))
        }
    }
    let more=Box(body.right-32,y-16,32,32),queue=more.offset(-34,0)
    let extra=queue.offset(-34,0)
    if audio && body.w>=574 {
        if windowTool(extra,"player.visual","Visualizer, "+displays[visual],{visual=(visual+1)%displays.count}) {
            gpu.rect(extra,ink,16,0.08)
        }
        gpu.icon("control-wave",extra.cx,y,18,visual==3 ? muted:ink)
    } else if video && body.w>=454 {
        let full=isFull("player")
        playerButton(extra,full ? "Exit Full Screen":"Full Screen",full ? "player-shrink":"player-expand",17,ink){toggleFull("player")}
    }
    if body.w>=574 || (audio && body.w>=496) {
        let wide=body.w>=574
        let pick=Box((wide ? extra:queue).x-(wide ? 81:74),y-15,wide ? 76:72,30)
        let surround=room != nil,label=room.map{"3D Surround, "+$0.title} ?? "Stereo"
        let over=windowTool(pick,"player.output","Audio Output, "+label){titlePopup(pick,outputOptions())}
        let color=surround ? (dark ? 0x71baff:0x0055b5):ink
        gpu.rect(pick.inset(2),color,8,over ? 0.14:surround ? 0.10:0.055)
        gpu.text(surround ? "3D":"Stereo",pick.cx-8,y,12,color,center:true,face:.medium)
        symbol("down",pick.right-15,y,11,color)
    }
    playerButton(queue,"Playlist","player-queue",20,ink,selected:presentation.list,togglePlaylist)
    playerButton(more,"More","player-more",21,ink){playerOptions(more)}
}

private var instantPlayer:Bool {on("reduceMotion") || on("lowPower")}
func playerFrame(_ box:Box,in work:Box,opening:Bool)->Box {
    presentation.editing=panelIndex != 0
    return presentation.frame(box,in:work,opening:opening,at:frame_time(),still:instantPlayer)
}

func playerWindow(_ b:Box) {
    if !compactFrames {
        let title=presentation.video && !song.isEmpty ? shortTrack(song):"Player"
        let picture=PlayerLayout.pictureButton(b)
        let room=2*(picture.x-b.cx-10)
        gpu.text(gpu.fittedMiddle(title,room,13,face:.semibold),b.cx,picture.cy,13,ink,center:true,face:.semibold)
        if playing {playerPill(picture,pictureAction,active:presentation.video,key:"picture",togglePicture)}
    }
    let body=PlayerLayout.body(b,compact:compactFrames),now=frame_time()
    let (layout,moving)=presentation.layout(body,at:now,still:instantPlayer,compact:compactFrames)
    lastLayout=layout;trackAreas.removeAll(keepingCapacity:true);searchField=nil
    if moving {pulse_at(now+0.016)}
    playerViewport(layout)
    if layout.search.h>0 {musicSearchBar(layout.search)}
    if layout.list.h>=42 {
        gpu.clipped(layout.list){playerList(layout.list)}
    }
    transport(body,layout)
}

extension WidgetSurface {
    func nowPlaying() {
        let active=sample || playerActive
        let duration=sample ? 216000:durationMS,position=sample ? 84000:(seekTo ?? positionMS)
        let color=night ? 0xff78aa:0xd53569
        type("Now Playing",28,42,28,.bold)
        let tile=layout.rect(28,90,116,116)
        gpu.gradient(tile,size(24),Color(0xb755d4),Color(0xf45286),Color(0xf08752))
        symbol(!sample && presentation.video ? "player-video":"music",tile.cx,tile.cy,size(58),0xffffff)
        let title=sample ? "Coastal Walk":widgetTrack
        lineText(title,172,110,395,29,.semibold)
        if active {
            if sample || passive {
                meter(172,151,400,8,Double(position)/Double(max(1,duration)),color)
            } else {
                playerTrack(layout.rect(172,151,400,8),position,duration,color,playing && duration>0,seek)
            }
            type(mediaTime(position),172,191,22,.medium,dim)
            type(mediaTime(duration),572,191,22,.medium,dim,2)
            for i in 0..<3 {
                let box=layout.rect(148+i*106,214,94,82)
                let name=i==0 ? "player-previous":i==2 ? "player-next":sample || showsPause ? "player-pause":"play-solid"
                if !sample && control(box,{if i==1 {togglePlay()} else {advanceTrack(i-1)}}) {gpu.rect(box,fg,size(18),0.1)}
                symbol(name,box.cx,box.cy,size(i==1 ? 48:38),color)
            }
        } else {
            type("Choose a track in Player",172,168,24,.regular,dim)
            rule(239);footer("Open Player",272){openPage("player")}
        }
    }
}
