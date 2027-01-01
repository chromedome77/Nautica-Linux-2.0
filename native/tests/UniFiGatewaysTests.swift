import PacificNativeKit

@main struct Test {
    static func main() {
        func link(_ address:String,_ type:String="Ethernet",_ up:Bool=true)->NetworkService {
            var s=NetworkService(address,type,type)
            s.values=["state":up ? "Connected":"Disconnected","gateway4":address]
            return s
        }
        var wifi=link("192.168.1.1","Wi-Fi")
        wifi.values["gateway6"]="fd00::1"
        let services=[link("10.1.2.1"),link("10.2.0.1","VPN"),link("192.168.2.1","Wi-Fi",false),wifi,link("192.0.2.1"),link("10.1.2.1")]
        let hosts=UniFiGateways.choices(services,preferred:wifi.id).map{$0.host}
        precondition(hosts==["192.168.1.1","fd00::1","10.1.2.1","0.0.0.0"])
        precondition(UniFiGateways.choices([],preferred:nil).map{$0.host}==["0.0.0.0"])
        precondition(UniFiGateways.local("172.31.255.1") && !UniFiGateways.local("172.32.0.1"))
        precondition(!UniFiGateways.local("fe80::1") && !UniFiGateways.local(UniFiGateways.manual))
        print("Current gateway, deduplication, local ranges and manual fallback passed")
    }
}
