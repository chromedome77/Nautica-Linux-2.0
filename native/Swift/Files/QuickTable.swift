import PacificNativeKit

final class QuickTable {
    typealias Cell=DelimitedTable.Cell
    var table:DelimitedTable
    var selected:Cell?,edit:TableEdit?
    private var filter=NameEntry(""),find=NameEntry("")
    private enum Focus:Equatable {case filter,find,heading(Int)}
    private var focus:Focus?,matches=[Cell](),match=0,lastClick=0.0
    private var widths=[Int](),side=0,overflow=0,lines=1,reveal:Int?
    private let pitch=26
    private var numbers=Set<Int>()
    var height:Int {min(596,max(322,170+pitch*table.records.count))}
    init(_ table:DelimitedTable) {
        self.table=table
        measure()
    }
    private func singleLine(_ value:String)->String {
        String(value.prefix(160).map{$0.isNewline || $0=="\t" ? " ":$0})
    }
    private func measure() {
        widths=Array(repeating:94,count:table.columns)
        var words=Set<Int>()
        numbers=[]
        for (r,row) in table.records.prefix(40).enumerated() {
            for (c,value) in row.enumerated() {
                if r>0 && !value.isEmpty {
                    if Double(value)?.isFinite==true {numbers.insert(c)} else {words.insert(c)}
                }
                if widths[c]>=340 {continue}
                let w=gpu.measure(singleLine(value),13,face:r==0 ? .semibold:.regular)
                widths[c]=max(widths[c],min(340,w+(r==0 ? 38:20)))
            }
        }
        numbers.subtract(words)
    }
    private func show(_ cell:Cell) {
        guard let row=table.visible.firstIndex(of:cell.row) else {selected=nil;return}
        selected=cell;reveal=cell.column
        quickScroll=max(0,min(row,max(quickScroll,row-lines+1)))
    }
    private func locate(_ step:Int=0) {
        if step==0 {
            matches=table.find(find.value)
            match=selected.flatMap{matches.firstIndex(of:$0)} ?? 0
            if selected != nil {return}
        }
        guard !matches.isEmpty else {return}
        match=(match+step+matches.count)%matches.count
        show(matches[match])
    }
    func changed(afterSave:Bool=false) {
        if afterSave {measure();focus=nil}
        lastClick=0
        if !afterSave {quickScroll=0}
        if let selected {show(selected)}
        locate()
    }
    private func narrow(_ column:Int?) {
        table.filter(filter.value,column:column);changed()
    }
    private func sort(_ column:Int?) {
        table.sort(column);changed()
    }
    private func clear(_ field:Focus) {
        if field == .filter {filter=NameEntry("");narrow(table.scope)}
        else {find=NameEntry("");locate()}
    }
    func scroll(_ delta:Int) {
        if let edit {edit.field.offset=max(0,edit.field.offset+delta)}
        else if shift_pressed() != 0 && overflow>0 {side=min(overflow,max(0,side+delta*30))}
        else {quickScroll=max(0,min(quickMax,quickScroll+delta))}
        dirty()
    }
    func key(_ a:Int32,_ b:Int32,command:Bool=false)->Bool {
        defer {dirty()}
        if let edit {edit.key(a,b,command,self);return true}
        let shift=shift_pressed() != 0
        if command {
            switch a {
            case 102:focus=shift ? .filter:.find
                if shift {filter.selected=true} else {find.selected=true}
                return true
            case 103:focus = .find;locate(shift ? -1:1);return true
            case 101:beginEdit();return true
            case 119:overlay="";return true
            case 99 where focus==nil:
                if let selected {pasteboard=table.cell(selected.row,selected.column)}
                return true
            default:break
            }
        }
        if !command && (a==0xff09 || a==0xfe20) {
            let backward=shift || a==0xfe20
            switch focus {
            case .filter:focus=backward ? .heading(table.columns-1):.find
            case .find:focus=backward ? .filter:.heading(0)
            case .heading:focus=backward ? .find:.filter
            case nil:focus=backward ? .heading(table.columns-1):.filter
            }
            if case .heading(let c)=focus {reveal=c}
            return true
        }
        if focus == .find || focus == .filter {
            let searching=focus == .find
            if a==0xff1b || (command && a==46) {
                clear(searching ? .find:.filter)
                focus=nil;return true
            }
            if a==0xff0d {
                if searching {locate(shift ? -1:1)} else {focus=nil}
                return true
            }
            var held=command && a==118 ? pasteboard:""
            if searching {
                let prior=find.value
                _=find.press(a,b,command:command,shift:shift,clipboard:&held)
                if find.value != prior {selected=nil;locate()}
            } else {
                _=filter.press(a,b,command:command,shift:shift,clipboard:&held)
                if filter.value != table.query {narrow(table.scope)}
            }
            if command && (a==99 || a==120) && !held.isEmpty {pasteboard=held}
            return true
        }
        if command {return false}
        if case .heading(let c)=focus {
            if a==0xff51 || a==0xff53 {
                let next=min(table.columns-1,max(0,c+(a==0xff51 ? -1:1)))
                focus = .heading(next);reveal=next;return true
            }
            if a==0xff0d || a==32 {sort(c);return true}
            if a==0xff1b {focus=nil;return true}
            if a==0xff54,let row=table.visible.first {show(Cell(row,c));focus=nil;return true}
        }
        if let selected,let index=table.visible.firstIndex(of:selected.row),(0xff51...0xff54).contains(a) {
            let i=min(table.visible.count-1,max(0,index+(a==0xff52 ? -1:a==0xff54 ? 1:0)))
            let c=min(table.columns-1,max(0,selected.column+(a==0xff51 ? -1:a==0xff53 ? 1:0)))
            show(Cell(table.visible[i],c));return true
        }
        switch a {
        case 0xff50:quickScroll=0
        case 0xff57:quickScroll=quickMax
        case 0xff55,0xff56:quickScroll=min(quickMax,max(0,quickScroll+(a==0xff55 ? -lines:lines)))
        default:return false
        }
        return true
    }

    private func search(_ b:Box,_ field:Focus) {
        let active=focus==field,searching=field == .find
        let entry=searching ? find:filter
        card(b,7,colors.field.rgb,active ? tint:colors.keyline.rgb)
        if active {gpu.outline(b.inset(-1),8,tint,0.45)}
        symbol("search",b.x+15,b.cy,15,active ? tint:muted)
        var right=b.right-7
        if !entry.value.isEmpty {right-=19}
        if searching && !find.value.isEmpty && b.w>165 {
            let label=matches.isEmpty ? "No matches":"\(match+1) of \(matches.count)"
            right-=gpu.measure(label,11)+6
            gpu.text(label,right+4,b.cy,11,muted)
        }
        let clip=Box(b.x+25,b.y+2,max(12,right-b.x-25),b.h-4)
        if entry.value.isEmpty {gpu.text(searching ? "Find":"Filter rows",clip.x+4,b.cy,13,muted,limit:clip.w-4)}
        let from=drawEntry(entry,clip,13,active:active)
        button(b){
            self.focus=field
            func move(_ x:Int,_ extend:Bool) {
                let i=gpu.column(entry.value,x-clip.x-3+from,13)
                if searching {self.find.move(i,extend:extend)} else {self.filter.move(i,extend:extend)}
            }
            move(pointerX,shift_pressed() != 0);slide={move($0,true)}
        }
        hits[hits.count-1].pointer="text"
        if !entry.value.isEmpty {
            let clear=b.child(b.w-25,2,24,24)
            let over=button(clear){self.clear(field);self.focus=field}
            gpu.rect(clear.inset(5),muted,7,over ? 1:0.8)
            symbol("close",clear.cx,clear.cy,10,colors.field.rgb)
        }
    }
    private func tools(_ area:Box) {
        let scopeWidth=min(156,max(90,area.w/5))
        let w=max(50,min(270,(area.w-scopeWidth-94)/2))
        search(area.child(0,0,w,28),.filter)
        let scope=area.child(w+7,0,scopeWidth,28)
        let over=button(scope){
            func choice(_ c:Int?)->MenuItem {
                let name=c.map{self.singleLine(self.table.title($0))} ?? "All Columns"
                return MenuItem(name=="-" ? "Column \((c ?? 0)+1)":name,checked:c==self.table.scope) {
                    self.narrow(c);self.focus = .filter
                }
            }
            titlePopup(scope,[choice(nil),.divider]+(0..<self.table.columns).map{choice($0)})
        }
        if over || table.scope != nil {gpu.rect(scope,table.scope==nil ? ink:tint,6,0.09)}
        let label=table.scope.map{singleLine(table.title($0))} ?? "All Columns"
        gpu.text(gpu.fitted(label,scope.w-29,12,face:.medium),scope.x+7,scope.cy,12,table.scope==nil ? ink:tint,face:.medium)
        symbol("down",scope.right-12,scope.cy,11)
        let right=area.right-65
        search(Box(right-w,area.y,w,28),.find)
        for i in 0...1 {
            let buttonBox=Box(right+5+i*30,area.y,30,28)
            if !matches.isEmpty,button(buttonBox,{self.locate(i==0 ? -1:1)}) {gpu.rect(buttonBox,ink,6,0.09)}
            symbol(i==0 ? "up":"down",buttonBox.cx,buttonBox.cy,14,matches.isEmpty ? muted:ink)
        }
    }
    private func footer(_ b:Box) {
        let count=table.visible.count,total=table.count
        let text=(table.query.isEmpty ? "\(total)":"\(count) of \(total)")+(total==1 ? " row":" rows")
        gpu.text(text,b.x+4,b.cy,12,muted)
        let mark=Box(b.right-193,b.cy-7,14,14)
        if table.header {gpu.rect(mark,tint,4);symbol("check",mark.cx,mark.cy,12,0xffffff)}
        else {card(mark,4,colors.field.rgb,colors.keyline.rgb)}
        gpu.text("Header Row",mark.right+6,b.cy,12,ink)
        button(mark.child(-4,-6,109,26)){self.focus=nil;self.table.useHeader(!self.table.header);self.changed()}
        let reset=Box(b.right-74,b.cy-12,74,24)
        smallButton(reset,"Reset",enabled:table.sortedColumn != nil || !table.query.isEmpty || table.scope != nil || !find.value.isEmpty) {
            self.focus=nil;self.find=NameEntry("");self.filter=NameEntry("");self.selected=nil
            self.table.filter("");self.sort(nil);self.side=0
        }
        let start=b.x+gpu.measure(text,12)+22,room=mark.x-start-18
        if room>100 {
            let detail=selected.map{singleLine(table.cell($0.row,$0.column))} ?? (count>0 ? "Double-click a cell to edit":"")
            gpu.text(gpu.fitted(detail,room,12),start,b.cy,12,selected==nil ? muted:ink)
        }
    }
    func draw(_ area:Box) {
        button(area){self.focus=nil;self.selected=nil}
        tools(area)
        footer(area.child(0,area.h-27,area.w,27))
        let head=area.child(0,37,area.w,28),total=widths.reduce(0,+)
        overflow=max(0,total-area.w);side=min(side,overflow)
        let body=Box(area.x,head.bottom,area.w,max(1,area.bottom-head.bottom-(overflow>0 ? 45:32)))
        lines=max(1,body.h/pitch)
        quickMax=max(0,table.visible.count-lines);quickScroll=min(quickMax,quickScroll)
        var edges=[0]
        for (i,w) in widths.enumerated() {edges.append(edges[i]+w+max(0,area.w-total)*(i+1)/widths.count-max(0,area.w-total)*i/widths.count)}
        if let c=reveal {
            side=max(0,min(edges[c],max(side,edges[c+1]-area.w)));reveal=nil
        }
        gpu.rect(head,tile,5)
        let shown=table.visible.dropFirst(quickScroll).prefix(lines)
        for i in 0..<shown.count where (quickScroll+i)%2==1 {gpu.rect(body.child(0,i*pitch,body.w,pitch),ink,4,dark ? 0.055:0.035)}
        let needle=find.value.lowercased()
        gpu.clipped(area) {
            for c in widths.indices where edges[c+1]>side && edges[c]<side+area.w {
                let box=head.child(edges[c]-side,0,edges[c+1]-edges[c],head.h)
                let sorted=table.sortedColumn==c
                let over=button(box){self.focus=nil;self.sort(c)}
                if sorted || over {gpu.rect(box,sorted ? tint:ink,5,sorted ? 0.11:0.06)}
                if focus == .heading(c) {gpu.outline(box.inset(1),5,tint)}
                if c>0 {gpu.rect(box.child(0,6,1,16),ink,0,0.16)}
                let title=gpu.fitted(singleLine(table.title(c)),box.w-34,12,face:.semibold)
                let numeric=numbers.contains(c)
                gpu.text(title,numeric ? box.right-26-gpu.measure(title,12,face:.semibold):box.x+9,box.cy,12,ink,face:.semibold)
                if sorted || over {symbol(sorted && !table.ascending ? "down":"up",box.right-14,box.cy,12,sorted ? tint:muted)}
                for (i,r) in shown.enumerated() {
                    let place=Box(box.x,body.y+i*pitch,box.w,pitch),cell=Cell(r,c)
                    let value=table.cell(r,c)
                    button(place){
                        let twice=self.selected==cell && frame_time()-self.lastClick<0.38
                        self.selected=cell;self.focus=nil;self.lastClick=frame_time()
                        if twice {self.beginEdit()}
                    }
                    if !needle.isEmpty && value.lowercased().contains(needle) {gpu.rect(place.inset(1),0xffbe21,4,dark ? 0.32:0.48)}
                    if selected==cell {gpu.rect(place.inset(1),tint,4,0.12);gpu.outline(place.inset(1),4,tint)}
                    if numeric {trailing(singleLine(value),box.right-26,place.cy,box.w-35,13,ink)}
                    else {gpu.text(gpu.fitted(singleLine(value),box.w-18,13),box.x+9,place.cy,13,ink)}
                }
            }
        }
        if shown.isEmpty {
            gpu.text(table.count==0 ? "No data rows":"No matching rows",body.cx,body.cy-10,15,ink,center:true,face:.semibold)
            gpu.text(table.count==0 ? "Turn off Header Row to include the first row.":"Clear the filter or choose another column.",body.cx,body.cy+13,13,muted,center:true)
        }
        scrollIndicator(body,quickScroll*pitch,quickMax*pitch){quickScroll=($0+self.pitch/2)/self.pitch}
        if overflow>0 {
            let track=Box(area.x,body.bottom,area.w,12),w=max(30,track.w*track.w/total)
            let x=track.x+side*(track.w-w)/overflow
            gpu.rect(Box(x,track.y+3,w,6),muted,3,0.5)
            button(track){
                let grab=(x..<x+w).contains(pointerX) ? pointerX-x:w/2
                slide={self.side=max(0,min(self.overflow,($0-track.x-grab)*self.overflow/max(1,track.w-w)))}
                slide?(pointerX)
            }
        }
        edit?.draw(area,self)
    }
}
