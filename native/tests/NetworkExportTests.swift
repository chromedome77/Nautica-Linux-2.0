@main struct Test {
    static func main(){
        let a=LiveConnections.Socket(["flow","Browser","18","TCP","51000","192.0.2.2","443","23.5","5000","750"])!
        let b=LiveConnections.Socket(["flow","Mail","9","UDP","50010","2001:db8::1","53","","25","20"])!
        let report=NetworkExport(events:nil,sockets:[a,b],stamp:"12:15:03")
        let sockets=report.html("Friday · 12:15")
        precondition(sockets.contains("<td>5000<td>750") && !sockets.contains("<td>25<td>20"))
        let events:[NetworkStream.Event]=[.init(stamp:"12:15:04",kind:.closed,title:"Browser",detail:"",socket:a),
             .init(stamp:"12:15:03",kind:.traffic,title:"Browser",detail:"",socket:a),
             .init(stamp:"12:15:02",kind:.open,title:"Mail",detail:"",socket:b),
             .init(stamp:"12:15:01",kind:.status,title:"Offline & local",detail:"</td><script>alert(1)</script>")]
        let report2=NetworkExport(events:events,sockets:[],stamp:"")
        let html=report2.html("Friday · 12:15")
        precondition(html.contains("&amp; local") && html.contains("&lt;script&gt;") && !html.contains("<script>alert"))
        precondition(html.split(separator:"<td>5000<td>750").count==2)
        precondition(report.text.contains("[2001:db8::1]:53") && report2.text.contains("Closed"))
        print(html)
    }
}
