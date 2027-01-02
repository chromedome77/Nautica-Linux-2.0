import PacificNativeKit

struct TitleTool {
    let symbol:String,label:String,enabled:Bool,selected:Bool,pressable:Bool,run:(Box)->Void
    var paint:((Box,Bool,Float)->Void)?
    /// Where there is room, the tool is a button with these words in the middle of the bar.
    var caption=""
    init(_ symbol:String,_ label:String="",enabled:Bool=true,selected:Bool=false,pressable:Bool=false,_ run:@escaping (Box)->Void) {
        self.symbol=symbol;self.label=label;self.enabled=enabled;self.selected=selected;self.pressable=pressable;self.run=run
    }
    @discardableResult func register(_ box:Box)->Bool {
        windowTool(box,"tool."+label,label,enabled:enabled,checked:selected ? true:nil,pressable:pressable){run(box)}
    }
}

extension DiminutiveTitleBar {
    /// The window or overlay owns its shadow and drag region. Register them before the bar's controls.
    @discardableResult static func draw(_ b:Box,_ name:String,close:@escaping ()->Void,zoom:(()->Void)?=nil,
                                        tools:[TitleTool]=[],action:(label:String,run:()->Void)?=nil,
                                        background:Color?=nil,tiled:Bool=false,active:Bool=true,overlayContent:Bool=false)->Box {
        if let theme=titleTheme {
            let content=Self.content(b,tiled:tiled)
            if !overlayContent {gpu.paint(content,background ?? colors.pane,tiled ? 0:inner)}
            let owner=zoom==nil ? nil:drawing
            // A revealed title floats over the picture. Only a permanent frame owns the side and bottom rims.
            gpu.clipped(overlayContent ? b.child(0,0,b.w,height):b) {
                WindowHeader(title:name,tools:tools.reversed(),action:action).draw(b,theme,id:owner,close:close,tiled:tiled,active:active)
            }
            return content
        }
        let bar=Self(b,zoom:zoom != nil,tools:tools.count,actionWidth:action.map{gpu.measure($0.label,11,face:.semibold)})
        let radius=tiled ? 0:corner,blue=colors.accent("blue"),contrast=on("contrast")
        gpu.frost(b,radius)
        gpu.rect(b,colors.bar.rgb,radius,contrast ? 1:0.76)
        if !tiled && (dark || contrast) {
            gpu.outline(b,radius,0,contrast ? 0.65:0.24)
            gpu.outline(b.inset(1),radius-1,0xffffff,dark ? 0.15:0.55)
        }
        gpu.standardMaterial(b,radius)
        func icon(_ box:Box,_ tool:TitleTool) {
            let over=tool.register(box),enabled=tool.enabled,selected=tool.selected,symbol=tool.symbol
            if selected || over {
                gpu.rect(Box(box.cx-10,box.cy-10,20,20),selected ? blue:ink,10,selected ? 1:0.09)
            }
            let size=box==bar.close || box==bar.zoom ? min(24,frameAppearance.buttonSize+8):20
            gpu.icon(symbol,box.cx,box.cy,size,selected ? 0xffffff:ink,!enabled ? 0.32:over || selected || contrast ? 1:active ? 0.8:0.52)
        }
        icon(bar.close,TitleTool("pk-fine-look-close"){_ in close()})
        if let zoom,let box=bar.zoom {icon(box,TitleTool("pk-fine-look-full"){_ in zoom()})}
        for (tool,box) in zip(tools,bar.tools) {icon(box,tool)}
        let t=bar.title
        gpu.text(gpu.fittedMiddle(name,t.w,12,face:.semibold),t.x,t.cy,12,ink,limit:t.w,alpha:active ? 1:0.65,face:.semibold)
        if let action,let pill=bar.action,let hit=bar.actionHit {
            let over=windowTool(hit,"action."+action.label,action.label,action.run)
            gpu.rect(pill,blue,10,over || active ? 1:0.65)
            if over {gpu.rect(pill,0,10,0.1)}
            gpu.controlLabel(gpu.fitted(action.label,pill.w-12,11,face:.semibold),pill,11,0xffffff,face:.semibold)
        }
        if let background {gpu.paint(bar.content,background,tiled ? 0:inner)}
        return bar.content
    }
}

func floatingPanel(_ b:Box,_ position:SheetPosition,_ title:String) {
    titleShadow(b,DiminutiveTitleBar.corner)
    button(b){}
    position.handle(b,DiminutiveTitleBar.height)
    DiminutiveTitleBar.draw(b,title,close:dismissOverlay,background:colors.pane)
}
