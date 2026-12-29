import PacificNativeKit
import FoundationEssentials

private let mib=1048576
private struct Region {
    let name:String,number:Int,title:String,size:Int,start:Int,format:String,state:String,action:String
    var free:Bool {name.isEmpty}
    var summary:String {
        if free {return "Outside existing volumes"}
        return [name,format.isEmpty ? "No filesystem":format,state].filter{!$0.isEmpty}.joined(separator:"   ·   ")
    }
    func color(_ i:Int)->Int {
        if free {return dark ? 0x62666d:0xb6bbc3}
        if title=="EFI System" {return 0xe49b31}
        if title.contains("recovery") {return 0xae70cd}
        return [0x307bd5,0x259b95,0x6870c8,0xba6986][i%4]
    }
}
private struct Drive {
    let name:String,model:String,size:Int,bus:String,table:String,warning:String,health:String,eject:Bool
    var regions=[Region]()
    var locked:Bool {!warning.isEmpty}
    var reason:String {String(warning.split(separator:" • ").first ?? "")}
    var summary:String {"\(bus)   ·   \(table)   ·   /dev/\(name)"}
}

private var drives=[Drive](),selectedDrive="",selectedRegion=0
private var diskToken="",diskNotice="",diskBusy=false,atStorage=false
private var operation="",amount=0
private var danger:Int {dark ? 0xff8177:0xb6291e}
var viewingDisk:Bool {pane=="storage" && (!selectedDrive.isEmpty || bootOpen || folderUsage.inside)}
private var showPartitions:Bool {!on(SettingsModule.partitions.hideKey)}
private var showUSB:Bool {!on(SettingsModule.bootUSB.hideKey)}
private var customizing=false
private let modules=SettingsModule.all.filter{$0.pane=="storage"}
private var moduleHeight:Int {44+(customizing ? modules.count*39+12:0)}
func leaveDisk() {
    if selectedDrive.isEmpty && !bootOpen {folderUsage.back();return}
    closeBootUSB();selectedDrive="";selectedRegion=0;operation="";scroll=0;leaveControls()
}
func storageNavigation() {
    let visible=shownStack.contains("settings") && pane=="storage"
    if visible != atStorage {
        atStorage=visible
        if visible {if showPartitions {requestStorage()}}
        else {closeBootUSB();selectedDrive="";operation="";customizing=false;folderUsage.resetPath()}
    }
}
private func requestStorage(_ packet:String="scan") {
    guard !diskBusy else {return}
    operation=""
    diskBusy=sendSetting("storage",packet)
    diskNotice=diskBusy ? (packet=="scan" ? "Checking drives…":"Waiting for disk operation. Keep the drive connected."):"Disk service unavailable."
    if !diskBusy {drives=[];selectedDrive=""}
}
func receiveStorage() {
    let rows=readRows("/run/storage/status")
    diskBusy=false;drives=[];diskToken="";operation=""
    diskNotice="Unable to read drives. Refresh to try again."
    guard let header=rows.first,header.count==3,header[0]=="status" else {selectedDrive="";return}
    diskToken=header[1];diskNotice=header[2]
    for r in rows.dropFirst() where r.count==9 {
        if r[0]=="disk",let bytes=Int(r[3]),bytes>0 {
            drives.append(Drive(name:r[1],model:r[2],size:bytes,bus:r[4],table:r[5],warning:r[6],health:r[7],eject:r[8]=="eject"))
        } else if ["part","free"].contains(r[0]),!drives.isEmpty,let n=Int(r[2]),let size=Int(r[4]),let start=Int(r[5]),size>0,start>=0 {
            drives[drives.count-1].regions.append(Region(name:r[1],number:n,title:r[3],size:size,start:start,format:r[6],state:r[7],action:r[8]))
        }
    }
    for i in drives.indices {drives[i].regions.sort{$0.start<$1.start}}
    if !drives.contains(where:{$0.name==selectedDrive}) {selectedDrive=""}
    selectedRegion=0
}
private func diskButton(_ b:Box,_ title:String,_ primary:Bool=false,enabled:Bool=true,_ run:@escaping ()->Void) {
    smallButton(b,title,enabled:enabled && !diskBusy,primary:primary,id:ControlID(windowScope("settings"),"storage."+title),run)
}
private func selectDrive(_ name:String) {
    selectedDrive=name;selectedRegion=0;operation="";scroll=0;leaveControls()
}
var driveListHeight:Int {moduleHeight+(showPartitions ? 58+max(1,drives.count)*51+(diskNotice.isEmpty ? 0:26):0)}
func driveList(_ area:Box) {
    let top=area.offset(0,109)
    gpu.text("Storage Tools",top.x+4,top.y+16,14,ink,face:.semibold)
    diskButton(top.child(top.w-108,3,106,26),customizing ? "Done":"Customize…"){customizing.toggle()}
    if showUSB {
        diskButton(top.child(top.w-262,3,145,26),bootBusy ? "USB Progress…":"Create Boot USB…",bootBusy){openBootUSB()}
    }
    if customizing {
        let rows=SettingsGroup(top,modules.count,pitch:39,offset:41)
        rows.draw()
        for (i,module) in modules.enumerated() {
            option(rows.row(i),module.title,!on(module.hideKey),control:(ControlID(windowScope("settings"),module.hideKey),module.title)){
                guard !diskBusy,!bootBusy else {return}
                toggle(module.hideKey);refreshModuleSearch()
                if module.hideKey==SettingsModule.partitions.hideKey && showPartitions {requestStorage()}
            }
        }
    }
    guard showPartitions else {return}
    let b=top.offset(0,moduleHeight)
    gpu.text("Disks & Partitions",b.x+4,b.y+16,14,ink,face:.semibold)
    diskButton(b.child(b.w-186,3,82,26),"Rescan"){requestStorage()}
    diskButton(b.child(b.w-96,3,94,26),"Manage…",enabled:!bootBusy && !drives.isEmpty){
        if let first=drives.first {selectDrive(first.name)}
    }
    let list=SettingsGroup(b,max(1,drives.count),pitch:51,offset:39);list.draw()
    if drives.isEmpty {gpu.text(diskBusy ? "Checking drives…":"No drives available",b.x+14,list.row(0).cy,13,muted)}
    for (i,d) in drives.enumerated() {
        let r=list.row(i)
        if windowTool(r,"drive."+d.name,"Manage "+d.model,enabled:!bootBusy && !diskBusy,{selectDrive(d.name)}) {gpu.rect(r.inset(2),ink,7,0.045)}
        gpu.icon("hybrid-disks",r.x+28,r.cy,32)
        gpu.text(gpu.fitted(d.model,r.w-182,13),r.x+53,r.cy-9,13,ink,face:.medium)
        gpu.text(gpu.fitted(d.summary,r.w-245,11),r.x+53,r.cy+10,11,muted)
        trailing(capacity(d.size),r.right-35,r.cy-9,112)
        if d.locked {
            let text=d.reason=="Possible operating system" ? "Possible OS" : d.reason
            let lock=gpu.fitted(text+" locked",142,11)
            symbol("lock-solid",r.right-44-gpu.measure(lock,11),r.cy+10,12,danger)
            trailing(lock,r.right-35,r.cy+10,142,11,danger)
        } else {trailing("Data disk",r.right-35,r.cy+10,112,11,muted)}
        symbol("forward",r.right-16,r.cy,14)
    }
    if !diskNotice.isEmpty {gpu.text(gpu.fitted(diskNotice,b.w-10,12),b.x+4,list.box.bottom+17,12,muted)}
}

private func diskMap(_ b:Box,_ d:Drive) {
    if ["resize","move","create"].contains(operation),d.regions.indices.contains(selectedRegion) {
        let r=d.regions[selectedRegion]
        gpu.rect(b,colors.track.rgb,5)
        for (i,region) in d.regions.enumerated() where !region.free || i==selectedRegion {
            let start=i==selectedRegion && operation=="move" ? amount*mib:region.start
            let size=i==selectedRegion && operation != "move" ? amount*mib:region.size
            let x=Int(Double(start)/Double(d.size)*Double(b.w))
            let w=max(2,Int(Double(size)/Double(d.size)*Double(b.w)))
            gpu.rect(b.child(x,0,w-1,b.h),i==selectedRegion ? tint:region.color(i),4)
        }
        let caption="Preview   ·   "+(operation=="create" ? "New partition":r.name)
        let badge=Box(b.cx-91,b.cy-11,182,22)
        gpu.rect(badge,0x131923,6,0.84);gpu.text(caption,b.cx,b.cy,12,0xffffff,center:true)
        return
    }
    let floorWidth=min(10,b.w/max(1,d.regions.count*2))
    let room=b.w-floorWidth*d.regions.count
    var x=b.x
    gpu.rect(b,colors.track.rgb,5)
    for (i,r) in d.regions.enumerated() {
        let w=min(b.right-x,floorWidth+Int(Double(r.size)/Double(d.size)*Double(room)))
        guard w>1 else {continue}
        let bar=Box(x,b.y,w-1,b.h)
        gpu.rect(bar,r.color(i),4,i==selectedRegion ? 1:0.78)
        if i==selectedRegion {gpu.outline(bar,4,ink,0.8)}
        let label=r.title+"   "+capacity(r.size)
        if gpu.measure(label,12)+12<bar.w {gpu.text(label,bar.cx,bar.cy,12,r.free && !dark ? 0x252830:0xffffff,center:true,face:.medium)}
        if !diskBusy {button(bar){selectedRegion=i;operation=""}}
        x+=w
    }
}

func diskDetail(_ b:Box)->Bool {
    if bootOpen && showUSB {bootUSBPane(b);return true}
    guard showPartitions,let d=drives.first(where:{$0.name==selectedDrive}) else {return false}
    let editing = !operation.isEmpty
    let header=235+(diskNotice.isEmpty ? 0:29)
    let controls=editing ? 124:57
    settingsScroll(b,header+controls+46*d.regions.count+22){p in
        diskButton(p.child(0,1,102,26),"All Drives",false,enabled:true){leaveDisk()}
        gpu.text("Disk Utility",p.x+118,p.y+14,15,ink,face:.semibold)
        diskButton(p.child(p.w-82,1,82,26),"Rescan"){requestStorage()}
        let drive=p.child(0,39,p.w,107)
        card(drive,10,tile,colors.s_line.rgb)
        gpu.icon("hybrid-disks",p.x+31,drive.y+31,38)
        gpu.text(gpu.fitted(d.model,p.w-184,14),p.x+60,drive.y+21,14,ink,face:.semibold)
        trailing(capacity(d.size),p.right-14,drive.y+21,110,14)
        gpu.text(gpu.fitted(d.summary,p.w/2-20,11),p.x+60,drive.y+42,11,muted)
        trailing("SMART   "+d.health,p.right-14,drive.y+42,p.w/2-55,11,d.health=="Failure predicted" || d.health=="Critical warning" ? danger:muted)
        diskMap(drive.child(13,62,p.w-26,31),d)
        let warning=p.child(0,156,p.w,62)
        let color=d.locked ? danger:(dark ? 0xffc164:0x8b4c00)
        gpu.rect(warning,color,9,0.10)
        gpu.outline(warning,9,color,0.28)
        if d.locked {symbol("lock-solid",p.x+21,warning.y+19,16,color)}
        else {symbol("ring-info",p.x+21,warning.y+19,16,color)}
        let title=d.locked ? d.reason+"  ·  Partition editing locked":"Data disk  ·  Back up before editing"
        let reason=d.locked ? String(d.warning.split(separator:"•").last ?? ""):" Changes may erase files or stop another system from starting."
        gpu.text(gpu.fitted(title,p.w-143,13),p.x+37,warning.y+19,13,color,face:.semibold)
        gpu.text(gpu.fitted(reason,p.w-49,12),p.x+34,warning.y+41,12,ink)
        if d.locked {
            diskButton(warning.child(p.w-90,8,78,23),"Why?"){
                ask("Disk protected",d.warning+" All partitions on /dev/"+d.name+" share one partition table. For system changes, verify a backup and use separate recovery media. This editor cannot override protection.",["OK"]){_,_ in}
            }
        } else if d.eject {
            diskButton(warning.child(p.w-90,8,78,23),"Eject"){volumeAction(d,nil,"eject")}
        }
        if !diskNotice.isEmpty {gpu.text(gpu.fitted(diskNotice,p.w-7,12),p.x+4,p.y+237,12,muted)}
        if d.regions.indices.contains(selectedRegion) {
            let part=d.regions[selectedRegion]
            if !d.locked || !part.action.isEmpty {
                editControls(p.child(0,header,p.w,controls-9),d,part)
            } else {
                gpu.text("Partitions",p.x+4,p.y+header+14,14,ink,face:.semibold)
                trailing("Read only",p.right-5,p.y+header+14,115,12)
            }
        }
        let list=SettingsGroup(p,d.regions.count,pitch:46,offset:header+(d.locked && d.regions.allSatisfy{$0.action.isEmpty} ? 31:controls))
        list.draw()
        if d.regions.isEmpty {gpu.text("No readable partitions",p.x+5,p.y+header+18,13,muted)}
        for (i,r) in d.regions.enumerated() {
            let row=list.row(i)
            let over=windowTool(row,"region.\(i)",r.title+" "+r.summary,enabled:!diskBusy,checked:i==selectedRegion){selectedRegion=i;operation=""}
            if i==selectedRegion || over {gpu.rect(row.inset(2),i==selectedRegion ? tint:ink,7,i==selectedRegion ? 0.11:0.04)}
            gpu.rect(Box(row.x+15,row.cy-6,12,12),r.color(i),4)
            gpu.text(gpu.fitted(r.title,row.w-170,13),row.x+39,row.cy-8,13,ink,face:.medium)
            gpu.text(gpu.fitted(r.summary,row.w-170,11),row.x+39,row.cy+10,11,muted)
            trailing(capacity(r.size),row.right-16,row.cy,118)
        }
    }
    return true
}

private func volumeAction(_ disk:Drive,_ part:Region?,_ action:String) {
    guard !diskBusy,!bootBusy else {return}
    requestStorage([diskToken,disk.name,action,String(part?.number ?? 0),"-","-"].joined(separator:"\t"))
}

private func review(_ disk:Drive,_ part:Region,_ action:String,_ value:String) {
    guard !diskBusy,!bootBusy,!disk.locked,!diskToken.isEmpty else {return}
    let token=diskToken,target=part.free ? disk.name:part.name
    let summary:String
    switch action {
    case "create":summary="Create \(value) MiB at \(part.number) MiB"
    case "resize":summary="Resize from \(part.size/mib) to \(value) MiB"
    case "move":summary="Move start from \(part.start/mib) to \(value) MiB"
    case "format":summary="Erase all files and format as "+value
    case "delete":summary="Delete partition and lose access to all its files"
    case "rename":summary="Rename GPT partition to “"+value+"”"
    default:return
    }
    let phrase=action.uppercased()+" "+target
    let detail=summary+" on /dev/"+target+" ("+capacity(part.size)+")."
    showPrompt("Review disk change",detail+" Type "+phrase+" to continue.","Review","",label:"Confirm"){typed in
        guard typed==phrase else {return "Type "+phrase+" exactly."}
        guard diskToken==token,!diskBusy else {return "Disk information changed. Cancel and rescan."}
        ask("Risk of permanent data loss",detail+" Drive /dev/"+disk.name+" • "+capacity(disk.size)+". This can prevent another system from starting. There is no undo. Keep power connected.",
            ["Request Approval","Cancel"],destroys:true,tick:"I verified the drive and my backup"){choice,backedUp in
            guard choice==0 else {return}
            guard backedUp,diskToken==token,!diskBusy else {
                ask("No changes requested",backedUp ? "Rescan and review the disk again.":"Verify your backup and check the box before continuing.",["OK"]){_,_ in}
                return
            }
            requestStorage([token,disk.name,action,String(part.number),value,phrase].joined(separator:"\t"))
        }
        return nil
    }
}

private func editControls(_ b:Box,_ d:Drive,_ r:Region) {
    let i=selectedRegion,regions=d.regions
    let before=i>0 && regions[i-1].free ? regions[i-1].size/mib:0
    let after=i+1<regions.count && regions[i+1].free ? regions[i+1].size/mib:0
    let size=r.size/mib,start=r.start/mib
    if operation.isEmpty {
        if d.locked || r.free {
            let canCreate=r.free && size>=64
            let title=r.free ? (canCreate ? "Create in unallocated space":"At least 64 MiB is required."):"/dev/"+r.name
            gpu.text(title,b.x+4,b.cy,13,ink,face:.medium)
            if canCreate {
                diskButton(b.child(b.w-110,10,110,27),"Create…",true){operation="create";amount=size}
            } else if !r.action.isEmpty {
                diskButton(b.child(b.w-110,10,110,27),r.action=="mount" ? "Mount":"Unmount"){volumeAction(d,r,r.action)}
            }
            return
        }
        let titles=["Resize…","Move…","Rename…","Format…","Delete…"]+(r.action.isEmpty ? []:["Mount"])
        let step=b.w/titles.count
        for (j,title) in titles.enumerated() {
            let cell=b.child(j*step+2,10,step-4,27)
            let enabled=j==0 ? (r.format.isEmpty || r.format=="ext4") && size+after>64:j==1 ? before+after>0:true
            if j==4 {
                let over=windowTool(cell,"deletePartition",title,enabled:!diskBusy){review(d,r,"delete","erase")}
                gpu.rect(cell,danger,6,over ? 0.18:0.09)
                gpu.text(title,cell.cx,cell.cy,13,danger,center:true,face:.medium)
            } else {
                diskButton(cell,title,enabled:enabled){
                    switch j {
                    case 0:operation="resize";amount=size
                    case 1:operation="move";amount=start
                    case 2:
                        showPrompt("Rename partition","Changes the GPT name only. Use 1–35 letters, digits, spaces, dots, dashes or underscores.","Review",""){name in
                            guard (1...35).contains(name.count),name.first?.isASCII==true,name.first?.isLetter==true || name.first?.isNumber==true,
                                  name.allSatisfy({$0.isASCII && ($0.isLetter || $0.isNumber || " _.-".contains($0))}) else {return "Start with a letter or digit and check the name."}
                            review(d,r,"rename",name)
                            return nil
                        }
                    case 3:operation="format";amount=0
                    default:volumeAction(d,r,r.action)
                    }
                }
            }
        }
        return
    }
    card(b,9,tile,colors.s_line.rgb)
    let op=operation,moving=op=="move"
    let title=op=="format" ? "Erase /dev/"+r.name:op=="create" ? "New partition":moving ? "Move /dev/"+r.name:"Resize /dev/"+r.name
    gpu.text(title,b.x+13,b.y+19,13,op=="format" ? danger:ink,face:.semibold)
    diskButton(b.child(b.w-201,7,82,25),"Cancel"){operation=""}
    let changed=op=="create" || op=="format" || amount != (moving ? start:size)
    diskButton(b.child(b.w-108,7,95,25),"Review…",true,enabled:changed){
        review(d,r,op,op=="format" ? (amount==0 ? "ext4":"exfat"):String(amount))
    }
    if op=="format" {
        gpu.text("Formatting permanently erases every file on this partition.",b.x+13,b.y+52,12,danger)
        segmented("Filesystem",["ext4","exFAT"],amount){amount=$0}(b.child(0,68,b.w,40))
        return
    }
    let low=moving ? start-before:64,high=moving ? start+after:op=="create" ? size:size+after
    let label=moving ? "Start":"Size"
    gpu.text("\(label)   \(amount) MiB   ·   \(capacity(amount*mib))",b.x+13,b.y+52,12,ink)
    diskButton(b.child(b.w-108,39,95,24),"Exact…"){
        showPrompt(label+" in MiB","Enter a whole number from \(low) to \(high).","Set",String(amount)){text in
            guard let value=Int(text),(low...high).contains(value) else {return "Outside the available space."}
            amount=value;return nil
        }
    }
    let track=b.child(21,66,b.w-42,26)
    let pos=Int(Double(amount-low)/Double(max(1,high-low))*Double(track.w))
    gpu.rect(track.child(0,9,track.w,8),colors.track.rgb,4)
    gpu.rect(track.child(0,9,pos,8),tint,4)
    card(track.child(pos-9,3,18,20),9,0xffffff,colors.keyline.rgb)
    slider(track){x in amount=low+Int((Double(x)/Double(track.w)*Double(high-low)).rounded())}
    gpu.text("\(low) MiB",b.x+14,b.bottom-13,11,muted)
    trailing("\(high) MiB",b.right-14,b.bottom-13,b.w/2,11)
}
