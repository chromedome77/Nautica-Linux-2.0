/// A question or a small form that belongs to one window, as a sheet of macOS 15 does. This holds everything but the drawing:
/// where each part goes and what the keys do. `measure` is the width of a text at a size in regular, medium or bold.
public enum QuestionFace {case regular,medium,bold}
public struct QuestionLayout {
    public struct Line {public let text:String,x:Int,y:Int}
    public private(set) var panel=Box(0,0,0,0),badge=Box(0,0,0,0),field=Box(0,0,0,0),error=(x:0,y:0),label=(x:0,y:0)
    /// Centred on x in a question, beginning at x in a form. y is the middle of the line.
    public private(set) var title=[Line](),detail=[Line](),buttons=[Box](),tick:(row:Box,box:Box,size:Int)?
    public static let width=260,formWidth=426
    public typealias Measure=(String,Int,QuestionFace)->Int

    /// Over the middle of its window. Without one it stands a little above the middle of the screen. It never leaves the screen,
    /// but it may be larger than a small window.
    static func place(_ w:Int,_ h:Int,over window:Box?,in screen:Box,top:Int)->Box {
        let home=window ?? Box(screen.x,screen.y,screen.w,screen.h*21/25)
        return Box(max(screen.x+8,min(screen.right-w-8,home.cx-w/2)),max(top+8,min(screen.bottom-h-8,home.cy-h/2)),w,h)
    }
    static func wrap(_ text:String,_ width:Int,_ size:Int,_ face:QuestionFace,_ measure:Measure)->[String] {
        if text.contains("\n") {
            return text.split(separator:"\n").flatMap{wrap(String($0),width,size,face,measure)}
        }
        var words=text.split(separator:" ").map(String.init)[...],out=[String]()
        while var line=words.popFirst() {
            while let next=words.first,measure(line+" "+next,size,face)<=width {line+=" "+next;words.removeFirst()}
            if measure(line,size,face)>width {
                while !line.isEmpty && measure(line+"…",size,face)>width {line.removeLast()}
                line+="…"
            }
            out.append(line)
        }
        return out
    }
    /// The first button is the default. Two short ones stand side by side with the default on the right, others below each other.
    public init(title t:String,detail d:String,tick name:String?=nil,buttons names:[String],over window:Box?,in screen:Box,top:Int,position:(Box)->Box={$0},measure:Measure) {
        let head=Self.wrap(t,228,13,.bold,measure),body=Self.wrap(d,228,11,.regular,measure)
        let beside=names.count==2 && names.allSatisfy{measure($0,13,.medium)+24<=110},rows=beside ? 1:names.count
        let b=position(Self.place(Self.width,16+64+9+head.count*17+9+body.count*15+(name==nil ? 0:29)+15+rows*34-6+16,over:window,in:screen,top:top))
        panel=b;badge=Box(b.cx-32,b.y+16,64,64)
        var y=badge.bottom+9
        for l in head {title.append(Line(text:l,x:b.cx,y:y+8));y+=17}
        y+=9
        for l in body {detail.append(Line(text:l,x:b.cx,y:y+7));y+=15}
        if let name=name {
            let size=measure(name,13,.regular)+22>236 ? 12:13,w=measure(name,size,.regular)+22,row=Box(b.cx-w/2,y+9,w,20)
            tick=(row,Box(row.x,row.y+2,16,16),size);y+=29
        }
        y+=15
        buttons=names.indices.map{beside ? Box($0==0 ? b.cx+4:b.x+16,y,110,28):Box(b.x+16,y+$0*34,228,28)}
    }
    /// A name to type. The buttons are the action, Cancel and, on the left, one more if there is one.
    public init(form t:String,detail d:String,label name:String="",action:String,extra:String?=nil,over window:Box?,in screen:Box,top:Int,position:(Box)->Box={$0},measure:Measure) {
        let head=Self.wrap(t,386,13,.bold,measure),body=Self.wrap(d,386,11,.regular,measure)
        let b=position(Self.place(Self.formWidth,20+head.count*17+4+body.count*15+10+28+22+28+16,over:window,in:screen,top:top))
        panel=b
        var y=b.y+20
        for l in head {title.append(Line(text:l,x:b.x+20,y:y+8));y+=17}
        y+=4
        for l in body {detail.append(Line(text:l,x:b.x+20,y:y+7));y+=15}
        y+=10
        let left=name.isEmpty ? 0:measure(name,13,.regular)+8
        label=(b.x+20,y+14);field=Box(b.x+20+left,y,386-left,28);error=(b.x+20,y+39)
        y+=50
        func wide(_ s:String)->Int {max(90,measure(s,13,.medium)+24)}
        let w=wide(action)
        buttons=[Box(b.right-20-w,y,w,28),Box(b.right-118-w,y,90,28)]+(extra.map{[Box(b.x+20,y,wide($0),28)]} ?? [])
    }
}

/// One line of text in a form. The whole text begins selected, so that typing replaces it.
public struct NameEntry {
    public enum Step {case typing,accept,cancel}
    public private(set) var value:String,error=""
    /// The cursor, and where a selection began, counted in characters.
    public private(set) var caret:Int,anchor:Int
    public static let limit=215
    public var room=limit
    /// All is chosen, or only as many characters at the start.
    public init(_ value:String,chosen:Int?=nil) {self.value=value;anchor=0;caret=min(value.count,max(0,chosen ?? value.count))}
    public var range:Range<Int> {min(caret,anchor)..<max(caret,anchor)}
    /// Everything is chosen. False puts the cursor at the end.
    public var selected:Bool {
        get {range==0..<value.count}
        set {caret=value.count;anchor=newValue ? 0:caret}
    }
    public mutating func fail(_ text:String) {selected=false;error=text}
    public mutating func move(_ to:Int,extend:Bool=false) {caret=min(value.count,max(0,to));if !extend {anchor=caret}}
    private mutating func remove(_ r:Range<Int>) {
        value.removeSubrange(value.index(value.startIndex,offsetBy:r.lowerBound)..<value.index(value.startIndex,offsetBy:r.upperBound))
        move(r.lowerBound)
    }
    public mutating func insert(_ text:String) {
        remove(range);error=""
        guard value.utf8.count+text.utf8.count<=room && !text.contains(where:{$0.isNewline || $0=="\t"}) else {return}
        // An accent joins the character before it, so the end is counted again.
        let rest=value.count-caret
        value.insert(contentsOf:text,at:value.index(value.startIndex,offsetBy:caret));move(value.count-rest)
    }
    /// Keys are X11 key names, `code` is the character. ⌘. cancels like Escape.
    public mutating func press(_ key:Int32,_ code:Int32=0,command:Bool=false,shift:Bool=false,clipboard:inout String)->Step {
        switch key {
        case 0xff1b:return .cancel
        case 46 where command:return .cancel
        case 0xff0d:return .accept
        case 97 where command:selected=true
        case 99 where command,120 where command:
            guard !range.isEmpty else {break}
            let start=value.index(value.startIndex,offsetBy:range.lowerBound)
            clipboard=String(value[start..<value.index(start,offsetBy:range.count)])
            if key==120 {remove(range)}
        case 118 where command:insert(clipboard)
        case 0xff08:remove(!range.isEmpty ? range:command ? 0..<caret:max(0,caret-1)..<caret)
        case 0xffff:remove(range.isEmpty ? caret..<min(value.count,caret+1):range)
        case 0xff51 where !command:move(range.isEmpty || shift ? caret-1:range.lowerBound,extend:shift)
        case 0xff53 where !command:move(range.isEmpty || shift ? caret+1:range.upperBound,extend:shift)
        case 0xff51,0xff52,0xff50:move(0,extend:shift)
        case 0xff53,0xff54,0xff57:move(value.count,extend:shift)
        default:
            guard !command,code>=32,code != 127,let c=Unicode.Scalar(UInt32(code)) else {return .typing}
            insert(String(c))
        }
        error=""
        return .typing
    }
}
