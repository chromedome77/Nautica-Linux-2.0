import Glibc
import PacificNativeKit

enum UniFiGateways {
    static let manual="0.0.0.0"

    // Suggestions mirror the local adapter. The host still validates each request.
    static func local(_ value:String)->Bool {
        var v4=in_addr(),v6=in6_addr()
        if value.withCString({inet_pton(AF_INET,$0,&v4)})==1 {
            let n=UInt32(bigEndian:v4.s_addr)
            return n>>24==10 || n>>20==0xac1 || n>>16==0xc0a8
        }
        return value.withCString{inet_pton(AF_INET6,$0,&v6)}==1 && withUnsafeBytes(of:v6){$0[0]&0xfe==0xfc}
    }
    static func choices(_ services:[NetworkService],preferred:String?)->[(host:String,hint:String)] {
        let active=services.filter{$0.connected && !$0.tunnel}
        var found=Set<String>(),result=[(String,String)]()
        for link in active.filter({$0.id==preferred})+active.filter({$0.id != preferred}) {
            for host in [link["gateway4"],link["gateway6"]] where local(host) && found.insert(host).inserted {
                result.append((host,link.id==preferred ? "Current · "+link.kind:link.kind))
            }
        }
        return result+[(manual,"Enter manually")]
    }
}
