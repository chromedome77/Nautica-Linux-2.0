import PacificNativeKit

private var rangeIndex=0,category=0,offset=0,numberOfRows=6,total=0,metric=0,layout=0
private var status="Reading sources…",stamp="",manualIP="",sent="",selected="",requestError=""
private var recording=false,confirming=false,monitorOffset=0,monitorFilter=""
private var watching:String?
private var hosts=[String:String]()
private var autoResolve:Bool {on("trafficAutoResolve")}
private func hostname(_ ip:String)->String? {
    guard autoResolve || manualIP==ip,let name=hosts[ip],name != "No name available" else {return nil}
    return name
}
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
    selected="";manualIP="";confirming=false;sent="";dirty()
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
    if !stamp.isEmpty {
        records=[];bins=[];hosts=[:];selected="";manualIP="";confirming=false
        total=0;stamp="";status="Reading sources…"
    }
    if let device {
        let packet="analysis\t"+device
        if sent != packet {send(packet);sent=packet}
    } else if !sent.isEmpty {
        send("leave");sent=""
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
        records=[];bins=[];hosts=[:];total=0;return
    }
    guard (first[5]=="names")==autoResolve else {return}
    requestError=""
    recording=first[1]=="1";status=first[2];total=Int(first[3]) ?? 0;offset=Int(first[4]) ?? 0
    stamp=first[6]
    hosts=[:]
    for item in history where item.count==3 && item[0]=="name" {hosts[item[1]]=item[2]}
    bins=history[history.startIndex+1].dropFirst().map{$0.split(separator:",").compactMap{Int($0)}}.filter{$0.count==3}
    records=history.dropFirst(2).filter{$0.count==12 && $0[0]=="peer"}
    if !selected.isEmpty && !records.contains(where:{selection($0)==selected}) {selected="";manualIP=""}
}
private func chart(_ b:Box) {
    card(b,10,tile,stroke)
    let data=metric==0 ? 0:2
    let sum=bins.reduce(0){$0+$1[data]},flagged=bins.reduce(0){$0+$1[1]}
    let amount=metric==0 ? "\(sum) "+(sum==1 ? "event":"events"):capacity(sum)+" over TCP"
    let title=gpu.fitted(amount,b.w-300,15,face:.semibold)
    gpu.text(title,b.x+14,b.y+20,15,ink,face:.semibold)
    let x=b.x+gpu.measure(title,15,face:.semibold)+28
    gpu.rect(Box(x,b.y+12,1,16),stroke)
    gpu.text("\(flagged) flagged",x+14,b.y+20,12,flagged>0 ? networkOrange:muted,face:.medium)
    segmentedControl(b.child(b.w-157,7,146,26),["Events","Bytes"],metric){metric=$0;if abs(order)>4 {order=(order<0 ? -1:1)*(5+$0);setView()}}
    guard b.h>40 else {return}
    let plot=b.child(14,43,b.w-28,b.h-67)
    for i in 0...2 {gpu.rect(plot.child(0,i*plot.h/2,plot.w,1),ink,0,0.09)}
    let peak=max(1,bins.map{$0[data]}.max() ?? 0)
    for (i,bucket) in bins.enumerated() {
        let gap=rangeIndex==0 ? 8:2
        let x=i*plot.w/bins.count,w=(i+1)*plot.w/bins.count-x-gap
        let h=max(bucket[data]>0 ? 2:0,Int(Double(bucket[data])/Double(peak)*Double(plot.h)))
        let flag=metric==0 ? max(bucket[1]>0 ? 2:0,Int(Double(bucket[1])/Double(peak)*Double(plot.h))):0
        if h>0 {gpu.rect(plot.child(x+gap/2,plot.h-h,w,h),0x2489ff,min(3,h/2),0.88)}
        if flag>0 {gpu.rect(plot.child(x+gap/2,plot.h-flag,w,flag),0xff9f0a,min(3,flag/2))}
    }
    gpu.text(["5 minutes ago","1 hour ago","24 hours ago","7 days ago","30 days ago"][rangeIndex],plot.x,b.bottom-12,11,muted)
    gpu.text("Now",plot.right-24,b.bottom-12,11,muted)
    if metric==0 && flagged>0 {
        gpu.rect(Box(plot.cx-28,b.bottom-16,8,8),0xff9f0a,4)
        gpu.text("Flagged",plot.cx-14,b.bottom-12,11,muted)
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
        case 1:value=(hostname(row[2]).map{$0+"  ·  "+row[2]} ?? namedAddress(row[2]),row[2])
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
private func table(_ b:Box,_ pitch:Int) {
    let w=b.w,grouped=layout==0
    card(b,10,tile,stroke)
    let header=b.child(1,1,w-2,30)
    gpu.rect(header,ink,9,0.035)
    let extra=max(0,w-520),process=106+extra/5,amount=63+min(30,extra/10)
    let serviceWidth=96+extra/6,state=94+extra/6
    let starts=[12,12+process,w-amount-state-serviceWidth,w-amount-state,w-amount,w-12]
    let labels=[rangeIndex==0 ? "Process":"Protocol",autoResolve ? "Remote host":"Remote IP",grouped ? "Service":"Local / Peer","Status",metric==0 ? "Events":"Bytes"]
    for (i,title) in labels.enumerated() {
        let column=i==4 ? 5+metric:i+1,sorted=abs(order)==column
        let cell=b.child(starts[i]-5,3,starts[i+1]-starts[i]+(i==4 ? 10:0),25)
        let room=cell.w-(i==4 ? 0:20)
        let text=gpu.fitted(title,room-(sorted ? 19:8),11,face:.semibold)
        let width=gpu.measure(text,11,face:.semibold)
        let sort=cell.child(0,0,i==4 ? room:min(room,width+(sorted ? 20:9)),cell.h)
        let color=sorted ? networkBlue:muted
        let sortTitle=i==1 ? "Remote IP":title
        if windowTool(sort,"sort."+String(i),"Sort by "+sortTitle,{sortBy(column)}) {gpu.rect(sort,ink,5,0.07)}
        let x=i==4 ? sort.right-width-5:sort.x+5
        gpu.text(text,x,header.cy,11,color,face:.semibold)
        if sorted {gpu.text(order>0 ? "↑":"↓",i==4 ? x-11:x+width+3,header.cy,11,color)}
        guard i<4 else {continue}
        let mark=cell.child(sort.w,2,20,21)
        if windowTool(mark,"filter."+String(i),"Filter by "+title,{titlePopup(mark,filterMenu(i))}) {gpu.rect(mark,ink,5,0.09)}
        symbol("down",mark.cx,mark.cy,11,i==3 && category != 0 ? networkBlue:muted)
    }
    gpu.rect(b.child(1,30,w-2,1),stroke)
    var hover:[String]?
    for (i,row) in records.prefix(numberOfRows).enumerated() {
        let line=b.child(4,32+pitch*i,w-8,pitch-1)
        let key=selection(row),active=selected==key
        let peer=row[2],host=autoResolve ? hostname(peer):nil
        let description=[processName(row),host,peer,row[6]].compactMap{$0}.joined(separator:" · ")
        let over=windowTool(line,"traffic.row."+String(key.hashValue),description,checked:active){
            selected=active ? "":key;manualIP="";confirming=false
        }
        if over {hover=row}
        if active {gpu.rect(line,tint,6,dark ? 0.30:0.16)}
        else if over {gpu.rect(line,tint,6,0.09)}
        else if i%2==1 {gpu.rect(line,ink,5,0.032)}
        let ports=[row[4],row[5]].map{$0=="0" ? "–":$0}.joined(separator:" / ")
        let bytes=(Int(row[8]) ?? 0)+(Int(row[9]) ?? 0)
        let n=metric==0 ? row[7]:(row[3] != "TCP" || row[6] != "Connected" ? "–":bytes<1000 ? "\(bytes) B":capacity(bytes))
        let flagged = !row[10].isEmpty
        let tone=flagged ? networkOrange:["Blocked","Failed","Rejected"].contains(row[6]) ? networkRed:ink
        let columns=[processName(row),host ?? namedAddress(peer),grouped ? service(row):ports,row[6],n]
        for (j,title) in columns.enumerated() {
            let pad=j==3 && flagged ? 12:0
            let width=starts[j+1]-starts[j]-pad-(j==4 ? 0:10)
            let x=b.x+starts[j]+pad
            if pad>0 {gpu.rect(Box(x-12,line.cy-3,7,7),0xff9f0a,4)}
            if j==1,let host {
                gpu.text(gpu.fittedMiddle(host,width,12,face:.medium),x,line.cy-8,12,ink,face:.medium)
                gpu.text(gpu.fittedMiddle(namedAddress(peer),width,11),x,line.cy+8,11,muted)
            } else {
                let value=j==1 ? gpu.fittedMiddle(title,width,12):gpu.fitted(title,width,12)
                gpu.text(value,j==4 ? b.right-12-gpu.measure(value,12):x,line.cy,12,j==3 ? tone:ink)
            }
        }
    }
    if records.isEmpty {
        let empty = !requestError.isEmpty ? "Traffic unavailable":stamp.isEmpty ? status:"No matching traffic"
        gpu.text(empty,b.cx,b.y+31+(b.h-87)/2,13,muted,center:true)
    }
    footer(b.child(1,b.h-55,w-2,54),hover)
}
private func footer(_ b:Box,_ hover:[String]?) {
    gpu.rect(b.child(0,0,b.w,1),stroke)
    let x=b.x+11
    if confirming {
        gpu.text("Stop recording and erase all history?",x,b.cy,13,ink)
        smallButton(b.child(b.w-178,14,75,26),"Cancel",id:ControlID(windowScope(drawing),"traffic.cancel")){confirming=false}
        let erase=b.child(b.w-95,14,84,26)
        gpu.rect(erase,0xd53232,6)
        gpu.controlLabel("Erase",erase,13,0xffffff)
        windowTool(erase,"traffic.erase","Erase"){send("erase");rangeIndex=0;setView()}
        return
    }
    let start=offset*numberOfRows,end=min(total,start+numberOfRows)
    let pages=offset>0 || end<total
    let count=pages ? "\(start+1)–\(end) of \(total)":"\(total) "+(total==1 ? "row":"rows")
    let right=b.right-11-(pages ? 68:0),width=gpu.measure(count,12,face:.medium)
    gpu.text(count,right-width,b.cy,12,muted,face:.medium)
    if pages {
        pageButtons(Box(b.right-67,b.cy-12,56,24),back:offset>0,forward:end<total){offset+=$0;setView(false)}
    }
    let space=right-width-x-16
    if !requestError.isEmpty {
        gpu.text(gpu.fitted(requestError,space,12),x,b.cy,12,networkOrange)
    } else if let row=records.first(where:{selection($0)==selected}) {
        let ip=row[2],reason=row[10].isEmpty ? row[6]:row[10]
        let endpoint=row[3]+(row[5]=="0" ? "":" "+row[5])
        let lookup=autoResolve || manualIP==ip
        let room=space-(lookup ? 0:101)
        let detail=lookup ? (hosts[ip] ?? "Looking up name…"):reason
        let address=namedAddress(ip)
        let rest=room-gpu.measure(address+"  ·  ",12,face:.medium)
        let title=rest<48 ? address:address+"  ·  "+gpu.fittedMiddle(detail,rest,12,face:.medium)
        gpu.text(gpu.fitted(title,room,12,face:.medium),x,b.cy-9,12,ink,face:.medium)
        let volume="↓ "+capacity(Int(row[8]) ?? 0)+"   ↑ "+capacity(Int(row[9]) ?? 0)
        let figures=row[6]=="Connected" && row[3]=="TCP" ? volume:row[7]+(row[7]=="1" ? " event":" events")
        let context=rest<48 ? detail:lookup && !row[10].isEmpty ? reason:service(row)
        let info=[row[1],endpoint,context,figures].joined(separator:"  ·  ")
        gpu.text(gpu.fitted(info,room,11),x,b.cy+9,11,muted)
        if !lookup {
            smallButton(Box(x+room+10,b.cy-13,91,26),"Resolve IP",id:ControlID(windowScope(drawing),"traffic.resolve")){
                manualIP=ip;send("resolve\t"+ip)
            }
        }
    } else {
        if stamp.isEmpty {return}
        let source=status+"  ·  "+stamp
        let hint:String
        if let row=hover {
            let name=hostname(row[2]) ?? (row[10].isEmpty ? processName(row):row[10])
            hint=namedAddress(row[2])+"  ·  "+name+"  ·  "+service(row)
        } else if autoResolve && records.contains(where:{hosts[$0[2]]==nil}) {hint="Looking up host names…"}
        else if records.isEmpty {hint="Try a different time range or filter."}
        else {hint=autoResolve ? "Select a row for the full address and traffic details.":"Select a row to see connection details."}
        gpu.text(gpu.fitted(source,space,12,face:.medium),x,b.cy-9,12,status.hasPrefix("Sample") ? networkOrange:ink,face:.medium)
        gpu.text(gpu.fitted(hint,space,11),x,b.cy+9,11,muted)
    }
}
func trafficPanel(_ b:Box) {
    let w=b.w,wide=w>=840
    let graphHeight=b.h<455 ? 40:106
    let controls=78+graphHeight+12,top=controls+(wide ? 38:76)
    let pitch=autoResolve ? 42:30
    let h=max(top+87+pitch+14,b.h)
    if drawing==page {
        maxScroll=max(0,(h-b.h+23)/24)
        monitorOffset=scroll
        monitorFilter=focusField=="traffic" ? query:""
    }
    let root=b.offset(0,-min(h-b.h,monitorOffset*24))
    let available=h-top-87-14
    let previous=numberOfRows
    numberOfRows=min(50,max(1,available/pitch))
    if numberOfRows != previous {offset=offset*previous/numberOfRows}
    let text=addressSearch(monitorFilter)
    let allowed=text.utf8.allSatisfy{(48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || [32,43,45,46,58,95].contains($0)}
    let needle=allowed && text.utf8.count<=64 && (text.count<=5 || !text.allSatisfy{$0.isNumber}) ? text:"invalid"
    let prefix=analysisVisible ? "both\t"+(primaryLink?["device"] ?? "")+"\t":""
    let packet=prefix+(layout==0 ? "summary":"ports")+"\t\(rangeIndex)\t\(category)\t\(needle)\t\(offset)\t\(numberOfRows)\t\(order)"+(autoResolve ? "\tnames":"")
    if sent != packet {send(packet);sent=packet;manualIP=""}
    gpu.clipped(b) {
        gpu.rect(root.child(1,11,9,9),recording ? 0xff9500:0x31be72,5)
        gpu.text(recording ? "Recording · Up to 30 days":"Live · Memory only",root.x+17,root.y+15,13,ink,face:.semibold)
        smallButton(root.child(w-263,1,104,28),"Firewall…",id:ControlID(windowScope(drawing),"traffic.firewall")){settingsPage("firewall")}
        smallButton(root.child(w-151,1,151,28),recording ? "Stop & Clear…":"Save up to 30 Days",id:ControlID(windowScope(drawing),"traffic.record")) {
            if recording {confirming=true} else {send("record");setView()}
        }
        segmentedControl(root.child(0,40,w,28),["Live","1 hour","24 hours","7 days","30 days"],rangeIndex){i in rangeIndex=i;setView()}
        chart(root.child(0,78,w,graphHeight))
        let field=wide ? min(w/4,250):w-298
        searchBox(root.child(0,controls,field,28),"traffic",rangeIndex==0 ? "App, IP or port":"IP, port or protocol")
        let filters=wide ? root.child(field+10,controls,w-field-308,28):root.child(0,controls+38,w,28)
        segmentedControl(filters,["All","Flagged","Blocked","Failed","Routine"],category){i in category=i;setView()}
        segmentedControl(root.child(w-288,controls,148,28),["Summary","Ports"],layout){layout=$0;setView()}
        option(root.child(w-137,controls,148,28),"Auto Resolve",autoResolve,control:(ControlID(windowScope(drawing),"traffic.autoResolve"),"Auto Resolve")){
            toggle("trafficAutoResolve");hosts=[:];manualIP="";dirty()
        }
        let rowHeight=min(pitch+4,available/numberOfRows)
        let visible=min(numberOfRows,max(2,records.count))
        table(root.child(0,top,w,87+visible*rowHeight),rowHeight)
    }
}
