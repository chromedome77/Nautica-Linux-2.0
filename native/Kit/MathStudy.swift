import Glibc

public enum MathLesson:String,CaseIterable {
    case scores="Sample & z-scores",paired="Paired t-test",pearson="Correlation"
    case line="Linear equation",system="Two equations",matrix="Matrix transform"
    case quadratic="Quadratic roots",newton="Newton’s method"
    case tangent="Tangent slope",integral="Signed area",flight="Projectile motion"

    public var practice:String? {
        switch self {
        case .scores:return "Find the selected student’s z-score."
        case .paired:return "Find t using after minus before, with zero as the hypothesized change."
        case .pearson:return "Find Pearson’s r."
        case .line:return "Solve for x."
        case .newton:return "Find the next estimate of the root."
        case .tangent:return "Find the slope at the given x."
        case .integral:return "Find the trapezoid estimate with the given number of strips."
        case .flight:return "Find the range in metres."
        default:return nil
        }
    }
    public struct Input {
        public let title,example:String
        public let step:Double?
        init(_ title:String,_ example:String,_ step:Double?=nil) {self.title=title;self.example=example;self.step=step}
    }
    public var lesson:(subject:String,question:String,inputs:[Input]) {
        switch self {
        case .scores:return ("Psych statistics","How far is each score from the mean? Select a dot to compare students.",
            [Input("Scores","12, 15, 14, 18, 16, 21, 16, 20"),Input("Student #","3",1)])
        case .paired:return ("Psych statistics","Did scores change? Keep participants in the same order in both lists.",
            [Input("Before","7, 9, 6, 8, 10, 7"),Input("After","6, 6, 7, 6, 7, 5")])
        case .pearson:return ("Psych statistics","How strong is the linear relationship? Change a score to see its influence.",
            [Input("Study hours (x)","1, 2, 3, 4, 5, 6"),Input("Test scores (y)","62, 67, 78, 75, 89, 91")])
        case .line:return ("Algebra","Where does ax + b meet c? Change the slope to move the crossing.",
            [Input("Slope a","2",0.5),Input("Intercept b","1",1),Input("Target c","7",1)])
        case .system:return ("Linear algebra","Solve ax + by = c and dx + ey = f. Try making the lines parallel.",
            [Input("Row 1  ·  a, b, c","2, 1, 7"),Input("Row 2  ·  d, e, f","1, -1, 2")])
        case .matrix:return ("Linear algebra","Multiply a matrix by a vector. Try 0, −1 and 1, 0 for a quarter turn.",
            [Input("Row 1","1, 0.5"),Input("Row 2","0, 1"),Input("Vector x, y","2, 3")])
        case .quadratic:return ("Nonlinear algebra","Where does ax² + bx + c cross zero? Change c to move the parabola.",
            [Input("a","1",0.5),Input("b","-2",1),Input("c","-3",1)])
        case .newton:return ("Nonlinear algebra","Follow the tangent to the axis. Take another step to approach a root.",
            [Input("f(x)","x^3 - x - 2"),Input("Estimate x","2",0.1)])
        case .tangent:return ("Calculus","How fast is f changing? Click the plot to move the point of tangency.",
            [Input("f(x)  ·  radians","sin(x) + x/2"),Input("Point x","1",0.25)])
        case .integral:return ("Calculus","Estimate the signed integral. Try more trapezoids or reverse the bounds.",
            [Input("f(x)  ·  radians","x^2"),Input("Bounds a, b","0, 2"),Input("Trapezoids","8",1)])
        case .flight:return ("Physics","How far does it travel? Compare 30° and 60° on level ground without drag.",
            [Input("Speed (m/s)","20",1),Input("Angle (°)","35",5),Input("Gravity (m/s²)","9.81",0.1)])
        }
    }

    public struct Work {
        public typealias Point=(Double,Double)
        public var title="",steps=[String](),value:Double?,result="",axes=("x","y")
        public var curves=[[Point]](),points=[Point](),highlights=[Point](),bars=[[Point]]()
        public var next:Double?
        public func check(_ expression:String)throws->Bool {
            guard let target=value else {throw FormulaError("This result needs more than one number.")}
            let formula=try Formula(expression)
            guard formula.isConstant,formula().isFinite else {throw FormulaError("Enter a finite number or expression.")}
            return abs(formula()-target)<=max(1e-9,abs(target)*0.001)
        }
        mutating func curve(_ left:Double,_ right:Double,_ f:(Double)->Double) {
            curves.append((0...120).map{i in let x=left+(right-left)*Double(i)/120;return (x,f(x))})
        }
    }
    public func evaluate(_ fields:[String]) throws -> Work {
        let inputs=lesson.inputs
        guard fields.count==inputs.count,fields.allSatisfy({$0.utf8.count<=600}) else {throw FormulaError("Check the number and length of your entries.")}
        func n(_ x:Double)->String {Formula.text(x,digits:7)}
        func list(_ i:Int,_ count:Int?=nil)throws->[Double] {
            let parts=fields[i].split(omittingEmptySubsequences:false){$0=="," || $0==";"}
            if let count,parts.count != count {throw FormulaError("Enter \(count) numbers in \(inputs[i].title), separated by commas.")}
            guard (1...100).contains(parts.count) else {throw FormulaError("Use at most 100 values per list.")}
            return try parts.map{part in
                let words=part.split(whereSeparator:\.isWhitespace)
                guard words.count==1,let x=Double(String(words[0].map{$0=="−" ? "-":$0})),x.isFinite,abs(x)<=1e10 else {
                    throw FormulaError("Check \(inputs[i].title). Use numbers up to 10¹⁰, separated by commas.")
                }
                return x
            }
        }
        func number(_ i:Int)throws->Double {try list(i,1)[0]}
        func integer(_ i:Int,_ max:Int)throws->Int {
            let x=try number(i)
            guard x.rounded()==x,x>=1,x<=Double(max) else {throw FormulaError("\(inputs[i].title) must be a whole number from 1 to \(max).")}
            return Int(x)
        }
        func mean(_ a:[Double])->Double {a.reduce(0,+)/Double(a.count)}
        func centered(_ a:[Double])->[Double] {let m=mean(a);return a.map{$0-m}}
        func dot(_ a:[Double],_ b:[Double])->Double {zip(a,b).reduce(0){$0+$1.0*$1.1}}
        var w=Work()
        switch self {
        case .scores,.paired,.pearson:
            let a=try list(0),count=a.count
            guard count>=2 else {throw FormulaError("Enter at least two observations.")}
            let b=self == .scores ? []:try list(1,count)
            let d=self == .paired ? zip(b,a).map{$0-$1}:a
            let m=mean(d),u=centered(d),ss=d.allSatisfy({$0==d[0]}) ? 0:dot(u,u),sd=sqrt(ss/Double(count-1))
            if self == .scores {
                let i=try integer(1,count)-1
                w.axes=("Student","Score")
                w.points=d.enumerated().map{(Double($0.offset+1),$0.element)}
                w.highlights=[w.points[i]]
                w.curves=[[(1,m),(Double(count),m)]]
                w.title="Mean \(n(m))    s = \(n(sd))"
                w.steps=["Mean = \(n(d.reduce(0,+))) / \(count) = \(n(m))","Sample s = √(\(n(ss)) / \(count-1)) = \(n(sd))"]
                if sd>0 {
                    let z=u[i]/sd
                    w.result="z = "+n(z);w.value=z
                    let location=z==0 ? "at the mean":n(abs(z))+" sample SDs "+(z<0 ? "below":"above")+" the mean"
                    w.steps+=["z = (\(n(d[i])) − \(n(m))) / \(n(sd))","Student \(i+1) is \(location)."]
                } else {w.result="s = 0";w.steps.append("All scores match. A z-score would divide by zero.")}
            } else if self == .paired {
                guard sd>0 else {throw FormulaError("All paired differences are equal. The t statistic needs variation.")}
                let se=sd/sqrt(Double(count)),t=m/se,df=count-1,p=Self.tail(t,df)
                w.axes=("Pair","Change")
                for (i,v) in d.enumerated() {let x=Double(i+1);w.points.append((x,v));w.bars.append([(x,0),(x,v)])}
                w.curves=[[(1,m),(Double(count),m)]]
                w.title="Mean change  \(n(m))";w.value=t;w.result="t(\(df)) = \(n(t))"
                w.steps=["After − before for \(count) pairs. SE = \(n(sd)) / √\(count) = \(n(se)).","Test mean change = 0. t = \(n(m)) / \(n(se)).","Two-sided p "+(p<0.0001 ? "< 0.0001":"= "+n(p))+"    dz = "+n(m/sd),"Assumes independent pairs and approximately normal differences."]
            } else {
                let v=centered(b),yy=dot(v,v),xy=dot(u,v)
                guard ss>0,yy>0,!b.allSatisfy({$0==b[0]}) else {throw FormulaError("Both variables must vary for Pearson’s r.")}
                let slope=xy/ss,offset=mean(b)-slope*m,r=xy/sqrt(ss*yy)
                w.axes=("Hours","Score");w.points=Array(zip(a,b))
                w.curve(a.min()!,a.max()!){offset+slope*$0}
                w.title="Linear fit";w.result="r = "+n(r);w.value=r
                w.steps=["Center both lists on their means.","r = \(n(xy)) / √(\(n(ss)) × \(n(yy)))","Fitted y = \(n(offset)) + (\(n(slope)))x","R² = \(n(r*r)). Correlation alone cannot show cause."]
            }
        case .line:
            let a=try number(0),b=try number(1),c=try number(2)
            guard a != 0 else {throw FormulaError(b==c ? "The lines coincide. Every x works.":"Parallel lines. No x works.")}
            let x=(c-b)/a,r=max(2,abs(x)*1.25)
            w.curve(-r,r){a*$0+b};w.curve(-r,r){_ in c};w.highlights=[(x,c)]
            w.title="Intersection";w.result="x = "+n(x);w.value=x
            w.steps=["\(n(a))x + (\(n(b))) = \(n(c))","Subtract \(n(b)) from both sides.","x = \(n(c-b)) / \(n(a))","Check  \(n(a*x+b)) = \(n(c))"]
        case .system:
            let p=try list(0,3),q=try list(1,3),a=p[0],b=p[1],c=p[2],d=q[0],e=q[1],f=q[2]
            let det=a*e-b*d,dx=c*e-b*f,dy=a*f-c*d
            if det==0 {
                let impossible=(a==0 && b==0 && c != 0) || (d==0 && e==0 && f != 0) || dx != 0 || dy != 0
                throw FormulaError(impossible ? "The equations are inconsistent. No solution.":"Dependent equations. Infinitely many solutions.")
            }
            let x=dx/det,y=dy/det,r=max(3,abs(x)*1.3,abs(y)*1.3)
            for row in [p,q] {
                if abs(row[0])>abs(row[1]) {w.curves.append([((row[2]+r*row[1])/row[0],-r),((row[2]-r*row[1])/row[0],r)])}
                else {w.curve(-r,r){(row[2]-row[0]*$0)/row[1]}}
            }
            w.highlights=[(x,y)];w.title="Intersection";w.result="(\(n(x)), \(n(y)))"
            w.steps=["D = ae − bd = \(n(det))","x = (ce − bf) / D = \(n(x))","y = (af − cd) / D = \(n(y))","Substitution gives \(n(a*x+b)) and \(n(d*x+e))."]
        case .matrix:
            let a=try list(0,2),b=try list(1,2),v=try list(2,2),x=dot(a,v),y=dot(b,v)
            let det=a[0]*b[1]-a[1]*b[0]
            w.curves=[[(0,0),(v[0],v[1])],[(0,0),(x,y)]]
            w.points=[(v[0],v[1])];w.highlights=[(x,y)]
            w.title="Transformed vector";w.result="(\(n(x)), \(n(y)))"
            w.steps=["Blue shows the input. Orange shows Av.","Row 1 · v = \(n(x))","Row 2 · v = \(n(y))","det A = \(n(det)). Areas scale by \(n(abs(det)))."]
        case .quadratic:
            let a=try number(0),b=try number(1),c=try number(2)
            guard a != 0 else {throw FormulaError("With a = 0 this is linear. Use Linear equation with target 0.")}
            let d=b*b-4*a*c,h = -b/(2*a),k = -d/(4*a),offset=sqrt(abs(d))/(2*abs(a)),r=max(2,1.4*offset)
            w.curve(h-r,h+r){a*($0-h)*($0-h)+k};w.points=[(h,k)]
            w.title=d<0 ? "Complex pair":d==0 ? "Repeated root":"Real roots"
            if d<0 {w.result="\(n(h)) ± \(n(offset))i"}
            else {
                let q = -0.5*(b+copysign(sqrt(d),b)),u=q/a,v=q==0 ? u:c/q
                w.result=d==0 ? "x = "+n(h):"\(n(min(u,v))),  \(n(max(u,v)))"
                w.highlights=[(u,0),(v,0)]
            }
            w.steps=["D = b² − 4ac = \(n(d))","x = (−b ± √D) / (2a)","Vertex  (\(n(h)), \(n(k)))",d<0 ? "No real crossing. The roots have opposite imaginary parts.":d==0 ? "The curve touches the axis once.":"Each orange dot is a zero of f."]
        case .newton,.tangent,.integral:
            let f=try Formula(fields[0])
            guard !(1...4).contains(where:f.uses) else {throw FormulaError("Use x as the only variable in f(x).")}
            w.axes=("x","f(x)")
            if self == .integral {
                let bounds=try list(1,2),a=bounds[0],b=bounds[1],count=try integer(2,200),h=(b-a)/Double(count)
                guard a != b else {throw FormulaError("Equal bounds give zero area. Choose distinct bounds to draw it.")}
                var total=0.0
                w.curve(a,b){f($0)}
                for i in 0..<count {
                    let l=a+Double(i)*h,r=l+h,u=f(l),v=f(r)
                    total+=h*(u+v)/2;w.bars.append([(l,0),(l,u),(r,v),(r,0)])
                }
                w.title="Trapezoid estimate";w.result="≈ "+n(total);w.value=total
                w.steps=["Width h = (b − a) / \(count) = \(n(h))","Each strip contributes h × (left height + right height) / 2.","Add all \(count) strips. Below-axis areas count negatively for increasing x.","Assumes f is continuous on the interval."]
            } else {
                let x=try number(1),y=f(x),h=1e-5*max(1,abs(x)),l=(y-f(x-h))/h,r=(f(x+h)-y)/h,slope=(l+r)/2
                guard slope.isFinite,abs(l-r)<0.001*max(1,abs(slope)) else {throw FormulaError("The two sides disagree or are undefined. Try a smooth point closer to zero.")}
                let radius=3.0
                // Keep a valid tangent visible even when the view reaches past a domain boundary.
                var a=x,b=x
                for sign in [-1.0,1.0] {
                    for i in 1...60 {
                        let u=x+sign*Double(i)*radius/60
                        guard abs(f(u))<1e25 else {break}
                        if sign<0 {a=u} else {b=u}
                    }
                }
                w.curve(a,b){f($0)}
                w.curve(a,b){y+slope*($0-x)}
                w.highlights=[(x,y)]
                if self == .newton {
                    guard abs(slope)>1e-12 else {throw FormulaError("A horizontal tangent gives no unique next estimate. Try a different x.")}
                    let next=x-y/slope
                    guard next.isFinite,abs(next)<=1e10,f(next).isFinite else {throw FormulaError("That step goes too far. Start closer to a root.")}
                    w.next=next;w.points=[(next,0)];w.value=next
                    w.title="Next estimate";w.result="x ≈ "+n(next)
                    w.steps=["f(x) = \(n(y))    f′(x) ≈ \(n(slope))","Next x = x − f(x) / f′(x)","New residual  \(n(f(next)))","Try another step. A shrinking residual means f is getting closer to zero."]
                } else {
                    w.title="Slope at x = "+n(x);w.result="f′(x) ≈ "+n(slope);w.value=slope
                    w.steps=["f(x) = \(n(y))    h = \(n(h))","Compare nearby points on both sides.","[f(x + h) − f(x − h)] / (2h)","The orange tangent rises by about \(n(slope)) for each unit to the right."]
                }
            }
        case .flight:
            let v=try number(0),angle=try number(1),g=try number(2)
            guard v>0,g>0,angle>0,angle<90 else {throw FormulaError("Use positive speed and gravity, with an angle between 0° and 90° (exclusive).")}
            let radians=angle*Double.pi/180,u=v*cos(radians),s=v*sin(radians),time=2*s/g,distance=u*time,height=s*s/(2*g)
            w.axes=("Range (m)","Height (m)")
            w.curve(0,distance){let t=$0/u;return t*(s-g*t/2)}
            w.highlights=[(distance/2,height)];w.title="Horizontal range";w.result=n(distance)+" m";w.value=distance
            w.steps=["Horizontal v = \(n(u)) m/s","Vertical v = \(n(s)) m/s","Flight time = 2vᵧ / g = \(n(time)) s","Peak = vᵧ² / (2g) = \(n(height)) m. Multiply flight time by horizontal speed for range."]
        }
        let all=w.curves.flatMap{$0}+w.bars.flatMap{$0}+w.points+w.highlights
        guard all.allSatisfy({abs($0.0)<1e25 && abs($0.1)<1e25}),w.value?.isFinite != false else {
            throw FormulaError("Values leave the graph’s range. Check the function and its domain.")
        }
        return w
    }

    // Two-sided Student probability. Reduce the normalized integral of sin^(df−1) from 0 to θ by pairs.
    private static func tail(_ t:Double,_ df:Int)->Double {
        let theta=atan2(sqrt(Double(df)),abs(t)),s=sin(theta),c=cos(theta)
        let odd=df%2==1
        var p=odd ? 2*theta/Double.pi:1-c,term=odd ? 2*s*c/Double.pi:s*s*c/2
        for k in stride(from:odd ? 1:2,to:df,by:2) {
            p-=term;term*=s*s*Double(k+1)/Double(k+2)
        }
        return min(1,max(0,p))
    }
}
