// The panel that shows a file without opening it.
import PacificNativeKit
import FoundationEssentials
import Glibc

var quickMarkdown:MarkdownReader?
var quickKey="",quickRows=[String](),quickScroll=0,quickMax=0
var quickTable:QuickTable?
func quickLook(_ key:String,stepping:Bool=false) {
    if sonyRaw(key),otherPicture(key)==nil {fetchOther(key,open:false,from:stepping ? quickKey:nil);return}
    if previewPhoto(key) && localPhotos[key]==nil {previewFile(photoPath(key));return}
    if NativeVolume.paper(key) && canPreview(key) {openPaper(key);return}
    if isOtherFile(key),otherText(key)==nil,otherPicture(key)==nil {fetchOther(key,open:false,from:stepping ? quickKey:nil);return}
    if htmlName(key) {editDocument(key);return}
    quickMarkdown=nil;quickTable=nil
    if overlay != "quick" || stepping {quickWhole=true}
    if localPhotos[key] != nil || imageID(key) != nil {
        quickPictures=QuickPictures(key);picturesChanged=false
        if stepping {
            if isFinder(page),let row=shownKeys.firstIndex(of:key) {
                selectedItem=key;revealFinderRow(row)
            } else if page.isEmpty && desktopRows.contains(key) {selectedItem=key}
        }
        quickKey=key;overlay="quick";dirty();return
    }
    quickPictures=nil
    guard let text=documentText(key) else {complain("No text preview available.");return}
    quickKey=key;quickScroll=0;quickRows=[]
    quickTable=DelimitedTable(text,extension:ending(key)).map(QuickTable.init)
    if quickTable != nil {overlay="quick";dirty();return}
    if Markdown.matches(itemTitle(key)) {quickMarkdown=MarkdownReader();quickRows=[text];overlay="quick";dirty();return}
    let columns=max(18,(min(width-40,680)-60)/10)
    for part in text.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline}) {
        var span=part.split(separator:"\t",omittingEmptySubsequences:false).joined(separator:"    ")[...]
        repeat {
            quickRows.append(String(span.prefix(columns)))
            span=span.dropFirst(columns)
        } while !span.isEmpty
    }
    overlay="quick";dirty()
}
// Resolve the current view only when the picture changes. Hidden Finder windows have their own order.
private struct QuickPictures {
    let keys:[String],index:Int
    init?(_ key:String) {
        let rows:[String]
        if isFinder(page),shownKeys.contains(key) {rows=shownKeys}
        else if page.isEmpty,desktopRows.contains(key) {rows=desktopRows}
        else if imageID(key) != nil {rows=contents("Wallpapers").map{$0.0}}
        else {
            let path=NativeVolume.parent(String(key.dropFirst(6)))
            let folder=OtherPlace.has(path) && OtherPlace.folders.contains(OtherPlace.inner(path)) ? OtherPlace.inner(path):path
            rows=dockFolderOrder(folder) ?? contents(folder).map{$0.0}
        }
        keys=rows.filter{localPhotos[$0] != nil || imageID($0) != nil || sonyRaw($0) || (isOtherFile($0) && NativeVolume.image($0) && canPreview($0))}
        guard keys.count>1,let i=keys.firstIndex(of:key) else {return nil}
        index=i
    }
    func draw(_ body:Box,in frame:Box) {
        // A separate hit makes entering or leaving the strip redraw even when the whole photo is draggable.
        let reveal=body.child(0,body.h-62,body.w,62)
        guard button(reveal,{if !compactFrames {beginQuickDrag(frame)}}) else {return}
        let count=keys.count,w=count<100 ? 144:count<1000 ? 164:188
        let bar=Box(body.cx-w/2,body.bottom-47,w,34)
        button(bar){}
        gpu.rect(bar,0x202125,17,0.91)
        gpu.outline(bar,17,0xffffff,0.16)
        gpu.controlLabel("\(index+1) of \(count)",bar,13,0xffffff)
        for step in [-1,1] {
            let b=bar.child(step<0 ? 0:w-42,0,42,bar.h)
            let enabled=keys.indices.contains(index+step)
            let over=enabled && button(b){stepQuickLook(step)}
            if over {gpu.rect(Box(b.cx-14,b.cy-14,28,28),tint,14)}
            gpu.icon(step<0 ? "pk-back":"pk-forward",b.cx,b.cy,19,0xffffff,enabled ? 1:0.3)
        }
    }
}
private var quickPictures:QuickPictures?,picturesChanged=false
func invalidateQuickPictures() {picturesChanged=true}
func stepQuickLook(_ step:Int) {
    if let quickPictures {
        let next=quickPictures.index+step
        if quickPictures.keys.indices.contains(next) {quickLook(quickPictures.keys[next],stepping:true)}
    } else if imageID(quickKey)==nil && localPhotos[quickKey]==nil {
        let documents=shownKeys.filter(canPreview)
        guard let i=documents.firstIndex(of:quickKey),documents.indices.contains(i+step) else {return}
        selectedItem=documents[i+step]
        quickLook(selectedItem)
    }
}
private var opensInPreview:Bool { !isOtherFile(quickKey) && quickKey.hasPrefix("local:") && localPhotos[quickKey] != nil}
func openPreviewItem() {
    if packageMember(quickKey) {overlay="";return}
    if let quickTable,quickTable.selected != nil {quickTable.beginEdit();return}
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
    button(compactFrames ? b.child(0,0,b.w,DiminutiveTitleBar.height):b){beginQuickDrag(b)}
}
private func beginQuickDrag(_ b:Box) {
    let x0=pointerX-b.x,y0=pointerY-b.y
    slide={_ in
        quickShift=(pointerX-x0-(width-b.w)/2,pointerY-y0-(height-b.h)/2)
        let held=quickFrame(b.w,b.h)
        quickShift=(held.x-(width-b.w)/2,held.y-(height-b.h)/2)
    }
}
private var quickImage:Int? {imageID(quickKey) ?? localPhotos[quickKey]}
private var copyPictureItem:MenuItem {
    let index=quickImage
    return MenuItem("Copy","⌘C",enabled:!copyingPicture && index.map(gpu.previewReady)==true) {
        guard !copyingPicture,let index,index==quickImage,gpu.previewReady(index) else {return}
        copyPicture(index,path:photoPath(quickKey))
    }
}
func quickCopy() -> Bool {
    guard quickImage != nil else {return false}
    let copy=copyPictureItem
    if copy.enabled {copy.action()} else {beep()}
    return true
}
func quickContext(_ x:Int,_ y:Int) {
    guard let index=quickImage,pictureFrame(index).has(x,y) else {return}
    titlePopup(Box(x,y,1,1),[copyPictureItem,.divider,MenuItem("Get Info","⌘I"){inspect(quickKey)}])
}
private func pictureFrame(_ image:Int)->Box {
    let bounds=Box(0,0,min(width-62,920),min(height-78,656))
    let canvas=borderless ? bounds:DiminutiveTitleBar.content(bounds)
    // Gallery thumbnails are widescreen until the full image reports its dimensions.
    guard let aspect=gpu.previewAspect(image) ?? (imageID(quickKey) != nil ? 16.0/9:nil) else {return quickFrame(bounds.w,bounds.h)}
    let photo=PreviewLayout.shaped(canvas,aspect,1,borderless:true)
    return quickFrame(photo.w+bounds.w-canvas.w,photo.h+bounds.h-canvas.h)
}
func quickView() {
    let image=quickImage
    // Shared items can arrive after the panel opens. Finder draws the updated rows before this overlay.
    if picturesChanged {
        picturesChanged=false
        quickPictures=image==nil ? nil:QuickPictures(quickKey)
    }
    let b=image.map(pictureFrame) ?? quickFrame(min(width-40,quickTable==nil ? 680:1040),min(height-68,quickTable?.height ?? 510))
    let label=packageMember(quickKey) ? "Done":quickTable?.selected != nil ? "Edit Cell":image==nil ? (NativeVolume.previewOnly(quickKey) ? "Edit a Copy":"Open in Editor"):opensInPreview ? "Edit Image":localPhotos[quickKey] != nil ? "Edit a Copy":"Open in Pictures"
    titleShadow(b,DiminutiveTitleBar.corner)
    if let image,borderless {
        gpu.paint(b,colors.line,DiminutiveTitleBar.corner)
        gpu.fullPreview(image,b,path:photoPath(quickKey),corner:DiminutiveTitleBar.corner,sized:true)
        quickPictures?.draw(b,in:b)
        if !showViewerControls(b) {return}
    }
    defer {if overlay=="quick",outsideFront==nil {activeWindowStroke(b,DiminutiveTitleBar.corner)}}
    quickGrab(b)
    var tools=[TitleTool]()
    if image != nil && localPhotos[quickKey] != nil {
        tools.append(TitleTool("pk-fine-look-turn","Rotate Left"){_ in editImage(quickKey,.rotate)})
        tools.append(TitleTool("pk-fine-look-edit","Adjust Image"){_ in editImage(quickKey,.edit)})
    }
    if compactFrames && !packageMember(quickKey) {
        if image != nil {tools.append(TitleTool("pk-screen","Borderless",selected:borderless){_ in toggleBorderless()})}
        tools.append(TitleTool("pk-fine-look-share","Share"){r in titlePopup(r,[
            MenuItem("Email…"){shareFile(quickKey,itemTitle(quickKey))},.divider,
            image != nil ? copyPictureItem:MenuItem("Copy Name"){pasteboard=itemTitle(quickKey)},
            MenuItem("Copy Path",enabled:quickKey.hasPrefix("local:")){pasteboard=String(quickKey.dropFirst(6))}])})
        tools.append(TitleTool("pk-ring-info","Get Info"){_ in inspect(quickKey)})
    }
    let floating=borderless && image != nil
    let body=DiminutiveTitleBar.draw(b,itemTitle(quickKey),close:{overlay=""},tools:tools,action:(label,openPreviewItem),background:image==nil ? colors.pane:colors.line,overlayContent:floating)
    if floating {return}
    if let image {
        gpu.fullPreview(image,body,path:photoPath(quickKey),corner:DiminutiveTitleBar.inner,sized:true)
        quickPictures?.draw(body,in:b)
        return
    }
    if let quickTable {quickTable.draw(body.inset(10));return}
    if let reader=quickMarkdown {reader.draw(body,0){quickRows.first ?? ""};return}
    let text=body.inset(18),count=max(1,text.h/21)
    quickMax=max(0,quickRows.count-count)
    quickScroll=min(quickScroll,quickMax)
    for (i,row) in quickRows.dropFirst(quickScroll).prefix(count).enumerated() {
        gpu.text(row,text.x,text.y+10+i*21,14,ink,limit:text.w)
    }
}
