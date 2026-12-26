/// Compact panel geometry in points. Tools run from the trailing edge toward the title.
/// Pass the measured action label width, or nil for a bar without a primary action.
public struct DiminutiveTitleBar {
    public static let height=31,rim=5,corner=17,inner=11
    public let close:Box,zoom:Box?,title:Box,tools:[Box],action:Box?,content:Box
    public var actionHit:Box? {action.map{$0.inset(-3)}}

    public init(_ frame:Box,zoom:Bool=false,tools:Int=0,actionWidth:Int?=nil) {
        content=Self.content(frame)
        close=Self.leading(0,frame)
        self.zoom=zoom ? Self.leading(1,frame):nil
        let start=(self.zoom ?? close).right+5
        let count=min(max(0,tools),max(0,(frame.right-start-13)/Self.pitch))
        let room=frame.right-8-start-count*Self.pitch-5
        let pill=actionWidth.flatMap{room>=32 ? Self.pill(frame,min(max(0,$0),room-20)):nil}
        action=pill
        self.tools=(0..<count).map{Self.trailing($0,frame,pill:pill?.w ?? 0)}
        let end=self.tools.last?.x ?? pill?.x ?? (frame.right-8)
        title=Box(start,frame.y,max(0,end-start-6),Self.height)
    }

    public static func content(_ b:Box)->Box {
        b.child(rim,height,max(0,b.w-2*rim),max(0,b.h-height-rim))
    }
    private static let pitch=30
    static func leading(_ i:Int,_ b:Box)->Box {b.child(6+22*i,3,22,25)}
    static func trailing(_ i:Int,_ b:Box,pill:Int)->Box {b.child(b.w-8-(pill>0 ? pill+5:0)-pitch*(i+1),3,pitch,25)}
    static func pill(_ b:Box,_ words:Int)->Box {b.child(b.w-8-(words+20),6,words+20,19)}
}
