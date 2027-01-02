// Monotonic milliseconds. A reply repeats a short tail so coalesced frames don't lose samples.
struct Throughput {
    struct Sample {
        let time:Int,down:Int,up:Int
        subscript(_ series:Int)->Int {series==0 ? down:up}
    }
    private(set) var samples=[Sample]()
    private(set) var device="",generation=0,unavailable=false
    var longRange=false
    var visible:ArraySlice<Sample> {
        let cutoff=(samples.last?.time ?? 0)-(longRange ? 120000:15000)
        return samples.drop(while:{$0.time<cutoff})
    }
    func nearest(_ x:Int,width:Int)->Sample? {
        let rates=visible
        guard width>0,let first=rates.first,let last=rates.last else {return nil}
        let at=first.time+Int(Double(last.time-first.time)*Double(min(width,max(0,x)))/Double(width))
        return rates.min{abs($0.time-at)<abs($1.time-at)}
    }
    mutating func watch(_ name:String)->String? {
        guard device != name else {return nil}
        device=name
        generation+=1
        reset()
        return name.isEmpty ? "leave":"watch\t\(generation)\t\(name)"
    }
    mutating func reset(failed:Bool=false) {
        samples.removeAll(keepingCapacity:true)
        unavailable=failed
    }
    mutating func receive(_ rows:[[String]])->Bool {
        guard !device.isEmpty,let header=rows.first,header.count==4,header[0]=="rates",
            header[1]==String(generation),header[2]==device else {return false}
        guard header[3]=="live" else {reset(failed:header[3]=="unavailable");return true}
        // With no overlap the worker restarted its baseline or the whole tail was missed.
        if let last=samples.last,rows.count>1,let first=rows[1].first,let begin=Int(first),begin>last.time {reset()}
        unavailable=false
        for row in rows.dropFirst() {
            guard row.count==3,let time=Int(row[0]),time>=0,
                let down=Int(row[1]),down>=0,let up=Int(row[2]),up>=0 else {continue}
            if let last=samples.last,time<=last.time {continue}
            samples.append(Sample(time:time,down:down,up:up))
        }
        let cutoff=(samples.last?.time ?? 0)-120000
        while let first=samples.first,first.time<cutoff {samples.removeFirst()}
        return true
    }
}

// Cubic Hermite with a common tangent on both sides of each sample. Flat at
// reversals and limited to twice the smaller absolute slope so each interval is monotone.
struct RateCurve {
    let left:Double,right:Double,start:Double,end:Double
    init(_ a:Double,_ b:Double,previous:Double,next:Double) {
        func tangent(_ x:Double,_ y:Double)->Double {x*y>0 ? 2*x*y/(x+y):0}
        left=a;right=b
        start=tangent(previous,b-a)
        end=tangent(b-a,next)
    }
    // Linear interpolation error is bounded by max |y″| / (8 n²).
    func segments(_ width:Double)->Int {
        let d=3*(right-left)-start-end
        let bend=max(abs(d-start),abs(d-end))
        return max(1,Int(min(width/1.5,bend.squareRoot()).rounded(.up)))
    }
    func value(_ t:Double)->Double {
        let u=1-t
        return left+(right-left)*t*t*(1+2*u)+t*u*(start*u-end*t)
    }
}
