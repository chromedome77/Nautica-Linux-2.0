import PacificNativeKit

func onOff(_ row:Box,_ title:String,_ on:Bool,key:String,automatic:Bool?=nil,detail:String="",
           enabled:Bool=true,renew:Bool=false,focused:Bool=false,_ choose:@escaping (OnOffControl.Choice)->Void) {
    let toggle=OnOffControl(on:on,automatic:automatic),labels=toggle.labels
    let w=segmentsWidth(labels),h=Segments.height
    let box=Box(row.right-13-w,row.cy-h/2,w,h)
    let note=automatic==true ? (on ? "Auto · On":"Auto · Off"):detail
    let space=max(0,box.x-row.x-25),extra=note.isEmpty ? 0:min(space/2,gpu.measure(note,12)+12)
    gpu.text(gpu.fitted(title,space-extra,13,face:.medium),row.x+13,row.cy,13,ink,face:.medium)
    if extra>0 {trailing(note,box.x-12,row.cy,extra-12,12,tint)}
    segmentedControl(box,labels,toggle.active,enabled:enabled,key:key,label:title,
                     selectionColor:colors.accent("blue"),reselect:renew && toggle.active==0) {
        choose(toggle.choices[$0])
    }
    if focused {gpu.outline(box.inset(-2),Segments.radius+2,tint)}
}
