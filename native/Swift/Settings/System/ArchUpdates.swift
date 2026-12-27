import FoundationEssentials
import Glibc
import PacificNativeKit

private struct ArchUpdates:Decodable {
    let version,checked,total:Int
    let items:[[String]]
    var fresh:Bool {(0...86400).contains(time(nil)-checked)}
    var valid:Bool {
        version==1 && fresh && (-1...100000).contains(total) && items.count==max(0,min(128,total)) &&
        items.allSatisfy{row in row.count==3 && row.allSatisfy{value in
            (1...128).contains(value.utf8.count) && value.utf8.allSatisfy{c in
                (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || "@._+:-~".utf8.contains(c)
            }
        }}
    }
}
private var arch:ArchUpdates?
func receiveArchUpdates() {
    guard let data=try? Data(contentsOf:URL(fileURLWithPath:"/run/system/Arch.plist")),data.count<=65536,
          let report=try? PropertyListDecoder().decode(ArchUpdates.self,from:data),report.valid else {arch=nil;return}
    arch=report
}
var archPending:Int {
    guard let report=arch,report.fresh,report.total>0 else {return 0}
    return report.total
}
func archSections()->[PrefSection] {
    var rows=[readout("Package repositories","Pacman"){inspectPackage("repositories")},readout("Source","fastly.mirror.pkgbuild.com · HTTPS")]
    guard let report=arch,report.fresh,report.total>=0 else {
        rows.append(readout("Update check",arch==nil ? "Waiting for check":"Unavailable"))
        return [("Arch Linux",rows)]
    }
    var t=report.checked,local=tm(),buffer=[CChar](repeating:0,count:48)
    localtime_r(&t,&local)
    strftime(&buffer,buffer.count,"%b %d at %H:%M",&local)
    rows.append(readout("Last checked",String(cString:buffer)))
    rows.append(readout("Official package updates",String(report.total)))
    for row in report.items {rows.append(updatePackage(row[0],row[0],row[1]+" → "+row[2]))}
    if report.total>report.items.count {rows.append(readout("Other packages",String(report.total-report.items.count)))}
    return [("Arch Linux",rows)]
}
