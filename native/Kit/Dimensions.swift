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
    public static func resize(_ id:String,frame:Box,in work:Box,right:Int,bottom:Int)->Box {
        let minimum:(Int,Int)
        switch id {
        case "settings":minimum=(782,420)
        case "files":minimum=(710,360)
        case "textedit":minimum=(454,320)
        case "stickies":minimum=StickyNote.least
        case "imagecapture":minimum=(880,454)
        case "preview":minimum=PreviewLayout.least
        case "preview.edit":minimum=PreviewLayout.leastEditing
        case "activity":minimum=(860,420)
        case "weather":minimum=(640,388)
        case "assistant":minimum=(505,360)
        case "iconpreview":minimum=IconStudioLayout.least
        case "widgets":minimum=(656,380)
        default:minimum=(600,320)
        }
        let w=min(work.right-frame.x,max(minimum.0,right-frame.x))
        let h=min(work.bottom-frame.y,max(minimum.1,bottom-frame.y))
        return Box(frame.x,frame.y,w,h)
    }
}

/// The server reference has a 920 × 438 client at two pixels per point.
/// The message is an extra line below the list only when feedback is needed.
public struct ServerLayout {
    public let bounds:Box
    public init(in screen:Box,feedback:Bool=false) {
        let h=219+(feedback ? 18:0)
        bounds=screen.child((screen.w-460)/2,(screen.h-h)/2,460,h)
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
    public init(in screen:Box,parent:Box?=nil) {
        let w=min(750,screen.w-24),h=min(542,screen.h-24)
        let center=parent?.cx ?? screen.cx
        let y=parent.map{$0.y+54} ?? screen.cy-h/2
        bounds=DesktopLayout.constrained(Box(center-w/2,y,w,h),to:screen.inset(12))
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
    private let pitch,columns,bend:Int
    public init(mode:StackStyle,items:Int,anchorX:Int,dockTop:Int,screen:Box) {
        self.mode=mode
        let fan=mode == .fan
        let grid=mode == .grid
        pitch=grid ? 110:fan ? 65:32
        tipY=dockTop-5
        let bottom=tipY-(fan ? 0:10)
        let title=grid ? 17:fan ? 0:40
        let rows=max(1,(bottom-screen.y-Metric.barHeight-title-6)/pitch)
        columns=grid ? min(3,items+1):1
        // The tilted label at the top must clear the menu bar.
        var capacity=rows*columns
        if fan {
            capacity=min(12,capacity)
            while capacity>1 && bottom-capacity*pitch-6*(capacity-1)<screen.y+Metric.barHeight {capacity-=1}
        }
        count=min(items+1,capacity)
        let w=grid ? 28+102*columns:286
        let h=title+((count+columns-1)/columns)*pitch
        bend=fan ? (81*(count-1)*(count-1)+50)/100:0
        let offset=grid ? w-83:fan ? w-31:w-46
        let left=max(screen.x+6,min(screen.right-w-bend-6,anchorX-offset))
        bounds=Box(left,bottom-h,w,h)
        tipX=max(left+16,min(left+w-16,anchorX))
    }
    public func angle(_ index:Int)->Float {mode == .fan ? Float(index)*0.025:0}
    public func cell(_ index:Int)->Box {
        if mode == .fan {
            let dx=bend*index*index/max(1,(count-1)*(count-1))
            return bounds.child(dx,bounds.h-pitch*(index+1),bounds.w,pitch)
        }
        if mode == .list {return bounds.child(8,34+pitch*index,bounds.w-16,pitch)}
        return bounds.child(14+102*(index%columns),19+pitch*(index/columns),102,pitch-2)
    }
}
