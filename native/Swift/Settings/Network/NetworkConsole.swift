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
private var order=0,category=0,copied=0,copyUntil=0.0
private func copyEvents(_ events:[NetworkStream.Event]) {
    pasteboard=events.map{$0.text}.joined(separator:"\n")
    copied=events.count;copyUntil=frame_time()+2
    dirty()
}
func resetConsoleFilter() {order=0;category=0;copyUntil=0}
func consolePane(_ b:Box,_ term:String) {
    if page=="networkanalysis" && scroll>0 && stream.frozen==nil {stream.pause(true)}
    let w=b.w,paused=stream.frozen != nil
    stream.filter(term,category,order)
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
    if count==0 {smallButton(export,"Export",menu:.down,enabled:false){}}
    else {smallButton(export,"Export",menu:.down,primary:true,id:ControlID(windowScope(drawing),"network.export")){exportNetwork(export,events:stream.filtered)}}
    let area=b.child(0,83,w,b.h-134)
    card(area,11,tile,stroke)
    let size=max(1,(area.h-34)/30),limit=max(0,count-size)
    if page=="networkanalysis" {maxScroll=limit;scroll=min(limit,max(0,scroll))}
    let start=min(limit,max(0,scroll)),end=min(count,start+size)
    let names=["Time","Event","Process","PID","Type","Local port","Remote IP","Port","RTT","Incoming","Outgoing"]
    let full=w>=860,showPID=w>=756,flex=w-10-65-79-46-76-53-90-90-(full ? 78:0)-(showPID ? 63:0)
    let widths=[65,79,flex*44/100,showPID ? 63:0,46,76,flex-flex*44/100,53,full ? 78:0,90,90]
    var x=area.x+5,columns=[Box]()
    for (i,name) in names.enumerated() {
        let cell=Box(x,area.y,widths[i],30),column=i+1
        columns.append(cell);x+=cell.w
        if cell.w==0 {continue}
        if windowTool(cell,"console.sort."+String(i),"Sort by "+name,{
            let first=[2,3,5,7].contains(column) ? column:-column
            order=order==first ? -first:order == -first ? 0:first;scroll=0;dirty()
        }) {gpu.rect(cell,tint,6,0.08)}
        let sorted=abs(order)==column
        let color=sorted ? tint:i==9 ? networkBlue:i==10 ? networkGreen:muted
        gpu.text(name,cell.x+5,cell.cy,11,color,face:.semibold)
        if sorted {symbol(order>0 ? "up":"down",cell.right-6,cell.cy,9,color)}
    }
    gpu.rect(area.child(0,30,w,1),stroke)
    if count==0 {
        let empty=stream.events.isEmpty ? "Waiting for the next scan…":"No matching events. Try All or clear the filter."
        gpu.text(empty,area.cx,area.cy,13,muted,center:true)
    }
    var hover=""
    for i in start..<end {
        let event=events[i],line=area.child(5,31+(i-start)*30,w-10,30)
        let color=event.kind.color
        if button(line,{copyEvents([event])}) {gpu.rect(line,networkBlue,5,0.11);hover=event.title+"  ·  "+event.detail}
        else if (i-start)%2==1 {gpu.rect(line,ink,4,0.03)}
        gpu.text(event.stamp,columns[0].x+5,line.cy,11,muted)
        let tag=Box(columns[1].x+2,line.cy-10,69,20)
        gpu.rect(tag,color,5,0.11)
        gpu.controlLabel(event.kind.rawValue,tag,11,color,face:.semibold)
        if let s=event.socket {
            let fields=[s.process,s.pid,s.transport,s.local,s.host,s.remote,s.delay.isEmpty ? "":s.delay+" ms",
                        event.incoming.map{capacity($0)} ?? "",event.outgoing.map{capacity($0)} ?? ""]
            for (j,value) in fields.enumerated() {
                let cell=columns[j+2]
                if cell.w==0 {continue}
                let inkColor=value.isEmpty ? muted:j==7 ? networkBlue:j==8 ? networkGreen:ink
                gpu.text(gpu.fitted(value.isEmpty ? "–":value,cell.w-9,12),cell.x+5,line.cy,12,inkColor)
            }
        } else {
            gpu.text(gpu.fitted(event.title+"  ·  "+event.detail,line.right-columns[2].x-12,12),columns[2].x+5,line.cy,12,ink)
        }
    }
    let scope=(paused ? "Paused":order==0 ? "Newest first":"Sorted")+"  ·  TCP bytes per scan  ·  Last 500 events in memory"
    let hint=frame_time()<copyUntil ? (copied==1 ? "Copied one event":"Copied \(copied) events"):hover.isEmpty ? "Click a row to copy it. Copy and Export use all matching events.":hover
    networkPages(b,hint,scope,count,start,end,limit,size)
}
