/// Monotonic time keeps arrival independent of the display refresh rate.
public struct WindowMotion {
    public let start,duration:Double
    public let from,to:SIMD4<Float>
    public let initialAlpha,finalAlpha:Float
    public init(_ from:SIMD4<Float>,_ to:SIMD4<Float>,at start:Double,duration:Double,
                fadeFrom:Float=1,fadeTo:Float=1) {
        self.from=from;self.to=to;self.start=start;self.duration=duration
        initialAlpha=fadeFrom;finalAlpha=fadeTo
    }
    public func sample(_ now:Double)->(bounds:SIMD4<Float>,alpha:Float,done:Bool) {
        if now>=start+duration || duration<=0 {return (to,finalAlpha,true)}
        let t=Float(max(0,(now-start)/duration))
        let progress=1-(1-t)*(1-t)*(1-t)
        return (from+(to-from)*progress,initialAlpha+(finalAlpha-initialAlpha)*progress,false)
    }
}
