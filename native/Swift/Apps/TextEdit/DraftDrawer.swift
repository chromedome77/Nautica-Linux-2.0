import PacificNativeKit
import Glibc

final class DraftDrawer {
    var visible=false,scroll=0
    private(set) var overlay=false
    private var pane=Box(0,0,0,0),maximum=0
    func toggle() {visible.toggle();scroll=0;dirty()}
    func wheel(_ lines:Int)->Bool {
        guard visible,pane.has(pointerX,pointerY) else {return false}
        scroll=max(0,min(maximum,scroll+lines));dirty();return true
    }
    func tool(_ box:Box) {
        let over=button(box,toggle)
        if visible || over {gpu.rect(box,visible ? tint:ink,6,visible ? 0.15:0.07)}
        symbol("sidebar",box.x+13,box.cy,16,visible ? tint:ink)
        gpu.text("Drafts",box.x+24,box.cy,12,ink,face:.medium)
    }
    func prepare(_ body:Box)->Box {
        overlay=body.w<638
        guard visible else {return body}
        pane=body.child(0,0,overlay ? 228:min(252,body.w-454),body.h)
        return overlay ? body:body.child(pane.w,0,body.w-pane.w,body.h)
    }
    private func timeLabel(_ timestamp:Int)->String {
        var when=timestamp
        if time(nil)-when<60 {return "Just now"}
        var local=tm(),stamp=[CChar](repeating:0,count:32)
        localtime_r(&when,&local)
        strftime(&stamp,stamp.count,"%b %-d, %-I:%M %p",&local)
        return String(cString:stamp)
    }
    func draw(_ body:Box,_ document:Editor) {
        if overlay {
            gpu.rect(body,0,0,0.23)
            button(body,toggle)
        }
        let id=drawing
        gpu.rect(pane,colors.s_page.rgb)
        gpu.rect(pane.child(pane.w-1,0,1,pane.h),stroke)
        button(pane){}
        gpu.text("Drafts",pane.x+14,pane.y+20,15,ink,true)
        let add=pane.child(pane.w-39,6,28,28)
        if button(add,{openDraft(nil,in:id)}) {gpu.rect(add,tint,6,0.13)}
        symbol("plus",add.cx,add.cy,16,tint)
        let list=pane.child(0,40,pane.w-1,pane.h-67)
        let step=66,count=max(1,list.h/step)
        maximum=max(0,draftOrder.count-count)
        scroll=min(scroll,maximum)
        if draftOrder.isEmpty {
            gpu.text("No drafts yet",list.cx,list.cy-11,13,ink,true,center:true)
            gpu.text("Start typing to save one.",list.cx,list.cy+10,12,muted,center:true)
        }
        for (i,n) in draftOrder.dropFirst(scroll).prefix(count).enumerated() {
            guard let record=draftRows[n] else {continue}
            let row=list.child(7,i*step,list.w-16,62)
            let selected=document.draft.number==n
            let over=button(row){
                if selected && self.overlay {self.toggle()} else {openDraft(n,in:id)}
            }
            if selected || over {gpu.rect(row,selected ? tint:ink,8,selected ? 0.16:0.055)}
            let x=row.x+9
            gpu.text(gpu.fitted(record.title,row.w-42,13,face:.semibold),x,row.y+14,13,ink,true)
            gpu.text(gpu.fitted(record.preview,row.w-18,12),x,row.y+33,12,muted)
            let detail=timeLabel(record.updated)+" · "+record.kind
            gpu.text(gpu.fitted(detail,row.w-18,11),x,row.y+50,11,muted)
            let more=row.child(row.w-29,2,25,24)
            let hover=button(more){
                titlePopup(more,[
                    MenuItem("Open"){openDraft(n,in:id)},
                    MenuItem("Rename…"){renameDraft(n)},
                    MenuItem("Duplicate"){duplicateDraft(n)},.divider,
                    MenuItem("Delete Draft…"){deleteDraft(n)}])
            }
            if hover {gpu.rect(more,ink,6,0.08)}
            gpu.text("•••",more.cx,more.cy,11,ink,center:true)
        }
        scrollIndicator(list,scroll,maximum,inside:true){self.scroll=$0}
        let summary=draftOrder.count==1 ? "1 draft":"\(draftOrder.count) drafts"
        gpu.text(summary,pane.cx,pane.bottom-15,12,muted,center:true)
    }
}
