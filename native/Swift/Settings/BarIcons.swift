import PacificNativeKit
import Glibc

func importBarPicture(_ path:String,logo:Bool=false)->String? {
    guard canBeLogo(path),!OtherPlace.has(path) else {return nil}
    let fd=volume.openImage(path)
    guard fd>=0 else {return nil}
    defer {close(fd)}
    var w:Int32=0,h:Int32=0
    guard let data=load_png("/proc/self/fd/"+String(fd),&w,&h) else {return nil}
    defer {free(data)}
    guard (1...4096).contains(w),(1...4096).contains(h) else {return nil}
    let pixels=reduced(data,Int(w),Int(h),ArtworkKind.icon.width)
    return logo ? volume.storeLogo(pixels):volume.storeArtwork(.icon,pixels)
}

private let glyphs=[
    "search","plus","minus","close","check","more-circle","controls","sidebar",
    "back","forward","up","down","fine-refresh","fine-look-full","share","grid",
    "folder","documents","list","columns","gallery","home","downloads","trash",
    "bar-wifi","bluetooth","speaker","headphones","microphone","camera","screen","keyboard",
    "pax-globe","pax-bell","pax-calendar","pax-chart","recent","lock","eye","music",
    "pax-sun","moon","star","heart","leaf","bolt","cloud","pax-drop"
]
private let symbols=Set(glyphs.map{"symbol:"+$0})
func hasBarIcon(_ value:String?)->Bool {
    guard let value else {return false}
    if ArtworkKind.icon.accepts(value) {return gpu.artwork(value,.icon) != nil}
    return symbols.contains(value) || (canBeLogo(value) && gpu.hasPicture(value))
}
@discardableResult func drawBarIcon(_ value:String?,_ b:Box,_ color:Int,size:Int=18,alpha:Float=1)->Bool {
    guard let value else {return false}
    if ArtworkKind.icon.accepts(value) {
        guard gpu.artwork(value,.icon) != nil else {return false}
        gpu.picture(value,b.cx,b.cy,size,0xffffff,alpha)
        return true
    }
    if symbols.contains(value) {
        gpu.icon("pk-"+value.dropFirst(7),b.cx,b.cy,size,color,alpha)
        return true
    }
    return canBeLogo(value) && gpu.ownPicture(value,b.cx,b.cy,size,alpha)
}

private var choice=(key:"",label:"",back:"")
func pickBarIcon(_ key:String,_ label:String) {
    choice=(key,label,overlay)
    popup("barIcon")
}
func cancelBarIcon() {overlay=choice.back}
func barIconPicker() {
    let (key,label,back)=choice
    let w=min(428,width-30),pitch=min((w-36)/8,(height-166)/6,48),h=132+pitch*6
    let box=Box((width-w)/2,(height-h+24)/2,w,h)
    gpu.rect(full,0,0,0.24);sheet(box);button(box){}
    gpu.text(gpu.fitted("Icon for "+label,w-46,16,face:.bold),box.x+22,box.y+26,16,ink,face:.bold)
    gpu.text("Pick a symbol or use a PNG from Pictures.",box.x+22,box.y+51,13,muted,limit:w-42)
    let grid=Box(box.cx-4*pitch,box.y+68,8*pitch,6*pitch)
    gpu.paint(grid,colors.pane,10)
    for (i,glyph) in glyphs.enumerated() {
        let r=grid.child(i%8*pitch,i/8*pitch,pitch,pitch)
        let value="symbol:"+glyph,selected=prefs[key]==value
        let over=button(r){prefs[key]=value;overlay=back}
        if selected || over {gpu.rect(r.inset(3),0x0867d9,8,selected ? 1:0.18)}
        symbol(glyph,r.cx,r.cy,20,selected ? 0xffffff:ink)
    }
    smallButton(box.child(20,h-46,76,27),"Default",enabled:prefs[key] != nil){prefs[key]=nil;overlay=back}
    smallButton(box.child(w-210,h-46,80,27),"Cancel",cancelBarIcon)
    smallButton(box.child(w-122,h-46,102,27),"PNG…",primary:true){
        FinderSheet.present(in:"Pictures",title:"Choose an Icon",format:"PNG",includeBinary:true,accepts:canBeLogo){path,_ in
            guard let image=importBarPicture(path) else {return "Couldn’t save this icon. Use a local PNG up to 4096 × 4096."}
            prefs[key]=image;nativePrefs.changed();overlay=back;dirty();return nil
        }
    }
}
