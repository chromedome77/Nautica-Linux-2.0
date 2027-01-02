import PacificNativeKit

/// Emoji & Symbols, and the menus of text fields. They lie above everything, also above a search or a dialog, which stay open.
private let layers:Set<String>=["characters","characterItem","textField","promptField","launcherItem"]
private var beneath=[String]()
private var table=[SpecialCharacter](),sections=[(name:String,range:Range<Int>)](),loaded=false
private var wanted="",chosen=0,offset=0,limit=0,itemAt=0
private var place=Box(0,0,0,0),lines=[Line](),shown=[Int](),jumps=[(row:Int,name:String)](),stale=true
private var keys=OptionKeys()
var textAreas=[(box:Box,window:String,field:String)](),promptArea=Box(0,0,0,0),launcherAreas=[(Box,String)]()
let characterChoices=["characters_recent","characters_tone"]
private let columns=9,cell=36

private enum Line {
    case title(String),cells(Range<Int>)
    var height:Int {if case .title=self {return 28};return cell}
}
private var tone:Int {Int(prefs["characters_tone"] ?? "").map{max(0,min(5,$0))} ?? 0}
private var recent:[String] {(prefs["characters_recent"] ?? "").split(separator:" ").map(String.init)}
var layered:Bool {layers.contains(overlay)}

/// After a menu or the picker has closed, what was open under it is there again.
func settleLayer() {
    guard !layered,!beneath.isEmpty else {return}
    if overlay.isEmpty {overlayLayers=beneath}
    launcherTarget=""
    beneath=[]
}
private func lay(_ name:String,_ x:Int,_ y:Int) {
    if !layered {beneath=overlayLayers}
    resetMenu();overlay=name;menuX=x;menuY=y;menuTrailing=false;dirty()
}
/// Everything else is drawn as if the layer were not there.
func drawBeneath(_ draw:()->Void) {
    let top=layered ? overlay:""
    if !top.isEmpty {overlayLayers=beneath}
    draw()
    if !top.isEmpty {overlay=top}
}
func drawLayer() {
    guard layered else {return}
    drawing=""
    let current=overlay
    if current=="characters" || current=="characterItem" {picker()}
    if current=="characters" {return}
    button(full){overlay=current=="characterItem" ? "characters":""}
    switch current {
    case "characterItem":drawMenu(current,itemMenu(),minimum:190)
    case "textField":drawMenu(current,queryMenu())
    case "promptField":drawMenu(current,promptMenu())
    case "launcherItem":drawMenu(current,launcherMenu())
    default:break
    }
}

// MARK: Typing

/// The Option layer of a Mac keyboard. Terminal programs get Option as Meta instead.
func optionTyped(_ key:Int32,_ code:Int32)->Bool {
    let typing=terminal_modifiers(),terminal=isTerminal(page) && overlay.isEmpty && inputSheet==nil && pending==nil
    guard code>=32,code != 127,!terminal,let scalar=Unicode.Scalar(Int(code)) else {
        if (0xff00...0xff9f).contains(key) {keys.forget()}
        return false
    }
    guard let text=keys.typed(Character(scalar),option:typing&2 != 0) else {return false}
    for s in text.unicodeScalars {
        if layered {characterKey(0,Int32(s.value))} else {keyPress(0,Int32(s.value))}
    }
    dirty();return true
}
private var searching:Bool {
    overlay=="spotlight" || overlay=="launcher" || (overlay.isEmpty && searchTyping)
}
private func addQuery(_ text:String) {
    for c in text where !c.isNewline && c != "\t" && query.count<48 {query.append(c)}
    cursor = -1;if focusField != "panes" {scroll=0}
}
/// The one way for a whole text into whatever has the keyboard. The same places as in keyPress, in the same order.
@discardableResult func typeText(_ text:String)->Bool {
    settleLayer()
    let held=typedText;typedText=text
    defer {typedText=held;dirty()}
    if overlay=="quick",let quickTable {return quickTable.key(118,0,command:true)}
    if overlay=="writing" {suggestion?.key(118,0,command:true);return true}
    if overlay=="terminalProfiles" {terminalProfilesKey(118,0,true);return true}
    if overlay=="frameColor" {frameColorKey(118,0,true);return true}
    if overlay=="routerSetup" {routerKey(118,0,true);return true}
    if overlay=="networkSheet" {networkKey(118,0,true);return true}
    if ["firewallSheet","server"].contains(overlay) {return false}
    if inputSheet != nil {questionKey(118,0,command:true);return true}
    guard pending==nil,!asking else {return false}
    if overlay.isEmpty {
        if page=="player",playerSearchKey(118,0,command:true) {return true}
        if isTerminal(page) {return terminalPaste(text)}
        if page=="assistant" {assistantShortcut(118);return true}
        if isEditor(page) {
            editor.edit("Paste")
            return true
        }
        if let note=stickies[page] {
            if note.note.collapsed {return false}
            note.insert(text);note.editor.reveal=true;return true
        }
    }
    if searching {addQuery(text);return true}
    return false
}
/// Copy, cut and paste for the search fields, which have no selection.
func queryShortcut(_ key:Int32)->Bool {
    guard searching,!(page=="assistant" || isTerminal(page)) || !overlay.isEmpty,!(overlay.isEmpty && isText(page)) else {return false}
    switch key {
    case 118:addQuery(pasteboard)
    case 99,120:
        if query.isEmpty {return false}
        pasteboard=query
        if key==120 {query="";addQuery("")}
    default:return false
    }
    dirty();return true
}

// MARK: Menus of text fields

let symbolsItem=MenuItem("Emoji & Symbols","⌃⌘Space"){openCharacters()}
func queryMenu()->[MenuItem] {
    func item(_ title:String,_ hint:String,_ key:Int32,_ enabled:Bool)->MenuItem {MenuItem(title,hint,enabled:enabled){settleLayer();_=queryShortcut(key)}}
    return [item("Cut","⌘X",120,!query.isEmpty),item("Copy","⌘C",99,!query.isEmpty),item("Paste","⌘V",118,!pasteboard.isEmpty),
            MenuItem("Clear",enabled:!query.isEmpty){settleLayer();query="";addQuery("")},.divider,symbolsItem]
}
private func promptMenu()->[MenuItem] {
    let value=inputSheet?.entry.value ?? "",some=inputSheet?.entry.range.isEmpty==false && inputSheet?.secure != true
    return [MenuItem("Cut","⌘X",enabled:some){settleLayer();questionKey(120,0,command:true)},MenuItem("Copy","⌘C",enabled:some){settleLayer();questionKey(99,0,command:true)},
            MenuItem("Paste","⌘V",enabled:!pasteboard.isEmpty){settleLayer();questionKey(118,0,command:true)},
            MenuItem("Select All","⌘A",enabled:!value.isEmpty){settleLayer();questionKey(97,0,command:true)},.divider,symbolsItem]
}
private(set) var launcherTarget=""
private func launcherMenu()->[MenuItem] {
    let id=launcherTarget,pinned=pins.contains(id)
    var items=[MenuItem("Open"){settleLayer();if let item=matches.first(where:{$0.id==id}) {select(item)}}]
    guard apps.contains(where:{$0.id==id}) else {return items}
    items.append(MenuItem("Show in Finder","⌘R"){settleLayer();revealApplication(id)})
    if let permissions=appPermissionsItem(id) {items.append(permissions)}
    if !isWindowsApp(id) && id != "files" && id != "launcher" {
        items += [.divider,MenuItem(pinned ? "Remove from Dock":"Keep in Dock"){
            if pinned {pins.removeAll{$0==id};hear(.poof)} else {pins.append(id)}
        }]
    }
    if let item=removalItem(id) {items += [.divider,item]}
    return items
}
func revealSearchResult() {
    if overlay=="launcherItem" {
        let id=launcherTarget
        overlay="";settleLayer();revealApplication(id)
    } else {
        let results=matches
        if !results.isEmpty {revealApplication(results[min(results.count-1,max(0,cursor))].id)}
    }
}
/// Right click on a text field, in the launcher or in the picker.
func textContext(_ x:Int,_ y:Int)->Bool {
    pointerX=x;pointerY=y
    if overlay=="characters" || overlay=="characterItem" {
        if place.has(x,y) {
            overlay="characters"
            if let i=characterAt(x,y) {itemAt=i;chosen=i;lay("characterItem",x+1,y+1)}
        } else {overlay=""}
        dirty();return true
    }
    settleLayer()
    if layered {overlay="";settleLayer()}
    if inputSheet != nil {
        if promptArea.has(x,y) {inputSheet?.entry.selected=false;lay("promptField",x+1,y+1)}
        return true
    }
    guard pending==nil,!asking else {return false}
    if overlay=="launcher" || overlay=="spotlight",let hit=launcherAreas.last(where:{$0.0.has(x,y)}) {
        launcherTarget=hit.1;lay("launcherItem",x+1,y+1);return true
    }
    guard let area=textAreas.last(where:{$0.box.has(x,y)}) else {return false}
    if area.window.isEmpty {
        guard overlay=="spotlight" || overlay=="launcher" else {return false}
    } else {
        guard overlay.isEmpty,shownStack.reversed().first(where:{windowBox($0)?.has(x,y)==true})==area.window else {return false}
        if area.window != page {clearInput();focus(area.window)}
        if focusField != area.field {focusField=area.field;query=area.field=="activity" ? activitySearch:""}
    }
    lay("textField",x+1,y+1);return true
}

// MARK: The picker

func openCharacters() {
    settleLayer()
    if overlay=="characters" {overlay="";settleLayer();dirty();return}
    guard pending==nil,!asking else {beep();return}
    if !loaded {
        loaded=true
        table=readRows("icons/characters.tsv").compactMap(SpecialCharacter.init).filter{!$0.emoji || gpu.hasPicture(Character($0.text()))}
        for i in table.indices {
            if sections.last?.name==table[i].section {sections[sections.count-1].range=sections[sections.count-1].range.lowerBound..<i+1}
            else {sections.append((table[i].section,i..<i+1))}
        }
    }
    let w=columns*cell+20,h=392,home=windowBox(page) ?? full
    place=Box(max(8,min(width-w-8,home.cx-w/2)),max(Metric.barHeight+6,min(height-h-8,home.bottom-h-40)),w,h)
    wanted="";chosen=0;offset=0;stale=true
    lay("characters",0,0)
}
private func symbolIndex(_ text:String)->Int? {table.firstIndex{c in c.text()==text || (c.toned && (1...5).contains{c.text(tone:$0)==text})}}
private func arrange() {
    stale=false;lines=[];shown=[];jumps=[]
    func add(_ name:String,_ list:[Int]) {
        if list.isEmpty {return}
        jumps.append((lines.count,name));lines.append(.title(name))
        for start in stride(from:0,to:list.count,by:columns) {
            let part=list[start..<min(list.count,start+columns)]
            lines.append(.cells(shown.count..<shown.count+part.count));shown+=part
        }
    }
    if !wanted.isEmpty {add("Results",SpecialCharacter.search(table,wanted))}
    else {
        add("Frequently Used",recent.compactMap(symbolIndex))
        for s in sections {add(s.name,Array(s.range))}
    }
    chosen=max(0,min(shown.count-1,chosen))
}
private func top(_ line:Int)->Int {lines[..<line].reduce(0){$0+$1.height}}
private var grid:Box {place.child(10,48,place.w-20,place.h-48-64)}
private func characterAt(_ x:Int,_ y:Int)->Int? {
    guard grid.has(x,y) else {return nil}
    var line=grid.y-offset
    for l in lines {
        if case .cells(let r)=l,y>=line,y<line+cell {
            let i=r.lowerBound+(x-grid.x)/cell
            return r.contains(i) ? i:nil
        }
        line+=l.height
    }
    return nil
}
private func text(_ i:Int)->String {table[shown[i]].text(tone:tone)}
private func insert(_ i:Int,_ exact:String?=nil) {
    guard shown.indices.contains(i) else {beep();return}
    let item=table[shown[i]],value=exact ?? item.text(tone:tone),stay=shift_pressed() != 0,under=beneath
    // The list keeps the plain form, so that another skin tone doesn't add the same hand again.
    prefs["characters_recent"]=([item.text()]+recent.filter{$0 != item.text()}).prefix(27).joined(separator:" ")
    overlay=""
    if !typeText(value) {
        pasteboard=value
        postNotice("Emoji & Symbols","Copied \(value). Click into a text and paste it with ⌘V.","",quiet:true)
    }
    if stay {beneath=under;overlay="characters"}
    dirty()
}
private func itemMenu()->[MenuItem] {
    guard shown.indices.contains(itemAt) else {return []}
    let i=itemAt,item=table[shown[i]],value=text(i)
    func copy(_ title:String,_ s:String)->MenuItem {MenuItem(title){pasteboard=s;overlay="characters"}}
    var out=[MenuItem("Insert"){insert(i)},copy("Copy",value),
             copy("Copy Name",item.name),copy("Copy Code",value.unicodeScalars.map{"U+"+String($0.value,radix:16,uppercase:true)}.joined(separator:" "))]
    if item.toned {
        out += [.divider,MenuItem("Skin Tone",children:SpecialCharacter.tones.enumerated().map{n,name in
            MenuItem(item.text(tone:n)+"  "+name,checked:n==tone){prefs["characters_tone"]=String(n);overlay="characters"}
        })]
    }
    if recent.contains(item.text()) {
        out += [.divider,MenuItem("Remove from Frequently Used"){
            prefs["characters_recent"]=recent.filter{$0 != item.text()}.joined(separator:" ");stale=true;overlay="characters"
        }]
    }
    return out
}
private func jump(_ row:Int) {
    offset=min(limit,top(row))
    if lines.indices.contains(row+1),case .cells(let r)=lines[row+1] {chosen=r.lowerBound}
}
private func picker() {
    if stale {arrange()}
    let b=place
    button(full){overlay=""}
    shadow(b,11);gpu.paint(b,colors.window,11);gpu.outline(b,11,dark ? 0xffffff:0,dark ? 0.16:0.14)
    button(b){}
    let field=b.child(10,10,b.w-20,28)
    gpu.paint(field,colors.s_search,6);gpu.outline(field,6,tint)
    symbol("search",field.x+17,field.cy,16,muted)
    gpu.text(wanted.isEmpty ? "Search":wanted,field.x+31,field.cy,13,wanted.isEmpty ? 0x88888b:ink,limit:field.w-62)
    gpu.rect(Box(field.x+31+min(field.w-62,gpu.measure(wanted,13)),field.cy-8,1,16),tint)
    if !wanted.isEmpty {
        let clear=Box(field.right-25,field.y+3,22,22)
        if button(clear,{wanted="";offset=0;chosen=0;stale=true}) {gpu.rect(clear,ink,11,0.1)}
        symbol("fine-cross",clear.cx,clear.cy,12,muted)
    }
    let area=grid,total=lines.reduce(0){$0+$1.height}
    limit=max(0,total-area.h);offset=min(limit,max(0,offset))
    let over=overlay=="characters" ? characterAt(pointerX,pointerY):nil
    var y=area.y-offset,current=""
    gpu.clipped(area) {
        for l in lines {
            defer {y+=l.height}
            if case .title(let name)=l,y<=area.y+30 {current=name}
            if y+l.height<area.y || y>area.bottom {continue}
            switch l {
            case .title(let name):gpu.text(name,area.x+6,y+15,11,muted,face:.semibold)
            case .cells(let r):
                for i in r {
                    let c=Box(area.x+(i-r.lowerBound)*cell,y,cell,cell)
                    if i==chosen {gpu.rect(c.inset(1),tint,7,dark ? 0.55:0.3)}
                    if button(c,{chosen=i;insert(i)}) && i != chosen {gpu.rect(c.inset(1),ink,7,0.1)}
                    gpu.text(text(i),c.cx,c.cy,table[shown[i]].emoji ? 22:20,ink,center:true)
                }
            }
        }
        if shown.isEmpty {gpu.text(table.isEmpty ? "The table of characters is missing.":"No characters found",area.cx,area.cy,13,muted,center:true)}
    }
    scrollIndicator(area,offset,limit,inside:false){offset=$0}
    let foot=b.child(0,b.h-64,b.w,26)
    gpu.rect(Box(b.x+10,foot.y,b.w-20,1),stroke)
    if let i=over ?? (shown.indices.contains(chosen) ? chosen:nil) {
        let name=table[shown[i]].name
        gpu.text(gpu.fitted(name.prefix(1).uppercased()+name.dropFirst(),b.w-32,12),b.x+16,foot.cy+1,12,muted)
    }
    // One sign for each kind of emoji. All kinds of symbols follow after the last.
    let bar=b.child(8,b.h-36,b.w-16,30)
    var tabs=[(String,String)]()
    for (sign,name) in [("🕘","Frequently Used"),("😀","Smileys & Emotion"),("👋","People & Body"),("🐻","Animals & Nature"),("🍔","Food & Drink"),
                        ("🚗","Travel & Places"),("⚽","Activities"),("💡","Objects"),("❤️","Symbols"),("🏳️","Flags"),("⌘","Keyboard Signs")]
        where jumps.contains(where:{$0.name==name}) {tabs.append((sign,name))}
    let step=bar.w/11,symbols=sections.first{$0.name=="Keyboard Signs"}.map{$0.range.lowerBound} ?? Int.max
    let inSymbols=sections.first{$0.name==current}.map{$0.range.lowerBound>=symbols} ?? false
    for (n,(sign,name)) in tabs.enumerated() {
        let c=Box(bar.x+n*step+(bar.w-step*tabs.count)/2,bar.y,step,bar.h),on=name==current || (name=="Keyboard Signs" && inSymbols)
        if on {gpu.rect(c.inset(1),ink,7,0.12)}
        if button(c,{if let j=jumps.first(where:{$0.name==name}) {jump(j.row)}}) && !on {gpu.rect(c.inset(1),ink,7,0.07)}
        gpu.text(sign,c.cx,c.cy,14,ink,center:true,alpha:on ? 1:0.75)
    }
}
func characterKey(_ key:Int32,_ code:Int32) {
    defer {dirty()}
    if overlay != "characters" {
        if key==0xff1b {overlay=overlay=="characterItem" ? "characters":""} else {_=menuKey(key)}
        return
    }
    switch key {
    case 0xff1b:if wanted.isEmpty {overlay=""} else {wanted="";offset=0;chosen=0;stale=true}
    case 0xff0d:if stale {arrange()};insert(chosen)
    case 0xff08:if !wanted.isEmpty {wanted.removeLast();offset=0;chosen=0;stale=true}
    case 0xff51,0xff53:step(key==0xff51 ? -1:1)
    case 0xff52,0xff54:vertical(key==0xff52 ? -1:1)
    case 0xff55,0xff56:offset=max(0,min(limit,offset+(key==0xff55 ? -grid.h:grid.h)))
    default:
        guard code>=32,code != 127,wanted.count<40,let c=Unicode.Scalar(Int(code)) else {return}
        wanted.unicodeScalars.append(c);offset=0;chosen=0;stale=true
    }
}
private func step(_ by:Int) {if !shown.isEmpty {chosen=max(0,min(shown.count-1,chosen+by));reveal()}}
private func vertical(_ by:Int) {
    let parts=lines.compactMap{l->Range<Int>? in if case .cells(let r)=l {return r};return nil}
    guard let at=parts.firstIndex(where:{$0.contains(chosen)}),parts.indices.contains(at+by) else {return}
    chosen=min(parts[at+by].upperBound-1,parts[at+by].lowerBound+chosen-parts[at].lowerBound);reveal()
}
private func reveal() {
    guard let n=lines.firstIndex(where:{if case .cells(let r)=$0 {return r.contains(chosen)};return false}) else {return}
    let y=top(n)
    if y-28<offset {offset=max(0,y-28)} else if y+cell>offset+grid.h {offset=y+cell-grid.h}
}
func characterScroll(_ direction:Int) {
    if overlay=="characters" {offset=max(0,min(limit,offset+direction*cell*2));dirty()} else {_=scrollMenu(direction)}
}

// MARK: Menus of windows that had none

private var windowMenus:[String:()->[MenuItem]] {[
    "terminalMenu":terminalContextMenu,
    "assistantMenu":assistantMenu,
    "mathMenu":calculatorContext,
    "pictureMenu":{
        guard let i=pickedPhoto,artwork.indices.contains(i) else {return []}
        let edits=pictureEdits.map{edit in MenuItem(edit.label){editPictureCopy(i,edit.tool)}}
        return [MenuItem("Quick Look"){quickLook("photo:\(i)")},MenuItem("Set as Wallpaper"){choosePaper(i)},.divider]+edits+[.divider,MenuItem("Copy Name"){pasteboard=artwork[i].title},
            .divider,MenuItem("Move to Trash","⌘⌫",enabled:artPlaces[i] != nil){trashPicture(i)}]
    },
    "previewMenu":previewContextMenu
]}
func windowMenu(_ name:String)->Bool {
    guard let menu=windowMenus[name] else {return false}
    drawMenu(name,menu());return true
}
var pictureAreas=[(Box,Int)]()
func windowContext(_ id:String,_ x:Int,_ y:Int)->String? {
    switch id {
    case _ where isTerminal(id):terminalContext(x,y);return "terminalMenu"
    case "assistant":focusMessage(x,y);return "assistantMenu"
    case "math":return "mathMenu"
    case "preview":return "previewMenu"
    case "pictures":
        guard let hit=pictureAreas.last(where:{$0.0.has(x,y)}) else {return nil}
        pickedPhoto=hit.1;return "pictureMenu"
    default:return nil
    }
}
