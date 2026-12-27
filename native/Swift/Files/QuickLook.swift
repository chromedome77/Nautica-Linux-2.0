// The panel that shows a file without opening it.
import PacificNativeKit
import FoundationEssentials
import Glibc

var quickKey="",quickRows=[String](),quickScroll=0,quickMax=0
func quickLook(_ key:String) {
    if NativeVolume.paper(key) && canPreview(key) {openPaper(key);return}
    if isOtherFile(key),otherText(key)==nil,otherPicture(key)==nil {fetchOther(key,open:false);return}
    if htmlName(key) {editDocument(key);return}
    if overlay != "quick" {quickWhole=true}
    if localPhotos[key] != nil || imageID(key) != nil {quickKey=key;overlay="quick";dirty();return}
    guard let text=documentText(key) else {complain("No text preview available.");return}
    quickKey=key;quickScroll=0;quickRows=[]
    let columns=max(18,(min(width-40,680)-60)/10)
    for part in text.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}) {
        var span=part[...]
        repeat {
            quickRows.append(String(span.prefix(columns)))
            span=span.dropFirst(columns)
        } while !span.isEmpty
    }
    overlay="quick";dirty()
}
private var opensInPreview:Bool { !isOtherFile(quickKey) && quickKey.hasPrefix("local:") && localPhotos[quickKey] != nil}
func openPreviewItem() {
    overlay=""
    if localPhotos[quickKey] != nil {editImage(quickKey,.edit);return}
    if let i=imageID(quickKey) {pickedPhoto=i;album=artwork[i].group;openPage("pictures")}
    else {editDocument(quickKey)}
}
/// How far the Quick Look panel was dragged from the middle of the screen. It stays there for the next file.
func resetQuickFrame() {quickWhole=true}
private var quickShift=(x:0,y:0),quickWhole=false
/// The panel's frame. Its bar always stays within reach, also after the screen has become smaller.
func quickFrame(_ w:Int,_ h:Int)->Box {
    let x=(width-w)/2,y=(height-h)/2,reach=160,bar=DiminutiveTitleBar.height
    // Opened anew, it is all on the screen, wherever it was pushed before.
    if quickWhole {
        quickWhole=false
        quickShift=(max(-x,min(x,quickShift.x)),max(min(0,Metric.barHeight-y),min(y,quickShift.y)))
    }
    return Box(max(reach-w,min(width-reach,x+quickShift.x)),max(min(y,Metric.barHeight),min(height-bar,y+quickShift.y)),w,h)
}
/// Keep the whole panel as the reference even when only the title can drag.
func quickGrab(_ b:Box) {
    button(compactFrames ? b.child(0,0,b.w,DiminutiveTitleBar.height):b){
        let x0=pointerX-b.x,y0=pointerY-b.y
        slide={_ in
            quickShift=(pointerX-x0-(width-b.w)/2,pointerY-y0-(height-b.h)/2)
            let held=quickFrame(b.w,b.h)
            quickShift=(held.x-(width-b.w)/2,held.y-(height-b.h)/2)
        }
    }
}
func quickView() {
    let image=imageID(quickKey) ?? localPhotos[quickKey]
    let b=image==nil ? quickFrame(min(width-40,680),min(height-68,510)):quickFrame(min(width-62,920),min(height-78,656))
    let label=image==nil ? "Open in TextEdit":opensInPreview ? "Edit Image":localPhotos[quickKey] != nil ? "Edit a Copy":"Open in Pictures"
    titleShadow(b,DiminutiveTitleBar.corner)
    if let image,borderless {
        gpu.paint(b,colors.pane,DiminutiveTitleBar.corner)
        gpu.fullPreview(image,b,path:photoPath(quickKey),corner:DiminutiveTitleBar.corner)
        if !showViewerControls(b) {return}
    }
    defer {if outsideFront==nil {activeWindowStroke(b,DiminutiveTitleBar.corner)}}
    quickGrab(b)
    var tools=[TitleTool]()
    if image != nil && localPhotos[quickKey] != nil {
        tools.append(TitleTool("pk-fine-look-turn","Rotate Left"){_ in editImage(quickKey,.rotate)})
        tools.append(TitleTool("pk-fine-look-edit","Adjust Image"){_ in editImage(quickKey,.edit)})
    }
    if compactFrames {
        if image != nil {tools.append(TitleTool("pk-screen","Borderless",selected:borderless){_ in toggleBorderless()})}
        tools.append(TitleTool("pk-fine-look-share","Share"){r in titlePopup(r,[
            MenuItem("Email…"){shareFile(quickKey,itemTitle(quickKey))},.divider,
            MenuItem("Copy Name"){pasteboard=itemTitle(quickKey)},
            MenuItem("Copy Path",enabled:quickKey.hasPrefix("local:")){pasteboard=photoPath(quickKey)}])})
        tools.append(TitleTool("pk-ring-info","Get Info"){_ in inspect(quickKey)})
    }
    if let theme=titleTheme,borderless,image != nil {
        WindowHeader(title:itemTitle(quickKey),tools:tools.reversed(),action:(label,openPreviewItem)).draw(b,theme,id:nil,close:{overlay=""})
        return
    }
    let body=DiminutiveTitleBar.draw(b,itemTitle(quickKey),close:{overlay=""},tools:tools,action:(label,openPreviewItem),background:colors.pane)
    if let image {
        gpu.fullPreview(image,body,path:photoPath(quickKey),corner:DiminutiveTitleBar.inner)
        return
    }
    let text=body.inset(18),count=max(1,text.h/21)
    quickMax=max(0,quickRows.count-count)
    quickScroll=min(quickScroll,quickMax)
    for (i,row) in quickRows.dropFirst(quickScroll).prefix(count).enumerated() {
        gpu.text(row,text.x,text.y+10+i*21,14,ink,limit:text.w)
    }
}
