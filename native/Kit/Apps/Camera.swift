/// Geometry of Image Capture, measured in the Hybrid app. Drawing and tests share it.
public struct CameraLayout {
    public static let side=194, footer=82, header=31, row=45
    public let window:Box
    public init(_ window:Box) {self.window=window}
    public var pane:Box {window.child(Self.side,Metric.titleUnified,window.w-Self.side,max(0,window.h-Metric.titleUnified-Self.footer))}
    public var foot:Box {window.child(Self.side,window.h-Self.footer,window.w-Self.side,Self.footer)}
    // Sidebar
    public func device(_ index:Int)->Box {window.child(10,83+30*index,173,30)}
    public var devices:Box {window.child(0,83,Self.side-1,max(0,window.h-83-52))}
    public var chooseFolder:Box {window.child(13,window.h-39,130,26)}
    // Toolbar
    public var options:Box {window.child(window.w-44,6,32,38)}
    public var refresh:Box {window.child(window.w-86,6,32,38)}
    public var filter:Box {window.child(window.w-198,13,102,24)}
    public func segments(review:Bool)->Box {window.child(window.w-(review ? 208:320),12,112,27)}
    public func segment(_ index:Int,review:Bool)->Box {segments(review:review).child(2+36*index,2,36,23)}
    // Footer
    public var status:Box {window.child(Self.side+12,window.h-69,window.w-Self.side-24,26)}
    public var note:Box {status.child(0,0,status.w-155,26)}
    public var smallGlyph:Box {status.child(status.w-148,7,12,12)}
    public var zoom:Box {status.child(status.w-126,0,97,26)}
    public var largeGlyph:Box {status.child(status.w-18,4,18,18)}
    public var buttons:Box {window.child(Self.side+12,window.h-38,window.w-Self.side-24,26)}
    /// Buttons at the right edge, last one first. The width is the text and 14 pixels at each side.
    public func trailing(_ widths:[Int])->[Box] {
        var right=buttons.right
        return widths.map { w in
            let b=Box(right-w-28,buttons.y,w+28,26)
            right=b.x-8
            return b
        }
    }
    public func progress(cancel:Int)->(bar:Box,button:Box) {
        let key=trailing([cancel])[0]
        return (Box(buttons.x,buttons.cy-2,key.x-12-buttons.x,5),key)
    }
    // Grid
    public static func columns(_ width:Int,_ size:Int)->Int {max(1,(width-20)/(size+20))}
    public static func cellHeight(_ size:Int)->Int {(size*76+50)/100}
    public static func pitch(_ size:Int,review:Bool)->Int {cellHeight(size)+(review ? 42:44)}
    public func cell(_ index:Int,_ size:Int,review:Bool,scroll:Int=0)->Box {
        let n=Self.columns(pane.w,size)
        return Box(pane.x+20+index%n*(size+20),pane.y+20+index/n*Self.pitch(size,review:review)-scroll,size,Self.cellHeight(size))
    }
    public func height(_ count:Int,_ size:Int,review:Bool)->Int {
        let n=Self.columns(pane.w,size),rows=(count+n-1)/n
        return rows==0 ? 0:28+rows*Self.pitch(size,review:review)-(review ? 10:12)
    }
    /// The picture inside its cell keeps two pixels of air.
    public static func fit(_ cell:Box,_ w:Int,_ h:Int)->Box {
        let ratio=min(Double(cell.w-4)/Double(max(1,w)),Double(cell.h-4)/Double(max(1,h)))
        let a=max(1,Int((Double(w)*ratio).rounded())),b=max(1,Int((Double(h)*ratio).rounded()))
        return Box(cell.x+(cell.w-a)/2,cell.y+(cell.h-b)/2,a,b)
    }
    public static func corner(_ b:Box)->Int {max(2,min(7,Int(Double(min(b.w,b.h))*0.07)))}
    // List: the text of each column starts 8 pixels after its edge.
    public var table:Box {pane.child(0,Self.header,pane.w,max(0,pane.h-Self.header))}
    public var columnText:[Int] {[pane.x+8,pane.right-461,pane.right-361,pane.right-173,pane.right-88]}
    public func listRow(_ index:Int,scroll:Int=0)->Box {pane.child(0,Self.header+Self.row*index-scroll,pane.w,Self.row)}
    public func listPhoto(_ row:Box)->Box {row.child(2,2,52,40)}
    // By Date…
    public func dates(_ rows:Int,over key:Box)->Box {
        let h=min(rows*23+25,max(160,window.h-190))
        let w=278,x=min(window.right-12-w,max(window.x+12,key.cx-w/2))
        return Box(x,key.y-13-h,w,h)
    }
    public static func zoomValue(_ x:Int,_ width:Int)->Int {
        let value=92+Double(min(width-18,max(0,x-9)))*118/Double(max(1,width-18))
        return min(210,Int((value-92)/4+0.5)*4+92)
    }
    public static func zoomPosition(_ size:Int,_ width:Int)->Int {9+(size-92)*(width-18)/118}
}

/// The list and the state that the host's camera service publishes.
public struct CameraList {
    public struct Shot {
        public let name,time,day,dayName:String
        public let hour:Int
        public let earlier:Bool
        public var files=[Int]()
    }
    public struct File {
        public let shot:Int
        public let name,kind,sort,date:String
        public let bytes:Int
        public let saved:Bool
    }
    public private(set) var generation = -1, revision = -1
    public private(set) var shots=[Shot](), files=[File]()
    public init() {}
    public init?(_ rows:[[String]]) {
        guard let head=rows.first,head.count==3,head[0]=="list",let g=Int(head[1]),let r=Int(head[2]) else {return nil}
        generation=g;revision=r
        for row in rows.dropFirst() {
            if row.count==7,row[0]=="shot",let hour=Int(row[5]),(0..<24).contains(hour) {
                shots.append(Shot(name:row[1],time:row[2],day:row[3],dayName:row[4],hour:hour,earlier:row[6]=="1"))
            } else if row.count==8,row[0]=="file",let shot=Int(row[1]),shots.indices.contains(shot),let size=Int(row[6]),size>=0 {
                shots[shot].files.append(files.count)
                files.append(File(shot:shot,name:row[2],kind:row[3],sort:row[4],date:row[5],bytes:size,saved:row[7]=="1"))
            } else {return nil}
        }
    }
    /// Files that an import of this shot takes. Movies come along with every choice.
    public func chosen(_ shot:Int,_ formats:String)->[Int] {
        shots[shot].files.filter { formats=="both" || files[$0].sort=="movie" || (files[$0].sort=="raw")==(formats=="raw") }
    }
    /// New shots only: nothing that was imported, or left out in an earlier import.
    public func offered(_ formats:String,earlier:Bool)->[Int] {
        shots.indices.filter { n in
            let wanted=chosen(n,formats)
            return !wanted.isEmpty && !wanted.allSatisfy{files[$0].saved} && (earlier || !shots[n].earlier)
        }
    }
    public func filtered(_ kind:String)->[Int] {
        files.indices.filter { i in
            switch kind {
            case "new":return !files[i].saved
            case "raw","jpeg":return files[i].sort==kind
            case "movies":return files[i].sort=="movie"
            default:return true
            }
        }
    }
    /// The file whose preview is the quickest to read.
    public func face(_ shot:Int)->Int {
        let own=shots[shot].files
        return own.first{files[$0].kind=="Sony RAW"} ?? own[0]
    }
    public func bytes(_ items:[Int])->Int {items.reduce(0){$0+files[$1].bytes}}

    private static let alphabet=Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_")
    /// Six rows in one character, so the choice of 20,000 fits in one request.
    public static func mask(_ chosen:Set<Int>,_ count:Int)->String {
        String(stride(from:0,to:count,by:6).map { start in
            alphabet[(0..<6).reduce(0){$0+(start+$1<count && chosen.contains(start+$1) ? 1<<$1:0)}]
        })
    }
    /// Sizes as the Hybrid desktop writes them.
    public static func amount(_ bytes:Int)->String {
        if bytes<1000 {return "\(bytes) byte"+(bytes==1 ? "":"s")}
        var value=Double(bytes)/1000,unit=0
        while value>=1000 && unit<3 {value/=1000;unit+=1}
        let tenths=Int((value*10).rounded())
        return "\(tenths/10).\(tenths%10) "+["kB","MB","GB","TB"][unit]
    }
    public static func grouped(_ n:Int)->String {
        let digits=Array(String(n))
        return String(digits.enumerated().flatMap{i,c in i>0 && (digits.count-i)%3==0 ? [",",c]:[c]})
    }
    public static func duration(_ seconds:Double)->String {
        seconds<90 ? "\(max(1,Int(seconds.rounded()))) s":"\(Int((seconds/60).rounded())) min"
    }
    public static func span(_ hour:Int)->String {
        func name(_ h:Int)->String {"\((h+11)%12+1) "+(h%24<12 ? "AM":"PM")}
        return name(hour)+" – "+name(hour+1)
    }
}

public struct CameraState {
    public struct Source {public let name:String;public let folder,selected:Bool;public let speed:Int}
    public private(set) var generation=0,revision=0,made=0,answered=0,progress=0
    public private(set) var phase="",note="",summary="",result="",fault=""
    public private(set) var sources=[Source]()
    public init() {}
    public init?(_ rows:[[String]]) {
        guard let head=rows.first,head.count==6,head[0]=="state",["ready","scanning","copying"].contains(head[2]),
              let g=Int(head[1]),let r=Int(head[3]),let m=Int(head[4]),let a=Int(head[5]) else {return nil}
        generation=g;phase=head[2];revision=r;made=m;answered=a
        for row in rows.dropFirst() {
            guard row.count>=2 else {continue}
            switch row[0] {
            case "source" where row.count==5:sources.append(Source(name:row[1],folder:row[2]=="folder",selected:row[3]=="1",speed:Int(row[4]) ?? 0))
            case "progress":progress=min(1000,max(0,Int(row[1]) ?? 0))
            case "note":note=row[1]
            case "summary":summary=row[1]
            case "result":result=row[1]
            case "fault":fault=row[1]
            default:break
            }
        }
    }
    public var busy:Bool {phase=="copying"}
    public var scanning:Bool {phase=="scanning"}
}
