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
        var count=0,tcp=0,peers=Set<String>()
    }
    private(set) var counts=[Int](),all=[Socket](),matches=[Socket](),groups=[Group]()
    private(set) var needle="",filter=0,group=0
    mutating func receive(_ rows:[[String]]) {
        counts=rows.first(where:{$0.first=="counts"})?.dropFirst().compactMap{Int($0)} ?? []
        all=rows.compactMap(Socket.init)
        refresh()
    }
    mutating func show(_ text:String,_ transport:Int,_ grouping:Int) {
        let word=text.lowercased()
        if needle==word && filter==transport && group==grouping {return}
        needle=word;filter=transport;group=grouping
        refresh()
    }
    private mutating func refresh() {
        matches=all.filter{(filter==0 || $0.tcp==(filter==1)) && (needle.isEmpty || $0.key.lowercased().contains(needle))}
        groups=[]
        if group==0 {
            matches.sort{($0.process,$0.host,$0.local,$0.remote)<($1.process,$1.host,$1.local,$1.remote)}
            return
        }
        var byName=[String:Group]()
        for item in matches {
            let name=group==1 ? item.process:item.host
            byName[name,default:Group(name:name)].count+=1
            if item.tcp {byName[name]!.tcp+=1}
            byName[name]!.peers.insert(group==1 ? item.host:item.process)
        }
        groups=byName.values.sorted{$0.count==$1.count ? $0.name<$1.name:$0.count>$1.count}
    }
}
