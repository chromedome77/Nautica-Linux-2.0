/// Values shared by the Native firewall sheet, preview and input validation.
public struct FirewallService {
    public let name:String,ports:[String]
    public init(_ name:String,_ ports:[String]) {self.name=name;self.ports=ports}
    public var detail:String {
        ports.map { spec in
            let parts=spec.split(separator:":",maxSplits:1)
            guard parts.count==2 else {return ""}
            return parts[0].uppercased()+" "+parts[1].split(separator:",").map{$0.split(separator:":").joined(separator:"–")}.joined(separator:", ")
        }.joined(separator:"  ·  ")
    }
}
public struct FirewallRule {
    public let id,title,detail,action:String
    public let incoming:Bool
    public init(_ fields:[String]) {
        id=fields[1];title=fields[2];detail=fields[3];action=fields[4];incoming=fields.count<6 || fields[5]=="in"
    }
}
public struct FirewallReport {
    public let token,state,enabled,policy,ipv6,networks,note,service,outgoing:String
    public let complete,editable:Bool
    public private(set) var rules=[FirewallRule](),presets=[FirewallService](),listeners=[FirewallService]()
    public private(set) var zone="",zones=[String](),services=[String](),permanent=false
    public private(set) var listenersAvailable=true
    public init?(_ rows:[[String]]) {
        guard let first=rows.first,(11...12).contains(first.count),first[0]=="status",first[1].count==24 else {return nil}
        token=first[1];state=first[2];enabled=first[3];policy=first[4];ipv6=first[5]
        complete=first[6]=="1";networks=first[8];note=first[9];service=first[10];outgoing=first.count>11 ? first[11]:""
        for fields in rows.dropFirst() {
            switch fields.first {
            case "zone" where fields.count>=4 && state=="firewalld":
                zone=fields[1];permanent=fields[2]=="permanent";zones=Array(fields.dropFirst(3))
            case "service" where fields.count==2 && state=="firewalld":services.append(fields[1])
            case "rule" where (5...6).contains(fields.count):rules.append(FirewallRule(fields))
            case "preset" where (3...4).contains(fields.count):presets.append(FirewallService(fields[1],Array(fields.dropFirst(2))))
            case "listener" where fields.count==3:listeners.append(FirewallService(fields[1],[fields[2]]))
            case "unavailable":listenersAvailable=false
            default:return nil
            }
        }
        editable=first[7]=="1" && complete && (["on","off"].contains(state) || (state=="firewalld" && zones.contains(zone)))
    }
    public var status:String {
        switch state {
        case "on":return "On"
        case "off":return "Off"
        case "firewalld","nftables":return "Managed by "+state
        case "missing":return "UFW unavailable"
        default:return "Status unknown"
        }
    }
}

public enum FirewallForm {
    public static func ports(_ input:String)->String? {
        let tokens=input.split(separator:",",omittingEmptySubsequences:false)
        var slots=0,output=[String]()
        for part in tokens {
            let values=part.split(omittingEmptySubsequences:false,whereSeparator:{$0=="-" || $0=="–" || $0==":"})
            slots+=values.count
            guard values.count<=2,slots<=15 else {return nil}
            var last=0,span=[String]()
            for text in values {
                let digits=text.drop(while:{$0==" "}).reversed().drop(while:{$0==" "}).reversed()
                guard digits.count<=5,digits.allSatisfy({$0.isASCII && $0.isNumber}),
                      let n=Int(String(digits)),(1...65535).contains(n),n>=last else {return nil}
                last=n;span.append(String(n))
            }
            output.append(span.joined(separator:":"))
        }
        return output.joined(separator:",")
    }
    public static func validName(_ name:String)->Bool {
        guard let first=name.first,first.isLetter || first.isNumber,name.count<=60 else {return false}
        return name.allSatisfy{$0.isASCII && ($0.isLetter || $0.isNumber || " .,&()+/-".contains($0))}
    }
    public static func bounds(in screen:Box,rule:Bool=false)->Box {
        let h=rule ? 438:250
        return screen.child((screen.w-540)/2,(screen.h-h)/2,540,h)
    }
}
