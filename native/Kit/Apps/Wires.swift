import Glibc
/// What goes through a wire between two Terminal windows: a job's text, or only that it ended well or badly.
/// `opened` leads from an agent to its helper and only shows that.
public enum WireOn:String,Codable {case text,passed,failed,opened}
public struct Wire:Codable,Equatable {
    public let from:String,on:WireOn,to:String
    public init(_ from:String,_ on:WireOn,_ to:String) {self.from=from;self.on=on;self.to=to}
}
/// Decides which job runs next. Passed and failed wires start one. A job with only text wires starts once each of them
/// has brought something new from a job that passed, so a broken build never reaches "install".
public struct WirePlan {
    public let rounds:Int
    public private(set) var wires:[Wire]
    public private(set) var starts=[String:Int](),running=Set<String>()
    private var queue=[String](),fresh=Set<Int>(),helpers=[String:Set<String>]()
    /// Wires of helpers. They report once, so a later round must not wait for them again.
    private var once=Set<Int>()
    /// Starts after helpers go on with the same round. The number of agents limits them.
    private var resumed=[String:Int]()
    public init(_ wires:[Wire],rounds:Int) {self.wires=wires;self.rounds=max(1,rounds)}
    private func incoming(_ n:String)->[Int] {wires.indices.filter{wires[$0].to==n}}
    private func triggered(_ n:String)->Bool {wires.contains{$0.to==n && ($0.on == .passed || $0.on == .failed)}}
    /// These, and then what follows them. Text that other jobs brought earlier still counts.
    public mutating func begin(_ nodes:[String],has:(String)->Bool) {
        var after=Set(nodes),todo=nodes
        while let n=todo.popLast() {for w in wires where w.from==n && after.insert(w.to).inserted {todo.append(w.to)}}
        fresh=Set(wires.indices.filter{wires[$0].on == .text && !after.contains(wires[$0].from) && has(wires[$0].from)})
        queue=nodes
    }
    /// Only for a job that has just ended: these run now, and then it again.
    public mutating func help(_ lead:String,_ nodes:[String]) {
        guard !nodes.isEmpty else {return}
        for n in nodes {wires+=[Wire(lead,.opened,n),Wire(n,.text,lead)];once.insert(wires.count-1);add(n)}
        helpers[lead]=Set(nodes)
    }
    private mutating func add(_ n:String) {if !queue.contains(n) {queue.append(n)}}
    public mutating func ended(_ n:String,passed:Bool) {
        running.remove(n)
        for (i,w) in wires.enumerated() where w.from==n {
            switch w.on {
            case .text where passed:
                fresh.insert(i)
                if helpers[w.to]==nil && !triggered(w.to) && fresh.isSuperset(of:Set(incoming(w.to)).subtracting(once)) {add(w.to)}
            case .passed where passed:add(w.to)
            case .failed where !passed:add(w.to)
            default:break
            }
        }
        // An agent goes on when its last helper has ended, well or badly.
        for (lead,left) in helpers where left.contains(n) {
            helpers[lead]=left.count==1 ? nil:left.subtracting([n])
            if left.count==1 {add(lead);resumed[lead,default:0]+=1}
        }
    }
    /// Takes what may start now. A job waits while it, or one that brings it text, still runs. `spent` has had all its rounds.
    public mutating func ready()->(go:[String],spent:String?) {
        let busy=running,all=wires
        let go=queue.filter{n in !busy.contains(n) && !all.contains{$0.to==n && $0.on == .text && busy.contains($0.from)}}
        queue.removeAll(where:go.contains)
        var taken=[String]()
        for n in go {
            if starts[n,default:0]-resumed[n,default:0]>=rounds {return (taken,n)}
            starts[n,default:0]+=1;running.insert(n);taken.append(n)
            fresh.subtract(incoming(n))
        }
        return (taken,nil)
    }
    public var done:Bool {running.isEmpty && queue.isEmpty}
    /// All that hangs together with this one.
    public static func together(_ n:String,_ wires:[Wire])->Set<String> {
        var found:Set=[n],size=0
        while size != found.count {
            size=found.count
            for w in wires where found.contains(w.from) || found.contains(w.to) {found.insert(w.from);found.insert(w.to)}
        }
        return found
    }
    /// Where a whole graph begins: what nothing leads to. In a pure circle there is no such place.
    public static func first(_ nodes:[String],_ wires:[Wire])->[String] {nodes.filter{n in !wires.contains{$0.to==n}}}
}
/// The S between two sockets. One that leads back to the left bows out, runs below both windows and bows in again.
public struct WireCurve {
    public typealias Point=(x:Double,y:Double)
    public let points:[Point]
    public init(_ a:Point,_ b:Point,below:Double?=nil) {
        func bend(_ p:Point,_ q:Point,_ r:Point,_ s:Point)->[Point] {
            (0...24).map{i in
                let u=Double(i)/24,v=1-u,c=(v*v*v,3*v*v*u,3*v*u*u,u*u*u)
                return (c.0*p.x+c.1*q.x+c.2*r.x+c.3*s.x,c.0*p.y+c.1*q.y+c.2*r.y+c.3*s.y)
            }
        }
        if let y=below,b.x<a.x+30 {
            let r=72.0,m=(a.x+b.x)/2
            points=bend(a,(a.x+r,a.y),(a.x+r,y),(a.x,y))+bend((a.x,y),(m,y),(m,y),(b.x,y)).dropFirst()+bend((b.x,y),(b.x-r,y),(b.x-r,b.y),b).dropFirst()
        } else {
            let d=max(36,min(220,abs(b.x-a.x)*0.5+abs(b.y-a.y)*0.15))
            points=bend(a,(a.x+d,a.y),(b.x-d,b.y),b)
        }
    }
    public func near(_ x:Int,_ y:Int,_ reach:Double=8)->Bool {
        zip(points,points.dropFirst()).contains {p,q in
            let dx=q.x-p.x,dy=q.y-p.y,l=dx*dx+dy*dy
            let t=l==0 ? 0:max(0,min(1,((Double(x)-p.x)*dx+(Double(y)-p.y)*dy)/l))
            return hypot(p.x+t*dx-Double(x),p.y+t*dy-Double(y))<reach
        }
    }
}
