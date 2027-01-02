import Glibc
import PacificNativeKit

var titleTheme:TitleBarTheme?,windowControls=WindowControls.monochrome
var compactFrames:Bool {titleTheme != nil}
var titleMenuItems=[MenuItem]()
private var focusedControl:Int?
private var hiddenSides=Set<String>()
func sideHidden(_ id:String)->Bool {compactFrames && hiddenSides.contains(id)}
func toggleSide(_ id:String) {
    if !hiddenSides.insert(id).inserted {hiddenSides.remove(id)}
    else if id=="settings" && focusField=="panes" {endSettingsSearch()}
}

func activeWindowStroke(_ b:Box,_ radius:Int) {
    guard frameAppearance.strokeEnabled else {return}
    gpu.outline(b,radius,frameAppearance.strokeColor)
}

func titleShadow(_ b:Box,_ radius:Int,active:Bool=true) {
    // Padding, blur width and vertical offset are logical points, scaled with the window.
    let pad=active ? 40:24
    let opacity:Float=active ? (dark ? 0.34:0.24):(dark ? 0.18:0.12)
    gpu.rect(b.inset(-pad),0,radius,opacity,-5,V(Float(pad),Float(pad),active ? 11:6,active ? 8:3))
}

func windowControlsFor(_ id:String,option:Bool)->[FrameAction?] {
    let flexible=id != "about" && (id != "math" || calculatorGraph)
    return [.close,id=="about" ? nil:.minimize,
            FrameAction.expansion(fullScreen:flexible && !isSticky(id),inFullScreen:isFull(id),
                                  zoomable:flexible,zoomed:isTiled(id) || stickies[id]?.smaller != nil,option:option)]
}
private func runFrameAction(_ action:FrameAction,_ id:String) {
    focusedControl=nil
    switch action {
    case .close:closePage(id)
    case .minimize:closePage(id,true)
    case .enter,.exit:toggleFull(id)
    case .zoom,.restore:zoom(id)
    }
    dirty()
}
func leaveTitleControls() {focusedControl=nil}
func titleKey(_ key:Int32)->Bool {
    guard compactFrames,!page.isEmpty,overlay.isEmpty,!asking,pending==nil else {return false}
    let actions=windowControlsFor(page,option:terminal_modifiers()&2 != 0)
    if key==0xff1b,focusedControl==nil,isFull(page),focusField != "panes",focusField != "playerSearch" {
        runFrameAction(.exit,page);return true
    }
    if key==0xffc3 {leaveControls();focusedControl=focusedControl==nil ? 0:nil;dirty();return true} // F6
    guard var i=focusedControl else {return false}
    switch key {
    case 0xff1b:focusedControl=nil
    case 0xff51,0xff53,0xff09,0xfe20:
        let step=key==0xff51 || key==0xfe20 || shift_pressed() != 0 ? 2:1
        repeat {i=(i+step)%3} while actions[i]==nil
        focusedControl=i
    case 0xff0d,32:if let action=actions[i] {runFrameAction(action,page)}
    default:return false
    }
    dirty();return true
}
func titlePopup(_ box:Box,_ items:[MenuItem],trailing:Bool=false) {
    titleMenuItems=items
    popup("titleActions",trailing ? box.right:box.x,box.bottom+3,trailing:trailing)
}
func titleMarks(_ theme:TitleBarTheme,_ bar:DiminutiveTitleBar,_ controls:WindowControls,_ active:Bool,
                _ actions:[FrameAction?],_ focus:Int?=nil,style appearance:FrameAppearance=frameAppearance,settings:[String:String]=prefs,run:((Int)->Void)?=nil)->String? {
    let boxes=[bar.close,bar.minimize!,bar.zoom!]
    let contrast=on("contrast"),hover=run != nil && boxes.contains{$0.has(pointerX,pointerY)}
    let style:WindowControls=hover || focus != nil ? .color:active ? controls:.monochrome
    let bright=MenuColors.luminance(appearance.material.text)>0.5
    let name=theme.frame(dark:dark,contrast:contrast,controls:style,foreground:appearance.shade==0 ? nil:bright)
    var label:String?
    for (i,box) in boxes.enumerated() {
        let enabled=actions[i] != nil
        if let run {
            // Disabled slots also exclude the drag region.
            button(box){if enabled {run(i)}}
        }
        if focus==i {
            gpu.outline(box.inset(1),12,theme.primary)
            label=actions[i]?.rawValue
        }
        let marked=hover || focus != nil || contrast || style == .monochrome
        let mode = !marked ? "idle":actions[i] == .restore || actions[i] == .exit ? "restore":"marked"
        let alpha:Float = !enabled ? 0.31:active || hover || contrast ? 1:0.58
        // Always reveal the standard action marks on hover or keyboard focus.
        if !hover && focus==nil && !contrast && drawBarIcon(settings[controlIconKey(i)],box,appearance.material.tools,size:appearance.buttonSize,alpha:alpha) {continue}
        gpu.frameMark(name+"-"+String(i)+"-"+mode,box,alpha,scale:appearance.buttonScale)
    }
    return label
}

struct WindowHeader {
    var title:String
    var tools:[TitleTool]=[]
    var action:(String,()->Void)?
    func draw(_ frame:Box,_ theme:TitleBarTheme,id:String?,close:(()->Void)?=nil,tiled:Bool=false,active:Bool=true,rim:Color?=nil) {
        let search=id=="settings" ? nil:id.flatMap(titleSearchField).flatMap{field in id==page && focusField==field ? field:nil}
        let reserve=search==nil ? 0:min(218,max(85,frame.w-155))
        var tools=orderedTools(self.tools,id).filter{search==nil || $0.symbol != "pk-search"}
        let bounds=frame.child(0,0,frame.w-reserve,frame.h)
        func layout()->DiminutiveTitleBar {
            frameAppearance.titleBar(bounds,tools:tools.count,actionWidth:action.map{gpu.measure($0.0,11,face:.semibold)})
        }
        var bar=layout(),middle:(tool:TitleTool,box:Box)?
        func icon(_ tool:TitleTool)->String? {
            guard let id,!tool.label.isEmpty else {return nil}
            return prefs[toolIconKey(appID(id),tool.label)]
        }
        if let i=tools.firstIndex(where:{!$0.caption.isEmpty && !hasBarIcon(icon($0))}) {
            let all=(tools,bar),tool=tools.remove(at:i)
            bar=layout()
            let from=bar.title.x+gpu.measure(title,12,face:.bold)+12
            if bar.tools.count==tools.count,let box=DiminutiveTitleBar.centered(frame,captionWidth(tool.caption),captionHeight,cy:bar.title.cy,from:from,to:bar.title.right-6) {
                middle=(tool,id=="settings" && pane=="network" ? box.offset(bar.title.right-6-box.right,0):box)
            } else {(tools,bar)=all}
        }
        let m=frameAppearance.material,contrast=on("contrast")
        gpu.titleMaterial(frame,tiled ? 0:DiminutiveTitleBar.corner,theme,rim:rim)
        let actions:[FrameAction?]=id.map{windowControlsFor($0,option:terminal_modifiers()&2 != 0)} ?? [.close,nil,nil]
        let focus=id==page && overlay.isEmpty && !asking ? focusedControl:nil
        let label=titleMarks(theme,bar,windowControls,active,actions,focus){i in
            guard let id else {if i==0 {close?()};return}
            if let action=windowControlsFor(id,option:terminal_modifiers()&2 != 0)[i] {runFrameAction(action,id)}
        }
        let t=bar.title
        gpu.text(gpu.fittedMiddle(label ?? title,t.w,12,face:.bold),t.x,t.cy,12,m.text,limit:t.w,alpha:active || contrast ? 1:0.7,face:.bold)
        var visible=tools
        if bar.tools.count<tools.count && !bar.tools.isEmpty {
            let first=bar.tools.count-1
            let hidden=Array(tools.dropFirst(first))
            visible=Array(tools.prefix(first))+[TitleTool("pk-ellipsis","More tools"){box in
                titlePopup(box,hidden.map{tool in MenuItem(tool.label,enabled:tool.enabled,checked:tool.selected){tool.run(box)}},trailing:true)
            }]
        }
        for (tool,box) in zip(visible,bar.tools.reversed()) {
            let hover=tool.register(box)
            let alpha:Float = !tool.enabled ? 0.32:active || hover || contrast || tool.selected ? 1:0.62
            let custom=icon(tool)
            if let paint=tool.paint,!hasBarIcon(custom) {paint(box,hover && tool.enabled,alpha);continue}
            // The bar can have the theme's own colour, where an icon in that colour fades. A frame marks the choice instead.
            if tool.selected {
                let mark=Box(box.cx-13,box.cy-11,26,22)
                gpu.rect(mark,m.tools,6,hover && tool.enabled ? 0.16:0.08)
                gpu.outline(mark,6,m.tools,contrast ? 1:0.7)
            } else if hover && tool.enabled {gpu.rect(Box(box.cx-10,box.cy-10,20,20),m.tools,10,0.10)}
            let color=tool.symbol=="pk-ring-stop" ? 0xda3531:m.tools
            if drawBarIcon(custom,box,m.tools,size:17,alpha:alpha) {continue}
            if tool.symbol=="pk-ellipsis" {
                for dx in [-4,0,4] {gpu.rect(Box(box.cx+dx-1,box.cy-1,2,2),color,1,alpha)}
            } else {gpu.icon(tool.symbol,box.cx,box.cy,tool.symbol.hasPrefix("pk-fine-") ? 20:14,color,alpha)}
        }
        if let middle {captionButton(middle.box,middle.tool,active || contrast ? 1:0.7)}
        if let search {
            let field=frame.child(frame.w-reserve-3,4,reserve-6,23)
            gpu.paint(field,colors.field,6)
            searchBox(field,search,search=="terminalFind" ? "Find on screen":"Search")
        }
        if let action,let pill=bar.action,let hit=bar.actionHit {
            let over=windowTool(hit,"action."+action.0,action.0,action.1)
            gpu.rect(pill,theme.primary,10)
            if over {gpu.rect(pill,0,10,0.1)}
            gpu.controlLabel(gpu.fitted(action.0,pill.w-12,11,face:.semibold),pill,11,0xffffff,face:.semibold)
        }
    }
}

var borderless:Bool {compactFrames && prefs["frame.borderless"]=="1"}
func toggleBorderless() {toggle("frame.borderless")}
func showViewerControls(_ frame:Box)->Bool {
    !borderless || focusedControl != nil || frame.child(0,0,frame.w,DiminutiveTitleBar.height+5).has(pointerX,pointerY)
}
