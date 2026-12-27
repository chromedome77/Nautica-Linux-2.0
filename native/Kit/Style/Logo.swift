import Glibc

private let pulsePeriod=5.0

/// How strong the N of the logo is: one slow breath in five seconds, never weaker than a third.
public func pulse(_ seconds:Double)->Double {
    0.67+0.33*cos(seconds*2*Double.pi/pulsePeriod)
}

public enum GradientLogo:String,CaseIterable {
    case aurora,prism,solar
    public var title:String {
        switch self {
        case .aurora:return "Aurora"
        case .prism:return "Prism Cube"
        case .solar:return "Solar Bloom"
        }
    }
    public func colors(onDark:Bool)->(Int,Int,Int) {
        switch self {
        case .aurora:return onDark ? (0x54ffd2,0x5ccaff,0xc89aff):(0x007463,0x0064cc,0x6521cf)
        case .prism:return onDark ? (0x73edff,0xc29aff,0xff93d2):(0x006eac,0x6523cb,0xc01176)
        case .solar:return onDark ? (0xff849d,0xffb062,0xfff486):(0xb3075b,0xd03614,0x9d6000)
        }
    }
    var period:Double {self == .aurora ? 6:self == .prism ? 8:5}
    public func phase(_ seconds:Double)->Float {
        return Float(seconds.truncatingRemainder(dividingBy:period)*2*Double.pi/period)
    }
}

/// One cycle per pointer entry or change of selection. A parked pointer never rearms the clock.
public struct LogoMotion {
    private var previous:String?
    private var inside=false
    private var start:Double?
    public init() {}

    public mutating func sample(_ mark:String,hovered:Bool,enabled:Bool,at now:Double)->(elapsed:Double,next:Double)? {
        let trigger=(hovered && !inside) || (previous != nil && previous != mark)
        previous=mark
        inside=hovered
        let gradient=GradientLogo(rawValue:mark)
        guard enabled && (mark=="box" || gradient != nil) else {start=nil;return nil}
        if trigger {start=now}
        guard let begin=start else {return nil}
        let end=begin+(gradient?.period ?? pulsePeriod)
        guard now<end else {start=nil;return nil}
        return (now-begin,min(end,now+(gradient==nil ? 0.1:1.0/15)))
    }
}
