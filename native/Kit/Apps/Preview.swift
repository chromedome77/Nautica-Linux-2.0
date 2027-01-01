import Glibc

/// What Preview does to a photo. The host's engine turns it into pixels; the numbers travel as text.
public struct PhotoRecipe:Equatable,Sendable {
    public static let sliders=["exposure","contrast","highlights","shadows","whites","blacks","temperature","tint","vibrance","saturation",
                               "clarity","sharpness","noise","vignette"]
    public struct Point:Equatable,Sendable {
        public var x,y:Double
        public init(_ x:Double,_ y:Double) {self.x=x;self.y=y}
    }
    public static let line=[Point(0,0),Point(1,1)]
    public static let looks=[("none","Original"),("vivid","Vivid"),("warm","Warm"),("cool","Cool"),("fade","Faded"),("mono","Mono"),("noir","Noir"),("sepia","Sepia")]
    public static let shapes=[("free","Freeform"),("own","Original"),("1","Square"),("1.5","3 : 2"),("1.3333","4 : 3"),("1.25","5 : 4"),("1.7778","16 : 9")]
    /// Thousandths, in the order of `sliders`.
    public var values=[Int](repeating:0,count:14)
    public var look="none",curve=PhotoRecipe.line
    public var quarters=0,flip=false
    /// Thousandths of a degree.
    public var angle=0
    /// Left, top, right and bottom as parts of the turned frame.
    public var crop=[0.0,0.0,1.0,1.0] {didSet {crop=crop.map{(min(1,max(0,$0))*1e6).rounded()/1e6}}}
    public init() {}
    public init?(_ text:String) {
        let p=text.split(separator:";",omittingEmptySubsequences:false).map{$0.split(separator:",").map(String.init)}
        guard p.count==7,p[1].count==1,Self.looks.contains(where:{$0.0==p[1][0]}) else {return nil}
        let numbers=p[0].compactMap{Int($0)},edges=p[6].compactMap{Int($0)}
        let points=p[2].compactMap { pair->Point? in
            let v=pair.split(separator:":").compactMap{Int($0)}
            return v.count==2 ? Point(Double(v[0])/1000,Double(v[1])/1000):nil
        }
        guard numbers.count==14,edges.count==4,points.count==p[2].count,(2...16).contains(points.count),
              zip(points,points.dropFirst()).allSatisfy({$0.x<$1.x}),
              let q=p[3].first.flatMap({Int($0)}),(0...3).contains(q),let a=p[5].first.flatMap({Int($0)}),abs(a)<=45000,
              edges[0]<edges[2],edges[1]<edges[3] else {return nil}
        values=numbers.map{min(1000,max(-1000,$0))};look=p[1][0];curve=points;quarters=q;flip=p[4]==["1"];angle=a
        crop=edges.map{(min(1,max(0,Double($0)/1e6))*1e6).rounded()/1e6}
    }
    public var text:String {
        let edges=crop.map{String(Int(($0*1e6).rounded()))}
        return [values.map(String.init).joined(separator:","),look,
                curve.map{"\(Int(($0.x*1000).rounded())):\(Int(($0.y*1000).rounded()))"}.joined(separator:","),
                String(quarters),flip ? "1":"0",String(angle),edges.joined(separator:",")].joined(separator:";")
    }
    /// Whether another picture has to be calculated, or only shown differently.
    public func sameColors(_ other:PhotoRecipe)->Bool {
        guard values==other.values && look==other.look && curve==other.curve else {return false}
        return values[13]==0 || self==other
    }
    public var plain:PhotoRecipe {
        var r=PhotoRecipe()
        r.quarters=quarters;r.flip=flip;r.angle=angle;r.crop=crop
        return r
    }
    public func number(_ slider:Int)->String {
        let v=values[slider]
        if slider==0 {return v==0 ? "0":PhotoRecipe.signed(Double(v)*0.0025,2)}
        let n=Int((Double(v)/10).rounded(.toNearestOrEven))
        return n>0 && slider != 11 && slider != 12 ? "+\(n)":String(n)
    }
    public var degrees:String {angle==0 ? "0°":PhotoRecipe.signed(Double(angle)/1000,1)+"°"}
    public static func signed(_ value:Double,_ places:Int)->String {
        let unit=places==1 ? 10:100,n=Int((abs(value)*Double(unit)).rounded(.toNearestOrEven)),rest=String(n%unit)
        return (value<0 ? "-":"+")+"\(n/unit)."+String(repeating:"0",count:places-rest.count)+rest
    }

    // MARK: Shape
    public func frame(_ w:Double,_ h:Double)->(Double,Double) {quarters%2==1 ? (h,w):(w,h)}
    /// From a place in the turned frame to one in the photo, both in the photo's pixels: x = a·x + b·y + c, y = d·x + e·y + f.
    public func matrix(_ w:Double,_ h:Double)->[Double] {
        let (fw,fh)=frame(w,h),turn=Double(angle)/1000 * .pi/180
        let co=cos(turn),si=sin(turn),grow=co+max(fw/fh,fh/fw)*abs(si)
        var a=co/grow,b=si/grow,d = -si/grow,e=co/grow
        if flip {a = -a;b = -b}
        for _ in 0..<quarters {(a,b,d,e)=(d,e,-a,-b)}
        return [a,b,w/2-a*fw/2-b*fh/2,d,e,h/2-d*fw/2-e*fh/2]
    }
    /// How the whole photo lies in the frame: its size there, the turn as cosine and sine, and whether it is mirrored first.
    public func placement(_ w:Double,_ h:Double)->(scale:Double,cos:Double,sin:Double,mirrored:Bool) {
        let m=matrix(w,h),det=m[0]*m[4]-m[1]*m[3]
        let mirrored=det<0
        // The inverse. A mirrored one is a turn after x was turned round.
        let a=m[4]/det*(mirrored ? -1:1),c = -m[3]/det*(mirrored ? -1:1),size=(a*a+c*c).squareRoot()
        return (size,a/size,c/size,mirrored)
    }
    public mutating func turn(_ by:Int) {
        let c=crop
        crop=by>0 ? [1-c[3],c[0],1-c[1],c[2]]:[c[1],1-c[2],c[3],1-c[0]]
        quarters=(quarters+(flip ? -by:by)+4)%4
    }
    public mutating func mirror(down:Bool) {
        let c=crop
        flip.toggle();angle = -angle
        if down {quarters=(quarters+2)%4}
        crop=down ? [c[0],1-c[3],c[2],1-c[1]]:[1-c[2],c[1],1-c[0],c[3]]
    }
    /// The largest crop of a shape around the present middle.
    public mutating func shape(_ ratio:Double,_ w:Double,_ h:Double) {
        let (fw,fh)=frame(w,h),wide=min(1,ratio*fh/fw),high=wide*fw/fh/ratio
        let cx=min(1-wide/2,max(wide/2,(crop[0]+crop[2])/2)),cy=min(1-high/2,max(high/2,(crop[1]+crop[3])/2))
        crop=[cx-wide/2,cy-high/2,cx+wide/2,cy+high/2]
    }
    /// The crop while an edge or its inside is pulled. dx and dy are parts of the frame.
    public mutating func pull(_ start:[Double],_ across:Int,_ down:Int,_ dx:Double,_ dy:Double,ratio:Double?,_ w:Double,_ h:Double) {
        let (x0,y0,x1,y1)=(start[0],start[1],start[2],start[3])
        if across==0 && down==0 {
            let x=min(1-x1,max(-x0,dx)),y=min(1-y1,max(-y0,dy))
            crop=[x0+x,y0+y,x1+x,y1+y];return
        }
        let (fw,fh)=frame(w,h),leastW=min(0.5,max(0.04,24/fw)),leastH=min(0.5,max(0.04,24/fh))
        var cw=x1-x0,ch=y1-y0
        if across != 0 {cw=min(across>0 ? 1-x0:x1,max(leastW,cw+Double(across)*dx))}
        if down != 0 {ch=min(down>0 ? 1-y0:y1,max(leastH,ch+Double(down)*dy))}
        if let ratio=ratio {
            let by=ratio*fh/fw
            if across != 0 && (down==0 || abs(dx)*fw>=abs(dy)*fh) {ch=cw/by} else {cw=ch*by}
            let mx=(x0+x1)/2,my=(y0+y1)/2
            let mostW=across>0 ? 1-x0:across<0 ? x1:2*min(mx,1-mx),mostH=down>0 ? 1-y0:down<0 ? y1:2*min(my,1-my)
            let less=min(1,mostW/cw,mostH/ch)
            cw*=less;ch*=less
        }
        let left=across>0 ? x0:across<0 ? x1-cw:(x0+x1)/2-cw/2,top=down>0 ? y0:down<0 ? y1-ch:(y0+y1)/2-ch/2
        crop=[max(0,left),max(0,top),min(1,left+cw),min(1,top+ch)]
    }

    // MARK: Curve
    /// A curve through the points that never swings past them, at `count` places from 0 to 1.
    public func curve(_ count:Int)->[Double] {
        let p=curve,d=zip(p,p.dropFirst()).map{($1.y-$0.y)/($1.x-$0.x)}
        var m=[d[0]]
        for i in 1..<max(1,d.count) {m.append(d[i-1]*d[i]>0 ? 2*d[i-1]*d[i]/(d[i-1]+d[i]):0)}
        m.append(d[d.count-1])
        return (0..<count).map { k in
            let t=Double(k)/Double(count-1)
            if let end=p.last,t>end.x {return min(1,max(0,end.y))}
            let n=max(0,(p.firstIndex{$0.x>=t} ?? p.count-1)-1),h=p[n+1].x-p[n].x,s=min(1,max(0,(t-p[n].x)/h)),r=1-s
            let from=p[n].y*(1+2*s)*r*r+h*m[n]*s*r*r,to=p[n+1].y*s*s*(3-2*s)+h*m[n+1]*s*s*(s-1)
            return min(1,max(0,from+to))
        }
    }
    /// A new point, or nil where there is no room for one.
    public mutating func addPoint(_ x:Double,_ y:Double)->Int? {
        guard curve.count<12,!curve.contains(where:{abs($0.x-x)<0.03}) else {return nil}
        let n=curve.firstIndex{$0.x>x} ?? curve.count
        curve.insert(Point(Self.thousandth(x),Self.thousandth(y)),at:n)
        return n
    }
    public mutating func movePoint(_ n:Int,_ x:Double,_ y:Double) {
        let low=n>0 ? curve[n-1].x+0.03:0,high=n<curve.count-1 ? curve[n+1].x-0.03:1
        curve[n]=Point(Self.thousandth(min(high,max(low,x))),Self.thousandth(min(1,max(0,y))))
    }
    static func thousandth(_ v:Double)->Double {(v*1000).rounded()/1000}
}

/// Steps that can be undone.
public struct PhotoHistory {
    public private(set) var steps=[PhotoRecipe()],now=0
    public init() {}
    public init(saved:PhotoRecipe,loose:PhotoRecipe?) {
        steps=[saved]
        if let loose=loose,loose != saved {steps.append(loose);now=1}       // Undo goes back to what was saved
    }
    public var current:PhotoRecipe {steps[now]}
    public mutating func add(_ recipe:PhotoRecipe)->Bool {
        guard recipe != steps[now] else {return false}
        steps=Array((steps[...now]+[recipe]).suffix(200));now=steps.count-1
        return true
    }
    public mutating func go(_ by:Int)->PhotoRecipe? {
        guard steps.indices.contains(now+by) else {return nil}
        now+=by
        return steps[now]
    }
    public var redo:Bool {now<steps.count-1}
}

/// What the host says about the open photo.
public struct PreviewState {
    public var answered=0,phase="empty",generation=0,listing=0,busy=false,copying=false
    public var name="",width=3.0,height=2.0,raw=false,inplace=false,edited=false
    public var saved=PhotoRecipe(),loose:PhotoRecipe?
    public var frame="",serial = -1,sharp=false,bars=[[Int]]()
    public var offerSerial = -1,offer:PhotoRecipe?
    public var note="",trouble=("","")
    public init() {}
    public init?(_ rows:[[String]]) {
        guard let s=rows.first,s.count==6,s[0]=="state",let a=Int(s[1]),let g=Int(s[3]),let l=Int(s[4]) else {return nil}
        answered=a;phase=s[2];generation=g;listing=l;busy=s[5]=="1"
        for r in rows.dropFirst() {
            switch (r[0],r.count) {
            case ("photo",7):
                guard let w=Double(r[2]),let h=Double(r[3]),w>=1,h>=1 else {return nil}
                name=r[1];width=w;height=h;raw=r[4]=="1";inplace=r[5]=="1";edited=r[6]=="1"
            case ("saved",2):saved=PhotoRecipe(r[1]) ?? PhotoRecipe()
            case ("loose",2):loose=PhotoRecipe(r[1])
            case ("frame",4):frame=r[1];serial=Int(r[2]) ?? -1;sharp=r[3]=="1"
            case ("bars",2):
                let bar=r[1].split(separator:",").compactMap{Int($0)}
                if bar.count==128 {bars.append(bar.map{min(1000,max(0,$0))})}
            case ("offer",3):offerSerial=Int(r[1]) ?? -1;offer=PhotoRecipe(r[2])
            case ("copying",2):copying=r[1]=="1"
            case ("note",2):note=r[1]
            case ("trouble",3):trouble=(r[1],r[2])
            default:break
            }
        }
        if bars.count != 3 {bars=[]}
    }
}

/// Geometry of Preview, measured in the Hybrid app. Drawing and tests share it.
public struct PreviewLayout {
    public static let side=250,title=34,grip=14
    /// The glass: its bar, its edge around the content, and both corners.
    public static let bar=DiminutiveTitleBar.height,rim=DiminutiveTitleBar.rim,corner=DiminutiveTitleBar.corner,inner=DiminutiveTitleBar.inner
    public static let least=(330,150),leastEditing=(770,556)
    /// The content, with a title of its own above it, from which the controls are measured.
    public let window:Box,gap:Int,viewing:Bool
    public init(_ window:Box) {self.window=window;gap=14;viewing=false}
    public init(glass b:Box,viewing:Bool,borderless:Bool=false,tiled:Bool=false) {
        let body=borderless && viewing ? b:DiminutiveTitleBar.content(b,tiled:tiled)
        window=Box(body.x,body.y-Self.title,body.w,body.h+Self.title)
        gap=viewing ? 0:14;self.viewing=viewing
    }
    /// The panel is as large as the photo, but leaves some of the screen free.
    public static func viewer(_ w:Double,_ h:Double,screen:(Int,Int),density:Int,borderless:Bool=false)->(Int,Int) {
        let rims=borderless ? 0:Double(2*rim),top=borderless ? 0:Double(bar+rim)
        let natural=borderless ? max(1/Double(density),Double(least.0)/w,Double(least.1)/h):1/Double(density)
        let by=min(natural,(Double(screen.0)*0.8-rims)/w,(Double(screen.1-30)*0.84-top)/h)
        return (max(least.0,Int((w*by+rims).rounded())),max(least.1,Int((h*by+top).rounded())))
    }
    /// The controls come beside the photo, which keeps its height.
    public static func editor(_ viewer:(Int,Int),screen:(Int,Int))->(Int,Int) {
        (max(leastEditing.0,min(viewer.0+side,screen.0*92/100)),max(leastEditing.1,min(viewer.1,(screen.1-30)*9/10)))
    }
    /// A viewer that somebody makes larger or smaller keeps the shape of its photo.
    public static func shaped(_ b:Box,_ w:Double,_ h:Double,borderless:Bool=false)->Box {
        if borderless {
            // Only the floating controls need a minimum. Keep a tall image within the available height.
            let fit=min(Double(b.w)/w,Double(b.h)/h)
            return b.child(0,0,min(b.w,max(200,Int((w*fit).rounded()))),min(b.h,max(80,Int((h*fit).rounded()))))
        }
        let by=max(Double(least.0-2*rim)/w,min(Double(b.w-2*rim)/w,Double(b.h-bar-rim)/h))
        return Box(b.x,b.y,Int((w*by).rounded())+2*rim,max(least.1,Int((h*by).rounded())+bar+rim))
    }
    public static func leading(_ i:Int,_ b:Box)->Box {DiminutiveTitleBar.leading(i,b)}
    public static func trailing(_ i:Int,_ b:Box,pill:Int)->Box {DiminutiveTitleBar.trailing(i,b,pill:pill)}
    public static func pill(_ b:Box,_ words:Int)->Box {DiminutiveTitleBar.pill(b,words)}
    public var canvas:Box {window.child(0,Self.title,window.w-(viewing ? 0:Self.side),window.h-Self.title)}
    public var panel:Box {window.child(window.w-Self.side,Self.title,Self.side,window.h-Self.title)}
    /// Everything in the panel starts here and is 221 wide.
    private func at(_ y:Int,_ h:Int,x:Int=0,w:Int=221)->Box {window.child(window.w-235+x,y,w,h)}
    public var segments:Box {at(44,26,x:45,w:130)}
    public func segment(_ i:Int)->Box {segments.child(2+63*i,2,63,22)}
    // Adjust
    public var page:Box {window.child(window.w-Self.side+1,78,Self.side-1,max(0,window.h-175))}
    public static let content=628
    public var curve:Box {at(78,112)}
    public var auto:Box {at(199,24,w:48)}
    public func popup(_ y:Int,_ w:Int)->Box {at(y,24,x:221-w,w:w)}
    public static let groups=[("Light",234,Array(0..<6)),("Color",431,Array(6..<10)),("Detail",574,Array(10..<14))]
    public func heading(_ i:Int)->Box {at(Self.groups[i].1,24)}
    public var dropper:Box {at(431,24,x:191,w:30)}
    public func control(_ slider:Int)->Box {
        let g=Self.groups.first{$0.2.contains(slider)}!
        return at(g.1+24+27*(slider-g.2[0]),27)
    }
    // Crop
    public var shape:Box {at(82,24)}
    public var straighten:Box {at(122,27)}
    public func sign(_ i:Int)->Box {at(163,24,x:19+38*i,w:30)}
    public var resetCrop:Box {at(201,23)}
    // Slider: the knob's middle runs from one end of the trough to the other.
    public static func trough(_ control:Box)->Box {control.child(1,17,219,3)}
    public static func knob(_ control:Box,_ part:Double)->Box {control.child(Int((1+219*part-6.5).rounded(.up)),12,13,13)}
    public static func value(_ control:Box,_ x:Int,low:Int,high:Int)->Int {
        let part=min(1,max(0,(Double(x-control.x)-0.5)/219)),v=Double(low)+part*Double(high-low)
        return abs(v)<Double(high)*0.012 ? 0:Int(v.rounded())
    }
    // Below
    public var note:Box {at(window.h-89,14)}
    public func tool(_ i:Int)->Box {at(window.h-67,24,x:30*i,w:30)}
    public var reset:Box {at(window.h-67,24,x:168,w:53)}
    public var more:Box {at(window.h-35,23,w:112)}
    public var save:Box {at(window.h-35,23,x:120,w:101)}

    /// Where the shown part of the frame lies: left, top and points for each pixel of the photo.
    public func place(_ size:(Double,Double),_ recipe:PhotoRecipe,cropping:Bool,zoom:Double,shift:inout (Double,Double))->(x:Double,y:Double,by:Double) {
        let W=Double(canvas.w),H=Double(canvas.h),(w,h)=Self.part(size,recipe,cropping:cropping)
        let gap=Double(self.gap+(cropping ? 8:0)),fit=max(1e-6,min((W-2*gap)/w,(H-2*gap)/h)),by=cropping ? fit:fit*zoom
        if cropping {return ((W-w*by)/2,(H-h*by)/2,by)}
        let rx=max(0,(w*by-W)/2+Double(self.gap)),ry=max(0,(h*by-H)/2+Double(self.gap))
        shift=zoom>1 ? (max(-rx,min(rx,shift.0)),max(-ry,min(ry,shift.1))):(0,0)
        return ((W-w*by)/2+shift.0,(H-h*by)/2+shift.1,by)
    }
    public static func part(_ size:(Double,Double),_ recipe:PhotoRecipe,cropping:Bool)->(Double,Double) {
        let (fw,fh)=recipe.frame(size.0,size.1),c=recipe.crop
        return cropping ? (fw,fh):((c[2]-c[0])*fw,(c[3]-c[1])*fh)
    }
    /// Which edges of the crop are under the pointer. (0, 0) is its inside, nil the outside.
    public static func grip(_ x:Double,_ y:Double,_ l:Double,_ t:Double,_ r:Double,_ b:Double)->(Int,Int)? {
        let g=Double(grip)
        guard x>l-g,x<r+g,y>t-g,y<b+g else {return nil}
        return (abs(x-l)<g && abs(x-l)<=abs(x-r) ? -1:abs(x-r)<g ? 1:0,abs(y-t)<g && abs(y-t)<=abs(y-b) ? -1:abs(y-b)<g ? 1:0)
    }
    // Choosing a photo
    public static func chooser(_ window:Box)->Box {
        let w=max(500,min(640,window.w-40)),h=max(380,min(470,window.h-60))
        return Box(window.cx-w/2,max(36,window.cy-h/2),w,h)
    }
    public static func chooserCell(_ i:Int,_ area:Box,scroll:Int)->Box {
        let columns=max(1,(area.w-12)/142),wide=(area.w-12)/columns
        return area.child(6+i%columns*wide+(wide-134)/2,8+i/columns*126-scroll,134,120)
    }
    public static func chooserHeight(_ count:Int,_ area:Box)->Int {
        let columns=max(1,(area.w-12)/142)
        return (count+columns-1)/columns*126+12
    }
}
