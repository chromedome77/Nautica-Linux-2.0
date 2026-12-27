/// The extra bit separates RGB from gallery indices without consuming image slots.
public struct SolidWallpaper:Equatable {
    public let rgb:Int
    public var id:Int {0x1000000 | rgb}
    public var key:String {"#"+String(String(id,radix:16,uppercase:true).suffix(6))}
    public init(rgb:Int) {
        precondition((0...0xffffff).contains(rgb))
        self.rgb=rgb
    }
    public init?(id:Int) {
        guard (0x1000000...0x1ffffff).contains(id) else {return nil}
        self.rgb=id & 0xffffff
    }
    public init?(key:String) {
        guard key.first=="#",key.utf8.count==7,key.dropFirst().allSatisfy(\.isHexDigit),
              let rgb=Int(key.dropFirst(),radix:16) else {return nil}
        self.rgb=rgb
    }
}
