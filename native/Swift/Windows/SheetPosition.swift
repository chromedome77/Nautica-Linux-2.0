import PacificNativeKit

// Named utility panels remember their position for this session. A window's
// question or file chooser owns its position only for the life of that sheet.
final class SheetPosition {
    private static var panels=[String:SheetPosition]()
    static func named(_ name:String)->SheetPosition {
        if let position=panels[name] {return position}
        let position=SheetPosition()
        panels[name]=position
        return position
    }

    private typealias Point=(x:Int,y:Int)
    private var origin:Point?
    private static var held:(position:SheetPosition,box:Box,start:Point,previous:Point?,parent:Box?)?
    static var dragging:Bool {held != nil}

    private static func fit(_ b:Box)->Box {
        DesktopLayout.sheet(b,screen:full,work:panelProcess ? full:desktopWork)
    }

    func frame(_ proposed:Box,over parent:Box?=nil)->Box {
        guard let origin else {return proposed}
        return Self.fit(Box(origin.x+(parent?.x ?? 0),origin.y+(parent?.y ?? 0),proposed.w,proposed.h))
    }

    func handle(_ b:Box,_ height:Int,over parent:Box?=nil,width:Int?=nil) {
        button(b.child(0,0,width ?? b.w,height)) {
            Self.held=(self,b,(pointerX,pointerY),self.origin,parent)
            settlePointer()
        }
        hits[hits.count-1].pointer="grab"
        hits[hits.count-1].sheet=self
    }

    static func validate() {
        guard let drag=held,!hits.contains(where:{$0.sheet === drag.position}) else {return}
        held=nil;pointerDown=false
    }

    // Capture before menus, hot corners and the file chooser's separate input route.
    static func input(_ type:Int32,_ a:Int32,_ b:Int32)->Bool {
        guard let drag=held else {return false}
        switch type {
        case 1,7:
            pointerX=Int(a);pointerY=Int(b)
            if a == -1 && b == -1 {break}
            let dx=pointerX-drag.start.x,dy=pointerY-drag.start.y
            let moved=fit(drag.box.offset(dx,dy))
            drag.position.origin=(dx==0 && dy==0) ? drag.previous:
                (moved.x-(drag.parent?.x ?? 0),moved.y-(drag.parent?.y ?? 0))
            dirty()
            if type==1 {return true}
        case 3:return true
        case 4 where a==0xff1b:drag.position.origin=drag.previous
        case 0,2,4,5,8,9:break
        case 27 where a != 0:break
        default:return false
        }
        held=nil
        pointerDown=false
        settlePointer();dirty()
        return type==7 || (type==4 && a==0xff1b)
    }
}

func movableSheet(_ proposed:Box,_ header:Int,key:String?=nil,radius:Int=17,background:@escaping ()->Void={}) -> Box {
    let position=SheetPosition.named(key ?? overlayLayers.first ?? overlay)
    let b=position.frame(proposed)
    sheet(b,radius);button(b,background)
    position.handle(b,header)
    return b
}
