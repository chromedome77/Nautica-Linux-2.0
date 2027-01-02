import PacificNativeKit

let crashReportFile="Documents/Crash Reports.txt"
private var section=0,first=0,limit=0,latest = -10.0,stamp=""
private var groups=[[[String]]]()
func showCrashReports() {
    if page != "activity" {openPage("activity")}
    section=0;first=0;latest = -10
    popup("activityCrashes")
}
func scrollCrashes(_ by:Int) {
    first=min(limit,max(0,first+by*3));dirty()
}
private func readReport(){
    latest=frame_time()
    groups=[[],[],[]];stamp=""
    guard let text=volume.load(crashReportFile),text.utf8.count<=65536,text.hasPrefix("Nautica OS  ·  Crash Reports  ·  ") else {return}
    let lines=text.split(separator:"\n")
    stamp=String(lines[0].suffix(12))
    var part=0
    for line in lines.dropFirst(2) {
        if line.hasPrefix("Extension stops  ·") {part=1}
        if line.hasPrefix("Recovery tests  ·") {part=2}
        let fields=line.split(separator:"|").map{$0.split(separator:" ").joined(separator:" ")}
        guard fields.count==5,let n=Int(fields[1]),let week=Int(fields[2]),(0...1000000000).contains(week),
              (0...week).contains(n),groups[part].count<48 else {continue}
        groups[part].append(fields)
    }
}
func crashPanel(_ b:Box) {
    if frame_time()-latest>5 {readReport()}
    pulse_at(latest+5)
    let w=b.w-30
    segmentedControl(b.child(15,43,w,28),["Apps & processes","Extension stops","Recovery tests"],section){section=$0;first=0}
    let all=groups[section],cols=[13,w-350,w-286,w-224,w-104]
    let info=["Most frequent first. A signal describes how a process stopped.","These stops can include extension sandbox tests.","Simulated crashes during recovery tests."][section]
    gpu.text(gpu.fitted(info,w,12),b.x+17,b.y+89,12,muted)
    let table=b.child(15,106,w,b.h-156)
    card(table,9,tile,stroke)
    let count=max(1,(table.h-35)/30)
    limit=max(0,all.count-count);first=min(first,limit)
    for (j,title) in ["Process","24 h","7 d","Last seen","Top signal"].enumerated(){
        gpu.text(title,table.x+cols[j],table.y+16,11,muted,face:.semibold)
    }
    gpu.rect(table.child(0,31,w,1),stroke)
    for (i,row) in all.dropFirst(first).prefix(count).enumerated(){
        let line=table.child(3,32+i*30,w-6,30)
        if i%2==1 {gpu.rect(line,ink,5,0.035)}
        for (j,value) in row.enumerated() {
            let width=(j<4 ? cols[j+1]:w-6)-cols[j]-5
            gpu.text(gpu.fitted(value,width,12),table.x+cols[j],line.cy,12,j==1 && value != "0" ? tint:ink,face:j==1 ? .semibold:.regular)
        }
    }
    if all.isEmpty {gpu.text(stamp.isEmpty ? "No crash report available":"No reports in the last seven days",table.cx,table.cy,13,muted,center:true)}
    scrollIndicator(table,first,limit,inside:true){first=$0}
    gpu.text(stamp.isEmpty ? "Waiting for the local crash report":"Updated "+stamp+"   ·   "+String(all.count)+" processes",b.x+17,b.bottom-25,12,muted)
    smallButton(b.child(b.w-145,b.h-39,130,28),"Open Text Log",enabled:!stamp.isEmpty,primary:true){
        overlay="";editDocument("local:"+crashReportFile)
    }
}
