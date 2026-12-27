import FoundationEssentials
import PacificNativeKit
import Glibc

struct PDFView:Decodable {
    var first=0,sizes=[[Int]](),spread=false,marks=[Int]()
    var hits=[[Double]](),focus:[Double]?,match = -1,total=0,scanned=0,text=""
}

final class PDFReader {
    enum Panel {case none,find,ocr,markup,print,more,marks,jump}
    var view=PDFView(),at=0,count=0,undo=false,size=(0,0)
    var panel=Panel.none,entry=NameEntry(""),searched="",tool="highlight",busy=false
    var hint="" {didSet {hintEnds=frame_time()+3}}
    var hintEnds=0.0,hoverAt=0.0
    var wide=false,offset=0,overflow=0,reveal=false,bookmarkTop=0
    var hover:(Box,String)?,dragBox:Box?,release:(()->Void)?
    var operation="",scanPage=0,scanAll=false
    var loaded:Bool {count>0}
    var writing:Bool {["mark","left","right","undo","earlier","later","remove","export","print"].contains(operation)}
    var previous:Bool {view.first>0}
    var next:Bool {view.first+view.sizes.count<count}
    var typing:Bool {panel == .find || panel == .jump || panel == .print || (panel == .markup && tool=="note")}
    var searchVisible:Bool {panel == .find && !searched.isEmpty && entry.value==searched}
    func send(_ packet:String) {
        guard loaded,!busy else {return}
        operation=String(packet.prefix{$0 != "\t"})
        busy=true;hint=""
        requestDocument(packet)
    }
    func saveAction(_ waiting:Bool)->(label:String,run:()->Void)? {
        guard loaded,panel != .print else {return nil}
        return ("Save a Copy",{if !waiting {self.send("export")}})
    }
    func saved(_ path:String) {
        panel = .none
        hint="Saved in Documents  ·  "+NativeVolume.name(path)
    }
    func receive(_ row:[String])->Bool {
        busy=false
        let op=row[1]
        guard let data=try? Data(contentsOf:URL(fileURLWithPath:"/run/documents/view.json")),
              let state=try? JSONDecoder().decode(PDFView.self,from:data),
              (1...2).contains(state.sizes.count),state.sizes.allSatisfy({$0.count==2 && $0.allSatisfy{(1...2201).contains($0)}}) else {return false}
        let changed=state.first != view.first || state.spread != view.spread || !loaded || writing
        count=Int(row[2]) ?? 0;at=Int(row[3]) ?? 0;undo=row[4]=="1";view=state
        if changed {
            size=gpu.loadDocumentPage()
            if op != "mark" {offset=0}
        }
        if ["find","forward","back"].contains(op) {reveal=true}
        if op=="bookmark" {hint=view.marks.contains(at) ? "Bookmarked page \(at+1)":"Bookmark removed"}
        if op=="ocr" {
            if scanAll && scanPage+1<count && overlay=="document" {
                scanPage+=1;send("ocr\t\(scanPage)")
            } else {
                hint=scanAll ? "OCR complete  ·  \(count) pages":view.text.isEmpty ? "No text detected on this page":"Text recognized  ·  Use Find to search"
                stopScan()
            }
        }
        if writing || op=="ocr" {searched=""}
        return true
    }
    func stopScan() {scanAll=false}
    func open(_ target:Panel) {
        guard !busy else {return}
        cancelMark()
        panel=panel==target ? .none:target
        hint=""
        switch panel {
        case .find:entry=NameEntry(searched)
        case .jump:entry=NameEntry(String(at+1))
        case .print:entry=NameEntry(count==1 ? "1":"1-\(count)")
        case .marks:bookmarkTop=0
        default:entry=NameEntry("")
        }
    }
    func find(_ reverse:Bool=false) {
        if searchVisible && view.total>0 {send(reverse ? "back":"forward");return}
        guard entry.value.contains(where:{!$0.isWhitespace}) else {hint="Enter text to find";return}
        searched=entry.value;send("find\t"+searched)
    }
    func applyEntry() {
        switch panel {
        case .find:find(shift_pressed() != 0)
        case .jump:
            guard let n=Int(entry.value),(1...count).contains(n) else {hint="Choose a page from 1 to \(count)";return}
            panel = .none;send("goto\t\(n-1)")
        case .print:
            let parts=entry.value.filter{!$0.isWhitespace}.split(separator:"-",omittingEmptySubsequences:false)
            guard parts.count<=2,let first=Int(parts.first ?? ""),let last=Int(parts.last ?? ""),
                  first>=1,first<=last,last<=count else {hint="Enter one page or a range from 1 to \(count)";return}
            send("print\t\(first-1)\t\(last-1)")
        default:break
        }
    }
    func key(_ key:Int32,_ code:Int32,_ command:Bool,_ waiting:Bool)->Bool {
        if key==0xff1b {
            if release != nil {cancelMark();return true}
            if scanAll {stopScan();return true}
            if panel != .none {panel = .none;hint="";return true}
            return false
        }
        if command && key==119 {return false}
        if waiting || !loaded {return typing || key != 32}
        if release != nil {return true}
        if command {
            switch key {
            case 102:if panel == .find {entry.selected=true} else {open(.find)}
            case 103:if panel == .find {find(shift_pressed() != 0)}
            case 112:open(.print)
            case 100:send("bookmark")
            case 115:send("export")
            case 122:if undo {send("undo")}
            case 114:send(shift_pressed() != 0 ? "left":"right")
            default:break
            }
            if [102,103,112,100,115,122,114].contains(key) {return true}
        }
        if typing {
            var held=command && key==118 ? pasteboard:""
            let step=entry.press(key,code,command:command,shift:shift_pressed() != 0,clipboard:&held)
            if command && (key==99 || key==120) && !held.isEmpty {pasteboard=held}
            if step == .accept {applyEntry()}
            if step == .cancel {open(.none)}
            return true
        }
        if command {return true}
        switch key {
        case 0xff51,0xff55:if previous {send("prev")}
        case 0xff53,0xff56:if next {send("next")}
        case 0xff50:send("goto\t0")
        case 0xff57:send("goto\t\(count-1)")
        default:return false
        }
        return true
    }
    func scroll(_ step:Int,_ waiting:Bool) {
        guard !waiting,release==nil else {return}
        if overflow==0 {
            if step>0 && next {send("next")} else if step<0 && previous {send("prev")}
        } else {offset=max(0,min(overflow,offset+step*64))}
    }
    func cancelMark() {
        if release != nil {slide=nil}
        release=nil;dragBox=nil
    }
    func lift() {
        let end=release
        release=nil;end?();dragBox=nil
    }
    func mark(_ box:Box,_ index:Int) {
        let x0=pointerX,y0=pointerY,kind=tool
        func packet(_ r:Box,_ suffix:String="")->String {
            let args=[r.x-box.x,r.y-box.y,r.w,r.h].enumerated().map{String(Double($0.element)/Double($0.offset%2==0 ? box.w:box.h))}
            return "mark\t\(index)\t"+kind+"\t"+args.joined(separator:"\t")+suffix
        }
        if kind=="note" {
            guard entry.value.contains(where:{!$0.isWhitespace}) else {hint="Type a note first, then click the page";return}
            send(packet(Box(x0,y0,0,0),"\t"+entry.value));return
        }
        slide={ [weak self] x in
            let x1=min(box.right,max(box.x,x)),y1=min(box.bottom,max(box.y,pointerY))
            self?.dragBox=Box(min(x0,x1),min(y0,y1),abs(x1-x0),abs(y1-y0))
        }
        release={ [weak self] in
            guard let r=self?.dragBox,r.w>2,r.h>2 else {return}
            self?.send(packet(r))
        }
    }
}
