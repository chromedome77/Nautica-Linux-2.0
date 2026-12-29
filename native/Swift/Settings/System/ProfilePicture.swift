import PacificNativeKit

private struct Portrait {
    let pixels:[UInt8]
    private let key="profile-"+String(UInt64.random(in:1...UInt64.max))
    init(_ pixels:[UInt8]) {self.pixels=pixels}
    func draw(_ box:Box) {
        let side=NativeVolume.profileSide,uv=gpu.made(key,side,side,pixels)
        gpu.rect(box,0xffffff,box.w/2,1,1,uv)
        gpu.outline(box,box.w/2,ink,0.12)
    }
}
private var current=volume.profilePicture().map(Portrait.init)
private var pendingProfile:(id:UInt64,until:Double)?

func drawProfile(_ box:Box) {
    if let current {current.draw(box);return}
    gpu.gradient(box,box.w/2,Color(0x81a6d3),Color(0x648bb9),Color(0x526fa5))
    gpu.text(String(user.prefix(1)).uppercased(),box.cx,box.cy,14,0xffffff,center:true,face:.bold)
}

private func save(_ picture:Portrait?) {
    guard volume.setProfilePicture(picture?.pixels) else {
        ask("Couldn’t save your picture","Check the space and permissions in your Native data folder.",["OK"]){_,_ in}
        return
    }
    current=picture
    dirty()
}
private func chooseProfile() {
    FinderSheet.present(in:"Pictures",title:"Choose a Profile Picture",format:"PNG or JPEG",accepts:NativeVolume.image){path,_ in
        let shared=OtherPlace.has(path)
        guard NativeVolume.image(path),!shared || otherShown,path.utf8.count<=3900,
              path.split(separator:"/",omittingEmptySubsequences:false).allSatisfy({NativeVolume.valid(String($0))}) else {
            return "Choose a PNG or JPEG from an available folder."
        }
        let id=UInt64.random(in:1...UInt64.max)
        pendingProfile=(id,frame_time()+10)
        requestPortrait(id,path)
        return nil
    }
}
func profileTick() {
    guard let request=pendingProfile else {return}
    guard page=="settings",pane=="users",viewingMyAccount,!asking,activeFileSheet==nil else {pendingProfile=nil;return}
    if frame_time()>=request.until {receivePortrait(request.id,"The picture service didn’t respond. Try again.")}
    else {pulse_at(request.until)}
}
func receivePortrait(_ id:UInt64,_ problem:String) {
    guard pendingProfile?.id==id else {return}
    pendingProfile=nil
    guard page=="settings",pane=="users",viewingMyAccount,!asking,activeFileSheet==nil else {return}
    guard problem.isEmpty,let pixels=NativeVolume.profilePreview() else {
        ask("Couldn’t use this picture",problem.isEmpty ? "The preview is unavailable. Try a different picture.":problem,["Choose Another…","Cancel"]){choice,_ in
            if choice==0 {chooseProfile()}
        }
        return
    }
    let preview=Portrait(pixels)
    ask("Use this profile picture?","Only this crop will be saved in Native Settings. Your original stays unchanged.",["Use Picture","Cancel"],drawBadge:preview.draw){choice,_ in
        if choice==0 {save(preview)}
    }
}

func profileRow(_ row:Box) {
    let scope=windowScope("settings"),ready=pendingProfile==nil
    let face=Box(row.x+12,row.cy-16,32,32),choose=Box(row.right-139,row.cy-13,126,27)
    drawProfile(face)
    if ready {button(face,chooseProfile)}
    let custom=current != nil,left=face.right+10,room=choose.x-left-(custom ? 84:8)
    gpu.text(gpu.fitted("Profile picture",room,13),left,row.cy,13,ink)
    if custom {
        smallButton(Box(choose.x-76,choose.y,68,27),"Reset",enabled:ready,id:ControlID(scope,"resetPicture")){
            ask("Reset profile picture?","Your initial will replace this picture in Native Settings.",["Reset","Cancel"],destroys:true){choice,_ in
                if choice==0 {save(nil)}
            }
        }
    }
    smallButton(choose,ready ? (custom ? "Change Picture…":"Choose Picture…"):"Checking…",enabled:ready,primary:true,id:ControlID(scope,"choosePicture"),chooseProfile)
}
