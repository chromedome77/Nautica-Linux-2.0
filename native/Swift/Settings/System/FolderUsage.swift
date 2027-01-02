import PacificNativeKit

let folderUsage=FolderUsage()

final class FolderUsage {
    private struct Folder {
        var name:String,bytes:Int,children=[Int]()
    }
    private var folders=[Folder(name:"",bytes:0)]
    private var trail=[(id:Int,expanded:Bool,offset:Int)]()
    private var expanded=false,busy=false,partial=false
    private var notice=""
    private var current:Int {trail.last?.id ?? 0}
    private var children:[Int] {folders[current].children}
    private var visible:Int {expanded ? children.count:min(5,children.count)}
    var inside:Bool {!trail.isEmpty}
    var height:Int {68+visible*36+(inside ? 32:0)}

    func back() {
        guard let previous=trail.popLast() else {return}
        expanded=previous.expanded;scroll=previous.offset;leaveControls();dirty()
    }
    func resetPath() {trail=[];expanded=false}
    private func request() {
        guard sendRecord("usage",busy ? "cancel":"scan") else {
            notice="Folder scan unavailable. Try again.";busy=false;return
        }
        busy=true;notice="Measuring folders…"
        if !systemBusy {requestSystem()}
    }
    func receive() {
        let rows=readRows("/run/usage/status")
        busy=false
        guard let header=rows.first else {notice="Couldn’t read folder sizes.";return}
        switch header.first {
        case "progress" where header.count==2:
            busy=true;notice="Scanning…  \(header[1]) folders checked"
        case "cancelled":notice="Scan cancelled."
        case "timeout":notice="Scan timed out. Try again."
        case "done" where header.count==3:
            var result=[Folder(name:"",bytes:0)]
            for row in rows.dropFirst() {
                guard row.count==3,let parent=Int(row[0]),result.indices.contains(parent),
                      let bytes=Int(row[1]),bytes>=0 else {notice="Incomplete scan. Try again.";return}
                result[parent].children.append(result.count)
                result.append(Folder(name:row[2],bytes:bytes))
            }
            resetPath();folders=result;partial=header[1]=="1"
            notice=children.isEmpty ? "No folders found.":""
        default:notice="Couldn’t measure folders. Try again."
        }
    }
    func draw(_ area:Box) {
        let b=area.offset(0,110)
        let scope=windowScope("settings")
        if inside {
            smallButton(b.child(0,2,67,25),"Back",id:ControlID(scope,"usage.back")){self.back()}
            let path=trail.map{folders[$0.id].name}.joined(separator:"/")
            gpu.text(gpu.fittedMiddle(path,b.w-175,13,face:.semibold,tail:16),b.x+78,b.y+14,13,ink,face:.semibold)
            trailing(capacity(folders[current].bytes),b.right-5,b.y+14,90)
        }
        let top=b.offset(0,inside ? 32:0)
        gpu.text("Largest Folders",top.x+4,top.y+15,14,ink,face:.semibold)
        let action=busy ? "Cancel":children.isEmpty ? "Scan Folders":"Scan Again"
        if !inside {
            smallButton(top.child(top.w-108,2,108,25),action,primary:!busy && !bootBusy,id:ControlID(scope,"usage.scan")){self.request()}
        }
        if children.count>5 {
            let x=top.w-(inside ? 100:216)
            smallButton(top.child(x,2,100,25),expanded ? "Show Less":"Show All",id:ControlID(scope,"usage.more")){
                self.expanded.toggle()
            }
        }
        let list=SettingsGroup(top,visible,pitch:36,offset:36)
        list.draw()
        let peak=max(1,children.first.map{folders[$0].bytes} ?? 1)
        for (i,id) in children.prefix(visible).enumerated() {
            let r=list.row(i)
            if r.bottom<gpu.clip.y || r.y>gpu.clip.bottom {continue}
            let folder=folders[id]
            if !busy && !folder.children.isEmpty {
                if windowTool(r,"usage.\(id)",folder.name,pressable:true,{
                    self.trail.append((id,self.expanded,scroll));self.expanded=false;scroll=0;leaveControls()
                }) {gpu.rect(r.inset(2),ink,7,0.05)}
                symbol("forward",r.right-16,r.cy,14)
            }
            gpu.icon("tag-folder-Blue",r.x+21,r.cy,22)
            let width=r.w>=395 ? r.w/4:0
            gpu.text(gpu.fittedMiddle(folder.name,r.w-165-width,13,tail:8),r.x+39,r.cy,13,ink)
            if width>0 {
                var bar=r.child(r.w-118-width,15,width,6)
                gpu.rect(bar,ink,3,0.09)
                bar.w=Int((Double(width)*Double(folder.bytes)/Double(peak)).rounded(.up))
                if bar.w>0 {gpu.rect(bar,tint,min(3,bar.w/2))}
            }
            trailing(capacity(folder.bytes),r.right-32,r.cy,86,13,ink)
        }
        let caption:String
        if !notice.isEmpty {caption=notice}
        else if inside {
            let rest=children.reduce(folders[current].bytes){max(0,$0-folders[$1].bytes)}
            caption="Files and smaller folders · "+capacity(rest)
        } else {caption=partial ? "Some folders were unreadable. Sizes may be lower.":"Home and system folders on this volume"}
        let text=partial && notice.isEmpty ? "Partial scan · "+caption:caption
        gpu.text(gpu.fitted(text,b.w-10,12),b.x+5,list.box.bottom+15,12,muted)
    }
}
