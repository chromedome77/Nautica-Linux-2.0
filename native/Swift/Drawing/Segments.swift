import PacificNativeKit

/// One choice out of a few, side by side. Settings, tools and windows all use this one. `key` tells two with the same labels apart.
func segmentedControl(_ b:Box,_ names:[String],_ active:Int,enabled:Bool=true,key:String="",label:String="",
                      selectionColor:Int?=nil,reselect:Bool=false,_ change:@escaping (Int)->Void) {
    gpu.paint(b,colors.fill,Segments.radius)
    let cells=Segments.cells(b,names.map(segmentLabel))
    for (i,cell) in cells.enumerated() {
        let name=names[i],on=i==active
        if on,let selectionColor {gpu.rect(cell,selectionColor,Segments.inner,enabled ? 1:0.5)}
        else if on {card(cell,Segments.inner,colors.key.rgb,colors.keyline.rgb)}
        else if i+1<cells.count,i+1 != active {gpu.rect(Box(cell.right,b.y+8,1,b.h-16),ink,0,0.16)}
        // The whole height is the target, the space around the chosen one included.
        let target=Box(cell.x-1,b.y,cell.w+2,b.h)
        let over=windowTool(target,"segment."+(key.isEmpty ? names.joined(separator:"|"):key)+"."+name,label.isEmpty ? name:label+" "+name,enabled:enabled,checked:on){if !on || reselect {change(i)}}
        if over && !on && enabled {gpu.rect(cell,ink,Segments.inner,0.06)}
        gpu.text(gpu.fitted(name,cell.w-6,12,face:.medium),cell.cx,cell.cy,12,on ? (selectionColor==nil ? ink:0xffffff):muted,center:true,alpha:enabled ? 1:0.5,face:.medium)
    }
}
func segmentLabel(_ name:String)->Int {gpu.measure(name,12,face:.medium)}
func segmentsWidth(_ names:[String])->Int {Segments.width(names.map(segmentLabel))}
