public struct InterfaceFont:Equatable {
    public let family:Int32,size:Int,weight:Typeface
    public init(_ values:[String:String]=[:]) {
        switch values["systemFont"] {
        case "Noto Sans":family=1
        case "Noto Serif":family=2
        default:family=0
        }
        let points=Int(values["systemFontSize"] ?? "") ?? 13
        size=(11...15).contains(points) ? points:13
        switch values["systemFontWeight"] {
        case "Medium":weight = .medium
        case "Bold":weight = .bold
        default:weight = .regular
        }
    }
    /// Glyph offsets and the result are device pixels. Snap once, after centering the ink.
    public static func controlBaseline(_ box:Box,scale:Int,top:Int,bottom:Int)->Int {
        box.y*scale+(box.h*scale-(bottom-top))/2-top
    }
    public func points(_ base:Int,_ face:Typeface)->Int {
        if face == .mono || face == .monoBold {return base}
        return max(1,base+size-13)
    }
    public func resolve(_ face:Typeface)->Typeface {
        if weight == .regular {return face}
        switch face {
        case .regular:return weight
        case .medium,.button:return weight == .bold ? .bold:.semibold
        case .italic:return weight == .bold ? .boldItalic:.italic
        case .semibold:return .bold
        default:return face
        }
    }
}
