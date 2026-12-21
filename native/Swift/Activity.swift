import PacificNativeKit

private var sample:ActivitySample?
private var list=[ActivitySample.Process]()
private var sortColumn=1,descending=true,paused=false,lastSearch="",selectedPID=0
private var lastRequest = -10.0, active=false, fault=false
private var cpuHistory=[Int](),memoryHistory=[Int]()

func activityTick() {
    let visible=stack.contains("activity") && !paused
    if active != visible {
        active=visible
        second_clock(active || on("clock_seconds") ? 1:0)
        lastRequest = -10
    }
    if visible && frame_time()-lastRequest>=1.9 {
        fault = !sendSetting("activity","sample")
        lastRequest=frame_time()
    }
}
private func updateList() {
    lastSearch=page=="activity" && focusField=="activity" && overlay.isEmpty ? query:""
    list=sample?.list(search:lastSearch,column:sortColumn,descending:descending) ?? []
}
func receiveActivity() {
    guard active else {return}
    guard let next=ActivitySample(readRows("/run/activity/status")) else {fault=true;return}
    sample=next;fault=false
    cpuHistory.append(max(0,next.cpu))
    memoryHistory.append(Int(100*Double(next.used)/Double(next.total)))
    if cpuHistory.count>60 {cpuHistory.removeFirst();memoryHistory.removeFirst()}
    updateList()
}
private func graph(_ box:Box,_ history:[Int],_ color:Int) {
    gpu.rect(box,color,5,0.065)
    for (index,percent) in history.reversed().enumerated() {
        let h=max(1,(box.h-6)*percent/100)
        gpu.rect(Box(box.right-5-index*2,box.bottom-h-3,2,h),color,0,0.85)
    }
}
func activityWindow(_ b:Box) {
    let r=b.child(0,52,b.w,max(0,b.h-116))
    gpu.text("Activity Monitor",b.x+92,b.y+26,15,ink,true)
    smallButton(b.child(b.w-310,13,81,26),paused ? "Resume":"Pause"){
        paused.toggle();activityTick()
    }
    searchBox(b.child(b.w-217,12,202,28),"activity","Search processes")
    gpu.paint(r,colors.pane)
    let columns=["Process Name","% CPU","Memory","Threads","PID","User"]
    let offsets=[16,b.w-446,b.w-359,b.w-248,b.w-163,b.w-92,b.w-9]
    gpu.rect(r.child(0,0,r.w,28),tile)
    for i in columns.indices {
        let head=r.child(offsets[i],0,offsets[i+1]-offsets[i],28)
        if i>0 {gpu.rect(head.child(-8,6,1,16),stroke)}
        gpu.text(columns[i],head.x,head.cy,12,i==sortColumn ? ink:muted,true)
        if i==sortColumn {symbol(descending ? "down":"up",head.right-21,head.cy,11,ink)}
        button(head){
            descending=sortColumn==i ? !descending:[1,2,3].contains(i)
            sortColumn=i;scroll=0;updateList()
        }
    }
    let needle=page=="activity" && focusField=="activity" && overlay.isEmpty ? query:""
    if needle != lastSearch {updateList()}
    let rows=max(0,(r.h-28)/25)
    let limit=max(0,list.count-rows), start=min(scroll,limit)
    if page=="activity" {maxScroll=limit}
    for (index,item) in list.dropFirst(start).prefix(rows).enumerated() {
        let row=r.child(7,28+index*25,r.w-14,25)
        let selected=item.pid==selectedPID
        if selected || index%2==1 {gpu.rect(row,selected ? tint:tile,5,selected ? 1:0.68)}
        let cpu=item.cpu<0 ? "—":"\(item.cpu/10).\(item.cpu%10)"
        let values=[item.name,cpu,ActivitySample.size(item.memory),String(item.threads),String(item.pid),item.owner]
        for i in values.indices {
            let value=gpu.fitted(values[i],offsets[i+1]-offsets[i]-12,13)
            gpu.text(value,r.x+offsets[i],row.cy,13,selected ? 0xffffff:ink)
        }
        button(row){selectedPID=item.pid}
    }
    scrollIndicator(r.child(0,28,r.w,r.h-28),start,limit,inside:true){scroll=$0}
    if list.isEmpty {
        gpu.text(fault ? "Process information unavailable":sample==nil ? "Reading processes…":"No matching processes",r.cx,r.cy,14,muted,center:true)
    }
    gpu.rect(r.child(0,r.h,r.w,1),stroke)
    let cy=b.bottom-32
    let countText=String(list.count)+(sample?.truncated==true ? "+":"")+" processes"
    gpu.text(countText,b.x+17,cy-9,13,ink,true)
    gpu.text(fault ? "Data unavailable":paused ? "Paused":"Read only",b.x+17,cy+10,12,muted)
    if let current=sample {
        let cx=b.x+max(146,b.w/4),mx=b.x+b.w*57/100
        graph(Box(cx,cy-19,126,38),cpuHistory,tint)
        gpu.text("CPU",cx+136,cy-9,12,muted,true)
        gpu.text(current.cpu<0 ? "—":"\(current.cpu)%",cx+136,cy+10,13,ink)
        graph(Box(mx,cy-19,126,38),memoryHistory,dark ? 0x42cc9b:0x138362)
        gpu.text("Memory",mx+136,cy-9,12,muted,true)
        let value=ActivitySample.size(current.used)+(b.w>735 ? " / "+ActivitySample.size(current.total):"")
        gpu.text(value,mx+136,cy+10,13,ink)
    }
}
