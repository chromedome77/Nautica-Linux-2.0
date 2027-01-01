import PacificNativeKit
import Glibc

/// Activity Monitor. The host's service reads the kernel; this view keeps the samples, so that it can go back in time.
private typealias Format=ActivityFormat
private var samples=[ActivitySample](),points=[Point]()
private var past:Int?                       // the time of the sample that is shown instead of the newest
private var rows=[ActivityRow](),needle="",cells=[(Box,Int)](),headBox=Box(0,0,0,0)
private var chosen=Set<Int>(),anchor:Int?,picked=Set<Int>(),toggled=[ActivityFilter:Set<Int>]()
private var clicked=(pid:-1,time:0.0),offset=0,visibleRows=1
private var lastRequest = -10.0,active=false,fault=false,paused=false,lastAct=0
private var inspected:(pid:Int,start:Int,name:String)?,inspectorTab=0,sheetOffset=0,sheetLimit=0
private var driveIndex=0,askedDrives = -100.0,coresOfCard=false
private let kept=600

private struct Point {
    let user,system,pressure:Double,level:Int,energy,watts,ioIn,ioOut,diskIn,diskOut,packetsIn,packetsOut,netIn,netOut,gpu:Double
    init(_ s:ActivitySample) {
        user=s.user;system=s.system;pressure=s.pressure;level=Int(s.memory[9])
        energy=s.processes.reduce(0){$0+$1[.energy]};watts=max(0,s.graphic(4));gpu=max(0,s.graphic(0))
        ioIn=s.disk.countInRate;ioOut=s.disk.countOutRate;diskIn=s.disk.bytesInRate;diskOut=s.disk.bytesOutRate
        packetsIn=s.network.countInRate;packetsOut=s.network.countOutRate;netIn=s.network.bytesInRate;netOut=s.network.bytesOutRate
    }
}

// MARK: Choices that are kept

let activityChoices=["activity_tab","activity_filter","activity_step","activity_columns","activity_widths","activity_order","activity_graphs","activity_text"]
var activitySearch:String {needle}
private var textSize:Int {Int(prefs["activity_text"] ?? "").flatMap{[11,14,16].contains($0) ? $0:nil} ?? 14}
private var tab:ActivityTab {
    get {ActivityTab.allCases.first{$0.key==prefs["activity_tab"]} ?? .cpu}
    set {prefs["activity_tab"]=newValue.key;offset=0;updateList()}
}
private var showing:ActivityFilter {
    get {ActivityFilter(rawValue:Int(prefs["activity_filter"] ?? "") ?? 0) ?? .all}
    set {
        if newValue == .selected {picked=chosen}
        prefs["activity_filter"]=String(newValue.rawValue);offset=0;updateList()
    }
}
private var step:Double {Double(prefs["activity_step"] ?? "").flatMap{[1,2,5].contains($0) ? $0:nil} ?? 2}
/// "cpu.name:1,cpu.pid:0" and the like, for columns, widths and the order.
private func pairs(_ key:String)->[String:Int] {
    Dictionary((prefs[key] ?? "").split(separator:",").compactMap{part in
        let p=part.split(separator:":");return p.count==2 ? Int(p[1]).map{(String(p[0]),$0)}:nil
    },uniquingKeysWith:{$1})
}
private func keep(_ key:String,_ name:String,_ value:Int) {
    var all=pairs(key);all[name]=value
    prefs[key]=all.sorted{$0.key<$1.key}.map{$0.key+":"+String($0.value)}.joined(separator:",")
}
private func columns(_ t:ActivityTab)->[ActivityColumn] {
    let choice=pairs("activity_columns")
    return ActivityColumn.all(t).filter{$0.id=="name" || (choice[t.key+"."+$0.id].map{$0==1} ?? !$0.optional)}
}
private var order:(column:ActivityColumn,up:Bool) {
    let all=ActivityColumn.all(tab),shown=columns(tab)
    if let (name,way)=pairs("activity_order").first(where:{$0.key.hasPrefix(tab.key+".") && $0.value != 0}),
       let c=shown.first(where:{tab.key+"."+$0.id==name}) {return (c,way==1)}
    return (all.first{$0.id==tab.order} ?? all[0],false)
}
private func sort(_ c:ActivityColumn) {
    let now=order,up=now.column.id==c.id ? !now.up:!c.isNumber || c.id=="pid"
    var all=pairs("activity_order").filter{!$0.key.hasPrefix(tab.key+".")}
    all[tab.key+"."+c.id]=up ? 1:2
    prefs["activity_order"]=all.sorted{$0.key<$1.key}.map{$0.key+":"+String($0.value)}.joined(separator:",")
    offset=0;updateList()
}
private func showsData(_ t:ActivityTab)->Bool {pairs("activity_graphs")[t.key]==1}

// MARK: Samples

private var live:ActivitySample? {samples.last}
private var shown:ActivitySample? {past.flatMap{t in samples.first{$0.time==t}} ?? live}
private var recentTotals=[ActivitySample](),nextSummary=0.0,summaryAt=0.0
private var needsSummary:Bool {on("bar.stats") || desktopShows(.monitor)}
var recentActivity:[ActivitySample] {frame_time()-summaryAt>16 ? []:recentTotals}
func activityTick() {
    // Open files cost time, so they are only read while somebody looks at them.
    let looking=overlay=="activityInspect" ? inspected:nil
    let visible=stack.contains("activity") && !paused
    if active != visible {
        active=visible
        refreshSecondClock()
        lastRequest = -10
    }
    if needsSummary {
        if !visible {
            if frame_time()>=nextSummary {
                _=sendSetting("activity","summary;")
                nextSummary=frame_time()+(on("lowPower") ? 10:3)
            }
            pulse_at(nextSummary)
        }
    } else {recentTotals.removeAll();nextSummary=0}
    if visible && frame_time()-lastRequest>=step-0.1 {
        fault = !sendSetting("activity","sample\t\(looking?.pid ?? 0)\t\(looking?.start ?? 0);")
        lastRequest=frame_time()
    }
}
private func soon() {lastRequest=min(lastRequest,frame_time()-step+0.9)}
private func updateList() {
    let o=order
    rows=shown?.rows(showing,search:needle,column:o.column,ascending:o.up,chosen:picked,toggled:toggled[showing] ?? []) ?? []
    // Only what can be seen stays selected, so that nobody quits a process that a search has hidden.
    chosen.formIntersection(rows.map{$0.process.pid})
}
private var notifiedVRAM=0,lastVRAMNotice = -120.0
func receiveActivity() {
    guard active || needsSummary else {return}
    let data=readRows("/run/activity/status")
    guard let next=ActivitySample(data) else {if active {fault=true};return}
    if let free=next.freeVRAM,let level=next.vramPressure {
        if level==0 {notifiedVRAM=0}
        else if level>notifiedVRAM && (frame_time()-lastVRAMNotice>60 || level==2 && notifiedVRAM==1) {
            lastVRAMNotice=frame_time()
            notifiedVRAM=level
            postNotice(level==2 ? "GPU memory critical":"GPU memory low",
                       Format.memory(free)+" free. Check GPU Memory in Activity Monitor.","activity",quiet:true)
        }
    }
    let summary=data.dropFirst().first?.first=="summary"
    if needsSummary {
        summaryAt=frame_time()
        if recentTotals.last?.time==next.time {recentTotals.removeLast()}
        recentTotals.append(next)
        if recentTotals.count>32 {recentTotals.removeFirst()}
    }
    if summary || !active {return}
    fault=false
    if let a=next.act,a.serial>lastAct {
        lastAct=a.serial
        if !a.trouble.isEmpty {complain(a.trouble)}
    }
    if let i=samples.indices.last,samples[i].time==next.time {samples[i]=next;points[i]=Point(next)}
    else {samples.append(next);points.append(Point(next))}
    if samples.count==1 {soon()}         // rates need a second look
    if samples.count>kept {samples.removeFirst(60);points.removeFirst(60)}
    if let t=past,!samples.contains(where:{$0.time==t}) {past=nil}
    if past==nil {updateList()}
}
private func clock(_ time:Int,_ format:String="%-I:%M:%S %p")->String {
    var t=time_t(time),parts=tm(),text=[CChar](repeating:0,count:64)
    localtime_r(&t,&parts)
    let n=strftime(&text,64,on("clock_24h") && format=="%-I:%M:%S %p" ? "%H:%M:%S":format,&parts)
    return String(decoding:text[..<n].map{UInt8(bitPattern:$0)},as:UTF8.self)
}

// MARK: Colours, as measured in pictures of Activity Monitor for PacificKit

private struct Shade {let ink,fill:Int}
private func both(_ light:Int,_ night:Int)->Int {dark ? night:light}
private var systemShade:Shade {Shade(ink:both(0xec493a,0xd0454c),fill:both(0xf8c9c1,0x6b3a3e))}
private var userShade:Shade {Shade(ink:both(0x78bbec,0x2c87cd),fill:both(0xd4ebf9,0x2e566f))}
private var calmShade:Shade {Shade(ink:both(0x83d95c,0x2f8f2b),fill:both(0xc9edbd,0x226a21))}
private var tenseShade:Shade {Shade(ink:both(0xe9b92f,0xd9ab26),fill:both(0xfbeab9,0x6d5a1d))}
private var systemText:Int {both(0xc4301a,0xec6a6f)}
private var userText:Int {both(0x2f7fb0,0x55a9e6)}
private var warnText:Int {both(0xb35c00,0xffa53a)}
private var boxLine:Int {both(0xc5c5c5,0x555557)}
private func levelShade(_ n:Int)->Shade {n==2 ? systemShade:n==1 ? tenseShade:calmShade}

// MARK: Graphs and boxes

/// Values as areas with a line on top. The newest is at the right. Apart means one up and one down from the middle.
private func plot(_ r:Box,_ series:[[Double]],_ shades:[Shade],most:Double?=nil,apart:Bool=false,levels:[Int]?=nil,step w:Int=2) {
    let n=min(series.map{$0.count}.max() ?? 0,r.w/w)
    guard n>0 else {return}
    let lists=series.map{Array($0.suffix(n))}
    var top=most ?? 0
    if most==nil {
        for i in 0..<n {
            let v=lists.map{$0[i]}
            top=max(top,(apart ? v.max() ?? 0:v.reduce(0,+))*1.08)
        }
    }
    top=max(top,0.0001)
    let colours=levels.map{Array($0.suffix(n))}
    gpu.clipped(r) {
        let half=r.h/2
        var before=[Int](repeating:0,count:lists.count)
        for i in 0..<n {
            let x=r.right-(n-i)*w
            var base=0.0
            for (k,list) in lists.enumerated() {
                let shade=colours.map{levelShade($0[i])} ?? shades[k]
                if apart {
                    let h=min(half-1,Int((Double(half-1)*list[i]/top).rounded())),old=i==0 ? h:before[k]
                    let y=k==0 ? r.y+half-h:r.y+half
                    if h>0 {gpu.rect(Box(x,y,w,h),shade.fill)}
                    let low=min(h,old),run=max(1,abs(h-old))
                    gpu.rect(Box(x,k==0 ? r.y+half-low-run:r.y+half+low,w,run),shade.ink)
                    before[k]=h
                } else {
                    let floor=Int((Double(r.h-1)*min(1,base/top)).rounded());base+=list[i]
                    let h=Int((Double(r.h-1)*min(1,base/top)).rounded()),old=i==0 ? h:before[k]
                    if h>floor {gpu.rect(Box(x,r.bottom-h,w,h-floor),shade.fill)}
                    let low=min(h,old),run=max(1,abs(h-old))
                    gpu.rect(Box(x,r.bottom-low-run,w,run),shade.ink)
                    before[k]=h
                }
            }
        }
    }
}
private typealias Line=(name:String,value:String,color:Int?)
private enum Part {
    case lines([Line])
    /// What the second row of the box before it is made of.
    case made([Line])
    case graph(String,menu:Bool,(Box)->Void)
}
private func line(_ name:String,_ value:String,_ color:Int?=nil)->Line {(name,value,color)}
/// Three joined boxes. The middle graph of the window can be clicked to go back in time.
private func boxes(_ b:Box,_ widths:[Int],_ parts:[Part],travel:Bool=false) {
    let total=widths.reduce(0,+),whole=Box(b.x+(b.w-total)/2,b.y,total,90)
    card(whole,5,both(0xffffff,0x343434),boxLine)
    var x=whole.x
    for (i,part) in parts.enumerated() {
        let r=Box(x,whole.y,widths[i],whole.h);x+=widths[i]
        if i>0 {
            if case .made=part {
                gpu.rect(Box(r.x,r.y,1,27),boxLine);gpu.rect(Box(r.x,r.y+43,1,r.h-43),boxLine)
                for k in 0..<8 {gpu.rect(Box(r.x-k,r.y+27+k,1,1),boxLine);gpu.rect(Box(r.x-k,r.y+42-k,1,1),boxLine)}
            } else {gpu.rect(Box(r.x,r.y,1,r.h),boxLine)}
        }
        switch part {
        case .lines(let list),.made(let list):
            var plain=false
            if case .made=part {plain=true}
            let pitch=20,first=plain ? (r.h-(list.count-1)*pitch)/2:15
            for (n,l) in list.enumerated() {
                let y=r.y+first+n*pitch,w=gpu.measure(l.value,12)
                gpu.text(gpu.fitted(l.name,max(20,r.w-30-w),12),r.x+12,y,12,ink)
                gpu.text(l.value,r.right-12-w,y,12,l.color ?? ink)
                if !plain && n<3 && n<list.count-(list.count>3 ? 1:0) {gpu.rect(Box(r.x+8,y+10,r.w-16,1),boxLine,0,0.6)}
            }
        case .graph(let title,let menu,let draw):
            gpu.text(title,r.cx,r.y+12,10,muted,center:true,face:.bold)
            if menu {
                let at=Box(r.cx-60,r.y+2,120,20)
                symbol("fine-arrow",r.cx+gpu.measure(title,10,face:.bold)/2+11,r.y+12,8,muted)
                button(at){popup("activityGraph",at.x,at.bottom)}
            }
            gpu.rect(Box(r.x+10,r.y+23,r.w-20,1),boxLine,0,0.6)
            let area=Box(r.x+4,r.y+28,r.w-8,r.h-32)
            draw(area)
            if travel {timeline(area)}
        }
    }
}
/// Every sample is kept, so a click on the graph shows the whole list as it was then.
private func timeline(_ r:Box,step w:Int=2) {
    let n=min(samples.count,r.w/w)
    if let t=past,let i=samples.firstIndex(where:{$0.time==t}),samples.count-i<=n {
        gpu.rect(Box(r.right-(samples.count-i)*w,r.y,2,r.h),tint)
    }
    slider(r){x in
        let back=(r.w-1-min(r.w-1,x))/w
        guard back<n else {return}
        let i=samples.count-1-back
        let next=back==0 ? nil:samples[i].time
        if next != past {past=next;updateList()}
    }
}
private func values(_ get:(Point)->Double)->[Double] {points.suffix(400).map(get)}
private func pressureGraph(_ r:Box,step w:Int=2) {
    plot(r,[values{$0.pressure}],[calmShade],most:1,levels:points.suffix(400).map{$0.level},step:w)
}
/// The lower corners follow those of the window.
private func panelGround(_ b:Box) {
    gpu.clipped(b){gpu.rect(Box(b.x,b.y-24,b.w,b.h+24),both(0xf6f6f6,0x2c2c2c),isTiled("activity") ? 0:Metric.windowRadius)}
    gpu.rect(Box(b.x,b.y,b.w,1),boxLine)
}
private func bottomPanel(_ b:Box,_ s:ActivitySample) {
    panelGround(b)
    let r=b.child(0,13,b.w,90),m=s.memory
    var widths=[216,204,216],parts=[Part]()
    func watts(_ v:Double)->String {v<0 ? "–":Format.one(v)+" W"}
    func traffic(_ t:ActivityTab,_ f:ActivityFlow,_ names:[String],_ count:[(Point)->Double],_ bytes:[(Point)->Double],_ counts:String) {
        let data=showsData(t),lists=(data ? bytes:count).map(values)
        parts=[.lines([line(names[0]+":",Format.count(f.countIn)),line(names[1]+":",Format.count(f.countOut)),
                       line(names[0]+"/sec:",Format.count(f.countInRate),data ? nil:userText),line(names[1]+"/sec:",Format.count(f.countOutRate),data ? nil:systemText)]),
               .graph(data ? "DATA":counts,menu:true){plot($0,lists,[userShade,systemShade],apart:true)},
               .lines([line(names[2]+":",Format.data(f.bytesIn)),line(names[3]+":",Format.data(f.bytesOut)),
                       line(names[2]+"/sec:",Format.data(f.bytesInRate),data ? userText:nil),line(names[3]+"/sec:",Format.data(f.bytesOutRate),data ? systemText:nil)])]
    }
    switch tab {
    case .cpu:
        parts=[.lines([line("System:",Format.percent(s.system),systemText),line("User:",Format.percent(s.user),userText),line("Idle:",Format.percent(s.idle)),
                       line("Temperature:",s.heat<0 ? "–":Format.count(s.heat)+" °C",s.heat>=90 ? warnText:nil)]),
               .graph("CPU LOAD",menu:false){plot($0,[values{$0.system},values{$0.user}],[systemShade,userShade],most:100)},
               .lines([line("Threads:",Format.count(s.threads)),line("Processes:",Format.count(Double(s.processes.count))+(s.truncated ? "+":"")),
                       line("Load:",s.load.map(Format.two).joined(separator:"  ")),line("Up:",Format.span(s.uptime/3600))])]
    case .memory:
        widths=[212,212,212]
        parts=[.graph("MEMORY PRESSURE",menu:false){pressureGraph($0)},
               .lines([line("Physical Memory:",Format.memory(m[0])),line("Memory Used:",Format.memory(m[2])),line("Cached Files:",Format.memory(m[3])),line("Swap Used:",Format.memory(m[4]))]),
               .made([line("App Memory:",Format.memory(m[6])),line("Wired Memory:",Format.memory(m[7])),line("Compressed:",Format.memory(m[8]))])]
    case .energy:
        parts=[.lines([line("Preventing Sleep:",Format.count(Double(s.processes.filter{$0.awake}.count))),line("Graphics Power:",watts(s.graphic(4))),line("Power Limit:",watts(s.graphic(5)))]),
               .graph("ENERGY IMPACT",menu:false){plot($0,[values{$0.energy}],[userShade])},
               .graph("GRAPHICS POWER",menu:false){plot($0,[values{$0.watts}],[calmShade],most:s.graphic(5)>0 ? s.graphic(5):nil)}]
    case .disk:traffic(.disk,s.disk,["Reads in","Writes out","Data read","Data written"],[{$0.ioIn},{$0.ioOut}],[{$0.diskIn},{$0.diskOut}],"IO")
    case .network:traffic(.network,s.network,["Packets in","Packets out","Data received","Data sent"],[{$0.packetsIn},{$0.packetsOut}],[{$0.netIn},{$0.netOut}],"PACKETS")
    case .gpu:
        func number(_ i:Int,_ unit:String)->String {s.graphic(i)<0 ? "–":Format.count(s.graphic(i))+unit}
        parts=[.lines(s.card.isEmpty ? [line("No graphics card found","")]:[line("Load:",Format.percent(s.graphic(0),0),userText),line("Memory:",Format.memory(s.graphic(1))),
                       line("Temperature:",number(3," °C")),line("Power:",watts(s.graphic(4)))]),
               .graph("GPU LOAD",menu:false){plot($0,[values{$0.gpu}],[userShade],most:100)},
               .lines([line("Clock:",number(6," MHz")),line("Fan:",number(7,"%")),line("Video Encoder:",number(8,"%")),line("Video Decoder:",number(9,"%"))])]
    }
    boxes(r,widths,parts,travel:true)
}

// MARK: The window

private func tool(_ x:Int,_ y:Int,_ enabled:Bool,_ draw:(Int)->Void,_ action:@escaping ()->Void) {
    let r=Box(x-15,y-14,30,28)
    if enabled,button(r,action) {gpu.rect(r,ink,6,0.08)}
    draw(enabled ? colors.f_tool.rgb:(dark ? 0x606064:0xb4b4b8))
}
func activityWindow(_ b:Box) {
    let focused=page=="activity" && focusField=="activity"
    if focused && needle != query {needle=query;offset=0;updateList()}
    gpu.text("Activity Monitor",b.x+92,b.y+18,14,ink,face:.bold)
    gpu.text(gpu.fitted(paused ? "Paused":showing == .tree ? "Hierarchically":showing.title,142,11),b.x+92,b.y+36,11,muted)
    let own=past==nil && live?.mayAct==true && targets.contains{$0.control}
    if !compactFrames {
    tool(b.x+250,b.y+27,own,{c in symbol("ring-stop",b.x+250,b.y+27,18,c)}){request("quit")}
    tool(b.x+282,b.y+27,!chosen.isEmpty,{c in symbol("ring-info",b.x+282,b.y+27,18,c)}){inspectChosen()}
    tool(b.x+318,b.y+27,true,{c in symbol("ring-more",b.x+314,b.y+27,18,c);symbol("down",b.x+328,b.y+27,8,c)}){popup("activityMore",b.x+300,b.y+45)}
    }
    let w=min(68,(b.w-356-150)/6),strip=Box(max(b.x+346,b.cx-3*w),b.y+14,6*w,26)
    gpu.paint(strip,colors.fill,6)
    for t in ActivityTab.allCases {
        let c=strip.child(t.rawValue*w,0,w,26)
        if t==tab {card(c.inset(2),4,colors.key.rgb,colors.keyline.rgb)}
        gpu.text(t.title,c.cx,c.cy,12,ink,center:true,face:t==tab ? .medium:.regular)
        button(c){if tab != t {tab=t}}
    }
    if !compactFrames {
    let left=strip.right+14
    let find=Box(max(left,b.right-215),b.y+13,b.right-14-max(left,b.right-215),28)
    let typing=focused && overlay.isEmpty
    searchBox(find,"activity",typing || needle.isEmpty ? "Search":"")
    if !needle.isEmpty {
        if !typing {gpu.text(gpu.fitted(needle,find.w-58,13),find.x+31,find.cy,13,ink)}
        let clear=Box(find.right-25,find.y+3,22,22)
        if button(clear,{needle="";query="";updateList()}) {gpu.rect(clear,ink,11,0.1)}
        symbol("fine-cross",clear.cx,clear.cy,12,muted)
    }

    }
    var top=b.y+Metric.titleUnified
    if let t=past {
        let bar=Box(b.x,top,b.w,30);top+=30
        gpu.rect(bar,tint,0,0.14)
        symbol("recent",bar.x+20,bar.cy,14,ink)
        gpu.text("This is how it was at "+clock(t)+". Click the graph for another moment.",bar.x+36,bar.cy,12,ink)
        smallButton(Box(bar.right-106,bar.y+3,92,24),"Back to Now"){past=nil;updateList()}
    }
    if tab == .gpu,let s=shown,let free=s.freeVRAM {
        let bar=Box(b.x,top,b.w,34),level=s.vramPressure ?? 0
        top+=bar.h
        let color=level==2 ? systemText:level==1 ? warnText:userText
        let label=level==2 ? "Critical":level==1 ? "Low":"GPU memory"
        gpu.rect(bar,color,0,0.07)
        let info=label+"  ·  "+Format.memory(free)+" free of "+Format.memory(s.graphic(2))
        gpu.text(gpu.fitted(info,bar.w-216,13),bar.x+14,bar.cy,13,level>0 ? color:ink,true)
        let track=bar.child(bar.w-184,14,168,6)
        gpu.rect(track,ink,3,0.11)
        let used=Int((Double(track.w)*s.graphic(1)/s.graphic(2)).rounded())
        if used>0 {gpu.rect(track.child(0,0,used,6),color,min(3,used/2))}
    }
    let table=Box(b.x,top,b.w,max(0,b.bottom-116-top)),inner=table.w-12
    gpu.paint(table,colors.pane)
    let list=columns(tab),kept=pairs("activity_widths"),letters=textSize
    let widths=list.map{c in (c.id,kept[tab.key+"."+c.id] ?? c.width*max(13,letters)/13)}
    let plan=ActivityColumn.layout(list,Dictionary(uniqueKeysWithValues:widths),inner)
    let o=order,head=table.child(0,0,table.w,28)
    headBox=head
    gpu.rect(head,tile)
    for (i,p) in plan.enumerated() {
        let cell=head.child(p.x,0,p.width,28),sorted=p.column.id==o.column.id
        button(cell){sort(p.column)}
        let face:Typeface=sorted ? .semibold:.regular,mark=sorted ? 14:0
        let title=gpu.fitted(p.column.title,p.width-18-mark,11,face:face),tw=gpu.measure(title,11,face:face)
        let x=p.column.isNumber ? cell.right-10-mark-tw:cell.x+(i==0 ? 28:10)
        gpu.text(title,x,cell.cy,11,ink,face:face)
        if sorted {symbol(o.up ? "up":"down",p.column.isNumber ? cell.right-13:cell.right-14,cell.cy,10,ink)}
        if i>0 {
            gpu.rect(cell.child(0,6,1,16),boxLine)
            let grip=cell.child(-3,0,7,28),id=tab.key+"."+p.column.id,right=cell.right
            button(grip){slide={x in keep("activity_widths",id,min(400,max(48,right-x)))}}
        }
    }
    gpu.rect(head.child(0,27,head.w,1),boxLine)
    let body=Box(table.x,head.bottom+5,table.w,max(0,table.bottom-head.bottom-5)),pitch=2*letters+2
    visibleRows=max(1,body.h/pitch)
    let limit=max(0,rows.count-visibleRows);offset=min(limit,max(0,offset))
    cells=[]
    let anyIcon=activeIcons.letters != nil || rows.contains{r in !r.process.app.isEmpty && apps.contains{$0.name==r.process.name}}
    gpu.clipped(body) {
        for i in 0..<visibleRows+1 {
            let r=body.child(0,i*pitch,body.w,pitch)
            let stripe=r.child(9,0,r.w-19,pitch)
            if i%2 != offset%2 {gpu.rect(stripe,ink,5,dark ? 0.045:0.035)}
            guard rows.indices.contains(offset+i) else {continue}
            let row=rows[offset+i],p=row.process,on=chosen.contains(p.pid)
            if on {gpu.rect(stripe,page=="activity" ? tint:muted,5,page=="activity" ? 1:0.4)}
            let fg=on && page=="activity" ? 0xffffff:p.state=="Z" ? systemText:p.paused ? muted:ink
            cells.append((r,p.pid))
            button(r){choose(p.pid)}
            for (k,c) in plan.enumerated() {
                let cell=r.child(c.x,0,c.width,pitch)
                if k==0 {
                    let x=cell.x+28+min(row.depth,12)*14
                    if row.opens {
                        symbol(row.open ? "down":"forward",x-11,cell.cy,11,fg)
                        button(Box(x-21,cell.y,20,pitch)){fold(p.pid)}
                    }
                    let name=p.name+(p.paused ? " (paused)":"")
                    if let known=apps.first(where:{$0.name==p.name && !p.app.isEmpty}) {gpu.icon(known.icon,x+8,cell.cy,min(18,letters+4))}
                    else if let mark=activeIcons.fallback(process:p.name,name:p.app) {
                        gpu.face(mark,x+8,cell.cy,min(18,letters+4),dark:dark)
                    }
                    let left=x+(anyIcon ? 25:0)
                    gpu.text(gpu.fitted(name,cell.right-left-8,letters),left,cell.cy,letters,fg,face:row.opens && p.pid<0 ? .medium:.regular)
                } else {
                    let value=gpu.fitted(c.column.text(p),c.width-16,letters)
                    gpu.text(value,c.column.isNumber ? cell.right-10-gpu.measure(value,letters):cell.x+10,cell.cy,letters,fg)
                }
            }
        }
        if rows.isEmpty {
            gpu.text(fault ? "Process information is unavailable.":live==nil ? "Reading processes…":"No matching processes",body.cx,body.cy,13,muted,center:true)
        }
    }
    scrollIndicator(body,offset,limit,inside:true){offset=$0}
    if let s=shown {bottomPanel(Box(b.x,b.bottom-116,b.w,116),s)}
    else {panelGround(Box(b.x,b.bottom-116,b.w,116))}
}

// MARK: Selection and actions

private func choose(_ pid:Int) {
    focusField=""
    let keys=terminal_modifiers(),ids=rows.map{$0.process.pid}
    if keys&1 != 0,let a=anchor.flatMap({ids.firstIndex(of:$0)}),let z=ids.firstIndex(of:pid) {chosen=Set(ids[min(a,z)...max(a,z)])}
    else if keys&12 != 0 {
        if chosen.remove(pid)==nil {chosen.insert(pid)}
        anchor=pid
    } else {
        let again=clicked.pid==pid && frame_time()-clicked.time<Double(number("clickDelay",400))/1000
        chosen=[pid];anchor=pid
        clicked=(again ? -1:pid,frame_time())
        if again {inspectChosen()}
    }
}
private func fold(_ pid:Int) {
    if toggled[showing,default:[]].remove(pid)==nil {toggled[showing,default:[]].insert(pid)}
    updateList()
}
/// The processes behind the selected rows. The row of an app stands for all that belong to it.
private var targets:[ActivityProcess] {
    guard let s=shown else {return []}
    return s.processes.filter{chosen.contains($0.pid) || ($0.group>0 && chosen.contains(-$0.group))}
}
private func inspectChosen() {
    guard let p=targets.first(where:{chosen.contains($0.pid) || $0.pid==$0.group}) ?? targets.first else {return}
    inspected=(p.pid,p.start,p.name);sheetOffset=0
    overlay="";popup("activityInspect");lastRequest = -10
}
private func request(_ action:String,_ list:[ActivityProcess]?=nil) {
    let all=(list ?? targets).filter{$0.control}
    guard past==nil,live?.mayAct==true,!all.isEmpty else {beep();return}
    let head=all.count>1 && Set(all.map{$0.group}).count==1 && all[0].group>0 && !all[0].app.isEmpty
    let title=head ? all[0].app:all.count==1 ? all[0].name:"\(all.count) processes"
    if action=="resume" || action=="normal" {act(action,all);return}
    let quits=action=="quit",many=all.count>1 && !head,named=many ? title:"“"+title+"”"
    let names=many ? all.prefix(6).map{$0.name}.joined(separator:", ")+(all.count>6 ? " and \(all.count-6) more. ":". "):""
    let text=quits ? "Force Quit ends \(many ? "them":"it") at once. Unsaved changes are lost."
        :action=="pause" ? (many ? "They stop where they are, keep their memory and don’t answer.":"It stops where it is, keeps its memory and doesn’t answer.")+" Choose Resume to continue."
        :"Other programs go first when the computer is busy. "+(live?.mayRaise==true ? "You can restore the normal priority later.":"This lasts until it is started again.")
    ask(quits ? "Are you sure you want to quit \(many ? "these ":"")\(named)?":action=="pause" ? "Pause \(named)?":"Lower the priority of \(named)?",names+text,over:"activity",
        quits ? ["Quit","Force Quit","Cancel"]:[action=="pause" ? "Pause":"Lower","Cancel"]) {answer,_ in
        if answer==0 {act(action,all)} else if quits && answer==1 {act("force",all)}
    }
}
private func act(_ action:String,_ all:[ActivityProcess]) {
    // An app that is asked to quit ends its helpers itself.
    let heads=Set(all.map{$0.pid}),list=action=="quit" ? all.filter{$0.group==0 || $0.group==$0.pid || !heads.contains($0.group)}:all
    let ids=list.map{"\($0.pid):\($0.start)"}
    let packet=stride(from:0,to:min(ids.count,256),by:64).map{action+"\t"+ids[$0..<min(ids.count,$0+64)].joined(separator:",")+";"}.joined()
    if !sendSetting("activity",packet) {complain("Process information is unavailable.")}
    soon()
}
private func copyRows() {
    let list=columns(tab),chosenRows=rows.filter{chosen.contains($0.process.pid)}
    guard !chosenRows.isEmpty else {beep();return}
    pasteboard=report(list,chosenRows)
}
private func report(_ list:[ActivityColumn],_ rows:[ActivityRow])->String {
    ([list.map{$0.title}]+rows.map{r in list.map{$0.text(r.process)}}).map{$0.joined(separator:"\t")}.joined(separator:"\n")
}
private func saveReport() {
    guard let s=shown else {return}
    let name="Activity "+clock(s.time,"%Y-%m-%d %H.%M.%S")+".txt"
    let text="Activity Monitor, "+clock(s.time,"%Y-%m-%d %H:%M:%S")+"\nCPU: "+Format.percent(s.system)+" system, "+Format.percent(s.user)+" user\nMemory used: "+Format.memory(s.memory[2])+" of "+Format.memory(s.memory[0])+"\n\n"+report(columns(tab),rows)+"\n"
    if volume.save(text,at:"Documents/"+name) {
        refreshNativeFiles();postNotice("Activity Monitor","Saved “"+name+"” in Documents.","activity")
    } else {complain("Couldn’t save the report.")}
}

// MARK: Menus

private func processItems()->[MenuItem] {
    let list=targets,own=past==nil && live?.mayAct==true && list.contains{$0.control}
    let allPaused=own && list.filter{$0.control}.allSatisfy{$0.paused},lower=own && list.filter{$0.control}.allSatisfy{$0.nice>0}
    return [MenuItem("Inspect Process","⌘I",enabled:!list.isEmpty){inspectChosen()},MenuItem("Copy","⌘C",enabled:!list.isEmpty){copyRows()},
            MenuItem("Ask Nautica AI",enabled:list.count==1){if let one=list.first {askAI("What is the program “"+one.name+"”, which runs on this computer? Is it normal, and can I quit it?")}},.divider,
            allPaused ? MenuItem("Resume"){request("resume")}:MenuItem("Pause…",enabled:own){request("pause")},
            lower ? MenuItem("Restore Normal Priority",enabled:live?.mayRaise==true){request("normal")}:MenuItem("Lower Priority…",enabled:own){request("lower")},.divider,
            MenuItem("Quit Process…","⌘⌫",enabled:own){request("quit")}]
}
private func columnItems()->[MenuItem] {
    let now=Set(columns(tab).map{$0.id}),t=tab
    return ActivityColumn.all(t).dropFirst().map{c in
        MenuItem(c.title,checked:now.contains(c.id)){keep("activity_columns",t.key+"."+c.id,now.contains(c.id) ? 0:1);updateList()}
    }+[.divider,MenuItem("Default Columns and Widths"){
        for key in ["activity_columns","activity_widths"] {
            prefs[key]=(prefs[key] ?? "").split(separator:",").filter{!$0.hasPrefix(t.key+".")}.joined(separator:",")
        }
        updateList()
    }]
}
private func panelItem(_ title:String,_ name:String)->MenuItem {MenuItem(title){popup(name)}}
private func moreItems()->[MenuItem] {
    let speeds=[(1,"Very Often (1 sec)"),(2,"Often (2 sec)"),(5,"Normally (5 sec)")]
    return [MenuItem("Show",children:ActivityFilter.allCases.map{f in MenuItem(f.title,enabled:f != .selected || !chosen.isEmpty,checked:f==showing){showing=f}}),
            MenuItem("Columns",children:columnItems()),
            MenuItem("Text Size",children:[(11,"Compact"),(14,"Regular"),(16,"Large")].map{n,title in MenuItem(title,checked:n==textSize){prefs["activity_text"]=String(n)}}),
            MenuItem("Update Frequency",children:speeds.map{n,title in MenuItem(title,checked:Int(step)==n){prefs["activity_step"]=String(n)}}),
            MenuItem(paused ? "Resume Updates":"Pause Updates"){paused.toggle()},.divider,
            MenuItem("CPU History"){coresOfCard=false;popup("activityCores")},MenuItem("GPU History",enabled:live?.card.isEmpty==false){coresOfCard=true;popup("activityCores")},
            panelItem("Memory Pressure","activityPressure"),MenuItem("Drive Health"){showDrives()},MenuItem("Crash Reports"){showCrashReports()},.divider,
            MenuItem("Save Report"){saveReport()},MenuItem("Clear History"){samples=Array(samples.suffix(1));points=Array(points.suffix(1));past=nil;updateList()}]
}
private func showDrives() {
    if frame_time()-askedDrives>60 {askedDrives=frame_time();_=sendSetting("activity","drives;")}
    soon();popup("activityDrives")
}
/// The menus in the menu bar, arranged like the ones on a Mac.
private func barMenu(_ name:String)->[MenuItem]? {
    let more=moreItems(),panels=6..<11
    switch name {
    case "File":return Array(more[12...])+[.divider,MenuItem("Close Window","⌘W"){closePage("activity")}]
    case "View":
        return ActivityTab.allCases.map{t in MenuItem(t.title,"⌘\(t.rawValue+1)",checked:t==tab){if tab != t {tab=t}}}+[.divider]+Array(more[..<5])+[.divider]+processItems()
    case "Window":
        var rows=commandMenu("Window",["Minimize","Zoom","-"]+menuWindows().map(windowTitle))
        rows.insert(contentsOf:Array(more[panels])+[.divider],at:3)
        return rows
    default:return nil
    }
}
func activityOverlay(_ name:String)->Bool {
    if page=="activity",let rows=barMenu(name) {drawMenu(name,rows,minimum:210);return true}
    let surface=MenuSurface.frost(colors.s_group)
    switch name {
    case "activityMore":drawMenu(name,moreItems(),minimum:210,surface:surface)
    case "activityItem":drawMenu(name,processItems(),minimum:200,surface:surface)
    case "activityColumns":drawMenu(name,columnItems(),surface:surface)
    case "activityGraph":
        let t=tab,data=showsData(t)
        drawMenu(name,[MenuItem(t == .disk ? "IO":"Packets",checked:!data){keep("activity_graphs",t.key,0)},MenuItem("Data",checked:data){keep("activity_graphs",t.key,1)}],minimum:110,surface:surface)
    case "activityInspect":inspector()
    case "activityCores":corePanel()
    case "activityPressure":pressurePanel()
    case "activityDrives":drivePanel()
    case "activityCrashes":crashPanel(floating(702,498,"Crash Reports"))
    default:return false
    }
    return true
}

// MARK: Panels above the window

private func floating(_ w:Int,_ h:Int,_ title:String)->Box {
    let area=Box(8,Metric.barHeight+6,width-16,height-Metric.barHeight-14),home=windowBox("activity") ?? area
    let ww=min(w,area.w),hh=min(h,area.h)
    let b=Box(min(area.right-ww,max(area.x,home.cx-ww/2)),min(area.bottom-hh,max(area.y,home.cy-hh/2)),ww,hh)
    if compactFrames {alertPanel(b)} else {
        shadow(b,11);gpu.paint(b,colors.window,11);gpu.outline(b,11,dark ? 0xffffff:0,dark ? 0.16:0.14)
    }
    button(b){}
    gpu.text(gpu.fitted(title,b.w-90,14,face:.bold),b.cx,b.y+21,14,ink,center:true,face:.bold)
    let close=Box(b.x+12,b.y+10,22,22)
    if button(close,{overlay=""}) {gpu.rect(close,ink,11,0.1)}
    symbol("fine-cross",close.cx,close.cy,15,muted)
    return b
}
private func inspector() {
    guard let who=inspected else {overlay="";return}
    let now=live?.process(who.pid,who.start),d=live?.detail.flatMap{$0.pid==who.pid && $0.start==who.start ? $0:nil}
    let b=floating(660,520,who.name+" (\(who.pid))"+(live != nil && now==nil ? " — Ended":""))
    let last=now ?? samples.last{$0.process(who.pid,who.start) != nil}?.process(who.pid,who.start)
    let parent=last.flatMap{p in live?.processes.first{$0.pid==p.parent}}
    func pair(_ x:Int,_ y:Int,_ w:Int,_ name:String,_ value:String) {
        gpu.text(name,x+104-gpu.measure(name,12),y,12,muted)
        gpu.text(gpu.fitted(value,w-112,12),x+112,y,12,ink)
    }
    let half=(b.w-24)/2
    if let p=last {
        pair(b.x+8,b.y+54,half,"Parent:",p.isKernel ? "–":(parent?.name ?? "–")+" (\(p.parent))")
        pair(b.x+8,b.y+74,half,"Started:",d.map{clock($0.began,"%b %-d, %Y, ")+clock($0.began)} ?? "–")
        pair(b.x+8,b.y+94,half,"State:",p.stateTitle+(p.nice>0 ? ", lower priority":""))
        pair(b.x+16+half,b.y+54,half,"User:",p.user)
        pair(b.x+16+half,b.y+74,half,"App:",p.app.isEmpty ? "–":p.app)
        pair(b.x+16+half,b.y+94,half,"Process Group:",d.map{String($0.group)} ?? "–")
        pair(b.x+8,b.y+114,b.w-24,"Program:",d?.program == "-" ? "–":d?.program ?? "–")
        pair(b.x+8,b.y+134,b.w-24,"Folder:",d?.folder == "-" ? "–":d?.folder ?? "–")
    }
    // What this one did over time. The Mac only shows that for the whole computer.
    let recent=samples.suffix(160).map{$0.process(who.pid,who.start)}
    for (i,(title,metric)) in [("% CPU",ActivityProcess.Metric.cpu),("MEMORY",.memory)].enumerated() {
        let g=Box(b.x+16+i*((b.w-44)/2+12),b.y+154,(b.w-44)/2,72)
        card(g,5,both(0xffffff,0x343434),boxLine)
        let series=recent.map{max(0,$0?[metric] ?? 0)}
        gpu.text(title,g.x+10,g.y+11,10,muted,face:.bold)
        let value=last.map{metric == .cpu ? Format.one($0[.cpu]):Format.memory($0[.memory])} ?? "–"
        gpu.text(value,g.right-10-gpu.measure(value,11),g.y+11,11,ink)
        plot(g.child(4,22,g.w-8,g.h-26),[series],[i==0 ? userShade:calmShade],most:max((series.max() ?? 0)*1.1,i==0 ? 5:1))
    }
    let names=["Memory","Statistics","Open Files"],strip=Box(b.cx-150,b.y+238,300,26)
    gpu.paint(strip,colors.fill,6)
    for (i,n) in names.enumerated() {
        let c=strip.child(i*100,0,100,26)
        if i==inspectorTab {card(c,6,colors.key.rgb,colors.keyline.rgb)}
        gpu.text(n,c.cx,c.cy,12,ink,center:true)
        button(c){inspectorTab=i;sheetOffset=0}
    }
    var list=[(String,String)]()
    func size(_ i:Int)->String {d.map{Format.memory($0.sizes[i])} ?? "–"}
    switch inspectorTab {
    case 0:list=[("Real Memory Size",size(0)),("Virtual Memory Size",size(1)),("Shared Memory Size",size(2)),("Private Memory Size",size(3)),
                 ("With Its Part of Shared Memory",size(4)),("Moved to Swap",size(5)),("Graphics Memory",last.map{Format.memory($0[.gpuMemory])} ?? "–")]
    case 1:
        func count(_ i:Int)->String {d.map{Format.count($0.counts[i])} ?? "–"}
        if let p=last {
            list=[("Threads",Format.count(p[.threads])),("CPU Time",Format.time(p[.time])),("Context Switches",count(2)),("Faults",count(0)),("Page Ins",count(1)),
                  ("Priority (nice)",String(p.nice)),("Bytes Read",Format.data(p[.read])),("Bytes Written",Format.data(p[.written])),
                  ("Bytes Sent",Format.data(p[.sent])),("Bytes Received",Format.data(p[.received]))]
        }
    default:
        let open=d?.open ?? []
        list=open.contains{$0.0<0} ? [("Only \(last?.user ?? "its owner") may see these.","")]:open.map{("\($0.0)  "+ActivityDetail.kind($0.1),$0.1)}
        if d != nil && open.isEmpty {list=[("No open files","")]}
    }
    let area=Box(b.x+16,b.y+274,b.w-32,b.h-274-54),fit=area.h/24
    card(area,5,both(0xffffff,0x262628),boxLine)
    sheetLimit=max(0,list.count-fit);sheetOffset=min(sheetOffset,sheetLimit)
    gpu.clipped(area.inset(1)) {
        for (i,row) in list.dropFirst(sheetOffset).prefix(fit+1).enumerated() {
            let r=area.child(1,1+i*24,area.w-2,24)
            if (i+sheetOffset)%2==1 {gpu.rect(r,ink,0,dark ? 0.045:0.035)}
            let split=inspectorTab==2 && !row.1.isEmpty ? 116:250
            gpu.text(gpu.fitted(row.0,row.1.isEmpty ? r.w-24:split-16,12),r.x+12,r.cy,12,ink)
            gpu.text(gpu.fitted(row.1,r.w-split-26,12),r.x+split,r.cy,12,ink)
        }
    }
    scrollIndicator(area.inset(1),sheetOffset,sheetLimit,inside:true){sheetOffset=$0}
    let own=now?.control==true && live?.mayAct==true && past==nil
    if let p=now {
        smallButton(Box(b.x+16,b.bottom-41,92,28),p.paused ? "Resume":"Pause…",enabled:own){request(p.paused ? "resume":"pause",[p])}
        let lower=p.nice>0
        smallButton(Box(b.x+116,b.bottom-41,lower ? 170:130,28),lower ? "Restore Normal Priority":"Lower Priority…",enabled:own && (!lower || live?.mayRaise==true)){request(lower ? "normal":"lower",[p])}
        smallButton(Box(b.right-108,b.bottom-41,92,28),"Quit…",enabled:own){request("quit",[p])}
    }
}
/// Bars of small lights on black for each core, or for the parts of the graphics card.
private func corePanel() {
    let list=samples.suffix(200)
    var cells=[(title:String,values:[(Double,Double)])]()
    if coresOfCard {
        for (title,get) in [("Load",{max(0,$0.graphic(0))}),("Memory",{$0.graphic(2)>0 ? 100*$0.graphic(1)/$0.graphic(2):0}),
                            ("Video Encoder",{max(0,$0.graphic(8))}),("Video Decoder",{max(0,$0.graphic(9))})] as [(String,(ActivitySample)->Double)] {
            cells.append((title,list.map{(0,get($0))}))
        }
    } else if let cores=live?.cores {
        let mixed=cores.contains{$0.small} && !cores.allSatisfy{$0.small}
        for (n,c) in cores.enumerated() {
            cells.append(("Core \(n+1)"+(mixed ? c.small ? " — Efficiency":" — Performance":""),list.map{n<$0.cores.count ? ($0.cores[n].system,$0.cores[n].user):(0,0)}))
        }
    }
    guard !cells.isEmpty else {_=floating(420,160,"Reading…");return}
    let across=coresOfCard ? 2:cells.count>12 ? 4:cells.count>4 ? 3:2,down=(cells.count+across-1)/across
    let cw=coresOfCard ? 220:min(200,(width-60)/across),ch=coresOfCard ? 104:min(100,max(44,(height-140)/down))
    let b=floating(across*(cw+4)+20,down*(ch+4)+56,coresOfCard ? "GPU History":"CPU History")
    for (n,cell) in cells.enumerated() {
        let r=Box(b.x+12+n%across*(cw+4),b.y+42+n/across*(ch+4),cw,ch)
        gpu.rect(r,0)
        let steps=(r.h-2)/3,shownValues=cell.values.suffix((r.w-2)/4)
        for (i,v) in shownValues.enumerated() {
            let x=r.right-1-(shownValues.count-i)*4
            let low=min(steps,Int((v.0/100*Double(steps)).rounded())),all=min(steps,max(low,Int(((v.0+v.1)/100*Double(steps)).rounded())))
            if low>0 {gpu.rect(Box(x,r.bottom-1-low*3,3,low*3),0xe14535)}
            if all>low {gpu.rect(Box(x,r.bottom-1-all*3,3,(all-low)*3),0x5cbf4d)}
        }
        for k in 0..<steps {gpu.rect(Box(r.x,r.bottom-1-k*3,r.w,1),0)}
        gpu.text(gpu.fitted(cell.title,r.w-12,12),r.x+6,r.y+11,12,0xffffff,face:.medium)
    }
}
private func pressurePanel() {
    let b=floating(680,372,"Memory Pressure")
    guard let s=live else {return}
    let m=s.memory,level=Int(m[9])
    gpu.text(["Normal. There is enough memory, and programs don’t wait for it.","Higher than usual. Programs sometimes wait for memory, or little of it is left.",
              "Critical. Programs wait for memory. Quit some that you don’t need."][min(2,max(0,level))],b.x+16,b.y+50,12,ink)
    let g=Box(b.x+16,b.y+66,b.w-32,190)
    card(g,5,both(0xffffff,0x343434),boxLine)
    for k in 1...3 {gpu.rect(Box(g.x+4,g.y+g.h*k/4,g.w-8,1),boxLine,0,0.5)}
    pressureGraph(g.inset(4))
    func p(_ i:Int)->String {Format.percent(m[i])}
    boxes(Box(b.x,b.y+268,b.w,90),[214,214,214],[
        .lines([line("Some Waited, 10 s:",p(10),m[10]>=5 ? warnText:nil),line("Some Waited, 1 min:",p(11)),line("Some Waited, 5 min:",p(12)),line("Pressure:",Format.percent(100*s.pressure,0))]),
        .lines([line("All Waited, 10 s:",p(13),m[13]>=5 ? systemText:nil),line("All Waited, 1 min:",p(14)),line("All Waited, 5 min:",p(15)),line("Available:",Format.memory(m[1]))]),
        .lines([line("Swap Used:",Format.memory(m[4])),line("Swap Size:",Format.memory(m[5])),line("Compressed:",Format.memory(m[8])),line("Cached Files:",Format.memory(m[3]))])])
}
private func drivePanel() {
    let b=floating(760,360,"Drive Health"),list=live?.drives ?? []
    let widths=[272,92,96,84,104,80],titles=["Drive","Connection","Capacity","Life Left","Temperature","Status"]
    let area=Box(b.x+16,b.y+44,b.w-32,b.h-44-116)
    card(area,5,both(0xffffff,0x262628),boxLine)
    guard !list.isEmpty else {
        gpu.text(frame_time()-askedDrives<8 ? "Asking the drives…":"No drives answered.",area.cx,area.cy,13,muted,center:true);return
    }
    driveIndex=min(driveIndex,list.count-1)
    func cells(_ r:Box,_ values:[String],_ colors:[Int],_ size:Int) {
        var x=r.x
        for (i,v) in values.enumerated() {
            let right=(2...4).contains(i),t=gpu.fitted(v,widths[i]-20,size)
            gpu.text(t,right ? x+widths[i]-10-gpu.measure(t,size):x+12,r.cy,size,colors[i]);x+=widths[i]
        }
    }
    cells(area.child(1,0,area.w-2,26),titles,Array(repeating:ink,count:6),12)
    gpu.rect(area.child(1,25,area.w-2,1),boxLine)
    for (i,d) in list.prefix((area.h-26)/24).enumerated() {
        let r=area.child(1,26+i*24,area.w-2,24),on=i==driveIndex
        if on {gpu.rect(r,tint)} else if i%2==1 {gpu.rect(r,ink,0,dark ? 0.045:0.035)}
        let status:(String,Int)
        switch d.verdict {
        case .good:status=("Good",ink)
        case .watch:status=("Attention",warnText)
        case .failing:status=("Failing",systemText)
        case .unknown:status=("Unknown",muted)
        }
        let fg=on ? 0xffffff:ink
        cells(r,[d.model,d.kind,Format.data(d.size),Format.percent(d.life,0),d.heat<0 ? "–":Format.count(d.heat)+" °C",status.0],[fg,fg,fg,fg,fg,on ? 0xffffff:status.1],13)
        button(r){driveIndex=i}
    }
    let d=list[driveIndex]
    func bad(_ v:Double)->Int? {v>0 ? warnText:nil}
    boxes(Box(b.x,b.bottom-102,b.w,90),[240,240,240],[
        .lines([line("Planned Life Left:",Format.percent(d.life,0)),line("Spare Cells:",Format.percent(d.spare,0)),line("Data Written:",Format.data(d.written)),line("Data Read:",Format.data(d.read))]),
        .lines([line("Media Errors:",Format.count(d.errors),bad(d.errors)),line("Bad Blocks:",Format.count(d.bad),bad(d.bad)),line("Unsafe Shutdowns:",Format.count(d.unsafeStops))]),
        .lines([line("Powered On:",Format.span(d.hours)),line("Starts:",Format.count(d.starts)),line("Capacity:",Format.data(d.size))])])
}

// MARK: Keys, wheel and right click

private func move(_ by:Int) {
    guard !rows.isEmpty else {return}
    let ids=rows.map{$0.process.pid},at=anchor.flatMap{ids.firstIndex(of:$0)}
    let next=at.map{min(ids.count-1,max(0,$0+by))} ?? 0
    chosen=[ids[next]];anchor=ids[next]
    if next<offset {offset=next} else if next>=offset+visibleRows {offset=next-visibleRows+1}
}
func activityKey(_ key:Int32)->Bool {
    guard page=="activity",overlay.isEmpty,pending==nil else {return false}
    if focusField=="activity" {
        guard key==0xff1b || key==0xff54 || key==0xff0d else {return false}
        if key==0xff1b {needle="";updateList()} else if key==0xff54 {move(0)}
        focusField="";query="";dirty();return true
    }
    switch key {
    case 0xff52:move(-1)
    case 0xff54:move(1)
    case 0xff55:move(-visibleRows)
    case 0xff56:move(visibleRows)
    case 0xff50:move(-rows.count)
    case 0xff57:move(rows.count)
    case 0xff51,0xff53:
        guard let row=rows.first(where:{$0.process.pid==anchor}),row.opens,row.open==(key==0xff51) else {return true}
        fold(row.process.pid)
    case 32,0xff0d:inspectChosen()
    case 0xff1b:
        guard past != nil || !needle.isEmpty else {return false}
        past=nil;needle="";updateList()
    default:return false
    }
    dirty();return true
}
func activityShortcut(_ key:Int32,_ shift:Bool)->Bool {
    guard overlay.isEmpty else {return false}
    switch key {
    case 49...54:if let t=ActivityTab(rawValue:Int(key)-49) {tab=t}
    case 97:chosen=Set(rows.map{$0.process.pid})
    case 99:copyRows()
    case 105:inspectChosen()
    case 0xff08:request("quit")
    default:return false
    }
    dirty();return true
}
func activityScroll(_ direction:Int)->Bool {
    if overlay=="activityCrashes" {scrollCrashes(direction);return true}
    if overlay=="activityInspect" {sheetOffset=min(sheetLimit,max(0,sheetOffset+direction*3));dirty();return true}
    guard page=="activity",overlay.isEmpty,pending==nil else {return false}
    offset=max(0,offset+direction*3);dirty();return true
}
/// The menu for this place, or nothing.
func activityContext(_ x:Int,_ y:Int)->String? {
    if headBox.has(x,y) {return "activityColumns"}
    guard let hit=cells.last(where:{$0.0.has(x,y)}) else {
        guard let b=windowBox("activity"),y>b.y+Metric.titleUnified else {return "activityMore"}
        return y>b.bottom-116 && (tab == .disk || tab == .network) && abs(x-b.cx)<102 ? "activityGraph":"activityMore"
    }
    if !chosen.contains(hit.1) {chosen=[hit.1];anchor=hit.1}
    return "activityItem"
}

func activityHeader(_ search:TitleTool)->WindowHeader {
    let own=past==nil && live?.mayAct==true && targets.contains{$0.control}
    return WindowHeader(title:tab.title,tools:[
        TitleTool("pk-ring-stop","Stop process",enabled:own){_ in request("quit")},
        TitleTool("pk-ring-info","Inspect",enabled:!chosen.isEmpty){_ in inspectChosen()},
        TitleTool("pk-pax-chart","Graphs"){r in titlePopup(r,ActivityTab.allCases.map{t in MenuItem(t.title,checked:t==tab){tab=t}})},
        TitleTool("pk-ellipsis","More"){r in popup("activityMore",r.x,r.bottom)},search])
}
func refreshSecondClock() {second_clock(active || on("clock_seconds") ? 1:0)}

extension WidgetSurface {
    func systemMonitor() {
        let list=sample ? []:recentActivity
        let current=list.last
        let heat=sample ? 46:current?.heat ?? -1
        type("System Monitor",28,43,28,.bold)
        if heat>0 {type("CPU  "+Format.count(heat)+"°C",570,43,23,.medium,dim,2)}
        func graph(_ row:Int,_ name:String,_ color:Int,_ info:String,_ values:[Double],limit:Double=100) {
            let y=119+row*77
            type(name,28,y,24,.semibold)
            let data=sample ? (0..<32).map{n in
                Double([12,56,28,17][row])+Double((n*n*13+7*n+row*31)%23)
            }:values
            for i in 0..<32 {
                gpu.rect(layout.rect(148+i*7,y-26,5,53),fg,size(2),0.055)
            }
            for (i,v) in data.enumerated() {
                let h=max(3,min(53,Int(53*min(1,max(0,v)/limit))))
                let x=148+7*(32-data.count+i)
                gpu.rect(layout.rect(x,y+25-h,5,h),color,size(2))
            }
            type(info,572,y,24,.medium,fg,2)
        }
        let cpu=sample ? "32%":current.map{$0.interval>0 ? Format.percent(100-$0.idle,0):"…"} ?? "—"
        graph(0,"CPU",0x408bea,cpu,list.map{100-$0.idle})
        let ram=sample ? "9.40 GB":current.map{Format.memory($0.memory[2])} ?? "—"
        graph(1,"Memory",0x18b28e,ram,list.map{100*$0.memory[2]/$0.memory[0]})
        let card=current?.graphic(0) ?? -1
        graph(2,"GPU",0xa16aec,sample ? "18%":Format.percent(card,0),list.map{$0.graphic(0)}.filter{$0>=0})
        let net=list.map{$0.network.bytesInRate+$0.network.bytesOutRate}
        let rate=sample ? "2.6 MB/s":(current?.interval ?? 0)>0 ? Format.data(net.last ?? 0)+"/s":"—"
        graph(3,"Network",0xee9343,rate,net,limit:sample ? 100:max(1,net.max() ?? 1))
        rule(384)
        footer("Open Activity Monitor",419){openPage("activity")}
    }
}
