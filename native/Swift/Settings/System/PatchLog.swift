import FoundationEssentials
import Glibc
import PacificNativeKit

/// What updates/heal.py wrote down: installed versions, repairs, and repairs that weren't used. For display only.
private struct PatchLog:Decodable {
    struct Row:Decodable {
        let time:Int
        let state,severity,title,detail,version,before,fault:String
        var used:Bool {["installed","update","undone"].contains(state)}
        var critical:Bool {severity=="critical"}
        var day:String {dayAndTime(time)}
    }
    let schema:Int
    let patches:[Row]
    static func read()->[Row] {
        let fd=open("/run/patch-review/Patches.plist",O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {return []}
        defer {_=close(fd)}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_uid==geteuid(),info.st_mode & S_IFMT == S_IFREG,(1...262144).contains(info.st_size) else {return []}
        var data=Data(count:info.st_size)
        let n=data.withUnsafeMutableBytes{Glibc.read(fd,$0.baseAddress,info.st_size)}
        guard n==info.st_size,let log=try? PropertyListDecoder().decode(Self.self,from:data),log.schema==1,log.patches.count<=60 else {return []}
        let now=Glibc.time(nil)
        return log.patches.filter{r in (1...now+60).contains(r.time) &&
            [r.title,r.detail,r.version,r.before].allSatisfy{$0.utf8.count<=1600 && $0.unicodeScalars.allSatisfy{$0.value>=32}}}
    }
}
private var patchLog=[PatchLog.Row](),openPatch = -1,allPatches=false
private let sessionStart=Glibc.time(nil)

func receivePatchLog(){
    _=sessionStart          // a global is only set when it is first used
    patchLog=PatchLog.read()
    let seen=Int(prefs["lastPatch"] ?? "") ?? 0
    guard let newest=patchLog.map({$0.time}).max(),newest>seen else {return}
    // Small ones are quiet. They stand in the list.
    if let row=patchLog.last(where:{$0.critical && $0.used && $0.time>seen}) {
        postNotice(row.state=="undone" ? "An update was taken back":"Critical update installed",row.title,"settings:update")
    }
    prefs["lastPatch"]=String(newest)
    nativePrefs.changed()
}
func dayAndTime(_ time:Int)->String {
    var t=time,local=tm(),buffer=[CChar](repeating:0,count:48)
    localtime_r(&t,&local)
    strftime(&buffer,buffer.count,on("dayFirst") ? "%d %b %Y, %H:%M":"%b %d, %Y, %H:%M",&local)
    return String(cString:buffer)
}
/// Cuts a text into lines that fit.
func textLines(_ text:String,_ width:Int,_ size:Int)->[String] {
    var lines=[String](),line=""
    for word in text.split(separator:" ") {
        let longer=line.isEmpty ? String(word):line+" "+word
        if gpu.measure(longer,size)<=width || line.isEmpty {line=longer} else {lines.append(line);line=String(word)}
    }
    return line.isEmpty ? lines:lines+[line]
}
func patchLogSections()->[PrefSection] {
    let waiting=patchLog.last{$0.used && $0.time>sessionStart}
    let current=patchLog.last{$0.used && $0.time<=sessionStart}
    let title=waiting==nil ? "Nautica OS Native is up to date":"Log out to finish updating"
    let version="Nautica OS Native "+(waiting?.version ?? current?.version ?? Metric.nativeVersion)
    var groups:[PrefSection]=[
        ("",[{r in
            gpu.rect(Box(r.x+13,r.cy-14,28,28),0x788290,7)
            gpu.icon("pref-update",r.x+27,r.cy,19)
            gpu.text(title,r.x+52,r.cy-8,13,ink,true)
            gpu.text(version,r.x+52,r.cy+9,11,muted)
        },prefSwitch("Automatic updates",!on("noSelfRepair"),default:true){toggle("noSelfRepair")}])]
    let shown=patchLog.enumerated().reversed().filter{allPatches || $0.element.used}.prefix(allPatches ? 60:8)
    var rows=[PrefRow]()
    for (i,p) in shown {
        rows.append{r in
            if button(r,{openPatch=openPatch==i ? -1:i;dirty()}) {gpu.rect(r.inset(2),ink,6,0.045)}
            let state=p.state=="refused" ? "Not installed":p.state=="none" ? "No repair needed":p.state=="removed" ? "Taken back":p.critical ? "Critical":""
            let w=gpu.measure(state,12)
            gpu.text(gpu.fitted(p.title,r.w-w-62,13),r.x+13,r.cy-8,13,ink)
            gpu.text(p.day,r.x+13,r.cy+9,11,muted)
            gpu.text(state,r.right-w-34,r.cy,12,p.critical && p.used ? 0xe5484d:muted)
            symbol(openPatch==i ? "down":"forward",r.right-18,r.cy,13)
        }
        if openPatch==i {
            var lines=textLines(p.detail,420,12)
            if !p.version.isEmpty {lines.append("Version "+(p.before.isEmpty ? "":p.before+" → ")+p.version)}
            for pair in stride(from:0,to:lines.count,by:2) {
                rows.append{r in
                    let two=pair+1<lines.count
                    gpu.text(gpu.fitted(lines[pair],r.w-40,12),r.x+22,r.cy-(two ? 8:0),12,muted)
                    if two {gpu.text(gpu.fitted(lines[pair+1],r.w-40,12),r.x+22,r.cy+9,12,muted)}
                }
            }
        }
    }
    if rows.isEmpty {rows=[readout("No updates yet","")]}
    if allPatches || patchLog.contains(where:{!$0.used}) || patchLog.count>8 {
        rows.append(prefAction(allPatches ? "Everything that was tried":"Repairs that weren't used are hidden",allPatches ? "Show Less":"Show All"){allPatches.toggle();openPatch = -1;dirty()})
    }
    groups+=accessSections()
    groups.append(("Installed Updates",rows))
    return groups
}
