@main struct Test {
    static func main() {
        let a=LiveConnections.Socket(["flow","Browser","18","TCP","51000","192.0.2.2","443","23.5","5000","750"])!
        let b=LiveConnections.Socket(["flow","Mail","9","TCP","50010","2001:db8::1","993","183","900","80"])!
        var stream=NetworkStream()
        func ingest(_ time:Int,_ rows:[LiveConnections.Socket],partial:Bool=false) {
            let scan=["scan",String(time),"2000","1800000000","24"]
            stream.ingest([scan],rows,totals:[rows.count+(partial ? 1:0)],delay:24,status:"Sockets",link:"Sample",peak:500)
        }
        ingest(2000,[a])
        precondition(stream.latest?.rate(5000)==nil && !stream.events.contains{$0.kind == .open})
        ingest(4000,[a,b])
        precondition(stream.latest?.apps.map{$0.name}==["Browser","Mail"] && stream.latest?.slow==1)
        precondition(stream.latest?.rate(5000)==2500 && stream.latest?.opened==[b.key])
        precondition(NetworkStream.nearest(3600,in:stream.scans)?.stamp==stream.latest?.stamp)
        precondition(NetworkStream.nearest(3600,in:stream.scans)?.time==4000 && NetworkStream.nearest(9900,in:stream.scans)==nil)
        stream.filter("",2,-10)
        precondition(stream.filtered.compactMap{$0.incoming}==[5000,900] && stream.filtered.first?.outgoing==750)
        precondition(stream.filtered.allSatisfy{$0.socket != nil && ($0.kind == .traffic || $0.outgoing==nil)})
        stream.filter("mAiL 993",1)
        precondition(stream.filtered.count==1 && stream.filtered[0].kind == .warning)
        stream.pause(true);ingest(6000,[a]);stream.filter("mail closed",0)
        precondition(stream.filtered.isEmpty)
        stream.pause(false)
        precondition(stream.filtered.count==1 && stream.filtered[0].text.contains("[2001:db8::1]:993"))
        stream.clear();ingest(8000,[],partial:true)
        precondition(!stream.events.contains{$0.kind == .closed})
        ingest(10000,[b]);ingest(10000,[a])
        precondition(stream.latest?.sockets.first?.key==b.key && stream.latest?.opened.isEmpty==true)
        stream.breakContinuity()
        precondition(stream.scans.isEmpty && !stream.events.isEmpty)
        stream.filter("",0)
        for n in 1...510 {ingest(n*2000,[a])}
        precondition(stream.filtered.count==500 && stream.scans.count==61)
        var list=LiveConnections()
        list.receive([a,b],[])
        list.show("",0,0,-7)
        precondition(list.matches.first?.key==b.key)
        list.show("",0,0,0,true)
        precondition(list.matches.count==1 && list.matches[0].pid=="9")
        list.show("",0,1,-6)
        precondition(list.groups.first?.received==5000 && list.groups.first?.sent==750)
        print("Socket changes, paused filters, history bounds, delayed connections, numeric sorts and rates passed.")
    }
}
