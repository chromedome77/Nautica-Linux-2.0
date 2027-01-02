import FoundationEssentials
/// Native replacements for the compact system window and Settings search field.
/// The original AboutLayout and SettingsLayout.search remain for Hybrid clients.
public struct ComputerLayout {
    public let bounds:Box
    public static func window(in work:Box)->Box {
        let w=min(360,work.w),h=min(400,work.h)
        return work.child((work.w-w)/2,(work.h-h)/2,w,h)
    }
    public init(_ bounds:Box){self.bounds=bounds}
    // Keep the text and controls at their natural sizes. On shorter desktops
    // the illustration gives up space first.
    public var modelY:Int {more.y-169}
    public var typeY:Int {modelY+25}
    public var screen:Box {
        let top=bounds.y+32
        let available=max(0,modelY-29-top)
        let w=max(0,min(170,bounds.w-40,available*100/58))
        let h=w*58/100
        return Box(bounds.cx-w/2,top+(available-h)/2,w,h)
    }
    public func row(_ index:Int)->Box {Box(bounds.x+15,typeY+17+22*index,bounds.w-30,22)}
    public var more:Box {
        let width=min(132,bounds.w/2-15)
        return Box(bounds.cx-width-5,bounds.bottom-72,width,28)
    }
    public var report:Box {more.offset(more.w+10,0)}
    public var footerY:Int {bounds.bottom-23}
}
public struct ReportLayout {
    public static let rowHeight=21
    public let bounds,tree,content,header,footer:Box
    public init(_ window:Box,compact:Bool=false) {
        bounds=window
        let w=DesktopLayout.sidebar("report")
        header=window.child(w,0,window.w-w,41)
        // Only Standard puts window controls inside the sidebar.
        let top=compact ? (header.h-Self.rowHeight)/2:39
        tree=window.child(0,top,w-1,window.h-top-9)
        footer=window.child(w,window.h-41,window.w-w,41)
        content=window.child(w,41,window.w-w,window.h-82)
    }
    public func node(_ i:Int,offset:Int)->Box {tree.child(14,i*Self.rowHeight-offset,tree.w-28,Self.rowHeight)}
}
public struct DisplayMode:Equatable {
    public let w,h:Int,rate:Double,preferred:Bool
    public var size:String {"\(w) × \(h)"}
    public var hertz:String {
        let rounded=Int((rate*100).rounded())
        return rounded==0 ? "Automatic":String(rounded/100)+(rounded%100==0 ? "":"."+(rounded%100<10 ? "0":"")+String(rounded%100))+" Hertz"
    }
}
public struct DisplayOutput {
    public let name,title,transform:String
    public let inches,current,x,y:Int
    public let scale:Double
    public var modes=[DisplayMode]()
    public var adaptive:Bool?=nil
    public static let scales=[2.0,1.75,1.5,1.25,1.0]
    public func workspace(at factor:Double)->String {
        let w=Int((Double(active.w)/factor).rounded()),h=Int((Double(active.h)/factor).rounded())
        return transform.hasSuffix("90") || transform.hasSuffix("270") ? "\(h) × \(w)":"\(w) × \(h)"
    }
    public var active:DisplayMode {modes[current]}
    public var builtIn:Bool {name.hasPrefix("eDP") || name.hasPrefix("LVDS") || name.hasPrefix("DSI")}
    public var summary:String {(inches>0 ? "\(inches)-inch  ·  ":"")+active.size}
    public var resolutions:[Int] {
        var unique=[String:Int]()
        for (i,m) in modes.enumerated() {
            if i==current {unique[m.size]=i;continue}
            if let previous=unique[m.size],previous==current || modes[previous].rate>=m.rate {continue}
            unique[m.size]=i
        }
        return unique.values.sorted{modes[$0].w==modes[$1].w ? modes[$0].h>modes[$1].h:modes[$0].w>modes[$1].w}
    }
    public var rates:[Int] {
        modes.indices.filter{modes[$0].size==active.size}.sorted{modes[$0].rate>modes[$1].rate}
    }
}

public struct MachineInfo {
    public let token,message:String,preview:Bool
    public private(set) var total=0,used=0,available=0
    public private(set) var vrrDeadline:Double?
    public private(set) var outputs=[DisplayOutput]()
    public private(set) var fields=[String:[(String,String)]]()
    public subscript(_ category:String,_ key:String)->String {fields[category]?.first{$0.0==key}?.1 ?? ""}
    public init?(_ rows:[[String]]) {
        guard let head=rows.first,head.count==4,head[0]=="status",head[1].count==24 else {return nil}
        token=head[1];preview=head[2]=="1";message=head[3]
        for row in rows.dropFirst() {
            switch row.first {
            case "vrrPreview" where row.count==2 && preview:
                guard let end=Double(row[1]),end.isFinite,end>0 else {return nil}
                vrrDeadline=end
            case "volume" where row.count==4:
                guard let t=Int(row[1]),let u=Int(row[2]),let a=Int(row[3]),t>0,u>=0,a>=0,u<=t,a<=t-u else {return nil}
                total=t;used=u;available=a
            case "info" where row.count==4:fields[row[1],default:[]].append((row[2],row[3]))
            case "screen" where row.count==9:
                guard let inches=Int(row[3]),let index=Int(row[4]),let scale=Double(row[5]),scale.isFinite,(0.1...8).contains(scale),
                      let x=Int(row[7]),let y=Int(row[8]) else {return nil}
                outputs.append(DisplayOutput(name:row[1],title:row[2],transform:row[6],inches:inches,current:index,x:x,y:y,scale:scale))
            case "adaptive" where row.count==2 && !outputs.isEmpty:
                guard row[1]=="1" || row[1]=="0" else {return nil}
                outputs[outputs.count-1].adaptive=row[1]=="1"
            case "mode" where row.count==5 && !outputs.isEmpty:
                guard let w=Int(row[1]),let h=Int(row[2]),let hz=Double(row[3]),(1...65535).contains(w),(1...65535).contains(h),(0...2000).contains(hz) else {return nil}
                outputs[outputs.count-1].modes.append(DisplayMode(w:w,h:h,rate:hz,preferred:row[4]=="1"))
            default:return nil
            }
        }
        guard total>0,outputs.allSatisfy({$0.modes.indices.contains($0.current)}) else {return nil}
    }
}

/// What the host found out about its devices: categories, their items, and facts in order. Written by report_facts.py.
public struct HardwareReport:Decodable {
    public struct Fact:Decodable {public let Key,Value:String}
    public struct Item:Decodable {public let Name:String;public let Facts:[Fact]}
    public let Version:Int
    public let Categories:[String:[Item]]
    public static func read(_ data:Data)->Self? {
        guard data.count<=1048576,let report=try? PropertyListDecoder().decode(Self.self,from:data),report.Version==1 else {return nil}
        return report
    }
    /// A row without a value is the heading of the rows after it.
    public func rows(_ category:String)->[(String,String)] {
        (Categories[category] ?? []).flatMap{[($0.Name,"")]+$0.Facts.map{($0.Key,$0.Value)}}
    }
}

/// The pages of Settings, in groups. The interface keeps them as rows, with "-" between two groups.
public struct SettingsPage:Decodable {
    public let Identifier,Title,Color:String
    public static func rows(_ data:Data)->[[String]] {
        let groups=(try? PropertyListDecoder().decode([[Self]].self,from:data)) ?? []
        return Array(groups.map{$0.map{[$0.Identifier,$0.Title,$0.Color]}}.joined(separator:[["-"]]))
    }
}

/// One surface with a shared hit grid and inset separators.
public struct SettingsGroup {
    public let box:Box, count:Int, pitch:Int
    public init(_ area:Box,_ count:Int,pitch:Int=42,offset:Int=0) {
        self.count=count;self.pitch=pitch
        box=area.child(0,offset,area.w,count*pitch)
    }
    public func row(_ i:Int)->Box {box.child(0,i*pitch,box.w,pitch)}
    public func separator(_ i:Int)->Box {box.child(13,i*pitch,box.w-26,1)}
}

public struct SettingReset {
    public let content,button:Box
    public init(_ row:Box) {
        content=row.child(0,0,row.w-36,row.h)
        button=Box(row.right-36,row.cy-14,28,28)
    }
    public func badge(in area:Box, textWidth:Int)->Box {
        let w=min(area.w,textWidth+18)
        let y=button.y-30>=area.y ? button.y-30:button.bottom+5
        return Box(min(area.right,button.right)-w,min(area.bottom-25,max(area.y,y)),w,25)
    }
}
