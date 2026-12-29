// The panel that shows a file without opening it.
import PacificNativeKit
import FoundationEssentials
import Glibc

var quickMarkdown:MarkdownReader?
var quickKey="",quickRows=[String](),quickScroll=0,quickMax=0
private struct QuickTable {
    let lines:[Substring],weights:[Int]
    init?(_ text:String) {
        let lines=text.split(omittingEmptySubsequences:false,whereSeparator:{$0.isNewline})
        guard let first=lines.first else {return nil}
        let n=first.split(separator:"\t",maxSplits:10,omittingEmptySubsequences:false).count
        guard (2...10).contains(n) else {return nil}
        var widths=[Int](repeating:68,count:n)
        for line in lines.prefix(40) {
            let cells=line.split(separator:"\t",maxSplits:n-1,omittingEmptySubsequences:false)
            for (i,cell) in cells.enumerated() {
                let w=gpu.measure(String(cell.prefix(40)),12,face:.medium)+20
                widths[i]=max(widths[i],min(340,w))
            }
        }
        self.lines=lines
        weights=widths
    }
    func draw(_ area:Box) {
        let n=weights.count,total=weights.reduce(0,+),count=max(1,area.h/26-1)
        quickMax=max(0,lines.count-count-1)
        quickScroll=min(quickMax,quickScroll)
        for i in 0...min(count,lines.count-1-quickScroll) {
            let index=i==0 ? 0:i+quickScroll
            let row=area.child(0,i*26,area.w,26)
            if i==0 {gpu.rect(row,tile,5)}
            else if index%2==0 {gpu.rect(row,ink,4,0.04)}
            let cells=lines[index].split(separator:"\t",maxSplits:n-1,omittingEmptySubsequences:false)
            var x=row.x
            for (j,cell) in cells.enumerated() {
                let extra=max(0,area.w-total)
                let w=weights[j]*(area.w-extra)/total+extra/n
                let value=cell.prefix(120).split(separator:"\t",omittingEmptySubsequences:false).joined(separator:"  ·  ")
                let face:Typeface=i==0 ? .semibold:.regular
                gpu.text(gpu.fitted(value,max(1,w-14),12,face:face),x+7,row.cy,12,ink,face:face)
                x+=w
            }
        }
    }
}
private var quickTable:QuickTable?
func quickLook(_ key:String,stepping:Bool=false) {
    if previewPhoto(key) && localPhotos[key]==nil {previewFile(photoPath(key));return}
    if NativeVolume.paper(key) && canPreview(key) {openPaper(key);return}
    if isOtherFile(key),otherText(key)==nil,otherPicture(key)==nil {fetchOther(key,open:false,from:stepping ? quickKey:nil);return}
    if htmlName(key) {editDocument(key);return}
    quickMarkdown=nil
    if overlay != "quick" {quickWhole=true}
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
    quickTable=ending(key)=="tsv" ? QuickTable(text):nil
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
        keys=rows.filter{localPhotos[$0] != nil || imageID($0) != nil || (isOtherFile($0) && NativeVolume.image($0) && canPreview($0))}
        guard keys.count>1,let i=keys.firstIndex(of:key) else {return nil}
        index=i
    }
    func draw(_ body:Box) {
        let count=keys.count,w=count<100 ? 144:count<1000 ? 164:188
        let bar=Box(body.cx-w/2,body.bottom-39,w,34)
        if borderless && !body.child(0,body.h-62,body.w,62).has(pointerX,pointerY) {return}
        button(bar){}
        gpu.rect(bar,0x202125,17,0.91)
        gpu.outline(bar,17,0xffffff,0.16)
        gpu.text("\(index+1) of \(count)",bar.cx,bar.cy,13,0xffffff,center:true,face:.medium)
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
    // Shared items can arrive after the panel opens. Finder draws the updated rows before this overlay.
    if picturesChanged {
        picturesChanged=false
        quickPictures=image==nil ? nil:QuickPictures(quickKey)
    }
    let b=image==nil ? quickFrame(min(width-40,quickTable==nil ? 680:1040),min(height-68,quickTable==nil ? 510:596)):quickFrame(min(width-62,920),min(height-78,656))
    let label=image==nil ? (NativeVolume.previewOnly(quickKey) ? "Edit a Copy":"Open in Editor"):opensInPreview ? "Edit Image":localPhotos[quickKey] != nil ? "Edit a Copy":"Open in Pictures"
    titleShadow(b,DiminutiveTitleBar.corner)
    if let image,borderless {
        gpu.paint(b,colors.pane,DiminutiveTitleBar.corner)
        gpu.fullPreview(image,b,path:photoPath(quickKey),corner:DiminutiveTitleBar.corner)
        quickPictures?.draw(b)
        if !showViewerControls(b) {return}
    }
    defer {if overlay=="quick",outsideFront==nil {activeWindowStroke(b,DiminutiveTitleBar.corner)}}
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
        let area=body.child(0,0,body.w,body.h-(quickPictures==nil ? 0:44))
        gpu.fullPreview(image,area,path:photoPath(quickKey),corner:DiminutiveTitleBar.inner)
        quickPictures?.draw(body)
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
