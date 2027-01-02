/// The other Pacific variant, whose folders Finder shows like those of another computer. See variants_service.py.
/// Finder writes its places as “Pacific-Hybrid/Documents/Letters”; the service only gets what follows the name.
public enum OtherPlace {
    public static let name="Pacific-Hybrid"
    /// The folders that both variants have.
    public static let folders=["Desktop","Documents","Downloads","Music","Pictures","Videos"]
    public static func terminalFolder(_ path:String)->Bool {
        has(path) && !inner(path).isEmpty && accountPath(inner(path))
    }
    public static func accountPath(_ value:String)->Bool {
        let parts=value.split(separator:"/",omittingEmptySubsequences:false)
        return parts.count<=32 && parts.first != "Applications" && value.utf8.count<1700 && parts.allSatisfy{NativeVolume.valid(String($0))}
    }
    public static func resolve(_ input:String,home:String)->String? {
        guard !home.isEmpty else {return nil}
        var value=input
        if value.hasSuffix("/") {value.removeLast()}
        if value=="~" || value==home {return "home"}
        for prefix in ["~/",home+"/",name+"/"] where value.hasPrefix(prefix) {
            let relative=String(value.dropFirst(prefix.count))
            return accountPath(relative) ? path(relative):nil
        }
        return nil
    }
    public static let modes=["off","read","write"]
    public static func has(_ path:String)->Bool {path==name || path.hasPrefix(name+"/")}
    public static func inner(_ path:String)->String {path==name ? "":String(path.dropFirst(name.count+1))}
    public static func path(_ inner:String)->String {inner.isEmpty ? name:name+"/"+inner}
    /// The names of one copy, in as many requests as the pipe needs. Only the last one starts it.
    public static func packets(_ command:String,to target:String,_ paths:[String],limit:Int=3900)->[String] {
        var packets=[(source:String,names:[String])](),size=0
        for path in paths {
            let source=NativeVolume.parent(path),name=NativeVolume.name(path)
            let head=command.utf8.count+target.utf8.count+source.utf8.count+8
            if let last=packets.last,last.source==source,size+name.utf8.count+1<=limit {packets[packets.count-1].names.append(name)}
            else {packets.append((source,[name]));size=head}
            size+=name.utf8.count+1
        }
        return packets.enumerated().map{([command,$0.offset+1==packets.count ? "last":"more",target,$0.element.source]+$0.element.names).joined(separator:"\t")}
    }
}
public struct VariantReport {
    public struct Folder {public let path:String,problem:String,others:Int,reach:UInt32}
    public struct Look {public let number:Int,path:String,file:String,problem:String}
    public struct Job {public let number:Int,running:Bool,done:Int,total:Int,note:String}
    public private(set) var answered = -1,mode="off",there=false
    public private(set) var home="",edited:(number:Int,problem:String)?
    public private(set) var folder:Folder?,look:Look?,job:Job?,made=[String](),changed=[String]()
    public private(set) var trash:(number:Int,count:Int,problem:String)?
    public private(set) var portrait:(number:UInt64,problem:String)?
    public private(set) var saved:(number:Int,problem:String)?,permitted:(number:Int,problem:String)?
    public init() {}
    public init?(_ rows:[[String]]) {
        guard let state=rows.first,state.count==4,state[0]=="state",let n=Int(state[1]),OtherPlace.modes.contains(state[2]) else {return nil}
        answered=n;mode=state[2];there=state[3]=="1"
        for row in rows.dropFirst() {
            if row.count==2,row[0]=="home",row[1].hasPrefix("/") {home=row[1]}
            if row.count==4,row[0]=="trash",let n=Int(row[1]),let count=Int(row[2]) {trash=(n,count,row[3])}
            if row.count==3,row[0]=="edited",let n=Int(row[1]) {edited=(n,row[2])}
            if row.count==5,row[0]=="folder",let others=Int(row[3]),let reach=UInt32(row[4]) {folder=Folder(path:row[1],problem:row[2],others:others,reach:reach)}
            // The file is in a folder of its own and has a number for a name, never a path.
            if row.count==5,row[0]=="look",let n=Int(row[1]),!row[3].contains("/") {look=Look(number:n,path:row[2],file:row[3],problem:row[4])}
            if row.count==6,row[0]=="job",let n=Int(row[1]),let done=Int(row[3]),let total=Int(row[4]),total>=0 {
                job=Job(number:n,running:row[2]=="running",done:min(total,max(0,done)),total:total,note:row[5])
            }
            if row.count==3,row[0]=="portrait",let n=UInt64(row[1]) {portrait=(n,row[2])}
            if row.count==3,row[0]=="saved",let n=Int(row[1]) {saved=(n,row[2])}
            if row.count==3,row[0]=="permitted",let n=Int(row[1]) {permitted=(n,row[2])}
            if row.count==2,row[0]=="changed" {changed.append(row[1])}
            if row.count==2,row[0]=="made",NativeVolume.valid(row[1]) {made.append(row[1])}
        }
    }
    /// The items of a folder. A damaged row is left out.
    public static func items(_ rows:[[String]])->[NativeItem] {
        rows.compactMap{row in
            guard row.count==4 || row.count==6,["folder","file"].contains(row[0]),NativeVolume.valid(row[1]),let bytes=Int(row[2]),let time=Int(row[3]) else {return nil}
            var item=NativeItem(name:row[1],directory:row[0]=="folder",bytes:max(0,bytes),modified:time)
            if row.count==6,["0","1"].contains(row[4]),let bits=UInt32(row[5]),bits<=0o777 {
                item.permissions=(row[4]=="1",bits)
            }
            return item
        }
    }
}
