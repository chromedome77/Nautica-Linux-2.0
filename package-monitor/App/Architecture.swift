import Foundation
import AppKit
import Dispatch

struct BinaryEvidence:Decodable{
    let small,native,missed:Int
    let examples:[String]
}
struct ProcessEvidence:Decodable{
    let small,native,unknown:Int
    let kernel:Int?
    let names:[String]
    let at:Double
    var summary:String{"\(small) running 32-bit   ·   \(native) running 64-bit"}
}
extension Package{
    var compatibility:Bool{compat != nil && !config}
    var formatNote:String{
        if let elf,elf.small>0{
            return "\(elf.small) 32-bit  ·  \(elf.native) 64-bit ELF files"
        }
        if let compat,!compat.isEmpty{return "Uses \(compat.count) lib32 dependencies"}
        return "32-bit support"
    }
    var binaryStatus:String{
        guard let elf else{return pending ? "Verify Archives to check file headers.":"Run Check Now to inspect installed files."}
        if elf.small+elf.native+elf.missed==0{return "No x86 ELF programs or libraries identified in checked files."}
        let origin=pending ? "Signed archive":"Installed files"
        let counts="\(origin)  ·  \(elf.small) 32-bit  ·  \(elf.native) 64-bit x86 ELF"
        return elf.missed==0 ? counts:counts+"  ·  \(elf.missed) unchecked"
    }
    var compatRank:Int{
        if pending{return 0}
        if !name.hasPrefix("lib32-"){return (compat ?? []).isEmpty ? 2:1}
        return role=="Explicit" ? 3:4
    }
}
@MainActor extension Board{
    func processes(){
        guard !busy else{return}
        busy=true;problem="Reading executable headers…";needsDisplay=true
        DispatchQueue.global(qos:.userInitiated).async{
            let result=Result{try helper(["--processes"]) as ProcessEvidence}
            DispatchQueue.main.async{[weak self] in
                guard let self,!closed else{return}
                finish("")
                guard sheet==nil else{return}
                switch result{
                case .failure(let e):present("Processes unavailable",e.localizedDescription)
                case .success(let data):
                    live=data
                    let title="Running processes  ·  "+stamp(data.at)
                    let names=data.names.isEmpty ? "":"\n"+String(data.names.prefix(8).joined(separator:", ").prefix(150))
                    let body=data.summary+names+"\n\nExcluded \(data.kernel ?? 0) kernel threads. Could not classify \(data.unknown) other entries, including protected processes or tasks that ended.\n\nThis snapshot reads x86 executable headers. Installed libraries alone do not show a program is running. The check leaves running apps alone."
                    present(title,body,"Refresh"){[weak self] in self?.processes()}
                }
            }
        }
    }
}
