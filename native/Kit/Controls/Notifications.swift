public struct NotificationLayout {
    public static let choices:[String:[(String,String)]]=[
        "notification_corner":[("top left","Top Left"),("top right","Top Right"),("bottom left","Bottom Left"),("bottom right","Bottom Right")],
        "notification_size":[("small","Small"),("regular","Standard"),("large","Large")],
        "notification_seconds":[("0","Automatic"),("3","3 seconds"),("5","5 seconds"),("10","10 seconds"),("30","30 seconds"),("-1","Until dismissed")]]
    public let header,group,screen:Box
    public init(_ b:Box,showsHeader:Bool=true) {
        header=b.child(0,showsHeader ? 10:0,b.w,showsHeader ? 129:0)
        group=b.child(0,showsHeader ? 153:0,b.w,402)
        screen=group.child((b.w-248)/2,11,248,155)
    }
    public func row(_ index:Int)->Box {group.child(0,176+45*index,group.w,45)}
    public func sample(_ position:String,size:String)->Box {
        let (w,h)=size=="small" ? (56,20):size=="large" ? (82,29):(68,24)
        return screen.child(position.hasSuffix("left") ? 7:screen.w-7-w,position.hasPrefix("top") ? 16:screen.h-25-h,w,h)
    }
    public static func banner(_ work:Box,corner:String,size:String)->Box {
        let (w,h)=size=="small" ? (294,62):size=="large" ? (406,90):(348,74)
        let width=min(w,work.w-24)
        return work.child(corner.hasSuffix("left") ? 12:work.w-12-width,corner.hasPrefix("top") ? 12:work.h-12-h,width,h)
    }
}
