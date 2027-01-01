import PacificNativeKit

extension NetworkStream.Kind {
    var color:Int {
        switch self {
        case .open,.present:return networkGreen
        case .failed,.blocked,.closed:return networkRed
        case .warning,.peak:return networkOrange
        case .status,.log:return muted
        default:return networkBlue
        }
    }
}
private var category=0,copied=0,copyUntil=0.0
private func copyEvents(_ events:[NetworkStream.Event]) {
    pasteboard=events.map{$0.text}.joined(separator:"\n")
    copied=events.count;copyUntil=frame_time()+2
    dirty()
}
func resetConsoleFilter() {category=0;copyUntil=0}
func consolePane(_ b:Box,_ term:String) {
    if page=="networkanalysis" && scroll>0 && stream.frozen==nil {stream.pause(true)}
    let w=b.w,paused=stream.frozen != nil
    stream.filter(term,category)
    let events=stream.filtered,count=events.count
    let status=paused ? "Paused":"Live"
    let color=paused ? networkOrange:networkGreen
    if w>770 {gpu.rect(b.child(353,10,8,8),color,4)
    gpu.text(status,b.x+369,b.y+14,13,color,face:.medium)}
    smallButton(b.child(w-330,0,90,28),paused ? "Resume":"Pause"){stream.pause(!paused);scroll=0;dirty()}
    smallButton(b.child(w-232,0,82,28),"Clear",enabled:!stream.events.isEmpty){stream.clear();scroll=0;dirty()}
    searchBox(b.child(0,41,w-427,29),"networkanalysis","Filter by app, IP, port or text")
    segmentedControl(b.child(w-417,41,243,29),["All","Alerts","Sockets"],category){category=$0;scroll=0;dirty()}
    smallButton(b.child(w-164,41,70,29),"Copy",enabled:count>0){copyEvents(stream.filtered)}
    let export=b.child(w-86,41,86,29)
    if count==0 {smallButton(export,"Export…",enabled:false){}}
    else {networkAction(export,"Export…"){exportNetwork("Network Console",stream.filtered.map{$0.text})}}
    let area=b.child(0,83,w,b.h-134)
    card(area,11,tile,stroke)
    let size=max(1,(area.h-10)/52),limit=max(0,count-size)
    if page=="networkanalysis" {maxScroll=limit;scroll=min(limit,max(0,scroll))}
    let start=min(limit,max(0,scroll)),end=min(count,start+size)
    if count==0 {
        let empty=stream.events.isEmpty ? "Waiting for the next scan…":"No matching events. Try All or clear the filter."
        gpu.text(empty,area.cx,area.cy,13,muted,center:true)
    }
    for i in start..<end {
        let event=events[i],line=area.child(6,5+(i-start)*52,w-12,52)
        let color=event.kind.color
        if i>start {gpu.rect(line.child(10,0,line.w-20,1),stroke)}
        gpu.text(event.stamp,line.x+10,line.y+17,12,muted)
        let tag=line.child(85,9,78,22)
        gpu.rect(tag,color,6,0.12)
        gpu.text(event.kind.rawValue,tag.cx,tag.cy,12,color,center:true,face:.semibold)
        gpu.text(gpu.fitted(event.title,line.w-188,14),line.x+176,line.y+16,14,ink,face:.medium)
        gpu.text(gpu.fitted(event.detail,line.w-188,12),line.x+176,line.y+36,12,muted)
        if button(line,{copyEvents([event])}) {gpu.rect(line,networkBlue,6,0.08)}
    }
    let scope=paused ? "Paused  ·  Resume to see new events":"Newest first  ·  Last 500 events in memory  ·  Updated about every 2 s"
    let hint=frame_time()<copyUntil ? (copied==1 ? "Copied one event":"Copied \(copied) events"):"Select a row to copy it. Copy and Export use all matching events."
    networkPages(b,hint,scope,count,start,end,limit,size)
}
