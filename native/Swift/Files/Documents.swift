import Glibc
import PacificNativeKit

private var closing=false,reviewing=false
private var serial=0,waiting=false,web=false,modified=false,problem="",documentName=""
private var paperSize=(0,0),at=0,count=0,undo=false,offset=0,overflow=0,actual=false
private var viewport=Box(0,0,0,0),began=0.0
private let webPath="/run/native-data/.web-source"

private func requestDocument(_ packet:String) {
    guard !waiting else {return}
    serial+=1
    problem=""
    waiting=sendSetting("documents","\(serial)\t"+packet)
    began=frame_time()
    if !waiting {problem="Document Viewer is unavailable."}
    dirty()
}
private func beginDocument(_ name:String,_ html:Bool) {
    documentName=name;web=html;reviewing=false;closing=false;waiting=false;modified=false;undo=false;actual=false
    paperSize=(0,0);at=0;count=0;offset=0;overlay="document"
}
func openPaper(_ key:String) {
    beginDocument(itemTitle(key),false)
    let path=String(key.dropFirst(6))
    requestDocument(isOtherFile(key) ? "shared\t"+OtherPlace.inner(path):"pdf\t"+path)
}
private func dismissDocument() {
    if modified {closing=true} else {overlay=reviewing && suggestion != nil ? "writing":""}
    dirty()
}
func documentTick() {
    if waiting && frame_time()-began>23 {waiting=false;problem="The viewer timed out. Try opening the document again.";dirty()}
    if !documentName.isEmpty && overlay != "document" && !waiting {
        documentName="";unlink(webPath)
        _=sendSetting("documents","\(serial)\tclose")
    }
}
func documentKey(_ key:Int32,_ command:Bool) {
    if closing {if key==0xff1b {closing=false;dirty()};return}
    if key==0xff1b || (command && key==119) || (!web && key==32) {dismissDocument();return}
    if key==0xff52 || key==0xff54 {documentScroll(key==0xff52 ? -1:1);return}
    guard !web else {return}
    if key==0xff51 && at>0 {requestDocument("prev")}
    if key==0xff53 && at+1<count {requestDocument("next")}
    if command && key==122 && undo {requestDocument("undo")}
    if command && key==115 && count>0 {requestDocument("export")}
}
func documentScroll(_ step:Int) {offset=max(0,min(overflow,offset+step*64));dirty()}

private func copyFile(_ source:String,_ name:String,pdf:Bool,art:Bool=false)->String? {
    guard let fp=fopen(source,"r") else {return nil}
    defer {fclose(fp)}
    guard fseek(fp,0,SEEK_END)==0 else {return nil}
    let n=ftell(fp)
    guard n>0,n<=48<<20 else {return nil}
    rewind(fp)
    var bytes=[UInt8](repeating:0,count:n)
    guard fread(&bytes,1,n,fp)==n else {return nil}
    let suffix=art ? (bytes.starts(with:[0xff,0xd8,0xff]) ? "jpg":"png"):ending(name)
    let base=art ? name:String(name.dropLast(suffix.count+1))
    let stem=NativeVolume.valid(base) ? String(base.prefix(40)):"Picture"
    for i in 1...100 {
        let path=(pdf ? "Documents/":"Pictures/")+stem+" Edited"+(i==1 ? "":" \(i)")+"."+suffix
        if pdf ? volume.savePaper(bytes,at:path):volume.saveNew(bytes,at:path) {return path}
    }
    return nil
}
func editPictureCopy(_ index:Int,_ tool:PhotoTool) {
    guard artwork.indices.contains(index),
          let copy=copyFile("/run/desktop/art/"+String(index),artwork[index].title,pdf:false,art:true) else {
        complain("Couldn’t make an editable copy in Pictures.");return
    }
    refreshNativeFiles()
    previewFile(copy,tool:tool)
}
func editImage(_ key:String,_ tool:PhotoTool) {
    if isOtherFile(key) {
        guard let file=otherPicture(key),let copy=copyFile(file,itemTitle(key),pdf:false) else {complain("Couldn’t copy this picture to Pictures.");return}
        previewFile(copy,tool:tool)
    } else {previewFile(photoPath(key),tool:tool)}
}
func receiveDocument() {
    guard let row=readRows("/run/documents/status").first,row.first==String(serial) else {return}
    waiting=false;dirty()
    guard row.count==6 else {
        problem=web ? "Web preview unavailable. Return to Code View to edit the source.":"Couldn’t read this PDF or apply the change."
        return
    }
    if row[1]=="export" {
        guard let path=copyFile("/run/documents/copy.pdf",documentName,pdf:true) else {problem="Couldn’t save the PDF to Documents.";return}
        modified=false;message="Saved "+path;return
    }
    count=Int(row[2]) ?? 0;at=Int(row[3]) ?? 0;undo=row[4]=="1"
    if ["left","right","earlier","later","remove","undo"].contains(row[1]) {modified=row.count>5 && row[5]=="1"}
    offset=0;paperSize=gpu.loadDocumentPage()
    if paperSize.0==0 {problem="The page image couldn’t be displayed."}
}
func previewWeb(_ source:String,review:Bool=false) {
    guard !waiting,let frame=windowBox(page) else {complain("Wait for the previous preview to finish.");return}
    let data=Array(source.utf8)
    guard data.count<=NativeVolume.limit else {complain("Web preview supports up to 256 KiB.");return}
    unlink(webPath)
    let fd=open(webPath,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
    guard fd>=0 else {complain("Can’t prepare the web preview.");return}
    let complete=data.withUnsafeBytes{write(fd,$0.baseAddress,$0.count)==$0.count}
    close(fd)
    guard complete else {unlink(webPath);complain("Can’t prepare the web preview.");return}
    let body=DesktopLayout.editorBody(clientWindow(page,frame))
    viewport=body.child(0,37,body.w,max(1,body.h-37))
    beginDocument(editor.title,true)
    reviewing=review
    requestDocument("web\t\(viewport.w)\t\(viewport.h)")
}
func webToggle(_ b:Box,showing:Bool=false) {
    let group=b.child(b.w-186,5,174,27)
    gpu.rect(group,ink,7,0.09)
    for (i,label) in ["Web View","Code View"].enumerated() {
        let cell=group.child(2+85*i,2,85,23)
        let active=showing==(i==0)
        if active {card(cell,5,colors.key.rgb,colors.keyline.rgb)}
        gpu.text(label,cell.cx,cell.cy,12,ink,center:true,face:active ? .semibold:.regular)
        if !active {button(cell){
            if showing {dismissDocument();return}
            previewWeb(editor.buffer.text)
        }}
    }
}
func documentViewer() {
    button(full,dismissDocument)
    var area=viewport
    if web {
        let tools=Box(viewport.x,viewport.y-37,viewport.w,37)
        gpu.paint(tools,colors.bar);button(tools){}
        gpu.text("Offline preview   ·   1:1",tools.x+14,tools.cy,12,muted)
        if reviewing {
            smallButton(tools.child(tools.w-162,5,150,27),"Back to Review",primary:true,dismissDocument)
        } else {webToggle(tools,showing:true)}
    } else {
        let b=quickFrame(min(width-42,1000),min(height-70,784))
        titleShadow(b,DiminutiveTitleBar.corner)
        quickGrab(b)
        let body=DiminutiveTitleBar.draw(b,documentName+(modified ? "  ·  Edited":""),close:dismissDocument)
        let side=body.child(body.w-182,0,182,body.h)
        area=body.child(0,0,body.w-182,body.h)
        let pitch=min(39,(side.h-56)/9),ready = !waiting && count>0
        func tool(_ label:String,_ op:String,_ i:Int,_ enabled:Bool=true) {
            smallButton(side.child(13,12+i*pitch,156,min(29,pitch-2)),label,enabled:ready && enabled,primary:op=="export"){requestDocument(op)}
        }
        for (i,label) in ["‹","›"].enumerated() {
            smallButton(side.child(13+i*124,10,32,26),label,enabled:ready && (i==0 ? at>0:at+1<count)){requestDocument(i==0 ? "prev":"next")}
        }
        gpu.text(count>0 ? "\(at+1) of \(count)":"—",side.cx,side.y+23,12,ink,center:true)
        tool("Rotate Left","left",1);tool("Rotate Right","right",2)
        tool("Move Earlier","earlier",3,at>0);tool("Move Later","later",4,at+1<count)
        tool("Remove Page","remove",5,count>1);tool("Undo","undo",6,undo)
        smallButton(side.child(13,12+7*pitch,156,min(29,pitch-2)),actual ? "Fit Page":"Fit Width",enabled:ready){actual.toggle();offset=0}
        tool("Save a Copy","export",8)
        if side.h>9*pitch+52 {
            gpu.text("Saves flattened pages",side.cx,side.y+9*pitch+22,11,muted,center:true)
            gpu.text("in Documents",side.cx,side.y+9*pitch+38,11,muted,center:true)
        }
    }
    button(area){}
    gpu.rect(area,web ? 0xffffff:0x353537)
    let (w,h)=paperSize
    if w>0 && h>0 {
        let fit=Double(area.w-32)/Double(w)
        let scale=web ? 1:actual ? fit:min(fit,Double(area.h-32)/Double(h))
        let rw=Int(Double(w)*scale),rh=Int(Double(h)*scale)
        overflow=max(0,rh-area.h+(web ? 0:32));offset=min(overflow,offset)
        let box=Box(area.cx-rw/2,area.y+max(web ? 0:16,(area.h-rh)/2)-offset,rw,rh)
        gpu.clipped(area){gpu.rect(box,0xffffff,0,1,5,V(0,0,1,1))}
        if overflow>0 {
            let length=max(25,area.h*area.h/(area.h+overflow))
            gpu.rect(area.child(area.w-7,(area.h-length)*offset/overflow,5,length),web ? 0:0xffffff,3,0.48)
            sliderForPage(area)
        }
    }
    if closing {
        let b=Box(width/2-178,height/2-60,356,120)
        button(full){closing=false}
        gpu.rect(full,0,0,0.24);sheet(b);button(b){}
        gpu.text("Discard unsaved edits?",b.x+18,b.y+25,15,ink,face:.bold)
        gpu.text("The original document will stay unchanged.",b.x+18,b.y+50,13,muted)
        smallButton(b.child(17,77,99,27),"Discard"){overlay=""}
        smallButton(b.child(205,77,133,27),"Keep Editing",primary:true){closing=false}
    } else if waiting || !problem.isEmpty {
        let label=waiting ? "Preparing document…":problem
        let w=min(area.w-12,gpu.measure(label,13)+32)
        gpu.rect(Box(area.cx-w/2,area.cy-19,w,38),0x19191e,10,0.92)
        gpu.text(gpu.fitted(label,w-16,13),area.cx,area.cy,13,0xffffff,center:true)
    }
}
private func sliderForPage(_ area:Box) {
    button(area.child(area.w-13,0,13,area.h)){
        slide={_ in offset=max(0,min(overflow,(pointerY-area.y)*overflow/area.h))}
        slide?(pointerX)
    }
}
