@main struct Test {
    static func main() {
        let two=RateCurve(0,100,previous:0,next:0)
        precondition(two.value(0.25)==15.625 && two.value(0.75)==84.375 && two.segments(500)>1)
        for a in [-500.0,0,1,80,4000] {
            for b in [-4000.0,-100,0,20,500] {
                for end in [0.0,10,100] {
                    let curve=RateCurve(10,end,previous:a,next:b)
                    var last=10.0
                    for i in 1...100 {
                        let y=curve.value(Double(i)/100)
                        precondition(y>=min(10,end) && y<=max(10,end) && (y-last)*(end-10)>=0)
                        last=y
                    }
                    precondition(last==end)
                }
            }
        }
        var graph=Throughput()
        precondition(graph.watch("wlan0")=="watch\t1\twlan0")
        let header=["rates","1","wlan0","live"]
        var rows=[[String]]()
        for i in 0...620 {
            rows.append([String(i*200),"123","321"])
            precondition(graph.receive([header]+rows.suffix(16)))
        }
        precondition(graph.visible.count==76 && graph.visible.last?[0]==123)
        precondition(graph.nearest(-1,width:500)?.time==109000)
        precondition(graph.nearest(251,width:500)?.time==116600)
        precondition(graph.nearest(525,width:500)?.time==124000)
        graph.longRange=true
        precondition(graph.visible.count==601 && graph.visible.first?.time==4000)
        precondition(graph.receive([header,["125000","2","5"]]) && graph.visible.count==1)
        precondition(graph.receive([["rates","1","wlan0","unavailable"]]) && graph.unavailable && graph.visible.isEmpty)
        precondition(graph.watch("")=="leave" && graph.watch("wlan0") != nil)
        precondition(!graph.receive([header,["126000","1","2"]]) && graph.visible.isEmpty)
        precondition(graph.receive([["rates","3","wlan0","live"],["126001","0","0"]]) && graph.visible.last?[1]==0)
        precondition(graph.watch("eth0") != nil && graph.visible.isEmpty)
        print("Throughput curves, windows, coalescing, resets and stale replies passed")
    }
}
