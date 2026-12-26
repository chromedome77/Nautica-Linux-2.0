import PacificNativeKit
import FoundationEssentials
import Glibc
import Dispatch

// What another program, such as a browser, drags over Native and drops here. windowserver/file-drag.c follows the drag and collects
// its contents, Arrival in the Kit says what they are, and Drops.swift which apps take them. A picture becomes a new file.

private let gate="/run/pacific/visit"
private struct Landing {let number:Int,until:Double,x:Int,y:Int,place:DropArea?}
private var landings=[Landing](),lastDrop=0,last=(-1,-1)       // where the drag was last: the pointer leaves the window (-1,-1) before the drop is told

private func bytes(_ path:String,_ most:Int)->[UInt8]? {
    let fd=open(path,O_RDONLY|O_NOFOLLOW|O_CLOEXEC)
    guard fd>=0 else {return nil}
    defer {close(fd)}
    var meta=stat()
    guard fstat(fd,&meta)==0,meta.st_mode & S_IFMT == S_IFREG,meta.st_size<=most else {return nil}
    var data=[UInt8](repeating:0,count:Int(meta.st_size)),at=0
    while at<data.count {
        let n=data.withUnsafeMutableBytes{read(fd,$0.baseAddress!+at,$0.count-at)}
        guard n>0 else {return nil}
        at+=n
    }
    return data
}
private func words(_ path:String)->String {bytes(path,1<<20).flatMap{String(validating:$0,as:UTF8.self)} ?? ""}
/// The pointer moved without a button of Native. True while it carries something of another program.
func visitMotion()->Bool {
    guard fileDrag==nil || fileDrag?.visitor != nil else {return false}
    guard access(gate,F_OK)==0,let now=Arrival(words(gate)) else {
        if fileDrag != nil {fileDrag=nil;dirty()}
        return false
    }
    dirty()
    if pointerX>=0 {last=(pointerX,pointerY)}
    if fileDrag?.visitor?.number != now.number {
        fileDrag=FileDrag(paths:[],lead:"",x:pointerX,y:pointerY,active:true,visitor:Arrival("over \(now.number)\n"+now.types.joined(separator:"\n")))
    }
    guard now.dropped else {return true}
    unlink(gate)
    if now.number != lastDrop {
        lastDrop=now.number
        let away=(pointerX,pointerY)
        (pointerX,pointerY)=last
        landings.append(Landing(number:now.number,until:frame_time()+25,x:pointerX,y:pointerY,place:dropTarget()))
        (pointerX,pointerY)=away
        look()
    }
    fileDrag=nil
    return false
}
/// Its data comes when the other program has made it. Nothing tells Native, so it looks 20 times a second until then.
private func look() {DispatchQueue.global().asyncAfter(deadline:.now()+0.05){pixels_ready()}}
func arrivalTick() {
    guard !landings.isEmpty else {return}
    let waiting=landings
    landings=[]
    for l in waiting {
        let place=gate+"-\(l.number)"
        if access(place,F_OK)==0 {
            let parts=["name","files","uris","text"].map{words(place+"/"+$0)},data=l.place==nil ? nil:bytes(place+"/data",64<<20)
            for name in ["name","files","uris","text","data"] {unlink(place+"/"+name)}
            rmdir(place)
            if let area=l.place {settle(area,l,parts[0],parts[1].split(separator:"\t").map(String.init),parts[2],parts[3],data)}
        } else if frame_time()<l.until {landings.append(l)}
        else if l.place != nil {complain("The other program didn’t send what was dropped.")}
    }
    if !landings.isEmpty {look()}
}
private func keep(_ data:[UInt8],_ name:String,in folder:String)->String? {
    guard let name=Arrival.fileName(name,data) else {return nil}
    let path=folder+"/"+volume.unused(name,in:folder)
    guard data.count<volume.free,volume.saveNew(data,at:path) else {return nil}
    newFile(path,"Drop");hear(.drop)
    return path
}
private func settle(_ area:DropArea,_ at:Landing,_ name:String,_ files:[String],_ uris:String,_ text:String,_ data:[UInt8]?) {
    let link=Arrival.address(uris) ?? Arrival.address(text),said=text.isEmpty ? link?.url ?? "":text
    dirty()
    guard area.take != nil else {
        if let data=data,keep(data,name,in:area.folder) != nil {return}
        if !files.isEmpty {transfer(files,to:area.folder,move:false)}
        else if !said.isEmpty {saveClipping(said,in:area.folder,name:said.split(whereSeparator:\.isWhitespace).map(String.init)==[link?.url] ? link?.host:nil);hear(.drop)}
        else {complain("What was dropped can’t be kept here.")}
        return
    }
    // The app gets what it would get from a drag within Native, at the place of the drop.
    var drag=FileDrag(paths:[],lead:"",x:at.x,y:at.y)
    if let data=data,[area.window,area.app].contains("preview") {
        guard let path=keep(data,name,in:"Downloads") else {complain("The picture couldn’t be saved.");return}
        drag=FileDrag(paths:[path],lead:"local:"+path,x:at.x,y:at.y)
    } else if !said.isEmpty {drag.text=said}
    else {drag=FileDrag(paths:files,lead:"",x:at.x,y:at.y)}
    let now=(pointerX,pointerY)
    (pointerX,pointerY)=(at.x,at.y)
    let app=area.window=="dock" ? dockDrop(drag):windowDrop(area.window,drag)
    app?.take?()
    (pointerX,pointerY)=now
}
/// What a window or an app in the Dock will do with it, as far as the types tell.
func visitorDrag(_ v:Arrival,_ app:String)->FileDrag? {
    app != "preview" && (v.text || v.addresses) ? FileDrag(paths:[],lead:"",x:pointerX,y:pointerY,text:" "):nil
}
