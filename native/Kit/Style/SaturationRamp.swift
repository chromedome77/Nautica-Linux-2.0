/// HSV at a fixed hue and value. Keep the same ramp through gray and repeated drags.
public struct SaturationRamp {
    public let percent:Int
    private let peak,span:Int
    private let channels:[Int]
    public init(_ rgb:Int,hue:Int=0x007aff) {
        func components(_ value:Int)->[Int] {[16,8,0].map{(value >> $0)&255}}
        let base=components(rgb),high=base.max()!,chroma=high-base.min()!
        peak=high
        percent=high==0 ? 0:(chroma*100+high/2)/high
        let reference=chroma>0 ? base:components(hue)
        let top=reference.max()!
        span=max(1,top-reference.min()!)
        channels=reference.map{top-$0}
    }
    public func rgb(at percent:Int)->Int {
        let level=min(100,max(0,percent)),scale=span*100
        return channels.reduce(0){($0<<8) | (peak-(peak*$1*level+scale/2)/scale)}
    }
}
