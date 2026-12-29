import Foundation
import AppKit
import Dispatch

extension Package{
    var repository:Bool{config && base=="Repository" && version != "Removed"}
    var disabled:Bool{repository && version=="Disabled"}
}
@MainActor extension Board{
    func removal(_ p:Package){
        guard !busy,group==6,let bytes=p.cleanupBytes,p.key==active?.key,p.role=="Dependency",p.users.isEmpty,p.optionalUsers?.isEmpty==true else{return}
        let size=String(format:"%.2f MiB",Double(bytes)/1048576)
        let info=p.name+"  ·  "+p.version+"  ·  "+size+"\n\n"+p.cleanupNote+"\n\nOnly this package will be requested. Pacific Admin asks for approval, then pacman shows the final removal list. Decline if it differs."
        present("Uninstall package?",info,"Uninstall",destructive:true){[weak self] in
            self?.maintain("remove",p.name,p.version,"Uninstall only "+p.name+" "+p.version+" after checking that it is still an orphan.")
        }
    }
    func repoChange(_ p:Package){
        guard !busy,p.repository,p.key==active?.key,let report else{return}
        guard let digest=report.rows.first(where:{$0.name=="/etc/pacman.conf" && $0.config})?.digest,digest.count==64 else{
            present("Check configuration","Run Check Now to get a current fingerprint for /etc/pacman.conf.");return
        }
        let verb=p.disabled ? "Enable":"Disable"
        let why=verb+" "+p.name+" in /etc/pacman.conf. Back up the file and change only the selected repository section."
        let info:String
        if p.disabled{
            info=p.name+" will supply packages and updates again. Only lines previously disabled by Package Monitor are restored.\n\nCheck its signature policy and mirror list before upgrading."
        }else{
            let installed=groups[1].filter{$0.repo==p.repo}.count
            let pending=groups[0].filter{$0.repo==p.repo}.count
            let risk=["core","extra"].contains(p.repo) ? "This essential repository supplies system updates. Package Monitor will block upgrades until you re-enable it.":"You may miss security fixes or end up with incompatible versions."
            info=p.name+"  ·  "+String(installed)+" installed matches  ·  "+String(pending)+" pending\n\nThis stops pacman from checking the whole repository. "+risk+"\n\nA backup is saved before commenting out the section. Restore it from Config. Installed packages stay in place."
        }
        present(verb+" repository?",info,verb,destructive:true){[weak self] in
            self?.maintain(p.disabled ? "enable":"disable",p.repo,digest,why)
        }
    }
    private func maintain(_ action:String,_ name:String,_ expected:String,_ why:String){
        guard !busy,!closed else{return}
        let helper=contents.appendingPathComponent("Helpers/package-maintain")
        let args=[action,name,expected]
        busy=true;installing=true;problem="Checking the requested change…";needsDisplay=true
        DispatchQueue.global(qos:.userInitiated).async{
            let check=Process(),pipe=Pipe()
            check.executableURL=helper;check.arguments=["--preview"]+args;check.standardError=pipe
            var errorText=""
            do{
                try check.run();check.waitUntilExit()
                if check.terminationStatus != 0{
                    errorText=String(decoding:pipe.fileHandleForReading.readDataToEndOfFile().prefix(220),as:UTF8.self)
                    if errorText.isEmpty{errorText="The current state could not be verified."}
                }
            }catch{errorText=error.localizedDescription}
            let failure=errorText
            DispatchQueue.main.async{[weak self] in
                guard let self,!closed else{return}
                guard failure.isEmpty else{finish("");present("Change stopped",failure);return}
                if ProcessInfo.processInfo.environment["PACIFIC_TEST"]=="1"{
                    finish("");present("Preview passed","Test desktop. No packages or repositories were changed.");return
                }
                let task=Process()
                let request=["/usr/bin/pacific-admin","--why",why,helper.path,"--apply"]+args
                if action=="remove"{
                    task.executableURL=URL(fileURLWithPath:"/usr/bin/foot")
                    task.arguments=["--config=/dev/null","--title=Review package removal"]+request
                }else{
                    task.executableURL=URL(fileURLWithPath:request[0]);task.arguments=Array(request.dropFirst())
                }
                task.currentDirectoryURL=URL(fileURLWithPath:"/")
                task.terminationHandler={ [weak self] t in
                    DispatchQueue.main.async{
                        guard let self,!self.closed else{return}
                        self.finish("")
                        if t.terminationStatus==0{
                            self.load(true)
                        }else{
                            let note=t.terminationStatus==125 ? "Pacific Admin is unavailable. Check your sign-in session.":"The request was cancelled or could not be completed. Run Check Now to review the latest state."
                            self.present("Change not confirmed",note)
                        }
                    }
                }
                do{
                    try task.run()
                    problem=action=="remove" ? "Review the final removal list in the terminal.":"Waiting for Pacific Admin approval…"
                    needsDisplay=true
                }catch{finish("");present("Cannot start approval",error.localizedDescription)}
            }
        }
    }
}
