import PacificNativeKit

private struct Stick {
    let name:String,model:String,bytes:Int,refusal:String,canUnmount:Bool
}
private struct BootImage {
    let token:String,name:String,size:Int,digest:String,kind:String,trust:String
}
private var images=[(key:String,name:String,size:Int,location:String)](),sticks=[Stick]()
private var imageReview:BootImage?,bootNote="",progress=0,completed=""
private(set) var bootOpen=false,bootBusy=false
private var warningInk:Int {dark ? 0xff8177:0xb6291e}

func openBootUSB() {
    bootOpen=true;scroll=0;leaveControls()
    if !bootBusy && completed.isEmpty {bootRequest("list")}
}
func closeBootUSB() {
    guard bootOpen else {return}
    bootOpen=false
    if !bootBusy {
        completed="";imageReview=nil
        bootBusy=sendSetting("bootusb","close")
    }
}
private func bootRequest(_ command:String) {
    guard !bootBusy else {return}
    bootBusy=sendSetting("bootusb",command)
    bootNote=bootBusy ? (command.hasPrefix("write") ? "Waiting for administrator approval…":"Checking boot media…"):"USB service unavailable."
    progress=0;scroll=0;completed=""
    if !bootBusy {imageReview=nil;sticks=[]}
}
func receiveBootUSB() {
    let rows=readRows("/run/bootusb/status")
    let h=rows.first ?? []
    if h.first=="progress",h.count==3 {
        progress=max(0,min(100,Int(h[2]) ?? 0));bootNote=h[1];bootBusy=true;return
    }
    bootBusy=false;images=[];sticks=[];imageReview=nil;bootNote=""
    switch h.first {
    case "closed":if bootOpen {bootRequest("list")};return
    case "list" where h.count==2:
        bootNote=h[1]
        for r in rows.dropFirst() where r.count==5 && r[0]=="image" {
            images.append((r[1],r[2],Int(r[3]) ?? 0,r[4]))
        }
    case "ready" where h.count==7:
        imageReview=BootImage(token:h[1],name:h[2],size:Int(h[3]) ?? 0,digest:h[4],kind:h[5],trust:h[6])
        for r in rows.dropFirst() where r.count==6 && r[0]=="usb" {
            sticks.append(Stick(name:r[1],model:r[2],bytes:Int(r[3]) ?? 0,refusal:r[4],canUnmount:r[5]=="1"))
        }
    case "done" where h.count==4:
        completed="Verified /dev/"+h[1]+"   ·   "+h[2]
        postNotice("Boot USB verified",completed,"settings")
    default:bootNote="Could not inspect this image or drive. No verification result."
    }
}
private func usbButton(_ r:Box,_ title:String,main:Bool=false,key:String="",_ run:@escaping ()->Void) {
    smallButton(r,title,primary:main,id:ControlID(windowScope("settings"),"boot."+(key.isEmpty ? title:key)),run)
}
private func confirmUSB(_ stick:Stick,_ image:BootImage) {
    guard stick.refusal.isEmpty,stick.bytes>=image.size,imageReview?.token==image.token else {return}
    let phrase="ERASE "+stick.name
    let target=stick.model+" • "+capacity(stick.bytes)+" • /dev/"+stick.name
    showPrompt("Erase entire USB stick?",target+". All partitions and files will be lost. Type "+phrase+" to review.","Review","",label:"Confirm"){text in
        guard text==phrase else {return "Type "+phrase+" exactly."}
        ask("All data will be lost",target+". Replace the entire drive with "+image.kind+" ("+capacity(image.size)+"). A wrong choice can destroy a system. There is no undo.",
            ["Request Erase","Cancel"],destroys:true,tick:"I checked the image, USB and backup"){answer,checked in
            guard answer==0 else {return}
            guard checked,imageReview?.token==image.token,bootOpen,!on(SettingsModule.bootUSB.hideKey),!bootBusy else {
                ask("Erase blocked","Verify the image, selected drive and backup before proceeding.",["OK"]){_,_ in}
                return
            }
            bootRequest(["write",image.token,stick.name,phrase].joined(separator:"\t"))
        }
        return nil
    }
}

private func explainBoot() {
    // Only fixed format classifications. Never include paths, device identifiers, hashes or labels.
    let context=imageReview.map{"Image type: "+$0.kind+". Verification: "+$0.trust+"."} ?? (bootNote.contains("Optical") ? "The ISO appears to require optical media.":"I am choosing a boot image.")
    askAI("Explain how to prepare and test a bootable USB with Nautica Storage. "+context+" Only removable USB sticks are accepted. Explain image checksums, hybrid ISO support, the one-time boot menu and backup precautions. Give information only. Do not select a drive, run tools or suggest bypasses.")
}

func bootUSBPane(_ b:Box) {
    let ready=imageReview != nil
    let count=ready ? sticks.count:images.count
    settingsScroll(b,330+max(1,count)*56){p in
        usbButton(p.child(0,0,96,27),"Storage"){leaveDisk()}
        gpu.text("Create Boot USB",p.x+111,p.y+14,15,ink,face:.semibold)
        if !bootBusy {usbButton(p.child(p.w-87,0,87,27),"Ask AI"){explainBoot()}}
        let banner=p.child(0,41,p.w,61)
        let ok = !completed.isEmpty
        let color=ok ? (dark ? 0x65dc95:0x137c40):warningInk
        gpu.rect(banner,color,9,0.1);gpu.outline(banner,9,color,0.32)
        gpu.text(ok ? "Read-back verified":"Writing a boot image erases the entire USB stick.",p.x+14,banner.y+20,13,color,face:.semibold)
        let detail=ok ? completed:"Use a spare stick. Check the model and capacity, then back up every file."
        gpu.text(gpu.fitted(detail,p.w-28,12),p.x+14,banner.y+42,12,ink)
        if bootBusy {
            gpu.text(bootNote,p.x+6,p.y+140,13,ink)
            trailing("\(progress)%",p.right-8,p.y+140,64)
            gpu.rect(p.child(6,163,p.w-12,8),colors.track.rgb,4)
            if progress>0 {gpu.rect(p.child(6,163,(p.w-12)*progress/100,8),tint,4)}
            gpu.text("Keep the stick connected and the computer powered on.",p.x+6,p.y+201,12,muted)
            return
        }
        if ok {
            gpu.text("Use the one-time boot menu to test the USB. Leave the boot order unchanged.",p.x+5,p.y+136,12,ink,limit:p.w-10)
            usbButton(p.child(p.w-112,170,112,27),"Done",main:true){leaveDisk()}
            return
        }
        if let image=imageReview {
            let cardBox=p.child(0,116,p.w,124)
            card(cardBox,9,tile,colors.s_line.rgb)
            gpu.text(image.kind,p.x+14,cardBox.y+20,13,ink,face:.semibold)
            usbButton(cardBox.child(p.w-104,8,92,25),"Change…"){bootRequest("list")}
            gpu.text(gpu.fitted(image.name,p.w-142,12),p.x+14,cardBox.y+44,12,ink)
            trailing(capacity(image.size),p.right-14,cardBox.y+44,109,12)
            gpu.text("SHA-256   ·   "+image.trust,p.x+14,cardBox.y+67,12,image.trust=="Release verified" ? muted:warningInk,face:.medium)
            gpu.text(String(image.digest.prefix(32)),p.x+14,cardBox.y+87,11,ink)
            gpu.text(String(image.digest.dropFirst(32)),p.x+14,cardBox.y+103,11,ink)
            gpu.text("Choose a removable USB stick",p.x+4,p.y+270,14,ink,face:.semibold)
            usbButton(p.child(p.w-91,257,91,26),"Rescan"){bootRequest("targets")}
            let list=SettingsGroup(p,sticks.count,pitch:56,offset:294);list.draw()
            if sticks.isEmpty {gpu.text("No USB stick detected. Connect a spare stick and rescan.",p.x+5,p.y+317,13,muted)}
            let single=sticks.filter{$0.refusal.isEmpty || $0.canUnmount}.count==1
            for (i,stick) in sticks.enumerated() {
                let row=list.row(i)
                gpu.text(gpu.fitted("/dev/"+stick.name+"   ·   "+stick.model+"   ·   "+capacity(stick.bytes),p.w-148,13),p.x+13,row.cy-10,13,ink,face:.medium)
                let safe=stick.refusal.isEmpty
                gpu.text(gpu.fitted(safe ? "All partitions will be erased.":stick.refusal,p.w-(safe || stick.canUnmount ? 143:25),12),p.x+13,row.cy+11,12,warningInk)
                if safe {usbButton(row.child(p.w-110,14,97,27),"Review…",main:single,key:stick.name){confirmUSB(stick,image)}}
                else if stick.canUnmount {
                    usbButton(row.child(p.w-110,14,97,27),"Unmount",main:single,key:stick.name){
                        bootRequest(["unmount",image.token,stick.name].joined(separator:"\t"))
                    }
                }
            }
        } else {
            gpu.text("Choose a disk image",p.x+4,p.y+133,14,ink,face:.semibold)
            usbButton(p.child(p.w-92,120,92,26),"Refresh"){bootRequest("list")}
            let tips=["Place an image in Downloads, Desktop, Documents or ISO in your home folder.",
                      "Use a bootable IMG, RAW or hybrid ISO. XZ, GZ, BZ2 and ZST are supported.",
                      "Add a matching .sha256 file to check the download or the unpacked image."]
            for (i,tip) in tips.enumerated() {gpu.text(gpu.fitted(tip,p.w-10,12),p.x+5,p.y+163+19*i,12,muted)}
            if !bootNote.isEmpty {gpu.text(gpu.fitted(bootNote,p.w-8,12),p.x+4,p.y+235,12,warningInk,face:.medium)}
            let list=SettingsGroup(p,images.count,pitch:56,offset:257);list.draw()
            if images.isEmpty {gpu.text("No images found. Add a file and refresh.",p.x+5,p.y+284,13,ink)}
            for (i,file) in images.enumerated() {
                let row=list.row(i)
                gpu.text(gpu.fitted(file.name,p.w-141,13),p.x+14,row.cy-10,13,ink,face:.medium)
                gpu.text(gpu.fitted(file.location+"   ·   "+capacity(file.size),p.w-141,12),p.x+14,row.cy+11,12,muted)
                usbButton(row.child(p.w-110,15,97,26),"Inspect…",main:images.count==1,key:file.key){bootRequest("inspect\t"+file.key)}
            }
        }
    }
}
