/// One continuous position for each visible control and its pointer target.
public struct PlayerLayout {
    public let stage,list,seek,play:Box
    public let video:Double
    public let spacing:Int
    public init(_ body:Box,video:Double,queue:Double) {
        self.video=video
        func mix(_ a:Int,_ b:Int)->Int {a+Int((Double(b-a)*video).rounded())}
        let side=body.w>=640 ? min(274,body.w/3):0
        let width=side>0 ? Int((Double(side+10)*queue).rounded()):0
        stage=body.child(0,0,body.w-width,body.h-mix(50,80))
        list=Box(stage.right+10,body.y,side,stage.h)
        let size=mix(50,36),y=mix(stage.bottom-41,body.bottom-24)
        let cx=mix(stage.cx,body.cx)
        play=Box(cx-size/2,y-size/2,size,size)
        spacing=mix(73,52)
        let inset=mix(68,57)
        seek=Box(body.x+inset,y-mix(50,37)-2,mix(stage.w,body.w)-inset*2,4)
    }
}

/// A manual queue choice belongs to its playback mode. Reversals start at the current position.
public struct PlayerTransition {
    public var video=false
    private var audioList=true,videoList=false
    public var list:Bool {
        get {video ? videoList:audioList}
        set {if video {videoList=newValue} else {audioList=newValue}}
    }
    private var motion:WindowMotion?
    public init() {}
    public mutating func layout(_ body:Box,at now:Double,still:Bool)->(layout:PlayerLayout,moving:Bool) {
        let goal=SIMD4<Float>(video ? 1:0,list ? 1:0,0,0)
        if motion?.to != goal || still && motion?.duration != 0 {
            let here=motion?.sample(now).bounds ?? goal
            motion=WindowMotion(here,goal,at:now,duration:still || here==goal ? 0:0.48)
        }
        let sample=motion!.sample(now)
        return (PlayerLayout(body,video:Double(sample.bounds.x),queue:Double(sample.bounds.y)),!sample.done)
    }
}
