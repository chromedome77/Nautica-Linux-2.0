import PacificNativeKit

@main struct ActivityReportTests {
    static func process(_ pid:Int,_ name:String,_ user:String,_ state:String,_ cpu:Double,_ memory:Int)->[String] {
        ["p",String(pid),"70","1","0",name,"-",user,"mine",state,"0","0","0","2",String(cpu),"3725.5",
         "4",String(memory),"9","1","0.5","-1","100","0","0","5","6","7","8","0","0","-1"]
    }
    static func main() {
        let head=[["sample","1000","2.0","1","1","1"],["cpu","10","5","0.5","0.6","0.7","9000","41"],
                  ["mem","8589934592","1048576","4294967296","700","0","0","1500","900","100","0","0","0","0","0","0","0"],
                  ["open","3","private-file"]]
        let items=[process(9,"Editor","guest","S",9,700*1024*1024),process(22,"Editor Helper","guest","R",116.1,2*1024*1024*1024),
                   process(100,"</td><script>bad()</script> & ✨","root","S",0,-1)]
        let sample=ActivitySample(head+items)!
        let html=ActivityReport.html(sample,tab:.disk,captured:"2027-01-01 10:00:00 UTC")
        precondition(html.contains("Partial sample") && html.contains("Bytes Written") && !html.contains("private-file"))
        precondition(html.contains("&lt;script&gt;bad()&lt;/script&gt; &amp; ✨") && !html.contains("<script>bad()"))
        let many=ActivitySample(head+Array(repeating:items[0],count:4096))!
        let large=ActivityReport.html(many,tab:.cpu,captured:"test")
        precondition(large.utf8.count>NativeVolume.limit && large.split(separator:"\n").filter{$0.hasPrefix("<tr>")}.count==4096)
        print(html)
    }
}
