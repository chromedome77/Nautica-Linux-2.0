import PacificNativeKit

let statsTitle="Menu Bar Stats",statsWidth=222
private typealias Format=ActivityFormat

func toggleMenuStats() {prefs["bar.stats"]=on("bar.stats") ? "0":"1"}
func statsRow(_ row:Box) {
    let icon=Box(row.x+13,row.cy-11,22,22)
    gpu.rect(icon,0x078b83,5);symbol("pax-chart",icon.cx,icon.cy,18,0xffffff)
    option(row.child(30,0,row.w-30,row.h),statsTitle,on("bar.stats"),toggleMenuStats)
    button(icon,toggleMenuStats)
}

private func rate(_ bytes:Double)->String {
    if bytes<1000 {return Format.count(bytes)+" B/s"}
    return Format.data(bytes)+"/s"
}

func statsBar(_ b:Box) {
    button(b){popup("menuStats",b.cx)}
    if overlay=="menuStats" {gpu.rect(b,barInk,6,0.13)}
    guard b.w==statsWidth,let now=recentActivity.last else {statusIcon(statsTitle,b,barInk);return}
    let flow=now.network
    for (i,v) in [flow.bytesOutRate,flow.bytesInRate].enumerated() {
        let text=(i==0 ? "↑ ":"↓ ")+(now.interval>0 ? rate(v):"…")
        gpu.text(gpu.fitted(text,80,10,face:.medium),b.x+5,b.y+9+i*12,10,barInk,face:.medium)
    }
    func meter(_ x:Int,_ label:String,_ value:Double?,_ history:[Double]) {
        gpu.text(label,x+16,b.cy-6,9,barInk,center:true,face:.semibold)
        gpu.text(value.map{Format.percent($0,0)} ?? "…",x+16,b.cy+6,11,barInk,center:true,face:.semibold)
        for i in 0..<5 {
            let r=Box(x+36+i*5,b.cy-9,4,18)
            gpu.rect(r,barInk,1,0.22)
            let j=history.count-5+i
            if j>=0 {
                let h=max(2,min(18,Int((history[j]*0.18).rounded())))
                gpu.rect(Box(r.x,r.bottom-h,r.w,h),barInk,1)
            }
        }
    }
    let samples=recentActivity.suffix(5)
    meter(b.x+86,"MEM",100*now.memory[2]/now.memory[0],samples.map{100*$0.memory[2]/$0.memory[0]})
    meter(b.x+153,"CPU",now.interval>0 ? 100-now.idle:nil,samples.filter{$0.interval>0}.map{100-$0.idle})
}

func menuStats() {
    guard on("bar.stats") else {overlay="";return}
    let samples=recentActivity,now=samples.last
    let devices=connectedAccessories
    let w=306,compact=height<550
    let base=(compact ? 315:371)+(powerLevel==nil ? 0:23)
    let capacity=max(1,min(6,(height-base-46)/23))
    let count=max(1,min(capacity,devices.count)),h=base+23*count
    let b=Box(max(7,min(menuX-w/2,width-w-7)),36,w,h)
    sheet(b,13);button(b){}
    let left=b.x+15,right=b.right-15
    var y=b.y
    func text(_ value:String,_ cy:Int,_ size:Int,_ color:Int) {
        gpu.text(value,right-gpu.measure(value,size),cy,size,color)
    }
    func section(_ icon:String,_ title:String,_ detail:String) {
        if y>b.y {gpu.rect(Box(left,y,right-left,1),ink,0,0.12)}
        symbol(icon,left+8,y+17,17,ink)
        gpu.text(title,left+23,y+17,13,ink,face:.semibold)
        text(detail,y+17,12,muted)
        y+=32
    }
    func line(_ label:String,_ value:String) {
        gpu.text(label,left,y+10,12,muted)
        text(value,y+10,12,ink);y+=20
    }
    func graph(_ values:[Double],_ color:Int) {
        if compact {return}
        let step=(right-left)/32
        let box=Box(right-step*32,y+3,step*32,19)
        gpu.rect(box,ink,4,0.045)
        for (i,v) in values.suffix(32).reversed().enumerated() {
            let h=max(2,min(19,Int((v*0.19).rounded())))
            gpu.rect(Box(box.right-(i+1)*step,box.bottom-h,step-1,h),color,1)
        }
        y+=28
    }
    let busy=now.flatMap{$0.interval>0 ? Format.percent(100-$0.idle,0):nil}
    section("pax-chart","CPU",busy ?? (now==nil ? "Waiting for data…":"Measuring…"))
    let heat=now.flatMap{$0.heat>0 ? "  ·  "+Format.count($0.heat)+"°C":nil} ?? ""
    line("User / System",now.flatMap{$0.interval>0 ? Format.percent($0.user,1)+"  /  "+Format.percent($0.system,1)+heat:nil} ?? "—")
    graph(samples.filter{$0.interval>0}.map{100-$0.idle},0x3989f8)
    y+=6
    section("pax-memory","Memory",now.map{Format.memory($0.memory[2])+" of "+Format.memory($0.memory[0])} ?? "")
    for (label,i) in [("App Memory",6),("Wired",7),("Compressed",8)] {
        line(label,now.map{Format.memory($0.memory[i])} ?? "—")
    }
    graph(samples.map{100*$0.memory[2]/$0.memory[0]},0x0cab94)
    y+=6
    section("pax-globe","Network","Rate  /  Total")
    func traffic(_ bytes:Double,_ total:Double)->String {
        ((now?.interval ?? 0)>0 ? rate(bytes):"—")+"  /  "+Format.data(total)
    }
    line("Upload",now.map{traffic($0.network.bytesOutRate,$0.network.bytesOut)} ?? "—")
    line("Download",now.map{traffic($0.network.bytesInRate,$0.network.bytesIn)} ?? "—")
    y+=6
    section("bolt","Batteries",devices.count>count ? "Showing \(count) of \(devices.count)":bluetoothSummary)
    func battery(_ icon:String,_ name:String,_ level:Int?,charging:Bool=false) {
        symbol(icon,left+8,y+11,16,muted)
        gpu.text(gpu.fitted(name,w-146,12),left+23,y+11,12,ink)
        if let level {
            batteryLabel(Box(right-68,y,70,22),level,false,charging,ink)
        } else {text("Not reported",y+11,12,muted)}
        y+=23
    }
    if let level=powerLevel {battery("screen",powerStatus,level,charging:powerStatus=="Charging")}
    for d in devices.prefix(count) {battery(d.icon,d.name,(0...100).contains(d.level) ? d.level:nil)}
    if devices.isEmpty {
        gpu.text("No connected Bluetooth accessories",left,y+11,12,muted)
        y+=23
    }
    let foot=b.child(6,h-37,w-12,31)
    gpu.rect(Box(left,foot.y-4,right-left,1),ink,0,0.12)
    if button(foot,{openPage("activity")}) {gpu.rect(foot,ink,7,0.07)}
    gpu.text("Open Activity Monitor",left,foot.cy,13,ink,face:.medium)
    gpu.text("›",right-9,foot.cy,18,muted)
}
