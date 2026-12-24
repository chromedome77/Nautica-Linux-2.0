import Dispatch
import PacificNativeKit
import Glibc

var captureFolder:String {prefs["captureFolder"] ?? "Screenshots"}
private let encoder=DispatchQueue(label:"Pacific.capture",qos:.utility)
private let captureLock=DispatchSemaphore(value:1)
private var saved:Bool?
private var target:(String,String,Double)?
private var saving=false
func scheduleCapture(_ front:Bool){
    guard !saving,target==nil else {complain("A capture is already in progress.");return}
    if front && page.isEmpty {complain("Open a window to capture.");dirty();return}
    let delay=number("captureDelay",0)
    target=(front ? page:"",captureFolder,frame_time()+Double(delay))
    if delay>0 {encoder.asyncAfter(deadline:.now()+Double(delay)+0.02){pixels_ready()}}
    dirty()
}
func checkCapture(){
    guard saving else {return}
    captureLock.wait();let ok=saved;saved=nil;captureLock.signal()
    guard let ok=ok else {return}
    let folder=target?.1 ?? captureFolder
    target=nil;saving=false
    if ok {
        refreshNativeFiles()
        if on("captureNotice") {postNotice("Screenshot","Saved in "+folder+".","settings:screenshots",quiet:true)}
    } else {complain("Couldn’t save this screenshot.")}
}
func readCapture(){
    guard !saving,let (id,folder,at)=target,frame_time()>=at else {return}
    guard id.isEmpty || page==id,overlay != "networkSheet",overlay != "firewallSheet",pending==nil,inputSheet==nil,alertQuestion==nil else {
        target=nil;message="Capture cancelled.";dirty();return
    }
    let b=id.isEmpty ? full:expanded.contains(id) ? DesktopLayout.workArea(full,dock:dockSize,hidden:autoHide):(frames[id] ?? Box(0,0,0,0)).intersection(full)
    let scale=gpu.scale,w=b.w*scale,h=b.h*scale
    guard (1...8192).contains(w),(1...8192).contains(h),w*h<=11_000_000 else {
        target=nil;complain("This capture size isn’t supported.");dirty();return
    }
    var bytes=[UInt8](repeating:0,count:w*h*4)
    glReadPixels(Int32(b.x*scale),Int32((height-b.bottom)*scale),Int32(w),Int32(h),GLenum(GL_RGBA),GLenum(GL_UNSIGNED_BYTE),&bytes)
    guard glGetError()==GL_NO_ERROR else {target=nil;complain("Capture failed.");dirty();return}
    let name=String(cString:clock_text("Screenshot %Y-%m-%d %H.%M.%S"))+"-"+String(UInt32.random(in:1000...9999))+".png"
    saving=true;hear(.shutter)
    encoder.async { [bytes] in
        let ok=write_capture(folder,name,bytes,Int32(w),Int32(h)) != 0
        captureLock.wait();saved=ok;captureLock.signal()
        pixels_ready()
    }
}
func finishCapture(){encoder.sync{}}
