/// Desktop numbers are one-based. Pictures use stable gallery keys and solid colors use #RRGGBB.
public struct DesktopWallpapers {
    public static let limit=8
    private let keys:[String]
    private var pictures=[Int](),requests=[Int?]()
    private var failed=Set<Int>()
    public var count:Int {pictures.count}
    public init(keys:[String],count:Int=2,inherited:Int=2,saved:[String:String]=[:]) {
        self.keys=keys
        let list=saved["desktopPapers"]?.split(separator:",",omittingEmptySubsequences:false) ?? []
        for i in 0..<min(Self.limit,max(1,count)) {
            let key=list.indices.contains(i) ? String(list[i]):i==0 ? saved["paper"]:nil
            let original=i==0 && keys.indices.contains(inherited) ? inherited:nil
            let restored=key.flatMap{SolidWallpaper(key:$0)?.id ?? keys.firstIndex(of:$0)}
            pictures.append(restored ?? original ?? unused())
            requests.append(nil)
        }
    }
    private func unused()->Int {
        let choices=keys.indices.filter{!failed.contains($0)}
        let taken=Set(pictures+requests.compactMap{$0})
        return choices.first{!taken.contains($0)} ?? (choices.isEmpty ? -1:choices[count%choices.count])
    }
    public var saved:[String:String] {
        let names=pictures.map{SolidWallpaper(id:$0)?.key ?? (keys.indices.contains($0) ? keys[$0]:"")}
        guard names.contains(where:{!$0.isEmpty}) else {return [:]}
        return ["paper":names[0],"desktopPapers":names.joined(separator:",")]
    }
    public mutating func add() {
        guard count<Self.limit else {return}
        pictures.append(unused());requests.append(nil)
    }
    public mutating func remove(_ desktop:Int) {
        guard count>1,(1...count).contains(desktop) else {return}
        pictures.remove(at:desktop-1);requests.remove(at:desktop-1)
    }
    public subscript(_ desktop:Int)->Int {requests[desktop-1] ?? pictures[desktop-1]}
    public mutating func choose(_ index:Int,on desktop:Int) {
        guard (1...count).contains(desktop) else {return}
        if SolidWallpaper(id:index) != nil {
            pictures[desktop-1]=index
            requests[desktop-1]=nil
        } else if keys.indices.contains(index) {
            requests[desktop-1]=pictures[desktop-1]==index ? nil:index
        }
    }
    // The visible desktop takes priority. Validate any outstanding choices even if
    // the user moved away before decoding finished. Never save a failed selection.
    public func nextLoad(on desktop:Int,displaying:Int)->Int? {
        if self[desktop] != displaying && self[desktop]>=0 {return self[desktop]}
        for case let index? in requests {return index}
        return nil
    }
    public mutating func decoded(_ index:Int,success:Bool) {
        if !success {failed.insert(index)}
        for i in pictures.indices {
            if requests[i]==index {
                if success {pictures[i]=index}
                requests[i]=nil
            }
            if !success && pictures[i]==index {pictures[i]=unused()}
        }
    }
}

public struct DesktopStrip {
    public let band:Box,previews:[Box],add:Box?
    public init(_ screen:Box,count:Int) {
        let n=min(DesktopWallpapers.limit,max(1,count))
        let gap=screen.w<900 ? 12:20
        let w=max(1,min(212,(screen.w-112+gap)/n-gap,screen.w*min(116,screen.h/8)/max(1,screen.h)))
        let h=max(1,w*screen.h/max(1,screen.w))
        let left=screen.cx-(n*(w+gap)-gap)/2
        band=screen.child(0,Metric.barHeight,screen.w,h+50)
        let top=band.y+14
        previews=(0..<n).map{Box(left+$0*(w+gap),top,w,h)}
        add=n<DesktopWallpapers.limit ? Box(screen.right-50,top+h/2-20,40,40):nil
    }
    public func cell(_ index:Int)->Box {
        let b=previews[index]
        return b.child(-4,-4,b.w+8,b.h+34)
    }
    public func target(_ x:Int,_ y:Int,from:Int)->Int? {
        if add?.has(x,y)==true {return previews.count+1}
        guard let i=previews.indices.first(where:{cell($0).has(x,y)}),i+1 != from else {return nil}
        return i+1
    }
    public func windowArea(_ base:Box)->Box {
        let top=max(base.y,band.bottom+20)
        return Box(base.x,top,base.w,max(1,base.bottom-top))
    }
}
