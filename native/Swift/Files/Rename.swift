import PacificNativeKit

/// Renaming a file where its name stands, on the desktop and in Finder. Return and a click beside it keep the new name, Escape the old one.
private var renaming:(key:String,window:String,entry:NameEntry)?
private var field=Box(0,0,0,0),shownFrom=0
func beginRename(_ key:String) {
    guard filePaths([key]).count==1,!working else {beep();return}
    let name=itemTitle(key),folder=key.hasPrefix("group:")
    let end=folder ? nil:name.lastIndex(of:".").map{name.distance(from:name.startIndex,to:$0)}.flatMap{$0>0 ? $0:nil}
    if isFinder(page),let i=shownKeys.firstIndex(of:key) {
        // The row has to be in sight.
        let rows=(shownKeys.count+fileColumns-1)/fileColumns-maxScroll,row=i/max(1,fileColumns)
        scroll=max(0,min(row,max(scroll,row-rows+1)))
    }
    overlay="";selectedItem=key
    renaming=(key,page,NameEntry(name,chosen:end))
    dirty()
}
/// A click elsewhere, another window and most shortcuts end it like Return.
func endRename(_ keep:Bool=true) {
    guard let r=renaming else {return}
    renaming=nil;dirty()
    guard keep,r.entry.value != itemTitle(r.key),let path=filePaths([r.key]).first else {return}
    if let problem=rename(path,to:r.entry.value) {complain(problem)}
}
func renameClick(_ x:Int,_ y:Int)->Bool {
    guard renaming != nil else {return false}
    if overlay.isEmpty && field.has(x,y) {
        renaming!.entry.move(gpu.column(renaming!.entry.value,x-field.x-4+shownFrom,fieldSize),extend:shift_pressed() != 0)
        dirty();return true
    }
    endRename();return false
}
/// True when the key belongs to the name.
func renameKey(_ key:Int32,_ code:Int32,_ command:Bool)->Bool {
    guard let r=renaming else {return false}
    guard page==r.window && overlay.isEmpty && pending==nil && !alerting else {endRename();return false}
    if command && ![97,99,120,118,46,0xff51,0xff52,0xff53,0xff54,0xff08].contains(key) {endRename();return false}
    var held=command && key==118 ? pasteboard:""
    let step=renaming!.entry.press(key,code,command:command,shift:shift_pressed() != 0,clipboard:&held)
    if command && (key==99 || key==120) && !held.isEmpty {pasteboard=held}
    if step != .typing {endRename(step == .accept)}
    dirty();return true
}
private var fieldSize=12,wideField:(()->Void)?
/// After all icons: a field that grew lies over the names beside it.
func drawWideField() {wideField?();wideField=nil}
/// Draws the field in place of the name. False: this name isn't being changed.
func renameField(_ key:String,_ place:Box,_ size:Int,grows:Bool=false)->Bool {
    guard let r=renaming,r.key==key,r.window==drawing else {return false}
    // Under an icon it gets as wide as the name, up to twice the place.
    let w=grows ? min(place.w*2,max(place.w,gpu.measure(r.entry.value,size)+14)):place.w
    let b=Box(max(4,min(width-4-w,place.cx-w/2)),place.y,w,place.h)
    field=b;fieldSize=size
    let draw={
        gpu.rect(b,colors.field.rgb,3)
        gpu.outline(b.inset(-1),4,tint);gpu.outline(b.inset(-2),5,tint,0.5)
        shownFrom=drawEntry(r.entry,b.inset(1),size,active:true)
    }
    if grows {wideField=draw} else {draw()}
    return true
}
/// The text of a field with its selection and cursor. It moves so far to the left that the cursor is always in sight.
@discardableResult func drawEntry(_ entry:NameEntry,_ b:Box,_ size:Int,active:Bool)->Int {
    func width(_ n:Int)->Int {gpu.measure(String(entry.value.prefix(n)),size)}
    let at=width(entry.caret),from=max(0,at-(b.w-8)),x=b.x+3-from
    gpu.clipped(b) {
        if active && !entry.range.isEmpty {gpu.rect(Box(x+width(entry.range.lowerBound),b.cy-size/2-3,width(entry.range.upperBound)-width(entry.range.lowerBound),size+6),tint,2,0.4)}
        gpu.text(entry.value,x,b.cy,size,ink)
        if active && entry.range.isEmpty {gpu.rect(Box(x+at,b.cy-size/2-2,1,size+4),tint)}
    }
    return from
}
