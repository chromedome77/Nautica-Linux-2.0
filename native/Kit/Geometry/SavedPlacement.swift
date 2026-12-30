public struct WindowPlacement {
    private let x,y,w,h,areaW,areaH:Int
    public var desktop:Int
    public init(box:Box,work:Box,desktop:Int) {
        x=box.x-work.x;y=box.y-work.y;w=box.w;h=box.h
        areaW=work.w;areaH=work.h;self.desktop=desktop
    }
    public init?(_ value:String) {
        let parts=value.split(separator:",",omittingEmptySubsequences:false)
        let n=parts.compactMap{Int($0)}
        guard parts.count==7,n.count==7,n.allSatisfy({(0...65535).contains($0)}),
              n[2]>0,n[3]>0,n[4]>0,n[5]>0,n[6]>0 else {return nil}
        (x,y,w,h,areaW,areaH,desktop)=(n[0],n[1],n[2],n[3],n[4],n[5],n[6])
    }
    public var encoded:String {[x,y,w,h,areaW,areaH,desktop].map(String.init).joined(separator:",")}
    public func rect(in work:Box,minimum:(Int,Int),fixed:Box?=nil)->Box {
        let width=fixed?.w ?? max(w,minimum.0),height=fixed?.h ?? max(h,minimum.1)
        let left=x*max(0,work.w-width)/max(1,areaW-w)
        let top=y*max(0,work.h-height)/max(1,areaH-h)
        return DesktopLayout.constrained(Box(work.x+left,work.y+top,width,height),to:work)
    }
}
