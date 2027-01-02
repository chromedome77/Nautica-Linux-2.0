import Glibc
import PacificNativeKit

func networkSpeed(_ bytes:Int)->String {
    let kb=Double(bytes)*0.008
    if kb<1000 {return "\(Int(kb.rounded())) Kbps"}
    return ActivityFormat.one(kb/1000)+" Mbps"
}

struct NetworkStream {
    typealias Socket=LiveConnections.Socket
    typealias App=LiveConnections.Group
    enum Kind:String {
        case open="Opened",present="Active",closed="Closed",traffic="Transfer",warning="Delay",blocked="Blocked",failed="Failed",log="Journal",status="Status",test="Check",peak="Spike"
        var alert:Bool {[.warning,.blocked,.failed,.peak].contains(self)}
    }
    struct Event {
        let stamp:String,kind:Kind,title:String,detail:String
        var socket:Socket?=nil
        var incoming:Int? {kind == .traffic ? socket?.received:nil}
        var outgoing:Int? {kind == .traffic ? socket?.sent:nil}
        var text:String {"\(stamp)  \(kind.rawValue)  \(title)  ·  \(detail)"}
    }
    struct Scan {
        let time:Int,stamp:String,interval:Int,totals:[Int]?,delay:Int
        let sockets:[Socket],apps:[App],opened:Set<String>
        let slow:Int,internet:Int
        func rate(_ n:Int)->Int? {interval>0 ? Int(Double(n)*1000/Double(interval)):nil}
    }
    static func clock(_ seconds:Int)->String {
        var t=seconds,parts=tm()
        localtime_r(&t,&parts)
        func two(_ x:Int32)->String {x<10 ? "0\(x)":"\(x)"}
        return two(parts.tm_hour)+":"+two(parts.tm_min)+":"+two(parts.tm_sec)
    }
    private(set) var scans=[Scan](),events=[Event](),filtered=[Event]()
    private var previous=[String:Socket](),comparable=false,lastStatus="",lastLink="",lastPeak=0
    private var term="",category=0,order=0
    private(set) var frozen:[Event]?
    var latest:Scan? {scans.last}
    static func nearest(_ time:Int,in scans:[Scan])->Scan? {
        guard let scan=scans.min(by:{abs($0.time-time)<abs($1.time-time)}),abs(scan.time-time)<=3000 else {return nil}
        return scan
    }
    mutating func filter(_ text:String,_ kind:Int,_ sort:Int=0) {
        let needle=text.lowercased()
        if needle==term && category==kind && order==sort {return}
        term=needle;category=kind;order=sort;refresh()
    }
    private mutating func refresh() {
        let words=term.split(separator:" ").map(String.init)
        filtered=(frozen ?? events).filter{event in
            if category==1 && !event.kind.alert {return false}
            if category==2 && event.socket==nil {return false}
            if words.isEmpty {return true}
            let text=event.text.lowercased()
            return words.allSatisfy{text.contains($0)}
        }
        let column=abs(order),ascending=order>0
        if column==1 && ascending {filtered.reverse()}
        if column<2 {return}
        func field(_ e:Event)->String {
            let s=e.socket
            switch column {
            case 2:return e.kind.rawValue
            case 3:return s?.process ?? e.title
            case 4:return s?.pid ?? ""
            case 5:return s?.transport ?? ""
            case 6:return s?.local ?? ""
            case 7:return s?.host ?? ""
            case 8:return s?.remote ?? ""
            case 9:return s?.delay ?? ""
            case 10:return e.incoming.map(String.init) ?? ""
            default:return e.outgoing.map(String.init) ?? ""
            }
        }
        filtered.sort{a,b in
            let x=field(a),y=field(b)
            if x.isEmpty || y.isEmpty {return !x.isEmpty}
            if let l=Double(x),let r=Double(y),![3,7].contains(column) {return ascending ? l<r:l>r}
            return ascending ? x<y:x>y
        }
    }
    mutating func pause(_ stop:Bool) {frozen=stop ? events:nil;refresh()}
    mutating func breakContinuity() {
        scans=[];previous=[:];comparable=false;lastPeak=0
        pause(false)
    }
    mutating func clear() {events=[];frozen=nil;refresh()}
    mutating func add(_ entry:Event) {
        events.insert(entry,at:0)
        if events.count>500 {events.removeLast()}
        if frozen==nil {refresh()}
    }
    mutating func ingest(_ rows:[[String]],_ sockets:[Socket],totals:[Int]?,delay:Int,status:String,link:String,peak:Int) {
        guard let scan=rows.first(where:{$0.first=="scan"}),scan.count==5,
              let time=Int(scan[1]),time>0,time>(latest?.time ?? 0),let span=Int(scan[2]),let wall=Int(scan[3]) else {return}
        let stamp=Self.clock(wall),complete=totals?.first==sockets.count
        let continuity=comparable && complete && time-(latest?.time ?? 0)<10000
        let interval=continuity && time-(latest?.time ?? 0)==span ? span:0
        var slowCount=0
        var next=[String:Socket](),apps=[String:App](),opened=Set<String>(),batch=[Event]()
        func emit(_ kind:Kind,_ title:String,_ detail:String,_ socket:Socket?=nil) {
            if batch.count<360 {batch.append(Event(stamp:stamp,kind:kind,title:title,detail:detail,socket:socket))}
        }
        let ports=["443":"HTTPS","80":"HTTP","22":"SSH","53":"DNS","853":"Encrypted DNS","67":"DHCP","68":"DHCP","993":"IMAP","123":"NTP"]
        func describe(_ x:Socket)->String {
            let pid=x.pid.isEmpty ? "":"  ·  PID "+x.pid
            return "\(x.transport)  ·  Local port \(x.local)"+pid+(x.delay.isEmpty ? "":"  ·  RTT \(x.delay) ms")
        }
        for item in sockets {
            let key=item.key
            next[key]=item
            apps[item.process,default:App(name:item.process)].add(item,byApp:true)
            let old=continuity ? previous[key]:nil
            let slow=(Double(item.delay) ?? 0)>=150
            if old==nil && continuity {opened.insert(key)}
            if slow {slowCount+=1}
            guard batch.count<360 else {continue}
            let service=ports[item.remote].map{"  ·  "+$0+" port"} ?? ""
            let label=item.process+"  →  "+item.endpoint+service
            if old==nil {emit(continuity ? .open:.present,label,describe(item),item)}
            if slow && (Double(old?.delay ?? "") ?? 0)<150 {emit(.warning,label,describe(item),item)}
            if interval>0 && item.tcp && (item.received>0 || item.sent>0) {
                emit(.traffic,label,describe(item)+"  ·  ↓ "+ActivityFormat.data(Double(item.received))+"   ↑ "+ActivityFormat.data(Double(item.sent)),item)
            }
        }
        if continuity {
            for (key,item) in previous where next[key]==nil && batch.count<400 {
                batch.append(Event(stamp:stamp,kind:.closed,title:item.process+"  →  "+item.endpoint,detail:describe(item),socket:item))
            }
        }
        comparable=complete;previous=next
        if status != lastStatus || link != lastLink {
            batch.append(Event(stamp:stamp,kind:.status,title:link,detail:status))
            lastStatus=status;lastLink=link
        }
        if continuity && peak>125000 && peak>4*lastPeak {
            batch.append(Event(stamp:stamp,kind:.peak,title:"Interface traffic increased",detail:"Peak "+networkSpeed(peak)))
        }
        lastPeak=peak
        for row in rows where row.first=="event" && row.count==7 {
            let kind:Kind=row[2]=="Failed" ? .failed:["Blocked","Rejected"].contains(row[2]) ? .blocked:.log
            let title=kind == .failed ? "SSH login from "+row[5]:(kind == .log ? row[2]+" ":"")+row[3]+"  ·  "+row[5]
            let local=row[4]=="0" ? "":"  ·  Local port "+row[4]+(ports[row[4]].map{" ("+$0+")"} ?? "")
            let detail=(row[6]=="0" ? "System journal":"Remote port "+row[6])+local
            batch.append(Event(stamp:Int(row[1]).map(Self.clock) ?? stamp,kind:kind,title:title,detail:detail))
        }
        if batch.isEmpty {emit(.status,totals==nil ? status:"\(sockets.count) open sockets","No changes since the last scan")}
        events=Array((batch.reversed()+events).prefix(500))
        if frozen==nil {refresh()}
        let ranked=apps.values.filter{$0.tcp>0}.sorted{$0.volume==$1.volume ? $0.name<$1.name:$0.volume>$1.volume}
        scans.append(Scan(time:time,stamp:stamp,interval:interval,totals:totals,delay:delay,sockets:sockets,apps:ranked,opened:opened,slow:slowCount,internet:Int(scan[4]) ?? -1))
        var count=scans.reduce(0){$0+$1.sockets.count}
        while scans.count>1 && (scans.count>64 || time-scans[0].time>120000 || count>16384) {count-=scans.removeFirst().sockets.count}
    }
}
