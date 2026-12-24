/// What the service for extensions tells the desktop: one row for each fact, in the order in which it is shown.
/// Nothing in here comes from an extension unchecked. The service has already shortened and cleaned every text.
public struct ExtensionReport: Equatable {
    /// How an extension looks: a colour and a sign. All of them are drawings of Pacific's own. The shape is chosen in Icon Studio.
    public struct Face: Equatable {
        public static let colors=["Blue","Red","Orange","Yellow","Green","Teal","Purple","Pink","Gray"]
        public static let signs=["None":"","Thermometer":"pk-pax-thermometer","Clock":"control-clock","Calendar":"pk-pax-calendar",
            "Cloud":"control-cloud","Sun":"pk-pax-sun","Moon":"pk-moon","Drop":"pk-pax-drop","Leaf":"pk-leaf","Bolt":"pk-bolt","Battery":"control-battery",
            "Chart":"pk-pax-chart","Memory":"pk-pax-memory","Globe":"pk-pax-globe","Bell":"pk-pax-bell","Music":"pk-music","Camera":"pk-camera",
            "Folder":"pk-folder","Document":"pk-pax-document","List":"pk-list","Check":"pk-check","Star":"pk-star","Heart":"pk-heart",
            "Tag":"pk-tag","Gamepad":"pk-gamepad"]
        public let color:String,sign:String
        public init(_ symbol:String="",_ color:String="") {
            sign=Self.signs[symbol] ?? ""
            self.color=Self.colors.contains(color) ? color:Self.colors[0]
        }
        /// Where the sign stands on a shape, in parts of 128: its middle and its size. Other pictures have none.
        public static func place(on shape:String)->(x:Int,y:Int,size:Int)? {
            switch shape {
            case "extension":return (56,64,56)
            case "extension-triangle":return (43,87,38)
            case "extension-pointer":return (56,64,28)
            case "extension-square":return (64,64,52)
            case "extension-circle":return (64,64,48)
            default:return nil
            }
        }
    }
    public struct Permission: Equatable {public let title,reason:String}
    public struct Setting: Equatable {
        public let key,kind,title,value:String,low,high:Int,unit:String,choices:[String]
    }
    public struct Folder: Equatable {public let key,label:String,shared:Bool}
    public struct Item: Equatable {
        public let id,name,version,state,note,load,memory,previous:String
        public let atLogin:Bool,description,author:String,paused:Bool,face:Face
        public fileprivate(set) var permissions=[Permission](),settings=[Setting](),folders=[Folder]()
        /// The text in the menu bar, and what a click on it shows.
        public fileprivate(set) var menu:String?,lines=[String](),buttons=[String]()
        public var on:Bool {state != "off"}
        /// One line under the name: what is wrong, or how much it uses.
        public var summary:String {
            if !note.isEmpty {return note}
            if state=="waiting" {return "Starts again in a moment"}
            if state=="off" {return "Off  ·  Version "+version}
            if paused {return "Paused for a moment, because it was too busy"}
            return memory.isEmpty ? "Version "+version:"Version "+version+"  ·  "+load+"% of a processor core  ·  "+memory+" MB"
        }
    }
    public struct Offer: Equatable {
        public let key,name,version,place,action,detail:String,face:Face
        public var usable:Bool {action != "problem"}
        public var label:String {action=="update" ? "Update…":action=="replace" ? "Replace…":"Install…"}
    }
    public struct Grant: Equatable {public let title,more,reason:String,new:Bool}
    public struct Question: Equatable {
        public let nonce,name,version,old:String,atLogin:Bool,author,description:String,face:Face
        public fileprivate(set) var grants=[Grant]()
        public var title:String {
            old.isEmpty ? "Install “"+name+"”?":old==version ? "Replace “"+name+"”?":"Change “"+name+"” from "+old+" to "+version+"?"
        }
        /// An update that wants more than before says so, and the new wishes come first.
        public var wants:String {
            if grants.isEmpty {return "It asks for no permission. It can only show itself and calculate."}
            return grants.contains{$0.new} ? "This version wants more than the one you have:":"It would like to:"
        }
        public var ordered:[Grant] {grants.filter{$0.new}+grants.filter{!$0.new}}
    }
    public struct Notice: Equatable {public let serial:Int,title,text:String}

    public private(set) var state="",trouble="",serial=0,said=""
    public private(set) var items=[Item](),offers=[Offer](),question:Question?,notices=[Notice]()
    /// Files that Finder asked about, by their path in Pacific-Native's folder.
    public private(set) var files=[String:Face]()

    /// nil when a row isn't what the service writes. Then nothing of it is used.
    public init?(_ rows:[[String]]) {
        func flag(_ text:String)->Bool? {["0":false,"1":true][text]}
        for row in rows {
            let last=items.count-1
            switch (row.first ?? "",row.count) {
            case ("state",3):
                guard ["ready","busy","error"].contains(row[1]) else {return nil}
                state=row[1];trouble=row[2]
            case ("say",3):
                guard let number=Int(row[1]),number>=0 else {return nil}
                serial=number;said=row[2]
            case ("extension",15):
                guard !row[1].isEmpty,!row[2].isEmpty,["running","waiting","off"].contains(row[4]),let login=flag(row[9]) else {return nil}
                items.append(Item(id:row[1],name:row[2],version:row[3],state:row[4],note:row[5],load:row[6],memory:row[7],previous:row[8],
                                  atLogin:login,description:row[10],author:row[11],paused:row[12]=="paused",face:Face(row[13],row[14])))
            case ("permission",3) where last>=0:
                items[last].permissions.append(Permission(title:row[1],reason:row[2]))
            case ("setting",8...) where last>=0:
                guard ["Switch","Number","Choice","Text"].contains(row[2]),let low=Int(row[5]),let high=Int(row[6]) else {return nil}
                if row[2]=="Number" {guard let value=Int(row[4]),low<high,(low...high).contains(value) else {return nil}}
                if row[2]=="Switch" {guard flag(row[4]) != nil else {return nil}}
                let choices=Array(row.dropFirst(8))
                if row[2]=="Choice" {guard choices.contains(row[4]) else {return nil}}
                items[last].settings.append(Setting(key:row[1],kind:row[2],title:row[3],value:row[4],low:low,high:high,unit:row[7],choices:choices))
            case ("folder",4) where last>=0:
                guard let shared=flag(row[3]) else {return nil}
                items[last].folders.append(Folder(key:row[1],label:row[2],shared:shared))
            case ("menu",2) where last>=0:items[last].menu=row[1]
            case ("line",2) where last>=0:items[last].lines.append(row[1])
            case ("button",2) where last>=0:items[last].buttons.append(row[1])
            case ("found",9):
                guard ["install","update","replace","problem"].contains(row[5]) else {return nil}
                offers.append(Offer(key:row[1],name:row[2],version:row[3],place:row[4],action:row[5],detail:row[6],face:Face(row[7],row[8])))
            case ("ask",10):
                guard question==nil,!row[1].isEmpty,let login=flag(row[5]) else {return nil}
                question=Question(nonce:row[1],name:row[2],version:row[3],old:row[4],atLogin:login,author:row[6],description:row[7],face:Face(row[8],row[9]))
            case ("grant",5):
                guard question != nil,let new=flag(row[4]) else {return nil}
                question?.grants.append(Grant(title:row[1],more:row[2],reason:row[3],new:new))
            case ("file",4):files[row[1]]=Face(row[2],row[3])
            case ("notice",4):
                guard let number=Int(row[1]) else {return nil}
                notices.append(Notice(serial:number,title:row[2],text:row[3]))
            default:return nil
            }
        }
        if state.isEmpty {return nil}
    }
}
/// Text in lines. A word that is too long goes on in the next line, because what somebody agrees to is never cut off.
public func wrapped(_ text:String,_ width:Int,_ measure:(String)->Int)->[String] {
    var lines=[String](),line=""
    for word in text.split(separator:" ") {
        let longer=line.isEmpty ? String(word):line+" "+word
        if measure(longer)<=width {line=longer;continue}
        if !line.isEmpty {lines.append(line)}
        line=""
        for c in word {
            if !line.isEmpty && measure(line+String(c))>width {lines.append(line);line=""}
            line.append(c)
        }
    }
    return line.isEmpty ? lines:lines+[line]
}
