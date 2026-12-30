import Glibc

/// What one process does. A value that this account may not read is -1.
public struct ActivityProcess {
    public enum Metric:Int,CaseIterable {
        case threads,cpu,time,wakes,memory,files,energy,average,read,written,readRate,writeRate
        case sent,received,packetsOut,packetsIn,gpu,gpuTime,gpuMemory
    }
    public static let first=13
    public let pid,start,parent,group,nice:Int
    public var name:String
    public let app,user,kind,state:String
    public let control,awake:Bool
    var values:[Double]
    init?(_ f:[String]) {
        guard f.count==Self.first+Metric.allCases.count,f[0]=="p",let a=Int(f[1]),a>=0,let b=Int(f[2]),b>=0,
              let c=Int(f[3]),let d=Int(f[4]),let n=Int(f[12]) else {return nil}
        pid=a;start=b;parent=c;group=d;nice=n
        name=f[5];app=f[6]=="-" ? "":f[6];user=f[7];kind=f[8];state=f[9]
        control=f[10]=="1";awake=f[11]=="1"
        values=f[Self.first...].compactMap{text in Double(text).flatMap{$0.isFinite ? $0:nil}}
        guard values.count==Metric.allCases.count else {return nil}
    }
    /// An app with everything that it started, as one row. It has its own number, so that it is never taken for a process.
    init(_ members:[ActivityProcess],_ head:ActivityProcess) {
        pid = -head.pid;start=head.start;parent=0;group=head.pid;nice=0
        name=head.app;app=head.app;user=head.user;kind=head.kind;state=head.state
        control=members.contains{$0.control};awake=members.contains{$0.awake}
        values=Metric.allCases.map{m in
            let known=members.map{$0[m]}.filter{$0>=0}
            return known.isEmpty ? -1:known.reduce(0,+)
        }
    }
    public subscript(_ m:Metric)->Double {values[m.rawValue]}
    public var isKernel:Bool {pid==0}
    public var paused:Bool {state=="T" || state=="t"}
    public var stateTitle:String {
        ["R":"Running","S":"Sleeping","D":"Waiting","Z":"Ended","T":"Paused","t":"Paused","I":"Idle"][state] ?? state
    }
}

public struct ActivityFlow {
    public let countIn,countOut,bytesIn,bytesOut,countInRate,countOutRate,bytesInRate,bytesOutRate:Double
    init(_ v:ArraySlice<Double>) {
        let n=Array(v)
        countIn=n[0];countOut=n[1];bytesIn=n[2];bytesOut=n[3];countInRate=n[4];countOutRate=n[5];bytesInRate=n[6];bytesOutRate=n[7]
    }
}
public struct ActivityDrive {
    public let model,kind:String
    public let size,life,spare,heat,written,read,hours,starts,unsafeStops,errors,bad:Double
    public let failing:Bool
    init?(_ f:[String]) {
        guard f.count==15 else {return nil}
        let n=f[3...].compactMap(Double.init)
        guard n.count==12 else {return nil}
        model=f[1];kind=f[2];size=n[0];life=n[1];spare=n[2];heat=n[3];written=n[4];read=n[5];hours=n[6]
        starts=n[7];unsafeStops=n[8];errors=n[9];bad=n[10];failing=n[11]==1
    }
    public enum Verdict {case unknown,good,watch,failing}
    public var verdict:Verdict {
        if failing || (0...10).contains(spare) {return .failing}
        if (0...10).contains(life) || errors>0 || bad>0 || heat>=70 {return .watch}
        return life<0 && heat<0 && hours<0 ? .unknown:.good
    }
}
public struct ActivityDetail {
    public let pid,start,group,session,began:Int
    public let program,folder:String
    /// Real, virtual, shared, private, proportional, swapped; then faults, page ins and switches.
    public let sizes,counts:[Double]
    public internal(set) var open=[(Int,String)]()
    init?(_ f:[String]) {
        guard f.count==17,let a=Int(f[1]),let b=Int(f[2]),let c=Int(f[3]),let d=Int(f[4]),let e=Int(f[5]) else {return nil}
        pid=a;start=b;group=c;session=d;began=e;program=f[6];folder=f[7]
        sizes=f[8..<14].compactMap(Double.init);counts=f[14..<17].compactMap(Double.init)
        guard sizes.count==6,counts.count==3 else {return nil}
    }
    public static func kind(_ name:String)->String {
        for (start,title) in [("socket:","Socket"),("pipe:","Pipe"),("anon_inode:","Event"),("/dev/","Device"),("/memfd:","Memory")] where name.hasPrefix(start) {return title}
        return "File"
    }
}

public struct ActivitySample {
    public let time:Int,interval:Double,truncated,mayAct,mayRaise:Bool
    public private(set) var user=0.0,system=0.0,load=[0.0,0,0],uptime=0.0,heat = -1.0
    public private(set) var cores=[(user:Double,system:Double,small:Bool)]()
    /// total, available, used, files, swap used, swap, app, wired, compressed, level, some waited (10, 60, 300 s), all waited
    public private(set) var memory=[Double]()
    public private(set) var disk:ActivityFlow,network:ActivityFlow
    public private(set) var card="",graphics=[Double]()
    public private(set) var vramPressure:Int?
    public var freeVRAM:Double? {
        guard graphic(2)>0,(0...graphic(2)).contains(graphic(1)) else {return nil}
        return graphic(2)-graphic(1)
    }
    public private(set) var processes=[ActivityProcess]()
    public private(set) var detail:ActivityDetail?,gone=0
    public private(set) var drives=[ActivityDrive]()
    public private(set) var act:(serial:Int,action:String,done:Int,trouble:String)?

    public init?(_ rows:[[String]]) {
        guard let h=rows.first,h.count==6,h[0]=="sample",let t=Int(h[1]),let s=Double(h[2]),s>=0,rows.count<8000 else {return nil}
        time=t;interval=s;truncated=h[3]=="1";mayAct=h[4]=="1";mayRaise=h[5]=="1"
        disk=ActivityFlow(ArraySlice(repeating:0,count:8));network=disk
        for f in rows.dropFirst() {
            let n=f.dropFirst().compactMap(Double.init).filter{$0.isFinite}
            switch f[0] {
            case "cpu":
                guard n.count==7 else {return nil}
                user=n[0];system=n[1];load=Array(n[2...4]);uptime=n[5];heat=n[6]
            case "core":if n.count==3 {cores.append((n[0],n[1],n[2]==1))}
            case "mem":
                guard n.count==16,n[0]>0,(0...n[0]).contains(n[1]) else {return nil}
                memory=n
            case "disk":if n.count==8 {disk=ActivityFlow(ArraySlice(n))}
            case "net":if n.count==8 {network=ActivityFlow(ArraySlice(n))}
            case "gpu":
                let v=f.dropFirst(2).compactMap(Double.init)
                if v.count==10,v.allSatisfy({$0.isFinite && abs($0)<1e16}) {card=f[1];graphics=v}
            case "vram":
                if f.count==2,let level=Int(f[1]),(0...2).contains(level) {vramPressure=level}
            case "p":if let p=ActivityProcess(f) {processes.append(p)}
            case "detail":detail=ActivityDetail(f)
            case "gone":gone=Int(f.count>1 ? f[1]:"") ?? 0
            case "open":if f.count==3,let i=Int(f[1]) {detail?.open.append((i,f[2]))}
            case "drive":if let d=ActivityDrive(f) {drives.append(d)}
            case "act":if f.count==5,let i=Int(f[1]),let k=Int(f[3]) {act=(i,f[2],k,f[4]=="-" ? "":f[4])}
            default:break
            }
        }
        guard !memory.isEmpty else {return nil}
    }
    public var idle:Double {max(0,100-user-system)}
    public var threads:Double {processes.reduce(0){$0+$1[.threads]}}
    /// 0 is no pressure and 1 the most: what is in use and can't be freed at once.
    public var pressure:Double {1-memory[1]/memory[0]}
    /// How much of a graphics value is known: load, memory used and total, °C, watts, limit, clock, fan, encoder, decoder
    public func graphic(_ i:Int)->Double {graphics.indices.contains(i) ? graphics[i]:-1}
    public func process(_ pid:Int,_ start:Int)->ActivityProcess? {processes.first{$0.pid==pid && $0.start==start}}
}

public enum ActivityFormat {
    private static func fixed(_ v:Double,_ digits:Int)->String {
        let scale=[1.0,10,100][digits],n=Int(min(9e15,(abs(v)*scale).rounded())),part=n%Int(scale)
        let end=digits==0 ? "":"."+(digits==2 && part<10 ? "0":"")+String(part)
        return (v<0 && n != 0 ? "-":"")+group(n/Int(scale))+end
    }
    private static func group(_ n:Int)->String {
        var s=Array(String(n)),i=s.count-3
        while i>0 {s.insert(",",at:i);i-=3}
        return String(s)
    }
    public static func count(_ v:Double)->String {v<0 ? "–":fixed(v,0)}
    public static func one(_ v:Double)->String {v<0 ? "–":fixed(v,1)}
    public static func two(_ v:Double)->String {v<0 ? "–":fixed(v,2)}
    public static func percent(_ v:Double,_ digits:Int=2)->String {v<0 ? "–":fixed(v,digits)+"%"}
    /// 1:23:45.67, 8:22.50 or 6.50
    public static func time(_ seconds:Double)->String {
        let n=Int((max(0,seconds)*100).rounded()),s=n/100,h=s/3600,m=s/60%60
        func two(_ v:Int)->String {v<10 ? "0\(v)":"\(v)"}
        let end="."+two(n%100)
        return h>0 ? "\(h):\(two(m)):\(two(s%60))"+end:m>0 ? "\(m):\(two(s%60))"+end:"\(s)"+end
    }
    private static func size(_ b:Double,_ step:Double)->String {
        if b<0 {return "–"}
        if b<step {return fixed(b,0)+(Int(b)==1 ? " byte":" bytes")}
        var v=b/step,n=0
        while v>=step*0.99995 && n<4 {v/=step;n+=1}
        return fixed(v,n==0 ? 0:n==1 ? 1:2)+" "+["KB","MB","GB","TB","PB"][n]
    }
    /// Memory counts in steps of 1,024, as on a Mac. Files and network traffic count in steps of 1,000.
    public static func memory(_ b:Double)->String {size(b,1024)}
    public static func data(_ b:Double)->String {size(b,1000)}
    public static func span(_ hours:Double)->String {hours<0 ? "–":hours>=48 ? fixed(hours/24,0)+" days":fixed(hours,0)+" hours"}
}

public enum ActivityTab:Int,CaseIterable {
    case cpu,memory,energy,disk,network,gpu
    public var title:String {["CPU","Memory","Energy","Disk","Network","GPU"][rawValue]}
    public var key:String {["cpu","memory","energy","disk","network","gpu"][rawValue]}
    /// The column that sorts a tab at first.
    public var order:String {["cpu","memory","energy","written","sent","gpu"][rawValue]}
}
public struct ActivityColumn {
    public enum Value {case number(ActivityProcess.Metric,(Double)->String),pid,parent,text((ActivityProcess)->String)}
    public let id,title:String,width:Int,value:Value
    /// Only there when it is chosen.
    public var optional=false
    public var isNumber:Bool {if case .text=value {return false};return true}
    public func text(_ p:ActivityProcess)->String {
        switch value {
        case .number(let m,let format):return format(p[m])
        case .pid:return p.pid<0 ? "":String(p.pid)
        case .parent:return p.pid<0 ? "":String(p.parent)
        case .text(let f):return f(p)
        }
    }
    func number(_ p:ActivityProcess)->Double {
        switch value {
        case .number(let m,_):return p[m]
        case .pid:return Double(abs(p.pid))
        case .parent:return Double(p.parent)
        case .text:return 0
        }
    }
    public static func all(_ tab:ActivityTab)->[ActivityColumn] {
        typealias F=ActivityFormat
        func n(_ id:String,_ title:String,_ w:Int,_ m:ActivityProcess.Metric,_ f:@escaping (Double)->String)->ActivityColumn {
            ActivityColumn(id:id,title:title,width:w,value:.number(m,f))
        }
        func hidden(_ c:ActivityColumn)->ActivityColumn {var c=c;c.optional=true;return c}
        let name=ActivityColumn(id:"name",title:"Process Name",width:230,value:.text{$0.state=="Z" ? "("+$0.name+")":$0.name})
        let pid=ActivityColumn(id:"pid",title:"PID",width:76,value:.pid),user=ActivityColumn(id:"user",title:"User",width:92,value:.text{$0.user})
        let cpu=n("cpu","% CPU",76,.cpu,F.one),time=n("time","CPU Time",98,.time,F.time),threads=n("threads","Threads",80,.threads,F.count)
        let wakes=n("wakes","Idle Wake Ups",118,.wakes,F.count),gpu=n("gpu","% GPU",74,.gpu,F.one),gpuTime=n("gputime","GPU Time",92,.gpuTime,F.time)
        let memory=n("memory","Memory",94,.memory,F.memory),files=n("files","Open Files",94,.files,F.count)
        let extra=[ActivityColumn(id:"parent",title:"Parent PID",width:92,value:.parent),
                   ActivityColumn(id:"state",title:"State",width:86,value:.text{$0.stateTitle}),
                   ActivityColumn(id:"nice",title:"Priority",width:78,value:.text{$0.pid<=0 ? "":$0.nice>0 ? "Lower":$0.nice<0 ? "Higher":"Normal"})].map(hidden)
        switch tab {
        case .cpu:return [name,cpu,time,threads,wakes,gpu,hidden(gpuTime),pid,user,hidden(memory)]+extra
        case .memory:return [name,memory,threads,files,pid,user,hidden(cpu)]+extra
        case .energy:
            let awake=ActivityColumn(id:"awake",title:"Preventing Sleep",width:128,value:.text{$0.awake ? "Yes":"No"})
            return [name,n("energy","Energy Impact",122,.energy,F.one),n("average","Average Impact",126,.average,F.two),awake,user,hidden(pid),hidden(cpu)]+extra
        case .disk:return [name,n("written","Bytes Written",116,.written,F.data),n("read","Bytes Read",108,.read,F.data),
                           n("writerate","Written/sec",106,.writeRate,F.data),n("readrate","Read/sec",96,.readRate,F.data),pid,user]+extra
        case .network:return [name,n("sent","Sent Bytes",102,.sent,F.data),n("received","Rcvd Bytes",104,.received,F.data),
                              n("packetsout","Sent Packets",114,.packetsOut,F.count),n("packetsin","Rcvd Packets",116,.packetsIn,F.count),pid,user]+extra
        case .gpu:return [name,gpu,gpuTime,n("gpumemory","GPU Memory",112,.gpuMemory,F.memory),cpu,pid,user]+extra
        }
    }
    /// The columns side by side. The name takes what is left, and all others shrink together when there is too little.
    public static func layout(_ columns:[ActivityColumn],_ widths:[String:Int],_ total:Int)->[(column:ActivityColumn,x:Int,width:Int)] {
        let least=150,wanted=columns.dropFirst().map{min(400,max(48,widths[$0.id] ?? $0.width))},sum=wanted.reduce(0,+)
        let room=max(0,total-least),fits=sum<=room
        let given=wanted.map{fits ? $0:$0*room/max(1,sum)}
        var x=total-given.reduce(0,+),out=[(column:ActivityColumn,x:Int,width:Int)]()
        if let name=columns.first {out.append((name,0,x))}
        for (c,w) in zip(columns.dropFirst(),given) {out.append((c,x,w));x+=w}
        return out
    }
}
public enum ActivityFilter:Int,CaseIterable {
    case all,tree,apps,mine,system,others,active,inactive,gpu,selected
    public var title:String {
        ["All Processes","All Processes, Hierarchically","Grouped by App","My Processes","System Processes","Other User Processes",
         "Active Processes","Inactive Processes","GPU Processes","Selected Processes"][rawValue]
    }
    func shows(_ p:ActivityProcess,_ chosen:Set<Int>)->Bool {
        switch self {
        case .all,.tree,.apps:return true
        case .mine:return p.kind=="mine"
        case .system:return p.kind=="system"
        case .others:return p.kind=="other"
        case .active:return p[.cpu]>0
        case .inactive:return p[.cpu]<=0
        case .gpu:return p[.gpu]>0 || p[.gpuMemory]>=0
        case .selected:return chosen.contains(p.pid)
        }
    }
}
public struct ActivityRow {
    public let process:ActivityProcess,depth:Int,opens,open:Bool
}
extension ActivitySample {
    /// The rows in their order. Closed holds the rows whose children are folded away, or for apps those that are unfolded.
    public func rows(_ filter:ActivityFilter,search:String,column:ActivityColumn,ascending:Bool,chosen:Set<Int>=[],toggled:Set<Int>=[])->[ActivityRow] {
        let word=search.split(separator:" ").joined(separator:" ").lowercased()
        func sorted(_ list:[ActivityProcess])->[ActivityProcess] {
            if column.isNumber {
                return list.map{($0,column.number($0))}.sorted{$0.1 != $1.1 ? ($0.1<$1.1)==ascending:abs($0.0.pid)<abs($1.0.pid)}.map{$0.0}
            }
            return list.map{($0,column.text($0).lowercased())}.sorted{$0.1 != $1.1 ? ($0.1<$1.1)==ascending:abs($0.0.pid)<abs($1.0.pid)}.map{$0.0}
        }
        let shown=processes.filter{p in filter.shows(p,chosen) && (word.isEmpty || p.name.lowercased().contains(word) || p.app.lowercased().contains(word)
            || String(p.pid).hasPrefix(word) || p.user.lowercased().hasPrefix(word))}
        // A search shows what it finds, without the programs above it.
        if !word.isEmpty || (filter != .tree && filter != .apps) {return sorted(shown).map{ActivityRow(process:$0,depth:0,opens:false,open:false)}}
        if filter == .apps {
            let sets=Dictionary(grouping:shown.filter{$0.group>0},by:{$0.group})
            var top=shown.filter{$0.group==0}
            for (head,members) in sets {
                if let first=members.first(where:{$0.pid==head}) {top.append(members.count==1 ? first:ActivityProcess(members,first))}
                else {top+=members}
            }
            return sorted(top).flatMap{p->[ActivityRow] in
                guard p.pid<0,let members=sets[-p.pid] else {return [ActivityRow(process:p,depth:0,opens:false,open:false)]}
                let open=toggled.contains(p.pid)
                return [ActivityRow(process:p,depth:0,opens:true,open:open)]+(open ? sorted(members).map{ActivityRow(process:$0,depth:1,opens:false,open:false)}:[])
            }
        }
        let there=Set(shown.map{$0.pid})
        var children=[Int:[ActivityProcess]](),top=[ActivityProcess]()
        for p in shown {
            if p.pid==0 || p.parent==p.pid || !there.contains(p.parent) {top.append(p)} else {children[p.parent,default:[]].append(p)}
        }
        var out=[ActivityRow](),seen=Set<Int>()
        func add(_ list:[ActivityProcess],_ depth:Int) {
            for p in sorted(list) where seen.insert(p.pid).inserted {
                let inside=children[p.pid] ?? [],open = !toggled.contains(p.pid)
                out.append(ActivityRow(process:p,depth:depth,opens:!inside.isEmpty,open:open))
                if open && depth<64 {add(inside,depth+1)}
            }
        }
        add(top,0)
        return out
    }
}
