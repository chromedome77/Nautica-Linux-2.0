import Foundation
import AppKit
import Dispatch

@MainActor extension Board {
    func install(){
        guard !busy,let r=report,!groups[0].isEmpty else{return}
        switchGroup(0)
        let items=groups[0],alerts=items.filter{$0.level>0}.count
        let count=items.count
        let verified=items.filter{$0.verifiedAt != nil && $0.archive.hasPrefix("SHA-256,")}.count
        let blocked=r.rows.contains{$0.level>1}
        if items.contains(where:{$0.runtimeChecked != true || $0.runtimeMissing?.isEmpty != true}){
            present("Check runtime requirements","Verify Archives to refresh the dependency information. Resolve any unmet runtime requirements before approval.")
            return
        }
        guard !blocked && r.gaps.isEmpty && !r.lock && verified==count && Date().timeIntervalSince1970-r.at<=900 else{
            let reason=blocked ? "Resolve priority alerts first.":r.lock ? "Wait for pacman to finish and check again.":!r.gaps.isEmpty ? "Missing checks include "+r.gaps.joined(separator:", ")+".":"\(verified) of \(count) archives verified in this report."
            present("Review needed before installation",reason+"\n\nUse Verify Archives for a fresh review. Only a complete review less than 15 minutes old can proceed.")
            return
        }
        let size=String(format:"%.2f MiB",Double(items.reduce(0){$0+$1.bytes})/1048576)
        let added=items.filter{$0.added}.map{$0.name}.joined(separator:", ")
        let summary=added.isEmpty ? "No new dependencies.":"New dependencies include "+String(added.prefix(120))+"."
        let existing=items.filter{$0.compatibility}.count
        let warning=existing==0 ? "":"\nThis updates 32-bit support in "+String(existing)+" existing packages."
        let detail="\(size)  ·  \(verified) verified  ·  \(alerts) to review\n"+summary+warning+"\n\nContinue rechecks this plan and opens Pacific Admin for a full system upgrade. Pacman refreshes the repositories and asks for the final OK. If the list differs, decline and check again."
        present("Review \(count) pending packages",detail,"Continue"){[weak self] in self?.confirm(r)}
    }
    private func confirm(_ r:Report){
        busy=true;installing=true;problem="Rechecking the approved versions, checksums and configuration…";needsDisplay=true
        let date=String(Int(r.at))
        DispatchQueue.global(qos:.userInitiated).async {
            let pre=Process(),err=Pipe()
            pre.executableURL=contents.appendingPathComponent("Helpers/package-review")
            pre.arguments=["--preflight",date];pre.standardError=err
            var failure=""
            do{
                try pre.run();pre.waitUntilExit()
                if pre.terminationStatus != 0{failure=String(decoding:err.fileHandleForReading.readDataToEndOfFile().prefix(200),as:UTF8.self)}
            }catch{failure=error.localizedDescription}
            let message=failure,valid=failure.isEmpty && pre.isRunning==false && pre.terminationStatus==0
            DispatchQueue.main.async { [weak self] in
                guard let self,!closed else{return}
                guard valid else{finish(message.isEmpty ? "Recheck failed. No upgrade started.":message);return}
                guard ProcessInfo.processInfo.environment["PACIFIC_TEST"] != "1" else{finish("Test desktop. Plan matched. No upgrade started.");return}
                handoff()
            }
        }
    }
    func finish(_ message:String){installing=false;busy=false;problem=message;needsDisplay=true}
    func handoff(){
        let task=Process()
        task.executableURL=URL(fileURLWithPath:"/usr/bin/foot")
        task.arguments=["--config=/dev/null","--title=Review full system upgrade","/usr/bin/pacific-admin","--why","Review the pending Arch upgrade. Decline if the package list differs from Package Monitor.","/usr/bin/pacman","-Syu"]
        task.currentDirectoryURL=URL(fileURLWithPath:"/")
        task.terminationHandler={ [weak self] p in
            DispatchQueue.main.async {
                guard let self,!self.closed else{return}
                if p.terminationStatus==0{self.finish("");self.load(true)}
                else{self.finish("Upgrade cancelled or unavailable. Check the terminal or run Check Now.")}
            }
        }
        do{try task.run();problem="Review the final transaction in the upgrade window. Decline if it changed.";needsDisplay=true}
        catch{finish("Could not open the approval window. No upgrade started.")}
    }
}
