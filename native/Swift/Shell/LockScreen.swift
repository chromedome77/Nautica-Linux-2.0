import PacificNativeKit

private let quickDelays=[5,10,15,30,60]
private var lockState="host"
var canLock:Bool {lockState=="ready"}
var ownsSeat:Bool {lockState != "host"}

func lockDelay(_ text:String)->Int? {
    guard let minutes=Int(text), (1...1440).contains(minutes), text==String(minutes) else {return nil}
    return minutes
}
private func durationLabel(_ minutes:Int)->String {
    let h=minutes/60,m=minutes%60
    if h==0 {return "\(m) minute"+(m==1 ? "":"s")}
    if m==0 {return "\(h) hour"+(h==1 ? "":"s")}
    return "\(h) hr \(m) min"
}
func setupLock() {
    if let row=readRows("/run/lock/status").first,row.count==3,row[0]=="lock" {lockState=row[1]}
    if canLock,let minutes=prefs["lockAfter"].flatMap(lockDelay),let error=setLockTime(minutes) {complain(error)}
    if canLock {sendLockLook()}
}
private let lockDefaults=[0,1,0]
func validLockLook(_ code:String)->Bool {
    code.utf8.count==3 && (48...51).contains(code.utf8.first ?? 0) && code.utf8.dropFirst().allSatisfy{(48...50).contains($0)}
}
private func lockLook()->[Int] {
    let code=prefs["lockLook"] ?? ""
    guard validLockLook(code) else {return lockDefaults}
    var look=code.utf8.map{Int($0)-48}
    if look[0]==3 && lockThumbnail==nil {look[0]=0}
    return look
}
private func sendLockLook() {
    if !sendSetting("lock","look "+lockLook().map(String.init).joined()+";") {
        complain("Couldn’t apply the lock screen appearance.")
    }
}
private func lockAppearance(_ title:String,_ choices:[String],_ field:Int)->PrefRow {
    segmented(title,choices,lockLook()[field],default:lockDefaults[field]) { value in
        var look=lockLook()
        look[field]=value
        prefs["lockLook"]=look.map(String.init).joined()
        if canLock {sendLockLook()}
    }
}
private func setLockTime(_ minutes:Int)->String? {
    guard sendSetting("lock","after \(minutes);") else {return "The time for the lock screen couldn’t be set."}
    prefs["lockAfter"]=String(minutes)
    return nil
}
func lockScreen() {
    if !canLock || !sendSetting("lock","now;") {complain("The screen couldn’t be locked. Log out to keep others away.")}
}
func lockRows()->[PrefRow] {
    let appearance=[lockAppearance("Clock size",["Small","Medium","Large"],1),
                    lockAppearance("Time format",["Auto","12h","24h"],2)]
    if !canLock {
        return [readout("Lock Screen",lockState=="host" ? "Managed by the outer desktop":"Not available. Log out when you leave."),
                readout("Appearance","For a Native login session")]+appearance
    }
    let minutes=number("lockAfter",10)
    let custom=prefAction("Lock after inactivity",durationLabel(minutes)+"…"){
        showPrompt("Lock after inactivity","Enter 1 to 1,440 minutes. For example, 180 minutes is 3 hours.","Save",String(minutes),over:"settings",label:"Minutes"){text in
            guard let value=lockDelay(text) else {return "Enter a whole number from 1 to 1,440."}
            return setLockTime(value)
        }
    }
    let quick=segmented("Quick choices",["5m","10m","15m","30m","1h"],quickDelays.firstIndex(of:minutes) ?? -1,default:1){index in
        if let error=setLockTime(quickDelays[index]) {complain(error)}
    }
    return [custom,quick,readout("Before sleep","Always")]+appearance+[
            prefAction("Lock Screen  ·  Control-Super-Q","Lock Now"){lockScreen()}]
}

private struct LockThumbnail {
    let pixels:[UInt8]
    let key="lock-"+String(UInt64.random(in:1...UInt64.max))
    init(_ bytes:[UInt8]) {pixels=bytes}
}
private var lockThumbnail=volume.lockPicture().map(LockThumbnail.init)
private var pendingLockImage:(id:UInt64,until:Double)?
private func chooseLockImage() {
    FinderSheet.present(title:"Choose a Lock Screen Picture",format:"PNG or JPEG",pictures:.background,accepts:NativeVolume.image){path,_ in
        importLockImage(path)
    }
}
func importLockImage(_ path:String)->String? {
    guard pendingLockImage==nil else {return "Another picture is still being prepared."}
    guard NativeVolume.image(path),!OtherPlace.has(path) || otherShown,path.utf8.count<=3900,
          path.split(separator:"/",omittingEmptySubsequences:false).allSatisfy({NativeVolume.valid(String($0))}) else {
        return "Choose a PNG or JPEG from an available folder."
    }
    let id=UInt64.random(in:1...UInt64.max)
    pendingLockImage=(id,frame_time()+10)
    requestPortrait(id,path,background:true)
    return nil
}
private func selectLockBackground(_ value:Int) {
    var look=lockLook()
    look[0]=value
    prefs["lockLook"]=look.map(String.init).joined()
    nativePrefs.changed()
    if canLock {sendLockLook()}
    dirty()
}
func lockImageTick() {
    guard let request=pendingLockImage else {return}
    guard page=="settings",pane=="energy",!asking,activeFileSheet==nil else {pendingLockImage=nil;return}
    if frame_time()>=request.until {receiveLockImage(request.id,"The picture service didn’t respond. Try again.")}
    else {pulse_at(request.until)}
}
func receiveLockImage(_ id:UInt64,_ problem:String) {
    guard pendingLockImage?.id==id else {return}
    pendingLockImage=nil
    guard page=="settings",pane=="energy",!asking,activeFileSheet==nil else {return}
    guard problem.isEmpty,volume.importLockPicture(at:"/run/variants/portrait"),let pixels=volume.lockPicture() else {
        ask("Couldn’t use this picture",problem.isEmpty ? "Check available space and try again.":problem,["Choose Another…","Cancel"]){choice,_ in
            if choice==0 {chooseLockImage()}
        }
        return
    }
    lockThumbnail=LockThumbnail(pixels)
    selectLockBackground(3)
}
func lockGallery(_ p:Box) {
    let look=lockLook(),scope=windowScope("settings"),ready=pendingLockImage==nil
    pictureDropZone=ready ? p.child(0,0,p.w,155).intersection(gpu.clip):nil
    let choose=Box(p.right-128,p.y+2,126,27)
    gpu.text("Background",p.x+4,p.y+16,14,ink,face:.semibold)
    if choose.x-p.x>(lockThumbnail==nil ? 258:349) {
        gpu.text("Drop a picture here",p.x+105,p.y+16,12,muted)
    }
    smallButton(choose,ready ? (lockThumbnail==nil ? "Choose Image…":"Replace Image…"):"Preparing…",enabled:ready,primary:true,id:ControlID(scope,"chooseLockImage"),chooseLockImage)
    if lockThumbnail != nil {
        smallButton(choose.offset(-91,0).child(0,0,82,27),"Remove…",enabled:ready,id:ControlID(scope,"removeLockImage")){
            ask("Remove your lock screen picture?","Only the saved lock screen copy will be removed. Your original stays unchanged.",["Remove","Cancel"],destroys:true){choice,_ in
                guard choice==0 else {return}
                guard volume.removeLockPicture() else {complain("Couldn’t remove this picture.");return}
                let active=lockLook()[0]
                lockThumbnail=nil
                selectLockBackground(active==3 ? 0:active)
            }
        }
    }
    let w=(p.w-8-3*14)/4
    for (i,name) in ["Graphite","Lagoon","Dusk",lockThumbnail==nil ? "Add Picture":"My Picture"].enumerated() {
        let box=p.child(4+i*(w+14),43,w,85),selected=i==look[0]
        let over=windowTool(box.child(0,0,w,108),"lock.background."+String(i),name,checked:selected){
            guard pendingLockImage==nil else {return}
            if i==3 && lockThumbnail==nil {chooseLockImage()} else {selectLockBackground(i)}
        }
        if selected {gpu.rect(box.inset(-4),tint,13);gpu.rect(box.inset(-1),tile,10)}
        if i==0,let id=artwork.firstIndex(where:{$0.title=="Nautica OS Dark"}) {gpu.thumbnail(id,box,9)}
        else if i==1 {gpu.gradient(box,9,Color(0x125d75),Color(0x093649),Color(0x071923))}
        else if i==2 {gpu.gradient(box,9,Color(0x723957),Color(0x382652),Color(0x181b37))}
        else if let photo=lockThumbnail {gpu.rect(box,0xffffff,9,1,1,gpu.made(photo.key,240,135,photo.pixels))}
        else {gpu.paint(box,colors.fill,9);gpu.text("+",box.cx,box.cy,32,tint,center:true)}
        if i<3 || lockThumbnail != nil {
            gpu.rect(box,0,9,i==3 ? 0.43:0.16)
            gpu.text(look[2]==1 ? "9:41 AM":"09:41",box.cx,box.cy-8,[14,17,20][look[1]],0xffffff,center:true,face:.bold)
            gpu.rect(Box(box.cx-13,box.bottom-19,26,5),0xffffff,3,0.57)
        }
        gpu.outline(box,9,ink,over ? 0.5:0.12)
        gpu.text(gpu.fitted(name,w,12),box.cx,box.bottom+17,12,selected ? ink:muted,center:true,face:selected ? .semibold:.regular)
    }
}
