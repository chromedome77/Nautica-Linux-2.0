import PacificNativeKit
import Glibc

// Only public messages and tool labels belong here. Keep parallel projects separate.
final class HydraActivity {
    let number:Int
    private var rows=[String]()
    private var live=[String:String]()
    func progress(_ id:String,_ text:String?) {
        if live[id] != text {live[id]=text;revision+=1}
    }
    private var clipped=false
    private(set) var revision=0
    init(_ number:Int){self.number=number}
    var markdown:String {
        let more=clipped ? "_Showing the latest \(rows.count) entries._\n\n":""
        let status=live.keys.sorted().compactMap{live[$0]}.joined(separator:"\n\n")
        return "# Hydra · Run \(number)\n\n"+more+rows.joined(separator:"\n\n")+"\n\n"+status+"\n"
    }
    func append(_ who:String,_ action:String,_ quote:String?=nil) {
        var now=time(nil),parts=tm(),stamp=[CChar](repeating:0,count:10)
        localtime_r(&now,&parts)
        let n=strftime(&stamp,10,"%H:%M:%S",&parts)
        let clock=String(decoding:stamp[..<n].map{UInt8(bitPattern:$0)},as:UTF8.self)
        var line="`"+clock+"`   **"+who+"** · "+action
        if let quote,!quote.isEmpty {
            // Flatten untrusted Markdown before rendering or saving it.
            let escapes=["<":"‹",">":"›","[":"［","]":"］","`":"’","*":"∗","_":"＿","\\":"＼","&":"＆","|":"│","~":"～"]
            let safe=quote.unicodeScalars.prefix(321).map { c -> String in
                if c.value<32 || (127...159).contains(c.value) || (0x202a...0x202e).contains(c.value) || (0x2066...0x2069).contains(c.value) {return " "}
                return escapes[String(c)] ?? String(c)
            }
            line+="\n\n> "+safe.prefix(320).joined()+(safe.count>320 ? "…":"")
        }
        rows.append(line)
        if rows.count>64 {rows.removeFirst();clipped=true}
        revision+=1
    }
}
