@main struct Test {
    static func main() {
        var list=LiveConnections()
        let one=["flow","Browser","123","TCP","50201","192.0.2.1","443","12.3","3424","124"]
        let two=["flow","Browser","124","TCP","50202","192.0.2.2","443","23.1","8211","121"]
        let other=["flow","Unknown","","UDP","44000","2001:db8::2","53","","0","0"]
        list.receive([["counts","2","1","1","1"],one,two,other,["flow"],["app","Browser","2"]])
        precondition(list.counts==[2,1,1,1] && list.matches.count==3)
        list.show("",0,1)
        precondition(list.groups.map{$0.count}==[2,1] && list.groups[0].peers.count==2)
        list.show("BROWSer",1,2)
        precondition(list.groups.count==2 && list.matches.count==2)
        list.show("123",0,0)
        precondition(list.matches.count==1 && list.matches[0].delay=="12.3")
        list.show("53",2,0)
        precondition(list.matches.count==1 && list.matches[0].endpoint=="[2001:db8::2]:53")
        list.show("443",2,0)
        precondition(list.matches.isEmpty)
        list.receive([])
        precondition(list.all.isEmpty && list.counts.isEmpty && list.groups.isEmpty)
        print("Connection counts, groups, PID, TCP/UDP filters, IPv6, empty and malformed rows passed")
    }
}
