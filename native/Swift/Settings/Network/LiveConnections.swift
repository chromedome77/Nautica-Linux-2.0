struct LiveConnections {
    struct Socket {
        let process:String,pid:String,transport:String,local:String,host:String,remote:String,delay:String,received:Int,sent:Int
        var tcp:Bool {transport=="TCP"}
        var endpoint:String {host.contains(":") ? "[\(host)]:\(remote)":"\(host):\(remote)"}
        var key:String {"\(process) \(pid) \(transport) \(local) \(endpoint)"}
        init?(_ row:[String]) {
            guard row.count==10,row[0]=="flow",["TCP","UDP"].contains(row[3]),
                let rx=Int(row[8]),rx>=0,let tx=Int(row[9]),tx>=0 else {return nil}
            process=row[1];pid=row[2];transport=row[3];local=row[4]
            host=row[5];remote=row[6];delay=row[7];received=rx;sent=tx
        }
    }
    struct Group {
        let name:String
        var count=0,tcp=0,peers=Set<String>(),received=0,sent=0
        var volume:Int {received+sent}
        mutating func add(_ item:Socket,byApp:Bool) {
            count+=1
            if item.tcp {tcp+=1;received+=item.received;sent+=item.sent}
            peers.insert(byApp ? item.host:item.process)
        }
    }
    private(set) var counts=[Int](),all=[Socket](),matches=[Socket](),groups=[Group]()
    private(set) var needle="",filter=0,group=0,order=0,slow=false
    mutating func receive(_ rows:[[String]]) {
        receive(rows.compactMap(Socket.init),rows.first(where:{$0.first=="counts"})?.dropFirst().compactMap{Int($0)} ?? [])
    }
    mutating func receive(_ items:[Socket],_ totals:[Int]) {
        all=items;counts=totals
        refresh()
    }
    mutating func show(_ text:String,_ transport:Int,_ grouping:Int,_ sort:Int=0,_ delayed:Bool=false) {
        let word=text.lowercased()
        if needle==word && filter==transport && group==grouping && order==sort && slow==delayed {return}
        needle=word;filter=transport;group=grouping;order=sort;slow=delayed
        refresh()
    }
    private mutating func refresh() {
        matches=all.filter{(!slow || (Double($0.delay) ?? 0)>=150) && (filter==0 || $0.tcp==(filter==1)) && (needle.isEmpty || $0.key.lowercased().contains(needle))}
        groups=[]
        if group==0 {
            let column=abs(order)
            func field(_ x:Socket)->String {
                switch column {
                case 2:return x.pid
                case 3:return x.transport
                case 4:return x.local
                case 5:return x.host
                case 6:return x.remote
                case 7:return x.delay
                case 8:return String(x.received)
                case 9:return String(x.sent)
                default:return x.process
                }
            }
            matches.sort{a,b in
                let x=field(a),y=field(b)
                if [2,4,6,7,8,9].contains(column) {
                    let l=Double(x) ?? -1,r=Double(y) ?? -1
                    if l != r {return order<0 ? l>r:l<r}
                } else if x != y {return order<0 ? x>y:x<y}
                return (a.host,a.local,a.remote)<(b.host,b.local,b.remote)
            }
            return
        }
        var byName=[String:Group]()
        for item in matches {
            let name=group==1 ? item.process:item.host
            byName[name,default:Group(name:name)].add(item,byApp:group==1)
        }
        func value(_ x:Group)->Int {
            switch abs(order) {
            case 3:return x.tcp
            case 4:return x.count-x.tcp
            case 5:return x.peers.count
            case 6:return x.received
            case 7:return x.sent
            default:return x.count
            }
        }
        groups=byName.values.sorted{a,b in
            if abs(order)==1 {return order<0 ? a.name>b.name:a.name<b.name}
            let x=value(a),y=value(b)
            return x==y ? a.name<b.name:order<=0 ? x>y:x<y
        }
    }
}
