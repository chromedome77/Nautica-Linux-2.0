import FoundationEssentials
import Glibc
import PacificNativeKit

// A report is for display only. The renderer has no installer or approval IPC.
private struct PatchReview:Decodable {
    let schema,checked,total,critical,security:Int
    let reference,installed,candidate,first,restart:String
    let items:[[String]],missing:[String],failures:[String:Int]
    let automatic:Bool
    let localPriority:String?
    private var consistent:Bool {
        let checks=["Arch packages","Security advisories","Native builds","Native diagnostics","Package manager busy","Codex"]
        guard missing.allSatisfy(checks.contains),["","native","security","system"].contains(first),
              ["","possible reboot","possible session restart","verify before updating"].contains(restart),
              first.isEmpty==restart.isEmpty,
              [installed,candidate].allSatisfy({$0.utf8.allSatisfy{(48...57).contains($0) || $0==45 || $0==46}}),
              failures.values.allSatisfy({(1...9999).contains($0)}) else {return false}
        return items.enumerated().allSatisfy {i,row in
            row[3]==(i<critical ? "critical":i<security ? "security":"recommended") &&
            row.prefix(3).allSatisfy{!$0.isEmpty && $0.utf8.allSatisfy{c in
                (48...57).contains(c) || (65...90).contains(c) || (97...122).contains(c) || "@._+:-~".utf8.contains(c)
            }}
        }
    }
    var pending:Bool {total>0 || !candidate.isEmpty || !failures.isEmpty}
    var stale:Bool {time(nil)-checked>8*86400}
    var date:String {
        var t=checked,local=tm(),buffer=[CChar](repeating:0,count:48)
        localtime_r(&t,&local)
        strftime(&buffer,buffer.count,"%b %d, %Y at %H:%M",&local)
        return String(cString:buffer)
    }
    static func read()->Self? {
        let fd=open("/run/patch-review/Review.plist",O_RDONLY|O_CLOEXEC|O_NOFOLLOW|O_NONBLOCK)
        guard fd>=0 else {return nil}
        defer {_=close(fd)}
        var info=stat()
        guard fstat(fd,&info)==0,info.st_uid==geteuid(),info.st_mode & 0o077==0,info.st_mode & S_IFMT == S_IFREG,(1...65536).contains(info.st_size) else {return nil}
        var data=Data(count:info.st_size)
        let n=data.withUnsafeMutableBytes{Glibc.read(fd,$0.baseAddress,info.st_size)}
        guard n==info.st_size,let report=try? PropertyListDecoder().decode(Self.self,from:data),
              report.schema==1,(1...time(nil)).contains(report.checked),
              report.reference.count==10,report.reference.allSatisfy({$0.isHexDigit}),
              (0...100000).contains(report.total),(0...report.total).contains(report.security),
              (0...report.security).contains(report.critical),report.items.count==min(report.total,128),
              report.items.allSatisfy({$0.count==4}),report.missing.count<=6,report.failures.count<=8,report.consistent else {return nil}
        let fields=[report.first,report.restart,report.installed,report.candidate]+report.missing+Array(report.failures.keys)
        guard (fields+report.items.flatMap{$0}).allSatisfy({text in text.utf8.count<=128 && text.utf8.allSatisfy{(32...126).contains($0)}}) else {return nil}
        return report
    }
}
private var latestReview:PatchReview?
func receivePatchReview(){
    latestReview=PatchReview.read()
    guard let report=latestReview,!report.stale,report.pending || !report.missing.isEmpty else {return}
    let previous=(prefs["lastReview"] ?? "").split(separator:":")
    if previous.count==2,previous[0]==report.reference,let stamp=Int(previous[1]),stamp>0,stamp<=report.checked,report.checked-stamp<6*86400 {return}
    let title = !report.missing.isEmpty ? "Patch check incomplete":report.critical>0 ? "Critical system patches":"Software Update"
    let detail=report.pending && report.missing.isEmpty ? "Review \(report.reference) before updating?":"Open Software Update for details."
    postNotice(title,detail,"settings:update")
    prefs["lastReview"]=report.reference+":"+String(report.checked)
    nativePrefs.changed()
}

func patchSections()->[PrefSection] {
    var status=[readout("Running version","Nautica OS Native "+Metric.nativeVersion)]
    guard let report=latestReview else {
        status.append(readout("Scheduled review","No report yet"))
        return [("Patch Review",status)]
    }
    status.append(readout("Patch review",report.date))
    if report.stale {status.append(readout("Report outdated","Recheck before updating"))}
    if report.pending && !report.stale && report.missing.isEmpty {
        status.append(readout("Review "+report.reference,"Verify with pacific-patches --review"))
    } else if report.missing.isEmpty && !report.stale {
        status.append(readout("Patch status","No updates found"))
    }
    if report.automatic {status.append(readout("Host update timer","Enabled separately"))}
    if let hint=report.localPriority,report.pending {
        let labels=["security":"Security fixes","native":"Nautica OS Native","system":"System packages","uncertain":"Uncertain","unavailable":"Unavailable","skipped":"Skipped"]
        status.append(readout("Local Ollama priority",labels[hint] ?? "Unavailable"))
    }
    if !report.first.isEmpty {
        let focus=["security":"Security fixes","native":"Nautica OS Native","system":"System packages"][report.first] ?? "Review"
        status.append(readout("Codex priority",focus+" · "+report.restart))
    }
    var groups:[PrefSection]=[("Patch Review",status)]
    if !report.missing.isEmpty {groups.append(("Incomplete checks",report.missing.map{readout($0,"Unavailable")}))}
    var native=[PrefRow]()
    if !report.candidate.isEmpty {native.append(readout("Local build · Source unverified",report.installed+" → "+report.candidate))}
    let reasons=["renderer_failed":"Renderer failures","session_failed":"Session failures","display_revert_failed":"Display restore failures",
                 "preferences_failed":"Preference errors","guest_failed":"Guest failures","service_failed":"Service errors","service_timeout":"Service timeouts"]
    for key in report.failures.keys.sorted(){
        if let title=reasons[key],let count=report.failures[key] {native.append(readout(title+" in the last week",String(count)))}
    }
    if !native.isEmpty {groups.append(("Nautica OS Native · Review needed",native))}
    if report.total>0 {
        var rows=[readout("Available updates",String(report.total))]
        if !report.missing.contains("Security advisories"){
            rows.append(readout("Security fixes","\(report.security) total · \(report.critical) critical"))
        }
        for row in report.items {
            let suffix=row[3]=="critical" ? " · Critical":row[3]=="security" ? " · Security":""
            rows.append(updatePackage(row[0],row[0]+suffix,row[1]+" → "+row[2]))
        }
        if report.total>report.items.count {rows.append(readout("Other packages",String(report.total-report.items.count)))}
        groups.append(("System packages",rows))
    }
    return groups
}

var pendingPatchStatus:String {
    guard let report=latestReview else {return "No patch review available"}
    if report.stale {return "Patch review outdated · Check again"}
    if !report.missing.isEmpty {return "Patch review incomplete · "+report.date}
    return (report.pending ? "Patch review needed":"No pending patches")+" · "+report.date
}
