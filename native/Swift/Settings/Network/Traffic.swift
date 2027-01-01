import PacificNativeKit

private var rangeIndex=0,category=0,offset=0,numberOfRows=6,total=0,metric=0,layout=0
private var status="Reading sources…",stamp="",resolution="",sent="",selected="",requestError=""
private var recording=false,confirming=false,monitorOffset=0,monitorFilter=""
private var watching:String?
private var records=[[String]](),bins=[[Int]]()
private func selection(_ row:[String])->String {row[2...6].joined(separator:" ")+" "+row[11]}
private func service(_ row:[String])->String {
    if row[3]=="SSH" {return "SSH login"}
    let port=row[6]=="Connected" ? row[5]:row[4]
    switch port {
    case "53":return "DNS"
    case "853":return "Encrypted DNS"
    case "5353":return "Local names"
    case "67","68":return "DHCP"
    case "123":return "Time sync"
    case "443":return "HTTPS"
    case "80":return "HTTP"
    case "22":return "SSH"
    case "993":return "IMAP"
    case "587","465":return "SMTP"
    case "0":return row[3]
    default:return row[3]+" "+port
    }
}
private func setView(_ first:Bool=true) {
    if first {offset=0}
    selected="";resolution="";confirming=false;sent="";dirty()
}
private func send(_ packet:String) {
    requestError=sendRecord("traffic",packet) ? "":"Monitor unavailable"
}
func trafficTick() {
    let overview=stack.contains("settings") && pane=="network" && networkOverview
    let analysis=analysisVisible,history=stack.contains("settings") && pane=="traffic"
    if !analysis && !stashed.contains("networkanalysis") {forgetAnalysisSelection()}
    let device=overview || analysis ? primaryLink?["device"] ?? "":nil
    watchThroughput(device ?? "")
    if device != watching {resetDashboard();watching=device}
    if history {return} // trafficPanel requests both views in one sample when Analysis is open.
    monitorFilter=""
    if let device {
        let packet="analysis\t"+device
        if sent != packet {send(packet);sent=packet}
    } else if !sent.isEmpty {
        send("leave");sent="";records=[];bins=[];selected="";resolution="";confirming=false
    }
}
func receiveTraffic() {
    let rows=readRows("/run/traffic/status")
    guard let head=rows.first?.first,head != "hidden" else {return}
    if head=="dashboard",watching != nil {receiveDashboard(rows)}
    if head=="error",watching != nil {resetDashboard(rows[0].count>1 ? rows[0][1]:"Unavailable")}
    guard pane=="traffic",stack.contains("settings") else {return}
    let history=rows.drop(while:{$0.first != "state" && $0.first != "error"})
    guard let first=history.first else {return}
    guard first.count==7,first.first=="state",history.count>=2 else {
        requestError=first.count>1 ? first[1]:"Traffic data unavailable"
        records=[];bins=[];return
    }
    requestError=""
    recording=first[1]=="1";status=first[2];total=Int(first[3]) ?? 0;offset=Int(first[4]) ?? 0
    resolution=first[5];stamp=first[6]
    bins=history[history.startIndex+1].dropFirst().map{$0.split(separator:",").compactMap{Int($0)}}.filter{$0.count==3}
    records=history.dropFirst(2).filter{$0.count==12 && $0[0]=="peer"}
}
private func chart(_ b:Box) {
    card(b,10,tile,stroke)
    let data=metric==0 ? 0:2
    let sum=bins.reduce(0){$0+$1[data]},flagged=bins.reduce(0){$0+$1[1]}
    let amount=metric==0 ? "\(sum) "+(sum==1 ? "event":"events"):capacity(sum)+" over TCP"
    let summary=amount+"   ·   \(flagged) flagged"
    gpu.text(summary,b.x+14,b.y+20,14,flagged>0 ? (dark ? 0xffbe71:0xa54d00):ink,limit:b.w-196,face:.semibold)
    segmentedControl(b.child(b.w-175,7,163,26),["Events","Bytes"],metric){metric=$0;if abs(order)>4 {order=(order<0 ? -1:1)*(5+$0);setView()}}
    let help=flagged>0 ? "Review the orange rows for repeated login failures or blocks across several ports." :
        "Flags cover repeated login failures and blocks across several ports."
    gpu.text(gpu.fitted(help,b.w-28,12),b.x+14,b.y+43,12,muted)
    let plot=b.child(14,59,b.w-28,b.h-81)
    for i in 0...2 {gpu.rect(plot.child(0,i*plot.h/2,plot.w,1),ink,0,0.11)}
    let peak=max(1,bins.map{$0[data]}.max() ?? 0)
    for (i,bucket) in bins.enumerated() {
        let x=i*plot.w/bins.count,w=(i+1)*plot.w/bins.count-x-3
        let h=max(bucket[data]>0 ? 2:0,Int(Double(bucket[data])/Double(peak)*Double(plot.h)))
        let flag=metric==0 ? max(bucket[1]>0 ? 2:0,Int(Double(bucket[1])/Double(peak)*Double(plot.h))):0
        if h>0 {gpu.rect(plot.child(x,plot.h-h,w,h),0x2489ff,2,0.90)}
        if flag>0 {gpu.rect(plot.child(x,plot.h-flag,w,flag),0xff9f0a,2)}
    }
    gpu.text(["5 minutes ago","1 hour ago","24 hours ago","7 days ago","30 days ago"][rangeIndex],plot.x,b.bottom-11,11,muted)
    gpu.text("Now",plot.right-24,b.bottom-11,11,muted)
    if metric==0 && flagged>0 {
        gpu.rect(Box(plot.cx-40,b.bottom-15,8,8),0xff9f0a,4)
        gpu.text("Flagged",plot.cx-27,b.bottom-11,11,muted)
    }
}
/// 1 to 6 are the service's columns, negative from the highest down, 0 the newest first. The last title is events or bytes.
private var order=0
private func sortBy(_ column:Int) {
    // Numbers start with the highest. The third click goes back to the newest first.
    let first=column>=5 ? -column:column
    order=order==first ? -first:order == -first ? 0:first
    setView()
}
private func processName(_ row:[String])->String {
    rangeIndex>0 ? row[3]:row[6] != "Connected" ? (row[3]=="SSH" ? "SSH server":"Firewall log"):row[11].isEmpty ? "Unknown":row[11]
}
/// What the rows shown here can be narrowed to. It goes into the search field, where it can be seen and cleared.
private func filterMenu(_ column:Int)->[MenuItem] {
    let typed=focusField=="traffic" ? query:""
    if column==3 {
        return ["All","Flagged","Blocked","Failed","Routine"].enumerated().map{i,name in MenuItem(name,checked:category==i){category=i;setView()}}
    }
    var found=[(name:String,needle:String)]()
    for row in records {
        let port=row[6]=="Connected" ? row[5]:row[4],value:(name:String,needle:String)
        switch column {
        case 0:value=rangeIndex>0 ? (row[3],row[3]):(row[11],row[11])
        case 1:value=(namedAddress(row[2]),row[2])
        default:value=(service(row)+(service(row).hasSuffix(port) ? "":"  ·  "+port),port=="0" ? "":port)
        }
        if !value.needle.isEmpty,value.needle != "Multiple",!found.contains(where:{$0.needle==value.needle}) {found.append(value)}
    }
    found.sort{$0.name.lowercased()<$1.name.lowercased()}
    func search(_ text:String) {focusField=text.isEmpty ? "":"traffic";resultFocus=false;query=text;setView()}
    return [MenuItem("All",checked:typed.isEmpty){search("")}]+(found.isEmpty ? []:[.divider])+found.prefix(20).map{item in
        MenuItem(item.name,checked:typed==item.needle){search(item.needle)}
    }
}
private func table(_ b:Box) {
    let w=b.w
    card(b,9,tile,stroke)
    let grouped=layout==0
    let starts=[12,w/4,w-305,w-202,w-70]
    let labels=[rangeIndex==0 ? "Process":"Protocol","Remote IP",grouped ? "Usual service":"Local / Remote","Status",metric==0 ? "Events":"Bytes"]
    for (i,title) in labels.enumerated() {
        let column=i==4 ? 5+metric:i+1,sorted=abs(order)==column
        let cell=b.child(starts[i]-6,3,(i<4 ? starts[i+1]:w-4)-starts[i],24)
        if windowTool(cell,"sort."+String(i),"Sort by "+title,{sortBy(column)}) {gpu.rect(cell,ink,5,0.06)}
        gpu.text(title,b.x+starts[i],b.y+15,11,sorted ? ink:muted,face:.semibold)
        let end=b.x+starts[i]+gpu.measure(title,11,face:.semibold)
        if sorted {symbol(order>0 ? "up":"down",end+8,b.y+15,10,tint)}
        guard i<4 else {continue}
        let on=i==3 && category != 0,mark=Box(min(end+15,cell.right-18),b.y+6,18,18)
        if windowTool(mark,"filter."+String(i),"Filter by "+title,{titlePopup(mark,filterMenu(i))}) {gpu.rect(mark,ink,5,0.12)}
        symbol("down",mark.cx,mark.cy,11,on ? tint:muted)
    }
    gpu.rect(b.child(0,29,w,1),stroke)
    for (i,row) in records.prefix(numberOfRows).enumerated() {
        let line=b.child(4,31+30*i,w-8,29)
        let key=selection(row)
        let over=button(line){selected=key;resolution="";confirming=false}
        let suspect = !row[10].isEmpty
        let name=suspect ? (row[6]=="Failed" ? "Repeated failures":"Multiple blocks"):row[6]
        let tone=suspect || row[6]=="Failed" ? (dark ? 0xffbe71:0xa54d00):ink
        if selected==key {gpu.rect(line,tint,6,0.24)}
        else if over {gpu.rect(line,ink,6,0.06)}
        let ports=[row[4],row[5]].map{$0=="0" ? "–":$0}.joined(separator:" / ")
        let bytes=(Int(row[8]) ?? 0)+(Int(row[9]) ?? 0)
        let n=metric==0 ? row[7]:(row[3] != "TCP" || row[6] != "Connected" ? "–":bytes<1000 ? "\(bytes) B":capacity(bytes))
        let process=processName(row)
        for (j,title) in [process,namedAddress(row[2]),grouped ? service(row):ports,name,n].enumerated() {
            let width=(j<4 ? starts[j+1]:w)-starts[j]-5
            gpu.text(gpu.fitted(title,width,j==4 ? 11:12),b.x+starts[j],line.cy,j==4 ? 11:12,j==3 ? tone:ink)
        }
    }
    if records.isEmpty {gpu.text("No matching traffic",b.cx,b.cy+13,13,muted,center:true)}
}
private func footer(_ b:Box) {
    if confirming {
        gpu.text("Stop recording and erase all history?",b.x,b.y+18,13,ink)
        smallButton(b.child(b.w-168,5,75,26),"Cancel"){confirming=false}
        let erase=b.child(b.w-85,5,85,26)
        gpu.rect(erase,0xd53232,6)
        gpu.text("Erase",erase.cx,erase.cy,13,0xffffff,center:true,face:.medium)
        button(erase){send("erase");rangeIndex=0;setView()}
    } else if let row=records.first(where:{selection($0)==selected}) {
        let reason=row[10].isEmpty ? row[6]:row[10]
        let endpoint=row[3]+(row[5]=="0" ? "":" port "+row[5])
        gpu.text(gpu.fitted(namedAddress(row[2])+"   ·   "+endpoint+"   ·   "+reason,b.w-110,12),b.x,b.y+12,12,ink,face:.medium)
        let volume="↓ "+capacity(Int(row[8]) ?? 0)+"    ↑ "+capacity(Int(row[9]) ?? 0)
        let purpose:String
        switch service(row) {
        case "HTTPS":purpose="Secure web port"
        case "HTTP":purpose="Web port"
        case "DHCP":purpose="Network address assignment"
        case "DNS":purpose="Domain name lookup"
        case "SSH login":purpose="Remote sign-in attempt"
        case "SSH":purpose="Remote access port"
        default:purpose=service(row)
        }
        let figures=row[6]=="Connected" && row[3]=="TCP" ? volume:row[7]+(row[7]=="1" ? " event":" events")
        let detail=resolution.isEmpty ? row[1]+"    "+purpose+"    "+figures:resolution
        gpu.text(gpu.fitted(detail,b.w-110,12),b.x,b.y+32,12,muted)
        smallButton(b.child(b.w-95,7,95,26),"Resolve IP"){resolution="Looking up name…";send("resolve\t"+row[2])}
    } else {
        let hint=rangeIndex==0 ? "Process names come from open connections. Select a row for details.":"Process names are available only in Live. Select a row for details."
        gpu.text(hint,b.x,b.y+11,12,muted,limit:b.w)
        gpu.text("Services are estimated from ports. Short connections may be missed.",b.x,b.y+30,11,muted,limit:b.w)
    }
    let bottom=b.bottom-15
    let count=total==0 ? "0 rows":"\(offset*numberOfRows+1)–\(min(total,(offset+1)*numberOfRows)) of \(total)"
    gpu.text(count,b.x,bottom,12,muted)
    gpu.text(gpu.fitted(requestError.isEmpty ? status+"  ·  "+stamp:requestError,b.w-200,11),b.x+100,bottom,11,requestError.isEmpty && !status.hasPrefix("Sample") ? muted:dark ? 0xffbe71:0xa54d00,face:status.hasPrefix("Sample") ? .semibold:.regular)
    pageButtons(Box(b.right-57,bottom-12,56,24),back:offset>0,forward:(offset+1)*numberOfRows<total){offset+=$0;setView(false)}
}
func trafficPanel(_ b:Box) {
    let w=b.w
    // In a narrow window the filters get a row of their own.
    let narrow=w<680,drop=narrow ? 36:0
    let h=max(400+drop,b.h)
    if drawing==page {
        maxScroll=max(0,(h-b.h+23)/24)
        monitorOffset=scroll
        monitorFilter=focusField=="traffic" ? query:""
    }
    let root=b.offset(0,-min(h-b.h,monitorOffset*24))
    numberOfRows=min(50,max(1,(h-352-drop)/30))
    let text=addressSearch(monitorFilter)
    let allowed=text.utf8.allSatisfy{(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [32,43,45,46,58,95].contains($0)}
    let needle=allowed && text.utf8.count<=64 && (text.count<=5 || !text.allSatisfy{$0.isNumber}) ? text:"invalid"
    let prefix=analysisVisible ? "both\t"+(primaryLink?["device"] ?? "")+"\t":""
    let packet=prefix+(layout==0 ? "summary":"ports")+"\t\(rangeIndex)\t\(category)\t\(needle)\t\(offset)\t\(numberOfRows)\t\(order)"
    if sent != packet {send(packet);sent=packet;resolution="";selected=""}
    gpu.clipped(b) {
        gpu.rect(root.child(1,11,9,9),recording ? 0xff9500:0x31be72,5)
        gpu.text(recording ? "Recording · Up to 30 days":"Live · Memory only",root.x+17,root.y+15,13,ink,face:.semibold)
        smallButton(root.child(w-263,1,104,28),"Firewall…"){settingsPage("firewall")}
        smallButton(root.child(w-151,1,151,28),recording ? "Stop & Clear…":"Save up to 30 Days") {
            if recording {confirming=true} else {send("record");setView()}
        }
        segmentedControl(root.child(0,40,w,28),["Live","1 hour","24 hours","7 days","30 days"],rangeIndex){i in rangeIndex=i;setView()}
        chart(root.child(0,78,w,124))
        let modes=158,field=narrow ? w-modes-12:min(200,w/4)
        searchBox(root.child(0,212,field,28),"traffic",rangeIndex==0 ? "App, IP, port":"IP, port, type")
        segmentedControl(narrow ? root.child(0,248,w,28):root.child(field+12,212,w-field-modes-36,28),["All","Flagged","Blocked","Failed","Routine"],category){i in category=i;setView()}
        segmentedControl(root.child(w-modes,212,modes,28),["Summary","Ports"],layout){layout=$0;setView()}
        table(root.child(0,250+drop,w,33+numberOfRows*30))
        footer(root.child(2,h-68,w-4,68))
    }
}
