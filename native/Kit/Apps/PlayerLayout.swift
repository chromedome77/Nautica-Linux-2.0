/// One continuous position for each visible control and its pointer target.
public struct PlayerLayout {
    public let stage,search,list,seek,play:Box
    public static let searchHeight=54,resultHeight=150
    public static func pictureButton(_ frame:Box)->Box {
        frame.child(frame.w-106,(Metric.titleHeight-24)/2,96,24)
    }
    public static func body(_ frame:Box,compact:Bool=false)->Box {
        let top=compact ? 3:Metric.titleHeight+10
        return frame.child(10,top,frame.w-20,frame.h-top-10)
    }
    public let video:Double
    public let spacing:Int
    public init(_ body:Box,video:Double,queue:Double,search:Double=0,results:Double=0,compact:Bool=false) {
        self.video=video
        func mix(_ a:Int,_ b:Int)->Int {a+Int((Double(b-a)*video).rounded())}
        // Keep the picture and transport in place when the lower edge has room to open.
        let audio=max(0,body.h-(compact ? 172:181)),movies=max(0,body.h-192)
        let extra=Int((search*Double(Self.searchHeight)+results*Double(Self.resultHeight)).rounded())
        let room=Int((queue*Double(mix(audio,movies))).rounded())
        let reveal=min(extra,max(0,room-62))
        let height=min(room-reveal,Int((queue*Double(mix(audio,148))).rounded()))
        list=Box(body.x,body.bottom-height,body.w,height)
        self.search=Box(body.x,list.y-reveal,body.w,max(0,reveal-6))
        let bottom=list.y-reveal-Int((8*queue).rounded())
        stage=body.child(0,0,body.w,max(0,bottom-body.y-80))
        let size=mix(42,38),y=bottom-24
        play=Box(body.cx-size/2,y-size/2,size,size)
        spacing=mix(48,44)
        seek=Box(body.x+50,y-37,body.w-100,4)
    }
}

/// A manual playlist choice belongs to its playback mode. Reversals start at the current position.
public struct PlayerTransition {
    public var video=false,editing=false,search=false,results=false
    private var audioList=true,videoList=false
    public var list:Bool {
        get {search || (video ? videoList:audioList)}
        set {if video {videoList=newValue} else {audioList=newValue}}
    }
    private var motion:WindowMotion?
    private var anchor,last:Box?
    public init() {}
    private mutating func sample(_ now:Double,_ still:Bool)->(bounds:SIMD4<Float>,alpha:Float,done:Bool) {
        let goal=SIMD4<Float>(video ? 1:0,list ? 1:0,search ? 1:0,search && results ? 1:0)
        if motion?.to != goal || still && motion?.duration != 0 {
            let here=motion?.sample(now).bounds ?? goal
            motion=WindowMotion(here,goal,at:now,duration:still || here==goal ? 0:0.24)
        }
        return motion!.sample(now)
    }

    /// Only floating windows expand. Keep a neutral frame so repeated switches cannot drift.
    public mutating func frame(_ box:Box,in work:Box,opening:Bool,at now:Double,still:Bool)->Box {
        let progress=sample(now,still).bounds
        let extra=Int((Float(PlayerLayout.searchHeight)*progress.z+Float(PlayerLayout.resultHeight)*progress.w).rounded())
        let minimum=min(DesktopLayout.least("player").1+Int(((editing ? 172:77)*progress.y).rounded())+extra,work.h)
        // With the queue closed, music folds right to the transport. Movies retain the picture height.
        let lift=Int((176*progress.x).rounded())
        let drop=extra+Int((233*progress.y+77*progress.x*(1-progress.y)).rounded())
        var base=box
        if !opening,let previous=last,let saved=anchor {
            // A move or resize changes only the edges the user moved.
            base.y=box.y==previous.y ? saved.y:box.y+lift
            base.h=(box.bottom==previous.bottom ? saved.bottom:box.bottom-drop)-base.y
        } else {
            base.h=max(DesktopLayout.least("player").1,box.h-233)
        }
        anchor=base
        let top=max(work.y,base.y-lift)
        let bottom=min(work.bottom,base.bottom+drop)
        let result=DesktopLayout.constrained(Box(base.x,top,base.w,max(minimum,bottom-top)),to:work)
        last=result
        return result
    }
    public mutating func layout(_ body:Box,at now:Double,still:Bool,compact:Bool=false)->(layout:PlayerLayout,moving:Bool) {
        let sample=sample(now,still)
        return (PlayerLayout(body,video:Double(sample.bounds.x),queue:Double(sample.bounds.y),search:Double(sample.bounds.z),results:Double(sample.bounds.w),compact:compact),!sample.done)
    }
}
