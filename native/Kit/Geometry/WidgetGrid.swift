/// A row fits its tallest preview. The caption and action share a baseline
/// even when the widgets in a row have different aspect ratios.
public struct WidgetGrid {
    public struct Tile {
        public let widget:Widget, preview:WidgetLayout, caption:Box
        public var action:Box {Box(caption.right-32,caption.cy-16,32,32)}
    }
    public let viewport:Box, tiles:[Tile], overflow:Int, offset:Int
    private static let featured:[Widget]=[.weather,.calendar,.monitor,.clock,.display,.tasks,.storage,.notes,.media,.sound,.wifi,.bluetooth,.battery,.focus]
    private static let catalog=featured+Widget.allCases.filter{$0.works && !featured.contains($0)}
    public static func matches(_ query:String)->[Widget] {
        if query.isEmpty {return catalog}
        let words=query.lowercased().filter{$0 != "-"}.split(whereSeparator:{$0.isWhitespace})
        return catalog.filter { w in
            let terms:[Widget:String]=[.monitor:"cpu gpu memory activity spectrum",.tasks:"tasks todo checklist",.calendar:"agenda dates events",.notes:"stickies",.media:"music player",.sound:"volume audio",.storage:"disk space",.wifi:"network"]
            let name=(w.rawValue+" "+w.group.rawValue+" "+(terms[w] ?? "")).lowercased().filter{$0 != "-"}
            return words.allSatisfy{name.contains($0)}
        }
    }
    public init(_ window:Box,query:String="",scroll:Int=0) {
        let viewport=window.child(0,60,window.w,max(0,window.h-60))
        self.viewport=viewport
        let widgets=Self.matches(query)
        let margin=window.w<700 ? 18:26
        let row=Flow(viewport.inset(margin),minimum:228,rowHeight:0,gap:24,spacing:0)
        var items=[Tile](),y=viewport.y+18
        for start in stride(from:0,to:widgets.count,by:row.columns) {
            let group=widgets[start..<min(start+row.columns,widgets.count)]
            let layouts=group.enumerated().map { i,w in
                let cell=row.cell(i)
                let (width,height)=w.panelSize
                let scale=min(1,Double(cell.w)*2/Double(width),448/Double(height))
                return WidgetLayout(w,x:0,y:0,scale:scale)
            }
            let h=layouts.map{$0.bounds.h}.max() ?? 0
            for (i,w) in group.enumerated() {
                let cell=row.cell(i),layout=layouts[i],b=layout.bounds
                let width=b.w
                let preview=WidgetLayout(w,x:cell.cx-b.w/2,y:y+(h-b.h)/2,scale:layout.scale)
                items.append(Tile(widget:w,preview:preview,caption:Box(cell.cx-width/2,y+h+6,width,32)))
            }
            y+=h+58
        }
        overflow=max(0,y-viewport.bottom)
        let dy=max(0,min(overflow,scroll))
        offset=dy
        tiles=items.map { item in
            let p=item.preview,b=p.bounds
            return Tile(widget:item.widget,preview:WidgetLayout(item.widget,x:b.x,y:b.y-dy,scale:p.scale),caption:item.caption.offset(0,-dy))
        }
    }
}
