import Glibc

/// One line of the graphing calculator: what it says decides what it draws.
public struct Plot {
    public enum Kind {
        case function(Formula),sideways(Formula),implicit(Formula),polar(Formula),curve(Formula,Formula)
        case surface(Formula),solid(Formula),wire(Formula,Formula,Formula),number(String,Double)
    }
    public let kind:Kind
    /// 2 or 3, and 0 for a number such as a = 2, which draws nothing.
    public var dimension:Int {
        switch kind {
        case .number:return 0
        case .surface,.solid,.wire:return 3
        default:return 2
        }
    }
    /// The value of a line without any variable, as a calculator shows it.
    public var constant:Double? {
        if case .function(let f)=kind,f.isConstant {return f()}
        if case .number(_,let v)=kind {return v}
        return nil
    }
    private static func parts(_ s:Substring,_ mark:Character)->[Substring] {
        var level=0,from=s.startIndex,out=[Substring]()
        for i in s.indices {
            if "([{".contains(s[i]) {level+=1} else if ")]}".contains(s[i]) {level-=1}
            if s[i]==mark && level==0 {out.append(s[from..<i]);from=s.index(after:i)}
        }
        return out+[s[from...]]
    }
    public init(_ text:String,known:[String:Double]=[:],degrees:Bool=false) throws {
        func read(_ s:Substring) throws ->Formula {try Formula(String(s),known:known,degrees:degrees)}
        var line=text[...];while line.last?.isWhitespace==true {line.removeLast()}
        while line.first?.isWhitespace==true {line.removeFirst()}
        let sides=Self.parts(line,"=")
        if sides.count>2 {throw FormulaError("Only one “=” fits in a line.")}
        if sides.count==1 {
            if line.first=="(",line.last==")" {
                let inner=Self.parts(line.dropFirst().dropLast(),",")
                if inner.count==2 || inner.count==3 {
                    let f=try inner.map(read)
                    if f.contains(where:{g in [0,1,2,4].contains(where:g.uses)}) {throw FormulaError("A curve in brackets uses only t, such as (cos t, sin t).")}
                    kind=f.count==2 ? .curve(f[0],f[1]):.wire(f[0],f[1],f[2]);return
                }
            }
            let f=try read(line)
            if f.uses(3) {throw FormulaError("A curve with t needs brackets, such as (cos t, sin t).")}
            if f.uses(2) {throw FormulaError("An equation with z needs an “=”.")}
            kind=f.uses(4) ? .polar(f):f.uses(1) ? .surface(f):.function(f);return
        }
        let name=String(sides[0].filter{!$0.isWhitespace}).lowercased(),right=try read(sides[1])
        if right.uses(3) {throw FormulaError("A curve with t needs brackets, such as (cos t, sin t).")}
        let heads:[(Set<String>,Set<Int>,(Formula)->Kind)]=[
            (["y","f(x)","g(x)","h(x)"],[0],Kind.function),(["x","x(y)"],[1],Kind.sideways),(["z","f(x,y)","g(x,y)","h(x,y)"],[0,1],Kind.surface),(["r","r(θ)","r(theta)"],[4],Kind.polar)]
        for (names,allowed,make) in heads where names.contains(name) {
            if (0..<5).allSatisfy({allowed.contains($0) || !right.uses($0)}) {kind=make(right);return}
            if name.hasPrefix("r") || name.contains("(") {throw FormulaError("The right side uses a variable that isn’t on the left.")}
        }
        if name.count==1,name.first!.isLetter,!Formula.variables.contains(name),Formula.constants[name]==nil {
            guard right.isConstant else {throw FormulaError("“\(name)” has to be a number here.")}
            kind = .number(name,right());return
        }
        let f=Formula.minus(try read(sides[0]),right)
        if f.uses(4) {throw FormulaError("θ belongs to r = …")}
        guard !f.isConstant else {throw FormulaError("There is no x or y in it.")}
        kind=f.uses(2) ? .solid(f):.implicit(f)
    }
    /// Reads all lines. Numbers such as a = 2 count in every line, wherever they stand.
    public static func read(_ lines:[String],degrees:Bool=false)->[Result<Plot,FormulaError>] {
        var known=[String:Double]()
        for _ in 0..<3 {
            for line in lines where line.contains("=") {
                if let p=try? Plot(line,known:known,degrees:degrees),case .number(let n,let v)=p.kind {known[n]=v}
            }
        }
        return lines.map { line in
            // A number doesn't know its own old value.
            do {return .success(try Plot(line,known:known,degrees:degrees))} catch {return .failure(error as? FormulaError ?? FormulaError("This can’t be read."))}
        }
    }
}

/// A drawing in points, y downwards. The screen and the PDF show the same one.
public struct Sketch {
    public struct Line {public var points:[SIMD2<Double>],width:Double,rgb:Int}
    public struct Face {public var a,b,c:SIMD3<Float>,rgb:Int}
    public struct Label {public var x,y:Double,text:String,rgb:Int,align:Int}
    public var lines=[Line](),faces=[Face](),labels=[Label]()
    public init() {}
}
public struct GraphColors {
    public var paper,grid,axis,text:Int
    public init(paper:Int,grid:Int,axis:Int,text:Int) {self.paper=paper;self.grid=grid;self.axis=axis;self.text=text}
    public static let print=GraphColors(paper:0xffffff,grid:0xe3e5e9,axis:0x8a8d93,text:0x55585e)
}
func mixed(_ a:Int,_ b:Int,_ part:Double)->Int {
    [16,8,0].reduce(0){let x=Double(a>>$1&255),y=Double(b>>$1&255);return $0|Int(max(0,min(255,x+(y-x)*part)))<<$1}
}

public struct GraphView:Equatable {
    /// The middle, and how far it is from there to the left and right edge.
    public var x=0.0,y=0.0,reach=10.0,yaw=0.6,pitch=0.5
    public init() {}
    public mutating func zoom(_ factor:Double) {reach=max(1e-6,min(1e9,reach*factor))}
    static func step(_ span:Double,_ most:Double)->Double {
        let raw=span/max(1,most),power=pow(10,floor(log10(raw)))
        return [1,2,5,10].map{$0*power}.first{$0>=raw*0.9999} ?? 10*power
    }
    static func ticks(_ lo:Double,_ hi:Double,_ step:Double)->[Double] {
        let first=Int((lo/step).rounded(.up)),last=Int((hi/step).rounded(.down))
        return first>last || last-first>200 ? []:(first...last).map{Double($0)*step}
    }

    // MARK: 2D
    public func flat(_ plots:[(Plot,Int)],_ w:Double,_ h:Double,_ colors:GraphColors)->Sketch {
        var s=Sketch()
        let unit=2*reach/w,left=x-reach,top=y+h/2*unit
        func px(_ v:Double)->Double {(v-left)/unit}
        func py(_ v:Double)->Double {(top-v)/unit}
        let gap=Self.step(2*reach,w/62),fine=gap/([2.0,0.2,20].contains{abs(gap/pow(10,floor(log10(gap)))-$0)<1e-6} ? 4:5)
        for (step,part) in [(fine,0.5),(gap,0.0)] {
            let color=mixed(colors.grid,colors.paper,part)
            for v in Self.ticks(left,left+2*reach,step) {s.lines.append(.init(points:[[px(v),0],[px(v),h]],width:1,rgb:color))}
            for v in Self.ticks(top-h*unit,top,step) {s.lines.append(.init(points:[[0,py(v)],[w,py(v)]],width:1,rgb:color))}
        }
        if (0...w).contains(px(0)) {s.lines.append(.init(points:[[px(0),0],[px(0),h]],width:1.4,rgb:colors.axis))}
        if (0...h).contains(py(0)) {s.lines.append(.init(points:[[0,py(0)],[w,py(0)]],width:1.4,rgb:colors.axis))}
        for (plot,rgb) in plots {
            func add(_ points:[SIMD2<Double>]) {if points.count>1 {s.lines.append(.init(points:points,width:2.2,rgb:rgb))}}
            /// Follows a function from edge to edge. Where it jumps the line ends: the gap doesn't close when the two places come closer together.
            func follow(_ count:Int,_ low:Double,_ high:Double,_ f:(Double)->SIMD2<Double>,jumps:Bool) {
                var run=[SIMD2<Double>](),before:(Double,SIMD2<Double>)?
                func flush() {add(run);run=[]}
                for i in 0...count {
                    let t=low+(high-low)*Double(i)/Double(count),p=f(t)
                    guard p.x.isFinite,p.y.isFinite else {
                        // To the very edge of where it is defined, such as √x at 0.
                        if let b=before {
                            var a=b.0,z=t
                            for _ in 0..<30 {let m=(a+z)/2,q=f(m);if q.x.isFinite && q.y.isFinite {a=m} else {z=m}}
                            run.append(limit(f(a)));flush()
                        }
                        before=nil;continue
                    }
                    if before==nil,i>0 {
                        var a=low+(high-low)*Double(i-1)/Double(count),z=t
                        for _ in 0..<30 {let m=(a+z)/2,q=f(m);if q.x.isFinite && q.y.isFinite {z=m} else {a=m}}
                        run.append(limit(f(z)))
                    }
                    if jumps,let b=before,abs(p.y-b.1.y)>12 {
                        var a=(b.0,b.1.y),z=(t,p.y)
                        for _ in 0..<40 {
                            let m=(a.0+z.0)/2,q=f(m).y
                            if !q.isFinite {a.1 = -.infinity;break}
                            if abs(q-a.1)>abs(z.1-q) {z=(m,q)} else {a=(m,q)}
                        }
                        if !(abs(z.1-a.1)<abs(p.y-b.1.y)*0.5) {
                            if a.1.isFinite {run.append(limit([px0(a.0),a.1]))}
                            flush()
                            if a.1.isFinite {run.append(limit([px0(z.0),z.1]))}
                        }
                    }
                    run.append(limit(p));before=(t,p)
                }
                flush()
                func px0(_ v:Double)->Double {f(v).x}
            }
            func limit(_ p:SIMD2<Double>)->SIMD2<Double> {[max(-4*w,min(5*w,p.x)),max(-4*h,min(5*h,p.y))]}
            switch plot.kind {
            case .function(let f):follow(Int(w*2),left,left+2*reach,{[px($0),py(f($0))]},jumps:true)
            case .sideways(let f):
                // The same, seen from the side.
                let from=s.lines.count
                follow(Int(h*2),top-h*unit,top,{[py($0),px(f(0,$0))]},jumps:true)
                for i in from..<s.lines.count {s.lines[i].points=s.lines[i].points.map{[$0.y,$0.x]}}
            case .polar(let f):follow(7200,0,24 * .pi,{let r=f(theta:$0);return [px(r*cos($0)),py(r*sin($0))]},jumps:false)
            case .curve(let a,let b):
                if a.isConstant && b.isConstant {
                    let p=limit([px(a()),py(b())])
                    s.lines.append(.init(points:[p,[p.x+0.01,p.y]],width:8,rgb:rgb))
                } else {follow(8000,-12 * .pi,12 * .pi,{[px(a(t:$0)),py(b(t:$0))]},jumps:false)}
            case .implicit(let f):
                let size=3.0,nx=Int(w/size)+1,ny=Int(h/size)+1
                func at(_ i:Double,_ j:Double)->Double {f(left+i*size*unit,top-j*size*unit)}
                var upper=(0...nx).map{at(Double($0),0)}
                for j in 0..<ny {
                    let lower=(0...nx).map{at(Double($0),Double(j+1))}
                    for i in 0..<nx {
                        let v=[upper[i],upper[i+1],lower[i+1],lower[i]]
                        let corner:[SIMD2<Double>]=[[Double(i),Double(j)],[Double(i+1),Double(j)],[Double(i+1),Double(j+1)],[Double(i),Double(j+1)]]
                        var cut=[SIMD2<Double>]()
                        for e in 0..<4 {
                            let a=v[e],b=v[(e+1)%4]
                            guard a.isFinite,b.isFinite,(a>0) != (b>0) else {continue}
                            let p=corner[e]+(corner[(e+1)%4]-corner[e])*(a/(a-b))
                            // Beside a pole the sign changes too, but there the value grows.
                            if abs(at(p.x,p.y))<=max(abs(a),abs(b)) {cut.append(p*size)}
                        }
                        if cut.count>=2 {add([cut[0],cut[1]])}
                        if cut.count==4 {add([cut[2],cut[3]])}
                    }
                    upper=lower
                }
            default:break
            }
        }
        let ax=max(4,min(w-6,px(0))),ay=max(2,min(h-18,py(0)))
        for v in Self.ticks(left,left+2*reach,gap) where abs(v)>gap/2 && px(v)>14 && px(v)<w-14 {s.labels.append(.init(x:px(v),y:ay+10,text:Formula.text(v,digits:6).signed,rgb:colors.text,align:0))}
        let flip=ax>w-60
        for v in Self.ticks(top-h*unit,top,gap) where abs(v)>gap/2 && py(v)>10 && py(v)<h-10 {s.labels.append(.init(x:flip || ax>40 ? ax-6:ax+6,y:py(v),text:Formula.text(v,digits:6).signed,rgb:colors.text,align:flip || ax>40 ? 1:-1))}
        return s
    }

    // MARK: 3D
    /// Everything of a scene that doesn't depend on where it is seen from.
    public struct Scene {
        public init() {}
        var faces=[(SIMD3<Double>,SIMD3<Double>,SIMD3<Double>,Int)](),lines=[(SIMD3<Double>,SIMD3<Double>,Double,Int)]()
        var low=0.0,high=0.0,tall=0.62
    }
    public func scene(_ plots:[(Plot,Int)])->Scene {
        var s=Scene()
        let n=72,x0=x-reach,y0=y-reach,cell=2*reach/Double(n)
        let equal=plots.contains{switch $0.0.kind {case .solid,.wire:return true;default:return false}}
        let grids=plots.compactMap{p,rgb->([Double],Int)? in
            guard case .surface(let f)=p.kind else {return nil}
            return ((0...n).flatMap{j in (0...n).map{i in f(x0+Double(i)*cell,y0+Double(j)*cell)}},rgb)
        }
        if equal {s.low = -reach;s.high=reach;s.tall=1}
        else {
            // One pole must not press everything else flat.
            let all=grids.flatMap{$0.0}.filter{$0.isFinite}.sorted()
            if all.isEmpty {s.low = -reach;s.high=reach}
            else {
                s.low=all[0];s.high=all[all.count-1]
                let a=all[all.count*3/100],b=all[all.count*97/100]
                if s.high-s.low>4*(b-a) && b>a {s.low=max(s.low,a-(b-a)*0.4);s.high=min(s.high,b+(b-a)*0.4)}
                if s.high-s.low<1e-9*max(1,abs(s.high)) {s.low-=1;s.high+=1}
            }
        }
        let low=s.low,high=s.high,tall=s.tall
        func height(_ z:Double)->Double {((z-low)/(high-low)*2-1)*tall}
        let light=SIMD3<Double>(-0.38,-0.55,0.74)
        func shade(_ rgb:Int,_ normal:SIMD3<Double>,_ z:Double)->Int {
            let long=(normal*normal).sum().squareRoot(),l=long>0 ? abs((normal*light).sum()/long):1,up=(z/tall+1)/2
            let base=up<0.5 ? mixed(mixed(rgb,0x14203c,0.45),rgb,up*2):mixed(rgb,0xffffff,(up-0.5)*0.75)
            return mixed(mixed(base,0,0.42),base,l)
        }
        for (z,rgb) in grids {
            func point(_ i:Int,_ j:Int)->SIMD3<Double> {
                let v=z[j*(n+1)+i];return [Double(i)/Double(n)*2-1,Double(j)/Double(n)*2-1,height(max(low,min(high,v)))]
            }
            func inside(_ i:Int,_ j:Int)->Bool {let v=z[j*(n+1)+i];return v>=low && v<=high}
            func real(_ i:Int,_ j:Int)->Bool {z[j*(n+1)+i].isFinite}
            for j in 0..<n {
                for i in 0..<n {
                    let c=[(i,j),(i+1,j),(i+1,j+1),(i,j+1)]
                    guard c.contains(where:{inside($0.0,$0.1)}) else {continue}
                    for t in [[0,1,2],[0,2,3]] where t.allSatisfy({real(c[$0].0,c[$0].1)}) {
                        let p=t.map{point(c[$0].0,c[$0].1)}
                        s.faces.append((p[0],p[1],p[2],shade(rgb,cross(p[1]-p[0],p[2]-p[0]),(p[0].z+p[1].z+p[2].z)/3)))
                    }
                }
            }
            let ink=mixed(rgb,0x0a1020,0.62)
            for a in stride(from:0,through:n,by:6) {
                for b in 0..<n {
                    if inside(a,b),inside(a,b+1) {s.lines.append((point(a,b),point(a,b+1),0.8,ink))}
                    if inside(b,a),inside(b+1,a) {s.lines.append((point(b,a),point(b+1,a),0.8,ink))}
                }
            }
        }
        for (plot,rgb) in plots {
            switch plot.kind {
            case .wire(let fx,let fy,let fz):
                var before:SIMD3<Double>?
                let single=fx.isConstant && fy.isConstant && fz.isConstant
                for i in 0...(single ? 0:6000) {
                    let t=(Double(i)/6000*2-1)*12 * .pi,p=SIMD3<Double>((fx(t:t)-x)/reach,(fy(t:t)-y)/reach,fz(t:t)/reach)
                    let ok=abs(p.x)<=1 && abs(p.y)<=1 && abs(p.z)<=1
                    if ok,let b=before {s.lines.append((b,p,2.6,shade(rgb,light,p.z)))}
                    if single && ok {s.lines.append((p,p+[0.001,0,0],9,rgb))}
                    before=ok ? p:nil
                }
            case .solid(let f):solid(f,rgb,&s,shade)
            default:break
            }
        }
        return s
    }
    /// The surface where an equation holds: each little cube is cut into six tetrahedra, and each of those by at most two triangles.
    private func solid(_ f:Formula,_ rgb:Int,_ s:inout Scene,_ shade:(Int,SIMD3<Double>,Double)->Int) {
        let n=52,m=n+1
        // Half a cell aside, so that a corner is seldom exactly on the surface.
        func place(_ i:Int,_ j:Int,_ k:Int)->SIMD3<Double> {[Double(i)/Double(n)*2-1,Double(j)/Double(n)*2-1,Double(k)/Double(n)*2-1]}
        func at(_ p:SIMD3<Double>)->Double {f(x+p.x*reach,y+p.y*reach,p.z*reach)}
        var v=[Double](repeating:0,count:m*m*m)
        for k in 0..<m {for j in 0..<m {for i in 0..<m {v[(k*m+j)*m+i]=at(place(i,j,k))}}}
        let corner=[(0,0,0),(1,0,0),(1,1,0),(0,1,0),(0,0,1),(1,0,1),(1,1,1),(0,1,1)]
        let tetra=[[0,5,1,6],[0,1,2,6],[0,2,3,6],[0,3,7,6],[0,7,4,6],[0,4,5,6]]
        let h=1e-4
        for k in 0..<n {for j in 0..<n {for i in 0..<n {
            let c=corner.map{v[((k+$0.2)*m+j+$0.1)*m+i+$0.0]}
            let first=c[0]>0
            if c.allSatisfy({($0>0)==first}) || !c.allSatisfy({$0.isFinite}) {continue}
            let p=corner.map{place(i+$0.0,j+$0.1,k+$0.2)}
            for t in tetra {
                let inside=t.filter{c[$0]>0},outside=t.filter{!(c[$0]>0)}
                guard !inside.isEmpty,!outside.isEmpty else {continue}
                func cut(_ a:Int,_ b:Int)->SIMD3<Double> {p[a]+(p[b]-p[a])*(c[a]/(c[a]-c[b]))}
                let q:[SIMD3<Double>]
                if inside.count==2 {q=[cut(inside[0],outside[0]),cut(inside[0],outside[1]),cut(inside[1],outside[1]),cut(inside[1],outside[0])]}
                else if inside.count==1 {q=outside.map{cut(inside[0],$0)}} else {q=inside.map{cut($0,outside[0])}}
                let mid=q.reduce(SIMD3<Double>()){$0+$1}/Double(q.count)
                if abs(at(mid))>c.map({abs($0)}).max()! {continue}      // a pole, not a surface
                let slope=SIMD3<Double>(at(mid+[h,0,0])-at(mid-[h,0,0]),at(mid+[0,h,0])-at(mid-[0,h,0]),at(mid+[0,0,h])-at(mid-[0,0,h]))
                let color=shade(rgb,slope,mid.z)
                s.faces.append((q[0],q[1],q[2],color))
                if q.count==4 {s.faces.append((q[0],q[2],q[3],color))}
            }
        }}}
    }
    /// The scene from the present side. Nearer things have the smaller third number.
    public func seen(_ scene:Scene,_ w:Double,_ h:Double,_ colors:GraphColors)->Sketch {
        var s=Sketch()
        let ca=cos(yaw),sa=sin(yaw),cp=cos(pitch),sp=sin(pitch),size=min(w*0.29,h*(scene.tall>0.9 ? 0.29:0.335)),far=5.5
        func project(_ p:SIMD3<Double>)->SIMD3<Double> {
            let side=p.x*ca-p.y*sa,back=p.x*sa+p.y*ca,depth=back*cp-p.z*sp,f=far/(far+depth)
            return [w/2+side*size*f,h/2-(p.z*cp+back*sp)*size*f,depth]
        }
        func flat(_ p:SIMD3<Double>)->SIMD2<Double> {let q=project(p);return [q.x,q.y]}
        let tall=scene.tall,wx=sa>=0 ? 1.0:-1.0,wy=ca>=0 ? 1.0:-1.0,floor=sp>=0 ? -tall:tall
        func line(_ a:SIMD3<Double>,_ b:SIMD3<Double>,_ rgb:Int,_ width:Double=1) {s.lines.append(.init(points:[flat(a),flat(b)],width:width,rgb:rgb))}
        let gap=Self.step(2*reach,5),rise=Self.step(scene.high-scene.low,4)
        func label(_ v:Double,_ from:SIMD3<Double>,_ out:SIMD3<Double>,name:String?=nil) {
            let a=flat(from),b=flat(from+out),d=b-a,long=max(0.001,(d*d).sum().squareRoot()),p=a+d/long*(name==nil ? 15:36)
            s.labels.append(.init(x:p.x,y:p.y,text:name ?? Formula.text(v,digits:5).signed,rgb:name==nil ? colors.text:colors.axis,align:0))
        }
        for v in Self.ticks(x-reach,x+reach,gap) {
            let p=(v-x)/reach
            line([p,-1,floor],[p,1,floor],colors.grid);line([p,wy,-tall],[p,wy,tall],colors.grid);label(v,[p,-wy,floor],[0,-wy*0.2,0])
        }
        for v in Self.ticks(y-reach,y+reach,gap) {
            let p=(v-y)/reach
            line([-1,p,floor],[1,p,floor],colors.grid);line([wx,p,-tall],[wx,p,tall],colors.grid);label(v,[-wx,p,floor],[-wx*0.2,0,0])
        }
        // The heights stand at the edge that is farther to the side, clear of the surface.
        let edges:[(SIMD3<Double>,SIMD3<Double>)]=[([wx,-wy,0],[0,-wy*0.2,0]),([-wx,wy,0],[-wx*0.2,0,0])]
        let edge=edges.min{flat($0.0).x<flat($1.0).x}!
        for v in Self.ticks(scene.low,scene.high,rise) {
            let p=((v-scene.low)/(scene.high-scene.low)*2-1)*tall
            line([wx,-1,p],[wx,1,p],colors.grid);line([-1,wy,p],[1,wy,p],colors.grid);if abs(p-floor)>0.06*tall {label(v,[edge.0.x,edge.0.y,p],edge.1)}
        }
        for (a,b) in [([-1,-1],[1,-1]),([1,-1],[1,1]),([1,1],[-1,1]),([-1,1],[-1,-1])] as [(SIMD2<Double>,SIMD2<Double>)] {line([a.x,a.y,floor],[b.x,b.y,floor],colors.axis,1.2)}
        for c in [[wx,wy],[wx,-wy],[-wx,wy]] as [SIMD2<Double>] {line([c.x,c.y,-tall],[c.x,c.y,tall],colors.axis,1.2)}
        line([wx,-1,-floor],[wx,1,-floor],colors.axis,1.2);line([-1,wy,-floor],[1,wy,-floor],colors.axis,1.2)
        label(0,[0,-wy,floor],[0,-wy*0.2,0],name:"x");label(0,[-wx,0,floor],[-wx*0.2,0,0],name:"y");label(0,[edge.0.x,edge.0.y,0],edge.1,name:"z")
        s.faces.reserveCapacity(scene.faces.count+2*scene.lines.count)
        func short(_ v:SIMD3<Double>)->SIMD3<Float> {SIMD3<Float>(v)}
        for f in scene.faces {s.faces.append(.init(a:short(project(f.0)),b:short(project(f.1)),c:short(project(f.2)),rgb:f.3))}
        // Lines are thin ribbons, a little nearer than the surface they lie on.
        for l in scene.lines {
            var a=project(l.0),b=project(l.1);a.z-=0.012;b.z-=0.012
            var d=SIMD2(b.x-a.x,b.y-a.y);let long=(d*d).sum().squareRoot()
            if long<1e-9 {continue}
            d*=l.2/2/long
            let n=SIMD3<Double>(-d.y,d.x,0),e=l.2>2 ? SIMD3<Double>(d.x,d.y,0):SIMD3<Double>()
            s.faces.append(.init(a:short(a-e+n),b:short(b+e+n),c:short(b+e-n),rgb:l.3))
            s.faces.append(.init(a:short(a-e+n),b:short(b+e-n),c:short(a-e-n),rgb:l.3))
        }
        return s
    }
}
func cross(_ a:SIMD3<Double>,_ b:SIMD3<Double>)->SIMD3<Double> {[a.y*b.z-a.z*b.y,a.z*b.x-a.x*b.z,a.x*b.y-a.y*b.x]}
extension String {
    /// With a real minus sign.
    var signed:String {hasPrefix("-") ? "−"+dropFirst():self}
}

extension Sketch {
    /// The picture of a 3D drawing, without its labels: each pixel shows the nearest face. RGBA, `factor` pixels for a point.
    public func pixels(_ w:Int,_ h:Int,factor:Int,paper:Int)->[UInt32] {
        func pack(_ rgb:Int)->UInt32 {0xff000000|UInt32(rgb&255)<<16|UInt32(rgb&0xff00)|UInt32(rgb>>16&255)}
        let W=w*factor,H=h*factor,k=Float(factor)
        var out=[UInt32](repeating:pack(paper),count:W*H),deep=[Float](repeating:.greatestFiniteMagnitude,count:W*H)
        out.withUnsafeMutableBufferPointer { o in deep.withUnsafeMutableBufferPointer { d in
            func fill(_ a:SIMD3<Float>,_ b:SIMD3<Float>,_ c:SIMD3<Float>,_ rgb:Int) {
                let area=(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)
                guard abs(area)>1e-6,area.isFinite else {return}
                let low=max(0,Int(min(a.y,b.y,c.y).rounded(.up))),high=min(H-1,Int(max(a.y,b.y,c.y).rounded(.down)))
                guard low<=high else {return}
                let color=pack(rgb),zx=((b.z-a.z)*(c.y-a.y)-(c.z-a.z)*(b.y-a.y))/area,zy=((c.z-a.z)*(b.x-a.x)-(b.z-a.z)*(c.x-a.x))/area
                for y in low...high {
                    let v=Float(y)
                    var from=Float.greatestFiniteMagnitude,to = -from
                    func edge(_ p:SIMD3<Float>,_ q:SIMD3<Float>) {
                        guard p.y != q.y,v>=min(p.y,q.y),v<=max(p.y,q.y) else {return}
                        let x=p.x+(q.x-p.x)*(v-p.y)/(q.y-p.y);from=min(from,x);to=max(to,x)
                    }
                    edge(a,b);edge(b,c);edge(c,a)
                    guard from<=to else {continue}
                    let x0=max(0,Int(max(-1,from).rounded(.up))),x1=min(W-1,Int(min(Float(W),to).rounded(.down)))
                    guard x0<=x1 else {continue}
                    var z=a.z+(Float(x0)-a.x)*zx+(v-a.y)*zy
                    for i in y*W+x0...y*W+x1 {
                        if z<d[i] {d[i]=z;o[i]=color}
                        z+=zx
                    }
                }
            }
            for l in lines {
                for (p,q) in zip(l.points,l.points.dropFirst()) {
                    let v=q-p,long=(v*v).sum().squareRoot();if long==0 {continue}
                    let n=SIMD2(-v.y,v.x)*(l.width/2/long)
                    func corner(_ c:SIMD2<Double>)->SIMD3<Float> {[Float(c.x)*k,Float(c.y)*k,1e9]}
                    fill(corner(p+n),corner(q+n),corner(q-n),l.rgb);fill(corner(p+n),corner(q-n),corner(p-n),l.rgb)
                }
            }
            for i in 0..<d.count {d[i] = .greatestFiniteMagnitude}
            let m=SIMD3<Float>(k,k,1)
            for f in faces {fill(f.a*m,f.b*m,f.c*m,f.rgb)}
        }}
        return out
    }
}
