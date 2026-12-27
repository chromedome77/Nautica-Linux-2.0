/// Compact panel geometry in points. Tools run from the trailing edge toward the title.
/// Pass the measured action label width, or nil for a bar without a primary action.
public struct DiminutiveTitleBar {
    public static let height=31,rim=5,corner=17,inner=11
    public let close:Box,minimize:Box?,zoom:Box?,title:Box,tools:[Box],action:Box?,content:Box
    public var actionHit:Box? {action.map{$0.inset(-3)}}

    public init(_ frame:Box,zoom:Bool=false,threeControls:Bool=false,tools:Int=0,actionWidth:Int?=nil,
                buttonPitch:Int=28,toolPitch:Int=30) {
        let leading=min(40,max(24,buttonPitch)),pitch=threeControls ? min(48,max(26,toolPitch)):30
        content=Self.content(frame)
        close=Self.leading(0,frame,wide:threeControls,pitch:leading)
        minimize=threeControls ? Self.leading(1,frame,wide:true,pitch:leading):nil
        self.zoom=threeControls ? Self.leading(2,frame,wide:true,pitch:leading):zoom ? Self.leading(1,frame):nil
        let start=(self.zoom ?? close).right+5
        let available=frame.right-8-start-6-(threeControls ? 32:0)
        let requested=max(0,tools)
        let reserve=threeControls && requested>0 ? pitch:0
        let width=actionWidth.map{max(0,$0)+20} ?? 0
        let cap=available-reserve-5
        let pillWidth=threeControls && cap>=32 ? min(cap,width):0
        let budget=available-(pillWidth>0 ? pillWidth+5:0)
        let count=min(requested,max(0,(threeControls ? budget:frame.right-start-13)/pitch))
        let room=frame.right-8-start-count*pitch-5
        let pill=actionWidth.flatMap{words -> Box? in
            if threeControls {return pillWidth>0 ? Self.pill(frame,pillWidth-20):nil}
            return room>=32 ? Self.pill(frame,min(max(0,words),room-20)):nil
        }
        action=pill
        self.tools=(0..<count).map{Self.trailing($0,frame,pill:pill?.w ?? 0,pitch:pitch)}
        let end=self.tools.last?.x ?? pill?.x ?? (frame.right-8)
        title=Box(start,frame.y,max(0,end-start-6),Self.height)
    }

    public static func content(_ b:Box,tiled:Bool=false)->Box {
        let inset=tiled ? 0:rim
        return b.child(inset,height,max(0,b.w-2*inset),max(0,b.h-height-inset))
    }
    /// A button in the middle of the frame. It moves aside for the title and the tools, and is nil where it doesn't fit between them.
    public static func centered(_ frame:Box,_ width:Int,_ height:Int,cy:Int,from:Int,to:Int)->Box? {
        guard width>0,to-from>=width else {return nil}
        return Box(min(to-width,max(from,frame.cx-width/2)),cy-height/2,width,height)
    }
    static func leading(_ i:Int,_ b:Box,wide:Bool=false,pitch:Int=28)->Box {
        wide ? b.child(6+pitch*i,2,pitch,27):b.child(6+22*i,3,22,25)
    }
    public static func mark(_ hit:Box)->Box {Box(hit.cx-12,hit.cy-12,24,25)}
    static func trailing(_ i:Int,_ b:Box,pill:Int,pitch:Int=30)->Box {b.child(b.w-8-(pill>0 ? pill+5:0)-pitch*(i+1),3,pitch,25)}
    static func pill(_ b:Box,_ words:Int)->Box {b.child(b.w-8-(words+20),6,words+20,19)}
}
