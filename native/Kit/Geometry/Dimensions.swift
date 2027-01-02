/// A zoom selection is a contract. Fit is the only choice that may rescale
/// the artwork. At fixed zoom the user can pan to every edge.
public enum PreviewZoom:String,CaseIterable {
    case fit="Fit", one="1×", two="2×"
}

public struct GalleryPreview {
    public static let sidebar=218
    public let viewport:Box, panel:WidgetLayout
    public let chip:Box?
    public let overflowX,overflowY,panX,panY:Int
    public init(_ window:Box,_ widget:Widget,_ zoom:PreviewZoom,density:Int=1,panX:Int=0,panY:Int=0) {
        let side=Self.sidebar
        // Keep the 578 px reference intact even above a 52 px Dock at 720p.
        let header=window.w<810 ? 64:max(29,min(37,window.h-578))
        viewport=window.child(side,header,max(1,window.w-side),max(1,window.h-header))
        let (width,height)=widget.panelSize
        let extra=widget == .battery ? 66:0
        let scale:Double
        switch zoom {
        case .fit:scale=min(2/Double(max(1,density)),Double(viewport.w)*2/Double(width),Double(viewport.h)*2/Double(height+extra))
        case .one:scale=1
        case .two:scale=2
        }
        let frame=WidgetLayout(widget,x:0,y:0,scale:scale)
        let prefix=frame.length(extra)
        overflowX=max(0,frame.bounds.w-viewport.w)
        overflowY=max(0,frame.bounds.h+prefix-viewport.h)
        self.panX=max(0,min(overflowX,panX))
        self.panY=max(0,min(overflowY,panY))
        let x=viewport.x+max(0,(viewport.w-frame.bounds.w)/2)-self.panX
        let y=viewport.y+max(0,(viewport.h-frame.bounds.h-prefix)/2)+prefix-self.panY
        panel=WidgetLayout(widget,x:x,y:y,scale:scale)
        chip=widget == .battery ? panel.rect(0,-66,160,50):nil
    }
}

extension WidgetLayout {
    /// Measure travel between the end caps, including the inset at both ends.
    public func thumb(perMille level:Int)->Box {
        let rail=brightness
        let d=length(42),travel=rail.w-d
        let offset=(travel*max(0,min(1000,level))+500)/1000
        return rail.child(offset,(rail.h-d)/2,d,d)
    }
    public func brightnessPerMille(_ offset:Int)->Int {
        let d=length(42),travel=max(1,brightness.w-d)
        return max(0,min(1000,((offset-d/2)*1000+travel/2)/travel))
    }
}

extension DesktopLayout {
    public static func constrained(_ box:Box,to work:Box)->Box {
        let w=min(box.w,work.w),h=min(box.h,work.h)
        return Box(max(work.x,min(work.right-w,box.x)),max(work.y,min(work.bottom-h,box.y)),w,h)
    }
    /// A large dialog can use the Dock's space. Keep its controls at their drawn size.
    public static func sheet(_ b:Box,screen:Box,work:Box)->Box {
        let left=b.w<=work.w ? work.x:screen.x,right=b.w<=work.w ? work.right:screen.right
        let top=b.h<=screen.bottom-work.y ? work.y:screen.y,bottom=b.h<=work.h ? work.bottom:screen.bottom
        return Box(max(left,min(b.x,right-b.w)),max(top,min(b.y,bottom-b.h)),b.w,b.h)
    }
    /// The smallest size of an app's window.
    public static func least(_ id:String)->(Int,Int) {
        switch id {
        case "networkanalysis":return (722,480)
        case "settings":return (782,420)
        case "files":return (710,360)
        case "textedit":return (454,320)
        case "recorder":return (550,350)
        case "player":return (536,227)
        case "terminal":return (240,120)
        case "stickies":return StickyNote.least
        case "imagecapture":return (880,454)
        case "preview":return PreviewLayout.least
        case "preview.edit":return PreviewLayout.leastEditing
        case "activity":return (860,420)
        case "weather":return (640,388)
        case "math.graph":return (800,520)
        case "assistant":return (505,360)
        case "uifix":return (752,476)
        case "iconpreview":return IconStudioLayout.least
        case "widgets":return (656,380)
        default:return (600,320)
        }
    }
    public static func resize(_ id:String,frame:Box,in work:Box,right:Int,bottom:Int)->Box {
        resize(id,from:frame,edges:[.right,.bottom],dx:right-frame.right,dy:bottom-frame.bottom,in:work)
    }
    /// The frame after the grabbed edges have moved by dx and dy since the drag began.
    /// An edge stops where the window would become smaller than the app allows, and at the work area, which wins on a small screen.
    /// The edges that are not grabbed stay where they are.
    public static func resize(_ id:String,from start:Box,edges:WindowEdges,dx:Int,dy:Int,in work:Box)->Box {
        let (wide,high)=least(id)
        var left=start.x,top=start.y,right=start.right,bottom=start.bottom
        if edges.contains(.right) {right=min(work.right,max(left+wide,start.right+dx))}
        if edges.contains(.left) {left=max(work.x,min(right-wide,start.x+dx))}
        if edges.contains(.bottom) {bottom=min(work.bottom,max(top+high,start.bottom+dy))}
        if edges.contains(.top) {top=max(work.y,min(bottom-high,start.y+dy))}
        return Box(left,top,right-left,bottom-top)
    }
    /// How far past its frame a window's border can be grabbed, how far into the frame, and how far a corner reaches along each side.
    /// As on a Mac, the border lies mostly outside the window, so that the controls at its edges keep their clicks.
    public static let gripOutside=5, gripInside=2, gripCorner=16
    /// The places that resize a frame. Each corner is an L of two thin strips along its sides, and comes after the sides so that it wins where they meet.
    public static func grips(_ b:Box)->[(Box,WindowEdges)] {
        let o=gripOutside,i=gripInside,c=gripCorner,band=o+i
        let sides:[(Box,WindowEdges)]=[(Box(b.x-o,b.y,band,b.h),.left),(Box(b.right-i,b.y,band,b.h),.right),
                                       (Box(b.x,b.y-o,b.w,band),.top),(Box(b.x,b.bottom-i,b.w,band),.bottom)]
        var corners=[(Box,WindowEdges)]()
        let ends:[(Int,Int,WindowEdges)]=[(b.x,b.y,[.left,.top]),(b.right,b.y,[.right,.top]),(b.x,b.bottom,[.left,.bottom]),(b.right,b.bottom,[.right,.bottom])]
        for (x,y,edges) in ends {
            let across=edges.contains(.left) ? x-o:x-c, down=edges.contains(.top) ? y-o:y-c
            let upright=edges.contains(.left) ? x-o:x-i, level=edges.contains(.top) ? y-o:y-i
            corners.append((Box(upright,down,band,c+o),edges))
            corners.append((Box(across,level,c+o,band),edges))
        }
        return sides+corners
    }
}

/// The edges of a window that a drag at its border moves.
public struct WindowEdges:OptionSet,Hashable {
    public let rawValue:Int
    public init(rawValue:Int) {self.rawValue=rawValue}
    public static let left=WindowEdges(rawValue:1), right=WindowEdges(rawValue:2), top=WindowEdges(rawValue:4), bottom=WindowEdges(rawValue:8)
    public static let all:WindowEdges=[.left,.right,.top,.bottom]
    /// The pointer of the theme that shows the directions.
    public var pointer:String {
        switch self {
        case [.left,.top],[.right,.bottom]:return "nwse-resize"
        case [.right,.top],[.left,.bottom]:return "nesw-resize"
        case .left,.right:return "ew-resize"
        case .top,.bottom:return "ns-resize"
        default:return ""
        }
    }
}

/// The server reference has a 920 × 438 client at two pixels per point.
/// The message is an extra line below the list only when feedback is needed.
public struct ServerLayout {
    public let bounds:Box
    public init(in screen:Box,feedback:Bool=false,position:(Box)->Box={$0}) {
        let h=219+(feedback ? 18:0)
        bounds=position(screen.child((screen.w-460)/2,(screen.h-h)/2,460,h))
    }
    public var field:Box {bounds.child(19,46,422,18)}
    public var list:Box {bounds.child(19,97,422,76)}
    public func row(_ i:Int)->Box {list.child(0,19*i,list.w,19)}
    public var actions:Box {bounds.child(19,bounds.h-38,84,20)}
    public var help:Box {bounds.child(113,bounds.h-38,20,20)}
    public var browse:Box {bounds.child(298,bounds.h-38,64,20)}
    public var connect:Box {bounds.child(372,bounds.h-38,69,20)}
}


/// Measurements relative to the 750 × 542 Customize Toolbar sheet.
/// Use one cell for the pointer target and the icon/label alignment.
public struct ToolbarLayout {
    public let bounds:Box
    public init(in screen:Box,parent:Box?=nil,position:(Box)->Box={$0}) {
        let w=min(750,screen.w-24),h=min(542,screen.h-24)
        let center=parent?.cx ?? screen.cx
        let y=parent.map{$0.y+54} ?? screen.cy-h/2
        bounds=position(DesktopLayout.constrained(Box(center-w/2,y,w,h),to:screen.inset(12)))
    }
    public var tray:Box {bounds.child(29,bounds.h-145,bounds.w-59,70)}
    public var done:Box {bounds.child(bounds.w-104,bounds.h-42,75,22)}
    public func choice(_ index:Int)->Box {
        let row=index/5,col=index%5
        let x=row==3 ? [114,221,328,435,541][col]:[114,238,362,498,634][col]
        let middle=bounds.w*x/750
        let pitch=min(72,(bounds.h-240)/3)
        let half=(row==3 ? 53:62)*bounds.w/750
        let top=67+row*pitch
        return bounds.child(middle-half,top-20,2*half,min(pitch,62))
    }
    public func slot(_ index:Int,items:[String])->Box {
        let edges=[0,88,237,280,337,387,446,521,691]
        func edge(_ i:Int)->Int {
            items==FolderToolbar.standard ? edges[i]*tray.w/691:i*tray.w/max(1,items.count)
        }
        return tray.child(edge(index),0,edge(index+1)-edge(index),tray.h)
    }
}

/// The reference grid spans 668 × 474 pixels for two rows at 2×.
/// Keep the arrow attached to the current Dock position during magnification.
public struct DownloadLayout {
    public let bounds:Box
    public let count,tipX,tipY:Int
    public let mode:StackStyle
    public let pitch:Int
    private let bend:Int
    public let columns:Int
    private let edge:DockEdge
    public init(mode requested:StackStyle,items:Int,anchorX:Int,dockTop:Int,screen:Box,edge:DockEdge = .bottom,anchorY:Int=0) {
        self.edge=edge
        let side=edge != .bottom,depth=screen.bottom-dockTop
        let base=side ? screen.bottom-16:dockTop-5
        let safe=screen.y+Metric.barHeight+6
        let mode:StackStyle=requested == .automatic ? (items>0 && items<8 && (items+1)*71<=base-safe ? .fan:.grid):requested
        self.mode=mode
        let fan=mode == .fan,grid=mode == .grid
        pitch=grid ? 104:fan ? 65:32
        let bottom=base-(fan ? 0:10)
        let title=grid ? 80:fan ? 0:40
        let rows=max(1,min(grid ? 4:Int.max,(bottom-safe-title)/pitch))
        let space=screen.w-(side ? depth+20:0)
        columns=grid ? max(1,min(max(3,min(5,(items+rows-1)/rows)),(space-40)/122)):1
        var capacity=rows*columns
        if fan {
            capacity=min(12,capacity)
            while capacity>1 && bottom-capacity*pitch-6*(capacity-1)<safe-6 {capacity-=1}
        }
        count=min(grid ? max(1,items):items+1,capacity)
        let w=grid ? 28+122*columns:286
        let h=title+((count+columns-1)/columns)*pitch
        bend=fan ? min(max(0,space-w-12),(81*(count-1)*(count-1)+50)/100):0
        if side {
            let left=edge == .left ? screen.x+depth+15:screen.right-depth-15-w-bend
            let top=max(safe+(fan ? (count-1)*6:0),min(bottom-h,anchorY-(fan ? h-32:h/2)))
            bounds=Box(left,top,w,h)
            tipX=edge == .left ? left-10:left+w+10
            tipY=max(top+16,min(top+h-16,anchorY))
        } else {
            let offset=grid ? w-83:fan ? w-31:w-46
            let left=max(screen.x+6,min(screen.right-w-bend-6,anchorX-offset))
            bounds=Box(left,bottom-h,w,h)
            tipX=max(left+16,min(left+w-16,anchorX));tipY=base
        }
    }
    public func angle(_ index:Int)->Float {mode == .fan ? Float(index)*(edge == .left ? -0.025:0.025):0}
    public func cell(_ index:Int)->Box {
        if mode == .fan {
            let dx=bend*index*index/max(1,(count-1)*(count-1))
            return bounds.child(edge == .right ? bend-dx:dx,bounds.h-pitch*(index+1),bounds.w,pitch)
        }
        if mode == .list {return bounds.child(8,34+pitch*index,bounds.w-16,pitch)}
        return bounds.child(16+122*(index%columns),47+pitch*(index/columns),118,pitch-4)
    }
}
