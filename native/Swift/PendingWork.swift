import FoundationEssentials
import PacificNativeKit

struct WorkItem:Decodable {
    let id,revision,at:Int
    let kind,title,note,origin,author,status:String
    var detail:String {title+(note.isEmpty ? "":"\n"+note)}
    var summary:String {"#\(id) · "+kind.capitalizedFirst+" · "+origin+(author==origin ? "":" → "+author)}
}
private extension String {
    var capitalizedFirst:String {prefix(1).uppercased()+dropFirst()}
}
private struct WorkRequest:Encodable {
    let action,kind,text:String
    let number,revision:Int
    let completed:Bool
}
struct PendingWork {
    var open=false,completed=false,more=false
    var rows=[WorkItem](),selected:WorkItem?
    var total=0,page=0,start=0,offset=0,limit=0


    func request(_ action:String="list",item:WorkItem?=nil,kind:String="",text:String="",page:Int=0,done:Bool=false) {
        let request=WorkRequest(action:action,kind:kind,text:text,number:item?.id ?? 0,revision:item?.revision ?? 0,completed:done)
        if let data=try? JSONEncoder().encode(request) {requestLocal("work",page,String(decoding:data,as:UTF8.self))}
    }
    func form(_ action:String,_ title:String,_ hint:String,item:WorkItem?=nil,kind:String="") {
        showPrompt(title,hint,action=="add" ? "Add":"Save","",over:"assistant"){value in
            guard value.contains(where:{!$0.isWhitespace}) else {return "Enter a short note."}
            self.request(action,item:item,kind:kind,text:value)
            return nil
        }
    }
    func back() {
        if selected != nil {workPanel.selected=nil;workPanel.offset=0}
        else {workPanel=PendingWork()}
        dirty()
    }
    func scroll(_ step:Int) {workPanel.offset=max(0,min(limit,offset+step))}
    func draw(_ b:Box,busy:Bool) {
        let head=b.y+27,foot=b.bottom-25
        smallButton(Box(b.x+16,head-13,60,26),selected==nil ? "Chat":"Back",enabled:!busy){self.back()}
        gpu.text(selected?.summary ?? ((completed ? "Completed":"Pending Work")+"  ·  \(total)"),b.x+89,head,15,ink,true,limit:b.w-314)
        let add=Box(b.right-86,head-13,70,26)
        if let item=selected {
            smallButton(Box(b.right-197,head-13,101,26),"Discuss…",enabled:!busy){discussWork(item)}
            smallButton(add,"Copy"){pasteboard=item.detail}
            let lines=assistantWrap(item.detail,b.w-46),count=max(1,(b.h-163)/18)
            workPanel.limit=max(0,lines.count-count)
            gpu.text(gpu.fitted(item.status.uppercased()+"   ·   "+dayAndTime(item.at)+"   ·   Revision \(item.revision)",b.w-46,12),b.x+23,b.y+66,12,muted)
            for (i,line) in lines.dropFirst(min(offset,workPanel.limit)).prefix(count).enumerated() {
                gpu.text(line,b.x+23,b.y+92+i*18,13,ink,limit:b.w-46)
            }
            if workPanel.limit>0 {gpu.text("\(min(offset,workPanel.limit)+1) / \(lines.count)",b.right-82,b.y+66,12,muted)}
            smallButton(Box(b.right-124,foot-13,108,26),completed ? "Reopen…":"Complete…",enabled:!busy,primary:true) {
                if self.completed {self.form("reopen","Reopen work","What remains to be done?",item:item)}
                else {self.form("done","Complete work","Record the result and how it was verified.",item:item)}
            }
            if !completed {
                smallButton(Box(b.right-224,foot-13,90,26),"Blocked…",enabled:!busy){self.form("block","Mark blocked","What is blocking progress? What is needed next?",item:item)}
                smallButton(Box(b.right-324,foot-13,90,26),"Update…",enabled:!busy){self.form("update","Update handoff","Record progress and the next check.",item:item)}
            }
        } else {
            smallButton(Box(b.right-197,head-13,101,26),completed ? "Pending":"Completed",enabled:!busy){self.request(done:!self.completed)}
            smallButton(add,"Add…",enabled:!busy,primary:true){
                titlePopup(add,["Audit","Fix","Patch","Handoff","Check"].map{kind in
                    MenuItem(kind){self.form("add","Add "+kind.lowercased(),"Name the project and the next action. This stays on this computer.",kind:kind.lowercased())}
                })
            }
            let count=max(1,(b.h-141)/64)
            workPanel.limit=max(0,rows.count-count)
            let first=min(offset,workPanel.limit)
            gpu.text(gpu.fitted(pendingPatchStatus,b.w-173,12),b.x+18,b.y+66,12,muted)
            smallButton(Box(b.right-148,b.y+54,132,24),"Software Update"){settingsPage("update")}
            if rows.isEmpty {
                gpu.text(busy ? "Loading…":completed ? "No completed items":"No pending work",b.cx,b.cy+12,16,muted,true,center:true)
            }
            for (i,item) in rows.dropFirst(first).prefix(count).enumerated() {
                let row=b.child(14,87+i*64,b.w-28,61)
                let over = !busy && button(row){workPanel.selected=item;workPanel.offset=0}
                if over {gpu.rect(row,tint,7,0.09)}
                let shade:Int=item.status=="blocked" ? (dark ? 0xffbc67:0x995000):tint
                gpu.text(gpu.fitted(item.summary,row.w-208,12),row.x+8,row.y+15,12,shade,true)
                gpu.text((item.status=="blocked" ? "Blocked   ·   ":"")+dayAndTime(item.at),row.right-213,row.y+15,12,muted,limit:205)
                gpu.text(gpu.fitted(item.title,row.w-48,14),row.x+8,row.y+39,14,ink)
                symbol("forward",row.right-14,row.y+39,12,muted)
                gpu.rect(row.child(8,row.h,row.w-16,1),stroke)
            }
            let previous=page>0 || first>0,next=first<workPanel.limit || more
            gpu.text(rows.isEmpty ? "Local only":"\(start+first+1)–\(start+min(first+count,rows.count)) of \(total)   ·   Local only",b.x+19,foot,12,muted,limit:b.w-302)
            smallButton(Box(b.right-283,foot-13,87,26),"Refresh",enabled:!busy){self.request(page:self.page,done:self.completed)}
            smallButton(Box(b.right-187,foot-13,88,26),"Previous",enabled:!busy && previous){
                if first>0 {self.scroll(-count)} else {self.request(page:self.page-1,done:self.completed)}
            }
            smallButton(Box(b.right-90,foot-13,74,26),"Next",enabled:!busy && next){
                if first<workPanel.limit {self.scroll(count)} else {self.request(page:self.page+1,done:self.completed)}
            }
        }
    }
}
var workPanel=PendingWork()
