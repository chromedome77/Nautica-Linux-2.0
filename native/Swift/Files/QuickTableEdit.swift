import PacificNativeKit

extension QuickTable {
    func beginEdit() {
        guard let selected else {return}
        edit=TableEdit(quickKey,selected,table)
    }
}

final class TableEdit {
    let field:Editor
    private let cell:DelimitedTable.Cell,key:String
    private var copy=false,busy=false,problem=""
    init(_ key:String,_ cell:DelimitedTable.Cell,_ table:DelimitedTable) {
        self.key=key;self.cell=cell
        field=Editor(table.cell(cell.row,cell.column))
        field.buffer.select(0..<field.buffer.chars.count)
        let permissions=isOtherFile(key) ? sharedPermissions(key):volume.permissions(String(key.dropFirst(6)))
        let writable=permissions.map{$0.mine && $0.bits & 0o311 == 0o200} ?? false
        copy = !writable || (isOtherFile(key) ? otherMode != "write":!key.hasPrefix("local:") || key.hasPrefix("local:Trash/"))
    }
    private func save(_ view:QuickTable) {
        guard !busy,quickTable===view,quickKey==key else {return}
        guard !field.buffer.text.utf8.elementsEqual(field.saved.utf8) else {view.edit=nil;return}
        guard let changed=view.table.replacing(cell,with:field.buffer.text) else {
            problem="Check the value and keep the file within 256 KiB.";return
        }
        func finish(_ error:String?,_ newKey:String) {
            guard quickTable===view,view.edit===self,quickKey==key else {return}
            busy=false
            if let error {problem=error;copy=true;dirty();return}
            quickKey=newKey;view.table=changed;view.edit=nil;view.changed(afterSave:true)
            refreshNativeFiles();dirty()
        }
        if copy {
            let path="Documents/"+volume.unused(itemTitle(key),in:"Documents",copy:true)
            guard volume.saveNew(Array(changed.source.utf8),at:path) else {problem="Couldn’t create a copy in Documents.";return}
            finish(nil,"local:"+path)
        } else if isOtherFile(key) {
            busy=true
            saveOther(key,old:view.table.source,new:changed.source){finish($0,self.key)}
        } else {
            let ok=volume.saveTable(changed,at:String(key.dropFirst(6)),previous:view.table.source)
            finish(ok ? nil:"The file changed or can’t be saved. Save a copy in Documents.",key)
        }
    }
    func key(_ a:Int32,_ b:Int32,_ command:Bool,_ view:QuickTable) {
        guard !busy else {return}
        if a==0xff1b || (command && a==46) {view.edit=nil;return}
        if command && a==115 || a==0xff0d && shift_pressed()==0 {save(view);return}
        if command {
            if let action=[97:"Select All",99:"Copy",118:"Paste",120:"Cut",122:shift_pressed()==0 ? "Undo":"Redo"][Int(a)] {field.edit(action)}
            else if (0xff51...0xff54).contains(a) || a==0xff08 {field.key(a,b)}
        } else {field.key(a,b)}
    }
    func draw(_ area:Box,_ view:QuickTable) {
        let w=min(490,area.w-32),h=min(228,area.h-22)
        hits.removeAll(keepingCapacity:true);button(full){}
        gpu.rect(area.inset(-10),0,11,dark ? 0.36:0.16)
        let b=movableSheet(Box(area.cx-w/2,area.cy-h/2,w,h),41,key:"editCell",radius:13)
        let title="Edit Cell   ·   Row \(cell.row+(view.table.header ? 0:1))   ·   "+String(view.table.title(cell.column).prefix(80))
        gpu.text(gpu.fitted(title,w-36,14,face:.semibold),b.x+18,b.y+23,14,ink,face:.semibold)
        let box=b.child(18,43,w-36,h-126)
        card(box,7,colors.field.rgb,tint);gpu.outline(box.inset(-1),8,tint,0.42)
        field.area=box.inset(8)
        field.drawText(focused:!busy,ink:ink,selected:0xffffff,mark:Color(tint,1))
        let detail=busy ? "Saving…":!problem.isEmpty ? problem:copy ? "A new copy will be saved in Documents.":"Shift-Return inserts a line break."
        gpu.text(gpu.fitted(detail,box.w,12),box.x,box.bottom+17,12,problem.isEmpty ? muted:ink)
        guard !busy else {return}
        button(box) {
            self.field.point(pointerX,pointerY,drag:false)
            slide={self.field.point($0,pointerY,drag:true)}
        }
        hits[hits.count-1].pointer="text"
        scrollIndicator(box,field.offset*field.rowHeight,max(0,field.rows.count-field.visible)*field.rowHeight,inside:true){self.field.offset=$0/self.field.rowHeight}
        smallButton(b.child(w-210,h-43,84,26),"Cancel"){view.edit=nil}
        smallButton(b.child(w-115,h-43,97,26),copy ? "Save Copy":"Save",primary:true){self.save(view)}
    }
}
