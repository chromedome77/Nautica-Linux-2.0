import Glibc
import PacificNativeKit

private var closing=false
struct WebSlice {
    var total=0,top=0
    init() {}
    init?(_ row:[String]) {
        guard row.count==6,row[1]=="web",let total=Int(row[2]),let top=Int(row[3]),
              (1...33554432).contains(total),(0..<total).contains(top) else {return nil}
        self.total=total;self.top=top
    }
    func covers(_ offset:Int,_ viewport:Int,_ height:Int)->Bool {
        offset>=top && min(offset+viewport,total)<=top+height
    }
}
private var webReply:((WebSlice?)->Void)?
private var previewSource="",previewSlice=WebSlice()
private var serial=0,waiting=false,web=false,modified=false,problem="",documentName=""
private var paperSize=(0,0),offset=0,overflow=0,reader=PDFReader()
private var viewport=Box(0,0,0,0),began=0.0
private let webPath="/run/native-data/.web-source"

func requestDocument(_ packet:String) {
    guard !waiting else {return}
    serial+=1
    problem=""
    waiting=sendRecord("documents","\(serial)\t"+packet)
    began=frame_time()
    if !waiting {problem="Document Viewer is unavailable."}
    dirty()
}
private func beginDocument(_ name:String,_ html:Bool) {
    webReply=nil
    documentName=name;web=html;closing=false;waiting=false;modified=false;reader=PDFReader()
    paperSize=(0,0);offset=0;overflow=0;previewSlice=WebSlice();overlay="document"
}
func openPaper(_ key:String) {
    resetQuickFrame()
    beginDocument(itemTitle(key),false)
    let path=String(key.dropFirst(6))
    requestDocument(isOtherFile(key) ? "shared\t"+OtherPlace.inner(path):"pdf\t"+path)
}
private func dismissDocument() {
    if waiting && !web && reader.writing {return}
    reader.cancelMark();reader.stopScan()
    if modified {closing=true} else {overlay=web && suggestion != nil ? "writing":""}
    dirty()
}
func documentTick() {
    if waiting && frame_time()-began>23 {reader.stopScan();waiting=false;problem="The viewer timed out. Try opening the document again.";dirty()}
    if !waiting,let reply=webReply {
        webReply=nil;unlink(webPath);reply(nil)
    }
    if !documentName.isEmpty && overlay != "document" && !waiting {
        documentName="";previewSource="";unlink(webPath)
        reader=PDFReader()
        _=sendRecord("documents","\(serial)\tclose")
    }
}
func documentKey(_ key:Int32,_ code:Int32,_ command:Bool) {
    if closing {if key==0xff1b {closing=false;dirty()};return}
    if !web && reader.key(key,code,command,waiting) {dirty();return}
    if key==0xff1b || (command && key==119) || (!web && key==32) {dismissDocument();return}
    if web {
        switch key {
        case 0xff50:offset=0
        case 0xff57:offset=overflow
        case 0xff55:offset=max(0,offset-viewport.h+36)
        case 0xff56,32:offset=min(overflow,offset+viewport.h-36)
        default:break
        }
        dirty()
    }
    if key==0xff52 || key==0xff54 {documentScroll(key==0xff52 ? -1:1)}
}
func documentScroll(_ step:Int) {
    guard !closing else {return}
    if !web {reader.scroll(step,waiting)}
    else {offset=max(0,min(overflow,offset+step*64))}
    dirty()
}
func documentLift() {if overlay=="document" && !web && !closing {reader.lift()}}
private func copyFile(_ source:String,_ name:String,pdf:Bool,art:Bool=false,printed:Bool=false)->String? {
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
        let path=(pdf ? "Documents/":"Pictures/")+stem+(printed ? " Printed":" Edited")+(i==1 ? "":" \(i)")+"."+suffix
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
        let name=sonyRaw(key) ? String(itemTitle(key).dropLast(4))+".jpg":itemTitle(key)
        guard let file=otherPicture(key),let copy=copyFile(file,name,pdf:false) else {complain("Couldn’t copy this picture to Pictures.");return}
        previewFile(copy,tool:tool)
    } else {previewFile(String(key.dropFirst(6)),tool:tool)}
}
func receiveDocument() {
    guard waiting,let row=readRows("/run/documents/status").first,row.first==String(serial) else {return}
    waiting=false;dirty()
    if let reply=webReply {
        webReply=nil
        reply(WebSlice(row))
        unlink(webPath)
        _=sendRecord("documents","\(serial)\tclose")
        return
    }
    guard row.count==6 else {
        reader.stopScan();reader.searched=""
        if row.last=="missing-ocr" {problem="OCR needs Tesseract and English language data.";return}
        problem=web ? "Web preview unavailable.":"Couldn’t read this PDF or apply the change."
        return
    }
    if web {
        guard let slice=WebSlice(row) else {problem="Couldn’t read the page size.";return}
        previewSlice=slice;paperSize=gpu.loadDocumentPage()
    }
    else if row[1]=="export" || row[1]=="print" {
        let printJob=row[1]=="print"
        guard let path=copyFile("/run/documents/copy.pdf",documentName,pdf:true,printed:printJob) else {problem="Couldn’t save the PDF to Documents.";return}
        if !printJob {modified=false}
        refreshNativeFiles()
        reader.saved(path)
        return
    } else {
        if ["left","right","earlier","later","remove","mark","undo"].contains(row[1]) {modified=row[5]=="1"}
        guard reader.receive(row) else {problem="Couldn’t read the page details.";return}
        paperSize=reader.size
    }
    if paperSize.0==0 {problem="The page image couldn’t be displayed."}
}
private func prepareWeb(_ source:String)->Bool {
    let data=Array(source.utf8)
    guard data.count<=NativeVolume.limit else {return false}
    unlink(webPath)
    let fd=open(webPath,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
    guard fd>=0 else {return false}
    let complete=data.withUnsafeBytes{write(fd,$0.baseAddress,$0.count)==$0.count}
    close(fd)
    if !complete {unlink(webPath)}
    return complete
}
// PDF operations and review previews own the same service until their overlays close.
func requestWebPage(_ buffer:TextBuffer,_ bounds:Box,_ y:Int,_ receive:@escaping (WebSlice?)->Void) {
    guard !waiting,webReply==nil,documentName.isEmpty,overlay != "document",resizing==nil else {return}
    guard prepareWeb(buffer.text) else {receive(nil);return}
    webReply=receive
    requestDocument("web\t\(bounds.w)\t\(bounds.h)\tmap\t\(y)")
}
func previewDesign(_ source:String) {
    guard !waiting,let frame=windowBox(page) else {complain("Wait for the previous preview to finish.");return}
    previewSource=source
    let body=DesktopLayout.editorBody(clientWindow(page,frame))
    viewport=body.child(0,37,body.w,max(1,body.h-37))
    beginDocument(editor.title,true)
    requestPreview()
}
private func requestPreview() {
    guard prepareWeb(previewSource) else {problem="Can’t prepare the web preview.";return}
    requestDocument("web\t\(viewport.w)\t\(viewport.h)\tpreview\t\(offset)")
}
func documentViewer() {
    button(full,dismissDocument)
    var area=viewport
    if web {
        let tools=Box(viewport.x,viewport.y-37,viewport.w,37)
        gpu.paint(tools,colors.bar);button(tools){}
        gpu.text("Offline preview   ·   1:1",tools.x+14,tools.cy,12,muted)
        smallButton(tools.child(tools.w-162,5,150,27),"Back to Review",primary:true,dismissDocument)
    } else {
        let b=quickFrame(min(width-42,1160),min(height-70,940))
        titleShadow(b,DiminutiveTitleBar.corner)
        quickGrab(b)
        let body=DiminutiveTitleBar.draw(b,documentName+(modified ? "  ·  Edited":""),close:dismissDocument,
            action:reader.saveAction(waiting),background:colors.pane)
        area=reader.draw(body,waiting)
    }
    if web {
        button(area){}
        gpu.rect(area,0xffffff)
        let (w,h)=paperSize
        overflow=max(0,previewSlice.total-area.h);offset=min(overflow,offset)
        if w>0 && !waiting && problem.isEmpty && !previewSlice.covers(offset,area.h,h) {requestPreview()}
        let box=Box(area.cx-w/2,area.y+previewSlice.top-offset,w,h)
        if w>0 {gpu.clipped(area){gpu.rect(box,0xffffff,0,1,5,V(0,0,1,1))}}
        scrollIndicator(area,offset,overflow,inside:true){offset=$0}
    }
    if closing {
        button(full){closing=false}
        gpu.rect(full,0,0,0.24)
        let b=movableSheet(Box(width/2-178,height/2-60,356,120),65,key:"discardDocument")
        gpu.text("Discard unsaved edits?",b.x+18,b.y+25,15,ink,face:.bold)
        gpu.text("The original document will stay unchanged.",b.x+18,b.y+50,13,muted)
        let discard=b.child(17,77,99,27)
        if button(discard,{overlay=""}) {gpu.rect(discard,0xe6453a,7,0.12)}
        gpu.text("Discard",discard.cx,discard.cy,13,dark ? 0xff6960:0xc62621,center:true,face:.medium)
        smallButton(b.child(205,77,133,27),"Keep Editing",primary:true){closing=false}
    } else if (waiting && (web || !reader.loaded)) || !problem.isEmpty {
        let label=waiting ? "Preparing document…":problem
        let w=min(area.w-12,gpu.measure(label,13)+32)
        gpu.rect(Box(area.cx-w/2,area.cy-19,w,38),0x19191e,10,0.92)
        gpu.text(gpu.fitted(label,w-16,13),area.cx,area.cy,13,0xffffff,center:true)
    }
}
