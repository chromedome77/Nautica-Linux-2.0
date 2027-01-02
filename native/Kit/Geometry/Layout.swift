/// Logical pixels shared by drawing, hit testing and the reference tests.
public struct Box: Equatable, Encodable {
    public var x, y, w, h: Int
    @inlinable public init(_ x: Int,_ y: Int,_ w: Int,_ h: Int) {
        self.x=x; self.y=y; self.w=w; self.h=h
    }
    @inlinable public var cx: Int { x+w/2 }
    @inlinable public var cy: Int { y+h/2 }
    @inlinable public var right: Int { x+w }
    @inlinable public var bottom: Int { y+h }
    @inlinable public func inset(_ by: Int) -> Box { Box(x+by,y+by,w-by*2,h-by*2) }
    @inlinable public func offset(_ dx:Int,_ dy:Int) -> Box { Box(x+dx,y+dy,w,h) }
    @inlinable public func child(_ dx:Int,_ dy:Int,_ width:Int,_ height:Int) -> Box {
        Box(x+dx,y+dy,width,height)
    }
    @inlinable public func has(_ a: Int,_ b: Int) -> Bool { a>=x && b>=y && a<right && b<bottom }
    @inlinable public func intersection(_ other:Box) -> Box {
        let l=max(x,other.x), t=max(y,other.y)
        return Box(l,t,max(0,min(right,other.right)-l),max(0,min(bottom,other.bottom)-t))
    }
}

public struct Color: Equatable {
    public let rgb:Int
    public let opacity:Float
    public init(_ rgb:Int,_ opacity:Float=1) { self.rgb=rgb; self.opacity=opacity }
}

public enum Typeface: Int32 { case regular=0, italic=3, medium=10, button=11, semibold=12, bold=14, boldItalic=15, mono=20, monoBold=21, display=30 }

/// A FlowBox gives leftover pixels to the first columns, keeping the trailing edge flush.
public struct Flow {
    public let bounds:Box
    public let columns, rowHeight, gap, spacing:Int
    public init(_ bounds:Box, minimum:Int, rowHeight:Int, gap:Int, spacing:Int, limit:Int=Int.max) {
        self.bounds=bounds
        self.columns=max(1,min(limit,(bounds.w+gap)/max(1,minimum+gap)))
        self.rowHeight=rowHeight
        self.gap=gap
        self.spacing=spacing
    }
    public var pitch:Int { rowHeight+spacing }
    public func cell(_ index:Int, scroll:Int=0) -> Box {
        let usable=bounds.w-(columns-1)*gap
        let width=usable/columns, extra=usable%columns, col=index%columns
        return bounds.child(col*(width+gap)+min(col,extra),index/columns*pitch-scroll,
                            width+(col<extra ? 1:0),rowHeight)
    }
    public func overflow(_ count:Int, padding:Int=0) -> Int {
        max(0,((count+columns-1)/columns)*pitch-spacing+padding-bounds.h)
    }
}

/// Geometry common to the display-manager session and the windowed preview.
public enum DesktopLayout {
    public static func workArea(_ screen:Box, dock:Int, hidden:Bool, edge:DockEdge = .bottom, acrylic _:Bool=false) -> Box {
        let reserved=hidden ? 0 : Metric.dockDepth(dock)+Metric.dockFloor
        let side=edge == .bottom ? 0:reserved
        return screen.child(edge == .left ? side:0,Metric.barHeight,max(0,screen.w-side),max(0,screen.h-Metric.barHeight-reserved+side))
    }
    public static func window(_ id:String, in work:Box) -> Box {
        let size:(Int,Int)
        switch id {
        case "report": size=(932,670)
        case "networkanalysis": size=(960,700)
        case "settings": size=(850,660)
        case "files": size=(960,580)
        case "uifix": size=(1000,670)
        case "care": size=(646,493)
        case "terminal": size=(650,428)
        case "recorder": size=(632,414)
        case "player": size=(680,460)
        case "activity": size=(1000,620)
        case "github": size=(988,636)
        case "aifigure": size=(900,680)
        case "aibrief": size=(745,626)
        case "assistant": size=(692,546)
        case "iconpreview": size=(990,780)
        case "widgets": size=(954,708)
        case "weather": size=(800,562)
        case "textedit": size=(640,480)
        case "stickies": size=(240,200)
        case "math": size=(378,388)
        case "math.history": size=(378+calculatorHistory,388)
        case "math.science": size=(738,388)
        case "math.science.history": size=(738+calculatorHistory,388)
        case "math.graph": size=(1020,660)
        case "about": size=(Metric.aboutWidth,Metric.aboutHeight)
        case "pictures": size=(1080,700)
        case "imagecapture": size=(1064,650)
        case "preview": size=(640,460)
        default: size=(600,440)
        }
        let w=min(work.w,size.0), h=min(work.h,size.1)
        return work.child((work.w-w)/2,(work.h-h)/2,w,h)
    }
    /// The history beside the keys of Calculator.
    public static let calculatorHistory=232
    public static func headerHeight(_ app:String)->Int {
        switch app {
        case "textedit","terminal","player":return Metric.titleHeight
        case "files":return 56
        case "weather","math":return 40
        case "uifix","about","assistant","aibrief","aifigure","github","networkanalysis":return 44
        case "care","recorder":return 50
        default:return Metric.titleUnified
        }
    }
    public static func titleLight(_ window:Box,_ index:Int) -> Box {
        window.child(Metric.titleInset+index*Metric.titlePitch,10,Metric.titleLight,Metric.titleLight)
    }
    public static func lightTarget(_ light:Box) -> Box {
        light.inset((light.w-Metric.titlePitch)/2)
    }
    public static func light(_ window:Box,_ id:String,_ index:Int) -> Box {
        if id=="player" {return window.child(Metric.titleInset+index*Metric.titlePitch,(Metric.titleHeight-Metric.titleLight)/2,Metric.titleLight,Metric.titleLight)}
        if id=="textedit" || id=="terminal" {return titleLight(window,index)}
        if id=="math" {return window.child(12+index*19,15,11,11)}
        return window.child((id=="about" ? 16:20)+index*Metric.titlePitch,id=="about" ? 15:20,
                            Metric.titleLight,Metric.titleLight)
    }
    public static func editorBody(_ b:Box) -> Box {
        b.child(0,Metric.titleHeight,b.w,b.h-Metric.titleHeight)
    }
    public static func sidebar(_ id:String) -> Int {
        switch id {
        case "settings": return 224
        case "files": return 176
        case "report": return 282
        case "pictures": return 196
        case "imagecapture": return CameraLayout.side
        default: return 0
        }
    }
    public static func key(_ window:Box,_ index:Int) -> Box {
        // The wide Calculator uses two equal pairs, each with a 4 px internal gap.
        let c=index%4, pair=(window.w-20)/2, width=pair-8
        return window.child(12+c/2*pair+(c%2)*(width/2+4),129+51*(index/4),
                            width/2+(c%2)*(width%2),43)
    }
}

public struct ControlCenterLayout {
    public let panel,connections,focus,stage,capture,display,sound,media,activity,more,preferences:Box
    public let rows:Int
    public init(width:Int,height:Int,listeners:Int) {
        let gap=Metric.controlAir,w=Metric.controlWide,x=width-2*gap-w,y=Metric.barHeight+6
        let side=Metric.controlSide,small=Metric.controlSmall
        let compact=height < (listeners>0 ? 482:459)
        let top=compact ? 112:side,strip=compact ? 48:small
        connections=Box(x,y+gap,side,top)
        focus=Box(x+side+gap,connections.y,side,compact ? 42:small)
        stage=Box(focus.x,focus.bottom+gap,small,connections.bottom-focus.bottom-gap)
        capture=stage.offset(small+gap,0)
        display=Box(x,connections.bottom+gap,w,strip)
        sound=display.offset(0,strip+gap)
        media=Box(x,sound.bottom+gap,w,compact ? 42:65)
        rows=min(listeners,3,max(1,(height-media.bottom-40)/23))
        activity=Box(x,media.bottom+4,w,rows*23)
        more=Box(x,activity.bottom,side,30)
        preferences=more.offset(side+gap,0)
        panel=Box(x-gap,y,w+2*gap,more.bottom+6-y)
    }
}

public struct SettingsLayout {
    public let window:Box
    public let compact:Bool
    private let categoryCount,groupBreaks:Int
    public init(_ window:Box,compact:Bool=false,categories:Int=0,breaks:Int=0) {
        self.window=window;self.compact=compact
        categoryCount=categories;groupBreaks=breaks
    }
    public var search:Box {window.child(27,52,168,28)}
    // Compact clients start 52 points below their virtual origin.
    public var categorySearch:Box {window.child(9,compact ? 62:51,DesktopLayout.sidebar("settings")-19,29)}
    public var results:Flow {
        let area=list.child(9,24,list.w-18,max(0,list.h-30))
        return Flow(area,minimum:area.w,rowHeight:44,gap:0,spacing:2,limit:1)
    }
    public func revealResult(_ index:Int,offset:Int)->Int {
        let row=results.cell(index,scroll:offset)
        if row.y<results.bounds.y {return index*results.pitch}
        return offset+max(0,row.bottom-results.bounds.bottom)
    }
    public var account:Box {list.child(18,0,187,46)}
    public var list:Box {
        let top=categorySearch.bottom+8
        return Box(window.x,top,DesktopLayout.sidebar("settings")-1,window.bottom-top)
    }
    public func row(_ index:Int, scroll:Int=0, gaps:Int=0) -> Box {
        let room=list.bottom-account.bottom-17
        let pitch=categoryCount==0 ? Metric.settingsRow:min(Metric.settingsRow,max(25,(room-groupBreaks*8)/categoryCount))
        let gap=groupBreaks==0 ? 13:min(14,max(8,(room-pitch*categoryCount)/groupBreaks))
        let top=categoryCount==0 ? window.y+162:account.bottom+9
        return Box(window.x+10,top+(index-gaps)*pitch+gaps*gap-scroll,203,pitch)
    }
    /// Reveal the selected pane only on navigation or resize, preserving manual scroll.
    public func reveal(_ index:Int, offset:Int, gaps:Int=0) -> Int {
        let selected=row(index,scroll:offset,gaps:gaps)
        if selected.y<list.y {return max(0,offset+selected.y-list.y)}
        return offset+max(0,selected.bottom-list.bottom)
    }
    public var navigationCapsule:Box {window.child(235,(Metric.titleUnified-28)/2,72,28)}
    public var headingX:Int {navigationCapsule.right+14}
    public func navigation(_ index:Int) -> Box {window.child(236+38*index,6,32,38)}
    public var content:Box {
        let start=DesktopLayout.sidebar("settings")+20
        return window.child(start,Metric.titleUnified+10,window.w-start-20,window.h-Metric.titleUnified-10)
    }
}

public struct GalleryLayout {
    public let bounds:Box
    public init(_ bounds:Box) {self.bounds=bounds}
    public var card:Box {bounds.child(0,0,bounds.w,133+2*(1+Metric.wallpaperPadding))}
    public var preview:Box {let pad=Metric.wallpaperPadding+1; return card.child(pad,pad,236,133)}
    public var title:Box {card.child(preview.right-card.x+19,48,card.right-preview.right-33,24)}
    public var choose:Box {card.child(title.x-card.x,105,144,28)}
    public var collection:Box {bounds.child(0,card.h+15,127,28)}
    public var search:Box {bounds.child(bounds.w-170,card.h+15,170,28)}
    public var grid:Flow {
        let top=search.bottom+15
        return Flow(Box(bounds.x,top,bounds.w,bounds.bottom-top),minimum:156,rowHeight:128,gap:10,spacing:12,limit:10)
    }
}

public struct FinderLayout {
    public let window:Box
    public init(_ window:Box) {self.init(window,sidebar:DesktopLayout.sidebar("files"))}
    public let sidebar:Int
    public let pathBar:Box?,statusBar:Box?
    /// The chosen width of the last column. Without one it has its measured size.
    public let lastColumn:Int?
    public init(_ window:Box, sidebar:Int,path:Bool=true,status:Bool=true,lastColumn:Int?=nil) {
        self.window=window;self.sidebar=sidebar;self.lastColumn=lastColumn
        let x=window.x+sidebar,w=window.w-sidebar
        statusBar=status ? Box(x,window.bottom-28,w,28):nil
        pathBar=path ? Box(x,(statusBar?.y ?? window.bottom)-27,w,27):nil
    }
    /// At the standard width these are the measured Hybrid column edges.
    /// Hide trailing metadata before it can overlap the filename.
    public var listEdges:[Int] {
        if body.w>=514 {return [body.x,body.right-396,body.right-206,body.right-120,body.right]}
        if body.w>=414 {return [body.x,body.right-276,body.right-86,body.right]}
        if body.w>=326 {return [body.x,body.right-190,body.right]}
        return [body.x,body.right]
    }
    public func inspector(_ requested:Int)->Int {
        let available=body.w-280
        return available<160 ? 0:min(requested,available)
    }
    public var search:Box {window.child(window.w-166,8,154,40)}
    public var sizeSlider:Box {window.child(window.w-106,window.h-27,96,27)}
    public func section(_ index:Int) -> Box {
        let count=index==0 ? 0:index==1 ? 10:15
        return window.child(10,Metric.titleUnified+index*Metric.finderHead+count*Metric.finderRow,
                            index==2 ? 155:129,Metric.finderHead)
    }
    public func row(_ index:Int) -> Box {
        window.child(0,Metric.titleUnified+(index>=10 ? 2:1)*Metric.finderHead+index*Metric.finderRow,
                     175,Metric.finderRow)
    }
    public var body:Box {window.child(sidebar,56,window.w-sidebar,(pathBar?.y ?? statusBar?.y ?? window.bottom)-window.y-56)}
    public var parents:Box {body.child(0,0,min(172,body.w/4),body.h)}
    public var detail:Box {
        let width=lastColumn.map(detailWidth) ?? min(260,body.w/3)
        return body.child(body.w-width,0,width,body.h)
    }
    /// Both columns beside the divider keep 160, or a third of a body too narrow for that.
    public func detailWidth(_ requested:Int)->Int {
        let least=min(160,body.w/3)
        return max(least,min(requested,body.w-parents.w-least))
    }
    public func nameCell(_ index:Int,columns:Bool)->Box {
        let left=columns ? parents.right:body.x
        let width=columns ? detail.x-left:listEdges[1]-left
        return Box(left+2,body.y+(columns ? 4:35)+index*29,width-4,21)
    }
    public var galleryImage:Box {body.child(10,8,body.w-20,body.h-189)}
    public var galleryTitle:Box {body.child(0,galleryImage.h+14,body.w,17)}
    public var galleryKind:Box {body.child(0,galleryImage.h+37,body.w,15)}
    public var strip:Flow {
        Flow(body.child(10,body.h-119,body.w-20,94),minimum:92,rowHeight:94,gap:2,spacing:2)
    }
    public func grid(_ icon:Int) -> Flow {
        Flow(body.child(10,10,body.w-20,body.h-11),
             minimum:icon+28,rowHeight:icon+30,gap:2,spacing:2)
    }
}

public struct AboutLayout {
    public let window:Box
    public init(_ window:Box) {self.window=window}
    public var title:Box {window.child(Metric.aboutInset,67,window.w-2*Metric.aboutInset,57)}
    public var details:Box {window.child(Metric.aboutInset,window.h-60,window.w-2*Metric.aboutInset,38)}
    public func key(_ index:Int) -> Box {
        window.child(Metric.aboutInset+Metric.aboutKey,164+33*index+(index>3 ? 13:0),
                     Metric.aboutValue-Metric.aboutKey,index==3 ? 45:32)
    }
}

public struct PicturesLayout {
    public let window:Box
    public init(_ window:Box) {self.window=window}
    public func row(_ index:Int) -> Box {
        window.child(0,Metric.titleUnified+Metric.sidebarHeight*index,DesktopLayout.sidebar("pictures")-1,Metric.sidebarHeight)
    }
    public var grid:Flow {
        let left=DesktopLayout.sidebar("pictures")+16
        return Flow(window.child(left,68,window.w-left-16,window.h-84),
                    minimum:Metric.photoSize+6,rowHeight:Metric.photoSize+30,gap:6,spacing:6)
    }
}

/// Lay out along the edge, then map the boxes to the screen. Icons and text stay upright.
public enum DockEdge:String,CaseIterable {
    case left="Left",bottom="Bottom",right="Right"
    public static func preferred(_ value:String?)->Self {Self(rawValue:value ?? "") ?? .left}
    public func axis(_ x:Int,_ y:Int)->Int {self == .bottom ? x:y}
    public func distance(_ x:Int,_ y:Int,in screen:Box)->Int {
        switch self {case .bottom:return screen.bottom-y;case .left:return x-screen.x;case .right:return screen.right-x}
    }
    public func box(_ along:Int,_ inset:Int,_ length:Int,_ depth:Int,in screen:Box)->Box {
        switch self {
        case .bottom:return Box(along,screen.bottom-inset-depth,length,depth)
        case .left:return Box(screen.x+inset,along,depth,length)
        case .right:return Box(screen.right-inset-depth,along,depth,length)
        }
    }
}
