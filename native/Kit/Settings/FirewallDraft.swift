import Glibc

/// An address or a network as a person types it, in the one form that ufw keeps.
public enum FirewallAddress {
    public static func read(_ text:String)->(value:String,bits:Int)? {
        let parts=text.split(separator:"/",omittingEmptySubsequences:false)
        guard parts.count<=2,let head=parts.first,!head.isEmpty else {return nil}
        let six=head.contains(":"),family=six ? AF_INET6:AF_INET,full=six ? 128:32
        var prefix=full
        if parts.count==2 {
            guard !parts[1].isEmpty,parts[1].count<=3,parts[1].allSatisfy({$0.isASCII && $0.isNumber}),let n=Int(parts[1]),(1...full).contains(n) else {return nil}
            prefix=n
        }
        var bytes=[UInt8](repeating:0,count:16),out=[CChar](repeating:0,count:64)
        guard inet_pton(family,String(head),&bytes)==1 else {return nil}
        for i in 0..<full/8 {let keep=min(8,max(0,prefix-i*8));bytes[i]&=keep==0 ? 0:UInt8(truncatingIfNeeded:0xff<<(8-keep))}
        guard inet_ntop(family,bytes,&out,64) != nil else {return nil}
        let value=String(cString:out)
        // ::ffff:1.2.3.4 is an IPv4 address in disguise. Filters for IPv6 never see it.
        guard !six || !value.contains(".") else {return nil}
        return (value+(prefix==full ? "":"/\(prefix)"),full-prefix)
    }
    public static func list(_ text:String)->[(value:String,bits:Int)]? {
        var found=[(value:String,bits:Int)]()
        for part in text.split(separator:",",omittingEmptySubsequences:false) {
            guard let one=read(part.filter{$0 != " "}) else {return nil}
            if !found.contains(where:{$0.value==one.value}) {found.append(one)}
        }
        return found.count<=8 ? found:nil
    }
    public static func size(_ bits:Int)->String {
        if bits==0 {return "one address"}
        if bits>=40 {return "2^\(bits) addresses"}
        var digits=String(1<<bits),out=""
        while digits.count>3 {out=","+digits.suffix(3)+out;digits.removeLast(3)}
        return digits+out+" addresses"
    }
}

/// A rule before it is made: what was chosen, what is wrong with it, how it reads, and what the host gets.
public struct FirewallDraft {
    public static let actions=["Allow","Block","Reject","Limit"],verbs=["allow","deny","reject","limit"]
    public var action=0,way=0,who=0,kind=0
    public var address="",ports="",name=""
    public var first:Bool?
    public var preset:FirewallService?
    public init(preset:FirewallService?=nil,who:Int=0) {self.preset=preset;self.who=who;name=preset?.name ?? ""}

    public var before:Bool {first ?? (action==1 || action==2)}
    public var lists:[String]? {
        if let preset {return preset.ports}
        if ports.allSatisfy({$0==" "}) {return ["any"]}
        guard let list=FirewallForm.ports(ports) else {return nil}
        return (kind==2 ? ["tcp","udp"]:[kind==0 ? "tcp":"udp"]).map{$0+":"+list}
    }
    public func problem(networks:String,ipv6:Bool)->String? {
        if who==1 && networks.isEmpty {return "This computer is in no local network now."}
        if who==2 {
            if address.isEmpty {return "Enter an address such as 203.0.113.5, or a range such as 203.0.113.0/24."}
            guard let list=FirewallAddress.list(address) else {return "Use addresses such as 203.0.113.5 or ranges such as 203.0.113.0/24, up to 8."}
            if !ipv6 && list.contains(where:{$0.value.contains(":")}) {return "IPv6 is turned off in this firewall."}
        }
        guard let lists else {return "Use ports 1–65535 or ascending ranges such as 8000-8010."}
        if action==3 && way==1 {return "Limit counts incoming connections only."}
        if action==3 && lists==["any"] {return "Limit needs a port, such as 22."}
        return name.isEmpty || FirewallForm.validName(name) ? nil:"Start the name with a letter or digit."
    }
    private var peer:String {
        switch who {
        case 1:return "this network"
        case 2:return FirewallAddress.list(address)?.map{$0.value}.joined(separator:", ") ?? "…"
        default:return way==0 ? "anyone":"any address"
        }
    }
    public var title:String {
        if !name.isEmpty {return name}
        let list=FirewallAddress.list(address) ?? []
        let whom=who==1 ? "this network":who==0 ? (way==0 ? "anyone":"any address"):list.count==1 && !list[0].value.contains(":") ? list[0].value:list.count==1 ? "IPv6 address":"\(list.count) addresses"
        return Self.actions[action]+" "+whom
    }
    public var sentence:String {
        let where_=lists.map{$0==["any"] ? "every port":FirewallService("",$0).detail} ?? "…"
        return Self.actions[action]+(way==0 ? " incoming connections from ":" outgoing connections to ")+peer+" on "+where_+"."
    }
    public var note:String {
        if who==2,let list=FirewallAddress.list(address) {
            let text=list.count==1 ? list[0].value+" is "+FirewallAddress.size(list[0].bits)+".":"\(list.count) addresses or ranges."
            return text+(action==1 || action==2 ? " Open connections stay until they close.":"")
        }
        if who==0 && way==0 && action==0 {return lists==["any"] ? "This opens the whole computer to every network.":"Everyone on any network may connect, also in public places."}
        if who==0 && way==1 && action != 0 && lists==["any"] {return "This cuts programs here off from the internet."}
        return action==3 ? "Blocks an address after 6 attempts within 30 seconds.":action==2 ? "Reject answers that the connection is refused. Block stays silent.":"The first rule that fits decides."
    }
    public var fields:[String] {
        let peers=who==0 ? "any":who==1 ? "local":(FirewallAddress.list(address) ?? []).map{$0.value}.joined(separator:",")
        return ["rule",Self.verbs[action],way==0 ? "in":"out",peers,before ? "first":"last",title]+(lists ?? [])
    }
}
