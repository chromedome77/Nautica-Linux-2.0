import PacificNativeKit

/// Edit › Show Clipboard: what the clipboard holds, and what it held before. clipboard_service.py keeps the history in memory
/// and leaves passwords out. Here are only the beginnings of the texts.
private struct Copy {
    let number:String,kind:String,forms:String,lines:[String]
    var icon:String {kind=="files" ? "folder":kind=="picture" ? "pictures":kind=="audio" ? "player":"documents"}
}
private var copies=[Copy](),now="",marked=0,first=0
private let shown=7,rowHeight=40
let clipboardItem=MenuItem("Show Clipboard"){showClipboard()}

func showClipboard() {receiveHistory();marked=0;first=0;overlay="clipboard";dirty()}
func receiveHistory() {
    let rows=readRows("/run/clipboard/history")
    now=rows.first?.first ?? ""
    copies=rows.dropFirst().compactMap{$0.count==4 ? Copy(number:$0[0],kind:$0[1],forms:$0[2],lines:$0[3].split(separator:"\u{1f}",omittingEmptySubsequences:false).map(String.init)):nil}
    marked=min(marked,max(0,copies.count-1));scrollClipboard(0)
    if overlay=="clipboard" || overlay=="spotlight" {dirty()}
}
func scrollClipboard(_ step:Int) {first=max(0,min(copies.count-shown,first+step));dirty()}
private func pick(_ index:Int) {
    guard copies.indices.contains(index) else {return}
    if copies[index].number != now {sendClipboard("pick",copies[index].number)}
    marked=0;first=0
}
func clipboardKey(_ key:Int32) {
    switch key {
    case 0xff1b:overlay=""
    case 0xff52,0xff54:
        marked=max(0,min(copies.count-1,marked+(key==0xff54 ? 1:-1)))
        first=max(0,min(marked,max(first,marked-shown+1)))
    case 0xff0d,0xff8d:pick(marked);overlay=""
    default:return
    }
    dirty()
}
func clipboardPanel() {
    let rows=min(shown,max(1,copies.count)),position=SheetPosition.named(overlay)
    let b=position.frame(Box((width-440)/2,max(40,(height-(250+rows*rowHeight))/2),440,250+rows*rowHeight))
    if compactFrames {floatingPanel(b,position,"Clipboard")} else {
        shadow(b,15);card(b,15,colors.pane.rgb,stroke);button(b){}
        position.handle(b,35)
        for i in 0...2 {gpu.light(i,"on",b.x+18+i*26,b.y+18,16)}
        button(b.child(6,6,24,24)){overlay=""}
        gpu.text("Clipboard",b.cx,b.y+18,14,ink,center:true,face:.semibold)
        gpu.rect(b.child(0,35,b.w,1),stroke)
    }
    let top=b.child(14,47,b.w-28,112)
    card(top,8,panel,stroke)
    if let copy=copies.first(where:{$0.number==now}) {
        gpu.clipped(top.inset(1)) {
            for (i,line) in copy.lines.prefix(5).enumerated() {
                gpu.text(gpu.fitted(i==4 && copy.lines.count>5 ? "…":line,top.w-24,13),top.x+12,top.y+17+i*19,13,ink)
            }
        }
        gpu.text(gpu.fitted("Contains: "+copy.forms,b.w-32,11),b.x+16,b.y+171,11,muted)
    } else {
        gpu.text(now=="secret" ? "A password. It isn’t shown or kept.":"The clipboard is empty.",top.cx,top.cy,13,muted,center:true)
    }
    gpu.text("Recently Copied",b.x+16,b.y+194,11,muted,face:.semibold)
    let list=b.child(8,204,b.w-16,rows*rowHeight)
    if copies.isEmpty {gpu.text("Nothing yet",list.cx,list.cy,13,muted,center:true)}
    for (i,copy) in copies.enumerated().dropFirst(first).prefix(rows) {
        let row=Box(list.x,list.y+(i-first)*rowHeight,list.w,rowHeight-2)
        let over=button(row){pick(i)}
        if over || i==marked {gpu.rect(row,ink,6,over ? 0.12:0.07)}
        symbol(copy.icon,row.x+18,row.cy,18)
        let title=copy.lines.first{!$0.allSatisfy(\.isWhitespace)} ?? " ",more=copy.kind=="files" && copy.lines.count>1 ? " and \(copy.lines.count-1) more":""
        gpu.text(gpu.fitted(title,row.w-90-gpu.measure(more,13),13)+more,row.x+38,row.y+13,13,ink)
        gpu.text(copy.forms,row.x+38,row.y+28,10,muted)
        if copy.number==now {symbol("check",row.right-18,row.cy,14,tint)}
    }
    let foot=b.bottom-24
    gpu.text("Kept until you sign out. Marked passwords aren’t.",b.x+16,foot,11,muted)
    if copies.count>1 {action(Box(b.right-124,foot-13,110,26),"Clear History"){sendClipboard("wipe","1")}}
}

func matchingCopies(_ term:String)->[App] {
    copies.compactMap {copy in
        guard let line=copy.lines.first(where:{!$0.isEmpty && (term.isEmpty || $0.lowercased().contains(term))}) else {return nil}
        return App("clip:"+copy.number,line,copy.kind=="picture" ? "pictures":copy.kind=="files" ? "folder":copy.kind=="audio" ? "player":"file")
    }
}
func restoreCopy(_ number:String) {
    if let i=copies.firstIndex(where:{$0.number==number}) {pick(i)}
    clearInput()
}
