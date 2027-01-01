import Glibc

/// The reference is 1038 × 658 at 150%. Keep the sidebar, rows and footer aligned.
public struct NetworkLayout {
    public let bounds,sidebar,body,footer:Box
    public init(_ screen:Box,position:(Box)->Box={$0}) {
        let w=min(692,screen.w-16),h=min(439,screen.h-12)
        bounds=position(screen.child((screen.w-w)/2,(screen.h-h)/2,w,h))
        let split=min(208,w-454)
        sidebar=bounds.child(0,0,split,h)
        body=bounds.child(split+20,20,w-split-40,h-94)
        footer=bounds.child(split,h-63,w-split,63)
    }
    public func row(_ index:Int)->Box {sidebar.child(10,58+29*index,sidebar.w-20,29)}
}
/// A band suffix may be part of the network name. Only the active link reports its real band.
public struct WifiLabel {
    public let name:String,suffix:String
    public init(_ raw:String) {
        for band in ["2.4 GHz","5 GHz","6 GHz"] {
            let tail=" ("+band+")"
            if raw.hasSuffix(tail),raw.count>tail.count {
                name=String(raw.dropLast(tail.count));suffix=band;return
            }
        }
        name=raw;suffix=""
    }
    public func status(_ service:NetworkService)->String {
        [service["state"],service["band"]==suffix ? "":service["band"],service["security"]].filter{!$0.isEmpty}.joined(separator:"  ·  ")
    }
}
public struct NetworkService {
    public let id,name,kind:String
    public var values=[String:String]()
    public init(_ id:String,_ name:String,_ kind:String){self.id=id;self.name=name;self.kind=kind}
    public subscript(_ key:String)->String {values[key] ?? ""}
    public var connected:Bool {self["state"]=="Connected"}
    public var wireless:Bool {kind=="Wi-Fi"}
    public var tunnel:Bool {["VPN","WireGuard","Tunnel"].contains(kind)}
    public var profile:Bool {!id.hasPrefix("device:")}
    public var icon:String {wireless ? "wifi":tunnel ? "lock":"wired"}
    public var linkSpeed:String {
        if !self["linkSpeed"].isEmpty {return self["linkSpeed"]}
        return (Int(self["speed"]) ?? 0)>0 ? self["speed"]+" Mb/s":""
    }
    public var wifiDetails:[(String,String)] {
        guard wireless,connected else {return []}
        let address=self[self["active4"].isEmpty ? "active6":"active4"].split(separator:"/").first
        return [("IP address",address.map(String.init) ?? ""),("Channel",self["channel"]),("Band",self["band"]),
                ("Security",self["security"]),("Connection speed",linkSpeed)].filter{!$0.1.isEmpty}
    }
}
public struct AccessPoint {
    public let id,name,security:String
    public let strength:Int
    /// The fan that shows it: 1 to 3 arcs.
    public var arcs:Int {strength>66 ? 3:strength>32 ? 2:1}
}
public struct NetworkReport {
    public let token,radio,message:String
    public let managed:Bool
    public private(set) var services=[NetworkService](),nearby=[AccessPoint]()
    private var air=[String:AccessPoint](),points=[String:AccessPoint]()
    public func signal(_ service:NetworkService)->AccessPoint? {
        if service.connected {return points[service["activeAP"]]}
        return air[service["ssid"]]
    }
    public var wifi:NetworkService? {services.first{$0.wireless && $0.connected}}
    public var saved:[NetworkService] {services.filter{$0.wireless && $0.profile}.sorted{($0.name.lowercased(),$0.id)<($1.name.lowercased(),$1.id)}}
    /// Saved networks that are in range, as on a Mac. The others are under Advanced.
    public var known:[NetworkService] {services.filter{$0.wireless && $0.profile && ($0.connected || $0["state"]=="Connecting" || signal($0) != nil)}}
    public init?(_ rows:[[String]]) {
        guard let first=rows.first,first.count==5,first[0]=="status",first[1].count==24 else {return nil}
        token=first[1];radio=first[2];managed=first[3]=="1";message=first[4]
        var found=[String:AccessPoint]()
        for r in rows.dropFirst() {
            switch r.first {
            case "service" where r.count==4:services.append(NetworkService(r[1],r[2],r[3]))
            case "value" where r.count==3 && !services.isEmpty:services[services.count-1].values[r[1]]=r[2]
            case "access" where r.count==5:
                guard let strength=Int(r[4]),(0...100).contains(strength) else {continue}
                let ap=AccessPoint(id:r[1],name:r[2],security:r[3],strength:strength)
                points[ap.id]=ap
                let key=ap.name+"\t"+ap.security
                if ap.strength>(found[key]?.strength ?? -1) {found[key]=ap}
            default:return nil
            }
        }
        services.sort{$0.connected != $1.connected ? $0.connected:($0.name.lowercased(),$0.id)<($1.name.lowercased(),$1.id)}
        air=found.values.reduce(into:[:]) {if $1.strength>($0[$1.name]?.strength ?? -1) {$0[$1.name]=$1}}
        nearby=found.values.filter { ap in !services.contains{$0["ssid"]==ap.name} }.sorted{($0.name.lowercased(),$0.id)<($1.name.lowercased(),$1.id)}
    }
}

public struct NetworkDraft {
    public static let fields=["auto","method4","ip4","mask","router4","client","method6","ip6","prefix","router6","dns4","domains","override4","dns6","override6","metric","mtu","proxy","http","https","socks","exclude"]
    public let source:NetworkService
    public var values:[String:String]
    public init(_ source:NetworkService) {self.source=source;values=source.values}
    public subscript(_ key:String)->String {
        get {values[key] ?? ""}
        set {values[key]=newValue}
    }
    public var changed:[String] {Self.fields.filter{self[$0] != source[$0]}}
    public var request:[String] {["save",source.id]+Self.fields.map{self[$0]}}
    public static func mask(_ prefix:String)->String {
        guard let n=Int(prefix),(1...32).contains(n) else {return ""}
        let value=UInt32.max << (32-n)
        return [24,16,8,0].map{String((value >> $0)&255)}.joined(separator:".")
    }
    public mutating func method(_ version:String,_ method:String) {
        self["method"+version]=method
        let prefix=version=="4" ? "mask":"prefix"
        if method=="manual" {
            let parts=source["active"+version].split(separator:"/")
            if parts.count==2 && self["ip"+version].isEmpty {
                self["ip"+version]=String(parts[0])
                self[prefix]=version=="4" ? Self.mask(String(parts[1])):String(parts[1])
                self["router"+version]=source["gateway"+version]
            }
        } else {
            self["ip"+version]="";self[prefix]="";self["router"+version]=""
        }
    }
    public var problem:String? {
        func valid(_ text:String,_ version:String)->Bool {
            var target=in6_addr()
            return text.withCString{inet_pton(version=="4" ? AF_INET:AF_INET6,$0,&target)}==1
        }
        if self["method4"]=="disabled" && self["method6"]=="disabled" {return "Enable IPv4 or IPv6."}
        for v in ["4","6"] {
            if self["method"+v]=="manual" {
                if !valid(self["ip"+v],v) {return "Check the IPv"+v+" address."}
                if !self["router"+v].isEmpty && !valid(self["router"+v],v) {return "Check the IPv"+v+" router."}
                if v=="4" && !(1...32).contains(where:{Self.mask(String($0))==self["mask"]}) {return "Check the subnet mask."}
                if v=="6" && !(1...128).contains(Int(self["prefix"]) ?? 0) {return "Use a prefix from 1 to 128."}
            }
            if changed.contains("dns"+v) && !self["dns"+v].isEmpty {
                let items=self["dns"+v].split(separator:",",omittingEmptySubsequences:false)
                if items.count>8 || !items.allSatisfy({valid(String($0.filter{$0 != " "}),v)}) {return "Check IPv"+v+" DNS servers."}
            }
        }
        if changed.contains("mtu") && self["mtu"] != "0" && !(1280...9000).contains(Int(self["mtu"]) ?? -1) {return "Use MTU 0 or 1280–9000."}
        if changed.contains("metric") && !(-1...99999999).contains(Int(self["metric"]) ?? -2) {return "Check IPv4 route priority."}
        let manual=["http","https","socks"].contains{!self[$0].isEmpty}
        if manual && !self["proxy"].isEmpty {return "Choose a URL or manual proxies."}
        if !manual && !self["exclude"].isEmpty {return "Enter a manual proxy."}
        if changed.contains("proxy") && !self["proxy"].isEmpty && !["http://","https://"].contains(where:{self["proxy"].hasPrefix($0)}) {return "Use an HTTP or HTTPS URL."}
        return nil
    }
}
