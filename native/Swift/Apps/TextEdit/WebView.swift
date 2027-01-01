import FoundationEssentials
import PacificNativeKit

extension Editor {
    func webToggle(_ b:Box) {
        let group=b.child(b.w-186,5,174,27)
        gpu.rect(group,ink,7,0.09)
        for (i,label) in ["Web View","Code View"].enumerated() {
            let cell=group.child(2+85*i,2,85,23)
            let active=(webView != nil)==(i==0)
            if active {card(cell,5,colors.key.rgb,colors.keyline.rgb)}
            gpu.text(label,cell.cx,cell.cy,12,ink,center:true,face:active ? .semibold:.regular)
            if !active {button(cell){
                self.findBar?.dismiss();trackingText=false;self.buffer.breakGroup()
                if i==0 {self.webView=WebView(self.buffer)}
                else {self.webView=nil;self.completePage()}
                dirty()
            }}
        }
    }
}

final class WebView {
    private let buffer:TextBuffer
    private var texture:Float=0,image=(0,0),loaded=(-1,0,0),area=Box(0,0,0,0)
    private var offset=0,lastClick=(0.0,0,0)
    private var slice=WebSlice()
    private var text:WebText?
    private var target:(Int,Int,Int) {(buffer.revision,area.w,area.h)}
    private var needsSlice:Bool {loaded != target || (image.0>0 && !slice.covers(offset,area.h,image.1))}
    private var ready:Bool {!needsSlice && text?.current==true}
    private var localY:Int {offset-slice.top}
    private var overflow:Int {max(0,slice.total-area.h)}
    private var marks:UInt8 {text?.marks ?? 0}
    private var points:Int {text?.points ?? 0}
    var selected:Bool {ready && text?.selection.isEmpty==false}
    var selectable:Bool {ready && (text?.count ?? 0)>0}
    init(_ buffer:TextBuffer) {self.buffer=buffer}
    deinit {gpu.forgetWebPage(texture)}

    private func refresh() {
        let request=target
        guard needsSlice else {return}
        requestWebPage(buffer,area,offset){[weak self] result in
            guard let self,request==self.target else {return}
            self.loaded=request
            let previousTop=self.slice.top
            self.slice=result ?? WebSlice()
            self.image=result != nil ? gpu.loadWebPage(&self.texture):(0,0)
            self.offset=min(self.offset,self.overflow)
            guard self.image.0>0,let raw=try? Data(contentsOf:URL(fileURLWithPath:"/run/documents/view.json")),
                  raw.count<=8<<20,let runs=try? JSONDecoder().decode([WebText.Run].self,from:raw) else {self.text=nil;return}
            let next=WebText(runs,in:self.buffer)
            if let old=self.text,previousTop==self.slice.top,!old.selection.isEmpty {
                next.move(old.anchor);next.move(old.caret,extend:true)
                if next.selected != old.selected {next.move(0)}
            }
            self.text=next
        }
    }
    func scroll(_ dy:Int) {offset=min(overflow,max(0,offset+dy));dirty()}
    func key(_ key:Int32) {
        let shift=shift_pressed() != 0
        switch key {
        case 0xff1b:text?.move(0)
        case 0xff50:scroll(-offset)
        case 0xff57:scroll(overflow)
        case 0xff52:scroll(-48)
        case 0xff54:scroll(48)
        case 0xff55,0xff56,32:scroll((area.h-36)*(key==0xff55 || (key==32 && shift) ? -1:1))
        case 0xff51,0xff53:
            if let text,ready {
                let left=key==0xff51
                let at=shift || text.selection.isEmpty ? text.caret+(left ? -1:1):(left ? text.selection.lowerBound:text.selection.upperBound)
                text.move(at,extend:shift)
            }
        default:return
        }
        dirty()
    }
    func edit(_ label:String) {
        switch label {
        case "Undo":buffer.undo()
        case "Redo":buffer.redo()
        case "Select All":
            if let text,ready {text.move(0);text.move(text.count,extend:true)}
        case "Copy":if let text,selected {pasteboard=text.selected}
        case "Larger","Smaller","Actual Size":
            let size=label=="Actual Size" ? 16:max(6,min(144,(points>0 ? points:16)+(label=="Larger" ? 2:-2)))
            style("font-size:\(size)px")
        default:return
        }
        dirty()
    }
    private func style(_ css:String) {
        guard let text,selected else {complain("Select text on the page first.");return}
        if !text.style(css) {complain("The formatted HTML would exceed 256 KiB.")}
        dirty()
    }
    func format(_ mask:UInt8) {
        let on=marks & mask==0
        switch mask {
        case 1:style(on ? "font-weight:bold":"font-weight:normal")
        case 2:style(on ? "font-style:italic":"font-style:normal")
        case 4,8:
            let lines=["none","underline","line-through","underline line-through"]
            style("text-decoration:"+lines[Int((marks ^ mask) >> 2) & 3])
        default:break
        }
    }
    private var fonts:[MenuItem] {
        [("Sans Serif","sans-serif"),("Serif","serif"),("Monospace","monospace"),("Inter","Inter,sans-serif"),
         ("JetBrains Mono","JetBrains Mono,monospace")].map{title,font in MenuItem(title){self.style("font-family:"+font)}}
    }
    private var sizes:[MenuItem] {
        [10,12,14,16,18,20,24,28,32,36,48,64,72].map{size in
            MenuItem("\(size) px",checked:size==points){self.style("font-size:\(size)px")}
        }
    }
    private func colorsList(swatches:Bool=false)->[MenuItem] {
        [("Black","000000"),("Gray","65656a"),("White","ffffff"),("Red","d62727"),("Orange","df6500"),
         ("Green","128241"),("Blue","0064d8"),("Purple","8240bb")].map{label,rgb in
            var item=MenuItem(label){self.style("color:#"+rgb)}
            if swatches {item.swatch=Int(rgb,radix:16)}
            return item
        }
    }
    private var styles:[MenuItem] {
        ["Bold","Italic","Underline","Strikethrough"].enumerated().map{i,name in
            let mask=UInt8(1<<i)
            return MenuItem(name,["⌘B","⌘I","⌘U",""][i],enabled:selected,checked:marks & mask != 0){self.format(mask)}
        }
    }
    var items:[MenuItem] {
        commandMenu("Edit",["Select All","Copy"])+[.divider,
            MenuItem("Font",enabled:selected,children:fonts),MenuItem("Size",enabled:selected,children:sizes),
            MenuItem("Text Color",enabled:selected,children:colorsList()),.divider]+styles
    }
    func toolbar(_ b:Box) {
        let wide=b.w>=610
        var x=b.x+10
        func buttonLabel(_ title:String,_ w:Int,_ enabled:Bool,_ active:Bool=false,_ face:Typeface = .medium,
                         menu:Bool=false,_ run:@escaping (Box)->Void) {
            let r=Box(x,b.y+5,w,26)
            let hover=enabled && button(r){run(r)}
            if active || hover || menu {gpu.rect(r,active ? colors.accent("blue"):ink,6,active ? 0.18:hover ? 0.10:0.05)}
            let fg=enabled ? ink:muted
            gpu.text(title,r.cx-(menu ? 6:0),r.cy,12,fg,center:true,face:face)
            if menu {symbol("down",r.right-10,r.cy,10,fg)}
            if title=="U" || title=="S" {gpu.rect(Box(r.cx-5,r.cy+(title=="U" ? 7:0),10,1),fg)}
            x+=w+2
        }
        buttonLabel(wide ? "Select All":"All",wide ? 66:32,selectable){_ in self.edit("Select All")}
        if wide {buttonLabel("Copy",44,selected){_ in self.edit("Copy")}}
        x+=4
        buttonLabel("Font",wide ? 60:50,selected,menu:true){titlePopup($0,self.fonts)}
        let size=points>0 && points<1000 ? String(points):"Size"
        buttonLabel(size,50,selected,menu:true){titlePopup($0,self.sizes)}
        buttonLabel(wide ? "Color":"A",wide ? 62:34,selected,menu:true){titlePopup($0,self.colorsList(swatches:true))}
        x+=3
        for (i,label) in ["B","I","U","S"].enumerated() {
            let mask=UInt8(1<<i)
            buttonLabel(label,wide ? 24:17,selected,marks & mask != 0,[Typeface.bold,.italic,.medium,.medium][i]){_ in self.format(mask)}
        }
        if !selected && b.right-190-x>=116 {gpu.text("Drag to select text",x+5,b.cy,12,muted)}
    }
    private func press() {
        guard ready,let text else {return}
        let now=frame_time(),x=pointerX-area.x,y=pointerY-area.y+localY
        let word=now-lastClick.0<0.38 && abs(x-lastClick.1)<5 && abs(y-lastClick.2)<5
        lastClick=(now,x,y)
        text.point(x,y,extend:shift_pressed() != 0,word:word)
        if !word {slide={ [weak self] x in
            guard let self,self.ready else {return}
            if pointerY<self.area.y {self.scroll(-18)}
            if pointerY>=self.area.bottom {self.scroll(18)}
            text.point(x-self.area.x,pointerY-self.area.y+self.localY,extend:true)
        }}
    }
    func draw(_ b:Box) {
        area=b;refresh()
        gpu.rect(b,0xffffff)
        button(b){self.press()}
        if selectable {hits[hits.count-1].pointer="text"}
        if image.0>0 {
            offset=min(offset,overflow)
            gpu.clipped(b){
                gpu.rect(b.child(0,-localY,image.0,image.1),0xffffff,0,1,texture,V(0,0,1,1))
                if ready,let text {
                    for box in text.highlights where box.bottom>localY && box.y<localY+b.h {
                        gpu.rect(box.offset(b.x,b.y-localY),0x238bff,0,0.36)
                    }
                }
            }
            scrollIndicator(b,offset,overflow,inside:true){self.offset=$0}
        }
        if needsSlice {
            let status=b.child(b.w/2-64,b.h-44,128,30)
            gpu.rect(status,0x18181c,8,0.86)
            gpu.text("Rendering…",status.cx,status.cy,13,0xffffff,center:true)
        } else if image.0==0 {
            gpu.text("Web View is unavailable.",b.cx,b.cy-20,14,0x333338,center:true)
            smallButton(Box(b.cx-40,b.cy+3,80,28),"Retry",primary:true){self.loaded=(-1,0,0)}
        }
    }
}
