import PacificNativeKit
import Glibc

@_cdecl("preference_event")
func preferenceEvent(_ filename:UnsafePointer<CChar>) {
    nativePrefs.reloadFile(String(cString:filename))
}

struct PreferenceDraft {
    let name:String,old:PacificPreferences.Values
    var values=PacificPreferences.Values()
    var changes:PacificPreferences.Values {values.filter{old[$0.key] != $0.value}}
}
private var draft:PreferenceDraft?
func lockPreferences() {draft=nil}
private func savePreferences(_ name:String) {
    guard page=="report",let edit=draft,edit.name==name else {return}
    do {
        try nativePrefs.commit(edit)
        lockPreferences()
    } catch PreferenceError.conflict {
        lockPreferences()
        nativePrefs.readSaved(name)
        complain("Another change arrived. Reopen the editor to review the latest values.")
    } catch {complain("The preferences could not be saved. Check the file permissions.")}
}
func preferenceInspector(_ body:Box,_ name:String) {
    guard let fields=nativePrefs.book.sections[name] else {return}
    let (note,rows)=nativePrefs.inspect(name),area=body.inset(14)
    let editing=draft?.name==name
    let head=area.child(0,0,area.w,30)
    gpu.text(gpu.fitted(name+".plist",area.w-130,15,face:.semibold),head.x+3,head.cy,15,ink,true)
    if editing {
        smallButton(head.child(head.w-116,1,116,28),"Save & Lock",primary:true){savePreferences(name)}
    } else {
        smallButton(head.child(head.w-94,1,94,28),"Unlock",primary:true){
            guard page=="report" else {return}
            do {draft=try nativePrefs.beginEditing(name)}
            catch {complain("Could not open the preferences for editing.")}
        }
    }
    let bar=area.child(0,37,area.w,28)
    if editing {
        smallButton(bar.child(0,0,139,26),"Restore Defaults"){
            guard draft?.name==name else {return}
            draft?.values=Dictionary(uniqueKeysWithValues:fields.map{($0.key,$0.value)})
        }
        smallButton(bar.child(bar.w-76,0,76,26),"Cancel"){lockPreferences()}
        if bar.w>410 {gpu.text("Review before saving",bar.x+153,bar.cy,12,muted)}
    } else {
        gpu.text(gpu.fitted("Locked   ·   Only the listed controls can be edited.",bar.w-6,13),bar.x+3,bar.cy,13,muted)
    }
    let list=area.child(0,74,area.w,area.h-74),pitch=82
    let y=fields.count*pitch+10
    settingsScroll(list,y+(rows.isEmpty ? 30:34+26*rows.count)) { p in
        for (i,row) in fields.enumerated() {
            let r=p.child(0,i*pitch,p.w-8,pitch-6)
            let value=editing ? draft?.values[row.key] ?? nativePrefs.current(row):nativePrefs.current(row)
            gpu.paint(r,colors.fill,9)
            let many=row.choices.count
            let isSwitch=row.value == .boolean(false) || row.value == .boolean(true)
            let w=editing && !isSwitch ? min(r.w/2,many*61):76
            gpu.text(gpu.fitted(row.title,r.w-w-34,14,face:.medium),r.x+12,r.y+18,14,ink,face:.medium)
            let detail=row.key+"   ·   Default "+row.label(row.value)
            gpu.text(gpu.fitted(detail,r.w-24,12),r.x+12,r.y+42,12,muted)
            if let text=row.note {gpu.text(gpu.fitted(text,r.w-24,12),r.x+12,r.y+60,12,muted)}
            else {gpu.text(value==row.value ? "Default value":"Custom value",r.x+12,r.y+60,12,muted)}
            if !editing {
                rightText(row.label(value),r.right-14,r.y+18,w,ink)
            } else if case .boolean(let yes)=value {
                switchControl(r.right-14,r.y+19,yes,true){
                    if draft?.name==name {draft?.values[row.key] = .boolean(!yes)}
                }
            } else {
                for (j,item) in row.choices.enumerated() {
                    let cell=Box(r.right-w-10+j*w/many,r.y+5,w/many-2,26)
                    let active=item==value
                    if active {gpu.rect(cell,tint,6,0.18)}
                    else {gpu.paint(cell,colors.module,6)}
                    gpu.text(gpu.fitted(row.names[j],cell.w-3,12),cell.cx,cell.cy,12,ink,center:true,face:active ? .semibold:.regular)
                    button(cell){if draft?.name==name {draft?.values[row.key]=item}}
                }
            }
        }
        if rows.isEmpty {
            if note.hasPrefix("Couldn") {gpu.text(note,p.x+8,p.y+y+12,13,muted)}
            return
        }
        gpu.text("Other values   ·   Read only",p.x+8,p.y+y+10,13,muted,true)
        let columns=[10,p.w*35/100,p.w*53/100,p.w*78/100,p.w-4]
        for (i,row) in rows.enumerated() {
            let r=p.child(0,y+29+i*26,p.w-8,26)
            if i%2==1 {gpu.rect(r,ink,4,0.035)}
            for (j,field) in [row.0,row.1,row.2,row.3].enumerated(){
                gpu.text(gpu.fitted(field,columns[j+1]-columns[j]-8,12),r.x+columns[j],r.cy,12,j==1 ? muted:ink)
            }
        }
    }
}
