import PacificNativeKit
import FoundationEssentials
import Glibc

enum FigureStyle:String,CaseIterable {
    case image,cartoon,diagram,plot
    var title:String {
        switch self {
        case .image:return "Illustration"
        case .cartoon:return "Cartoon"
        case .diagram:return "Diagram"
        case .plot:return "Academic graph"
        }
    }
    var command:String {"/"+rawValue}
    static func parse(_ text:String)->(FigureStyle,String)? {
        let word=text.prefix{!$0.isWhitespace}
        guard word.first=="/",let style=Self(rawValue:word.dropFirst().lowercased()) else {return nil}
        return (style,String(text.dropFirst(word.count).drop(while:{$0.isWhitespace})))
    }
}

private(set) var currentFigure:AnswerFigure?
func clearFigure() {
    currentFigure=nil
    if stack.contains("aifigure") || stashed.contains("aifigure") {closePage("aifigure")}
}

final class AnswerFigure {
    let title:String
    private let path:String,table:String,note:Editor
    private var saved:String?,showText:Bool
    init?(_ token:String?,_ title:String?,_ explanation:String?,_ table:String?) {
        guard let token,token.utf8.count==24,token.allSatisfy(\.isHexDigit) else {return nil}
        path="/run/insights/"+token+".png"
        self.title=title ?? "Illustration"
        self.table=table ?? ""
        let text=explanation ?? ""
        showText = !text.isEmpty
        note=Editor(text);note.size=17
        typesetReply(note,text,15)
    }
    func open() {currentFigure=self;openPage("aifigure")}
    func scroll(_ by:Int) {
        guard showText else {return}
        note.offset=max(0,min(note.rows.count-note.visible,note.offset+by));dirty()
    }
    func key(_ key:Int32) {
        switch key {
        case 0xff1b:closePage("aifigure")
        case 0xff52,0xff54:scroll(key==0xff52 ? -1:1)
        case 0xff55,0xff56:scroll(key==0xff55 ? -note.visible:note.visible)
        case 32:if !note.saved.isEmpty {showText.toggle();dirty()}
        default:break
        }
    }
    private func picture(_ box:Box,large:Bool) {
        gpu.rect(box,ink,9,0.035)
        if access(path,R_OK) != 0 {
            gpu.text("Image preview expired.",box.cx,box.cy,13,muted,center:true)
        } else if !large || !gpu.photo(path,filling:box,corner:6) {
            if let (w,h)=gpu.photoSize(path),w>0 {gpu.photo(path,CameraLayout.fit(box,w,h),6,1)}
        }
    }
    private func saveButton(_ box:Box,primary:Bool) {
        smallButton(box,saved==nil ? "Save to Pictures":"Open Picture",enabled:saved != nil || access(path,R_OK)==0,primary:primary){
            if let saved=self.saved {quickLook("local:"+saved);return}
            let target="Pictures/"+volume.unused(self.title+".png",in:"Pictures")
            guard let data=try? Data(contentsOf:URL(filePath:self.path)),data.count<volume.free,volume.saveNew(Array(data),at:target)
            else {complain("Couldn’t save this picture.");return}
            self.saved=target;refreshNativeFiles()
            postNotice("Picture saved",target,"files")
        }
    }
    func preview(_ box:Box,large:Bool) {
        let frame=box.child(0,0,box.w,box.h-38)
        picture(frame,large:large)
        button(frame){self.open()}
        smallButton(Box(box.right-238,box.bottom-30,88,27),"Pop Out"){self.open()}
        saveButton(Box(box.right-142,box.bottom-30,142,27),primary:false)
    }
    func draw(_ b:Box) {
        if !compactFrames {gpu.text(title,b.cx,b.y+22,14,ink,true,center:true)}
        let body=b.child(0,44,b.w,b.h-96)
        gpu.paint(body,colors.pane)
        let content=body.inset(14)
        var frame=content
        if showText {
            note.area=content.inset(10);note.layout()
            let rows=min(note.rows.count,max(1,content.h/3/note.rowHeight))
            let height=rows*note.rowHeight
            note.area=Box(content.x+10,content.bottom-height-2,content.w-20,height)
            note.reveal=false
            note.drawText(focused:false,ink:ink,selected:ink,mark:Color(tint))
            if rows<note.rows.count {
                let h=max(10,height*rows/note.rows.count)
                gpu.rect(Box(content.right-5,note.area.y+(height-h)*note.offset/(note.rows.count-rows),4,h),muted,2,0.55)
            }
            frame=content.child(0,0,content.w,content.h-height-16)
        }
        picture(frame,large:page=="aifigure" && overlay.isEmpty)
        gpu.rect(Box(b.x,body.bottom,b.w,1),stroke)
        let y=b.bottom-40
        var x=b.x+14
        if !note.saved.isEmpty {
            smallButton(Box(x,y,144,28),showText ? "Hide Explanation":"Show Explanation"){self.showText.toggle();dirty()}
            x+=152
        }
        if !table.isEmpty {smallButton(Box(x,y,105,28),"Copy Data"){pasteboard=self.table}}
        smallButton(Box(b.right-240,y,76,28),"Close"){closePage("aifigure")}
        saveButton(Box(b.right-156,y,142,28),primary:true)
    }
}
