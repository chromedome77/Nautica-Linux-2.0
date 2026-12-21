/// Read-only rows. No command lines or control handles cross the session boundary.
public struct ActivitySample {
    public struct Process {
        public let pid:Int, name:String, owner:String, cpu:Int, memory:Int, threads:Int
        init?(_ fields:[String]) {
            guard fields.count==6, let id=Int(fields[0]), id>0, let percent=Int(fields[3]),
                  let bytes=Int(fields[4]), bytes>=0, let n=Int(fields[5]),n>=0 else {return nil}
            pid=id;name=fields[1];owner=fields[2];cpu=percent;memory=bytes;threads=n
        }
    }
    public let cpu,total,used:Int
    public let truncated:Bool
    public let processes:[Process]
    public init?(_ rows:[[String]]) {
        guard let head=rows.first,head.count==4,rows.count<=4097,
              let load=Int(head[0]),(-1...100).contains(load),let capacity=Int(head[1]),
              capacity>0,let available=Int(head[2]),(0...capacity).contains(available) else {return nil}
        cpu=load;total=capacity;used=capacity-available;truncated=head[3]=="1"
        processes=rows.dropFirst().compactMap(Process.init)
    }
    public func list(search:String,column:Int,descending:Bool)->[Process] {
        let needle=search.lowercased()
        let rows=needle.isEmpty ? processes:processes.filter{
            $0.name.lowercased().contains(needle) || String($0.pid).contains(needle) || $0.owner.lowercased().contains(needle)
        }
        return rows.sorted { lhs,rhs in
            let (a,b)=descending ? (rhs,lhs):(lhs,rhs)
            switch column {
            case 0:if a.name != b.name {return a.name<b.name}
            case 1:if a.cpu != b.cpu {return a.cpu<b.cpu}
            case 2:if a.memory != b.memory {return a.memory<b.memory}
            case 3:if a.threads != b.threads {return a.threads<b.threads}
            case 4:return a.pid<b.pid
            case 5:if a.owner != b.owner {return a.owner<b.owner}
            default:break
            }
            return lhs.pid<rhs.pid
        }
    }
    public static func size(_ bytes:Int)->String {
        let unit=bytes>=1073741824 ? 1073741824:1048576
        let suffix=unit==1048576 ? " MB":" GB"
        return "\(bytes/unit).\((bytes%unit)*10/unit)"+suffix
    }
}
