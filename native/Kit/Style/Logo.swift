import Glibc

/// How strong the N of the logo is: one slow breath in five seconds, never weaker than a third.
public func pulse(_ seconds:Double)->Double {
    0.67+0.33*cos(seconds*2*Double.pi/5)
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
    public func phase(_ seconds:Double)->Float {
        let period:Double = self == .aurora ? 6:self == .prism ? 8:5
        return Float(seconds.truncatingRemainder(dividingBy:period)*2*Double.pi/period)
    }
}
