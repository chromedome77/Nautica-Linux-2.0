/// One continuous position for each visible control and its pointer target.
public struct PlayerLayout {
    public let stage,list,seek,play:Box
    public let video:Double
    public let spacing:Int
    public init(_ body:Box,video:Double,queue:Double) {
        self.video=video
        func mix(_ a:Int,_ b:Int)->Int {a+Int((Double(b-a)*video).rounded())}
        // Keep the picture and transport in place when the lower edge has room to open.
        let audio=max(0,body.h-204),movies=min(150,max(0,body.h-206))
        let height=Int((queue*Double(mix(audio,movies))).rounded())
        let gap=Int((10*queue).rounded())
        list=Box(body.x,body.bottom-height,body.w,height)
        let bottom=body.bottom-height-gap
        stage=body.child(0,0,body.w,max(0,bottom-body.y-90))
        let size=mix(50,42),y=bottom-29
        play=Box(body.cx-size/2,y-size/2,size,size)
        spacing=mix(60,52)
        seek=Box(body.x+55,y-41,body.w-110,4)
    }
}

/// A manual playlist choice belongs to its playback mode. Reversals start at the current position.
public struct PlayerTransition {
    public var video=false
    private var audioList=true,videoList=false
    public var list:Bool {
        get {video ? videoList:audioList}
        set {if video {videoList=newValue} else {audioList=newValue}}
    }
    private var motion:WindowMotion?
    private var anchor,last:Box?
    public init() {}
    private mutating func sample(_ now:Double,_ still:Bool)->(bounds:SIMD4<Float>,alpha:Float,done:Bool) {
        let goal=SIMD4<Float>(video ? 1:0,list ? 1:0,0,0)
        if motion?.to != goal || still && motion?.duration != 0 {
            let here=motion?.sample(now).bounds ?? goal
            motion=WindowMotion(here,goal,at:now,duration:still || here==goal ? 0:0.42)
        }
        return motion!.sample(now)
    }

    /// Only floating windows expand. Keep a neutral frame so repeated switches cannot drift.
    public mutating func frame(_ box:Box,in work:Box,opening:Bool,at now:Double,still:Bool)->Box {
        let progress=sample(now,still).bounds
        let minimum=min(DesktopLayout.least("player").1,work.h)
        let lift=Int((96*progress.x).rounded()),drop=Int((160*progress.y).rounded())
        var base=box
        if !opening,let previous=last,let saved=anchor {
            // A move or resize changes only the edges the user moved.
            base.y=box.y==previous.y ? saved.y:box.y+lift
            base.h=(box.bottom==previous.bottom ? saved.bottom:box.bottom-drop)-base.y
        } else {
            base.h=max(minimum,box.h-64)
        }
        anchor=base
        let top=max(work.y,base.y-lift)
        let bottom=min(work.bottom,base.bottom+drop)
        let result=DesktopLayout.constrained(Box(base.x,top,base.w,max(minimum,bottom-top)),to:work)
        last=result
        return result
    }
    public mutating func layout(_ body:Box,at now:Double,still:Bool)->(layout:PlayerLayout,moving:Bool) {
        let sample=sample(now,still)
        return (PlayerLayout(body,video:Double(sample.bounds.x),queue:Double(sample.bounds.y)),!sample.done)
    }
}
