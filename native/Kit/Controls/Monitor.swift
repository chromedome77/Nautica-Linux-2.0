/// Gaps keep their place in the history. Missing counters must not look like zero load.
public struct MonitorReadings {
    public static let historyCount=32
    public struct Tile {
        public let name,value:String,levels:[Double?]
        init(_ name:String,_ value:String,_ history:[Double],limit:Double=100) {
            self.name=name;self.value=value
            levels=history.map{$0.isFinite && $0>=0 ? min(1,$0/limit):nil}
        }
    }
    public let tiles:[Tile],temperature:String?
    public init(_ samples:[ActivitySample]) {
        let now=samples.last
        let cpu=samples.map{$0.interval>0 ? 100-$0.idle:-1}
        let ram=samples.map{100*$0.memory[2]/$0.memory[0]}
        let gpu=samples.map{$0.graphic(0)}
        let net=samples.map{$0.interval>0 ? $0.network.bytesInRate+$0.network.bytesOutRate:-1}
        func percent(_ v:Double?)->String {
            guard let v,v>=0 else {return "—"}
            return ActivityFormat.percent(v,0)
        }
        func rate(_ v:Double?)->String {
            guard let v,v>=0 else {return "—"}
            return (v<1000 ? ActivityFormat.count(v)+" B":ActivityFormat.data(v))+"/s"
        }
        temperature=now.flatMap{$0.heat>0 ? ActivityFormat.count($0.heat)+"°C":nil}
        tiles=[Tile("CPU",now?.interval==0 ? "…":percent(cpu.last),cpu),
               Tile("Memory",now.map{ActivityFormat.memory($0.memory[2])} ?? "—",ram),
               Tile("GPU",percent(gpu.last),gpu),
               Tile("Network",rate(net.last),net,limit:max(1,net.max() ?? 0))]
    }
    private init(_ tiles:[Tile],_ temperature:String) {self.tiles=tiles;self.temperature=temperature}
    public static let example=MonitorReadings([
        Tile("CPU","69%",[24,37,32,42,57,52,68,62,78,57,60,45,37,55,65,61,75,63,57,62,51,55,42,30,37,51,48,65,58,66,78,69]),
        Tile("Memory","11.26 GB",[32,30,31,36,34,33,36,32,33,32,35,34,34,36,33,34,32,33,37,34,32,33,33,32,37,34,33,34,32,31,35,34]),
        Tile("GPU","15%",[12,18,13,17,25,21,18,21,15,12,19,22,30,26,17,17,12,10,18,21,15,19,28,27,16,14,12,20,15,17,20,15]),
        Tile("Network","214 KB/s",[5,9,17,12,10,13,7,9,11,10,28,11,13,6,8,17,11,10,14,29,12,10,23,13,17,15,11,7,13,9,20,100])
    ],"55°C")
}

extension WidgetLayout {
    public func monitorTile(_ index:Int)->Box {rect(26+281*(index%2),80+144*(index/2),267,130)}
    public func monitorRow(_ index:Int)->Box {rect(24,78+72*index,552,64)}
    public var monitorLink:Box {rect(14,380,572,64)}
}

public enum MonitorView:String {
    case compact="Compact",quad="Quad",stacked="Stacked"
    public init(_ size:DesktopWidgetSize) {
        switch size {
        case .small:self = .compact
        case .medium:self = .quad
        case .large:self = .stacked
        }
    }
}
