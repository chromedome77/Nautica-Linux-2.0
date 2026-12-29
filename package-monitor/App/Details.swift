import Foundation
import AppKit
import Dispatch

extension Package{
    func dependentKey(_ name:String)->String{(added ? "Pending/":"Installed/")+name}
    var cleanupNote:String{
        switch name{
        case "lua54":return "Keep if scripts use lua5.4 or luac5.4, or an app loads liblua5.4. A newer Lua version may be incompatible."
        case "python-pyelftools":return "Keep if you use readelf.py or Python tools that import elftools for ELF or debugging data."
        default:return "Check local scripts, plugins and manually installed tools for uses that pacman cannot see."
        }
    }
    var need:String{
        if cleanupBytes != nil && level==0{return "Removal candidate · no declared users"}
        if added{return users.isEmpty ? "New package · reason unclear":"New dependency for "+users.joined(separator:", ")}
        guard let role else{return "Run Check Now to assess usage"}
        if !users.isEmpty{return "Keep · required by \(users.count) installed "+(users.count==1 ? "package":"packages")}
        if role=="Explicit"{return "Installed by choice · check your usage"}
        if let n=optionalUsers?.count,n>0{return "Optional features for \(n) packages"}
        if role=="Dependency"{return "No declared users · check local usage"}
        return "Usage uncertain · check manually"
    }
    var runStatus:String{
        guard runtimeChecked==true else{return "Runtime needs unchecked"}
        if let n=runtimeMissing?.count,n>0{return "\(n) unresolved · review required"}
        if let n=covered?.count,n>0{return "\(n) supplied by the full upgrade"}
        return "All declared requirements present"
    }
    var recipeResult:String{
        guard let recipe else{return "Signed recipe hash unavailable"}
        guard let tagDigest else{return "Tagged recipe not checked or unavailable"}
        return recipe==tagDigest ? "Tagged recipe matches the signed build record":"Recipe mismatch · stop and investigate"
    }
    var recipeLink:String?{
        guard ["extra","core","multilib"].contains(repo) else{return nil}
        let tag=version.replacingOccurrences(of:":",with:"-")
        return "https://gitlab.archlinux.org/archlinux/packaging/packages/"+base+"/-/blob/"+tag+"/PKGBUILD"
    }
    func context(_ section:Int)->String{
        if !added && !config && section==0{return "Affected apps"}
        return (config ? ["Explain role","Audit policy","Inspect file","Compare"]:[ "Why needed?","Inspect","Rebuild plan","Compare"])[section]
    }
}
struct Impact:Decodable{
    struct App:Decodable{let app,package,via:String}
    let affected,optional,critical:[String],direct,indirect:[App],at:Double
}
struct Details{
    static let dependents=4,advisor=5
    enum Style{case title,body,note,link,jump,warning,prompt}
    struct Line{let text:String,style:Style,target:String}
    let item:Package,section:Int,title:String,at:Double
    var lines=[Line](),stale=false
    var copyText:String{([item.name+"  "+item.version,title,stamp(at)]+lines.map{$0.text+($0.style == .link ? "  "+$0.target:"")}).joined(separator:"\n")}
    var previewIndex:Int?
    mutating func impact(_ result:Result<Impact,Error>){
        guard let index=previewIndex else{return}
        var entries=[Line]()
        func add(_ value:String,_ style:Style = .body,_ target:String=""){entries.append(Line(text:value,style:style,target:target))}
        switch result{
        case .failure(let e):
            add("Live removal preview unavailable",.title);add(e.localizedDescription,.note)
        case .success(let info):
            let n=info.affected.count-1
            if !info.critical.isEmpty{
                add("Keep · system or login components at risk",.warning)
                add(info.critical.joined(separator:", "))
            }
            let apps=info.direct+info.indirect
            add("Removing "+item.name+"  ·  "+stamp(info.at),.title)
            add(n==0 ? "Pacman lists only this package.":"A normal removal would be blocked. Removing dependents too would include \(n) other packages.")
            add("Read-only preview. Nothing has been removed.",.note)
            if !apps.isEmpty{
                add("\(apps.count) desktop entries in the removal preview",.title)
                for (title,items) in [("Direct or bundled",info.direct),("Through other packages",info.indirect)] where !items.isEmpty{
                    add(title,.note)
                    for app in items{
                        add(app.app+"   ·   "+app.package,.jump,"Installed/"+app.package)
                        if title=="Through other packages"{add(app.via,.note)}
                    }
                }
            }else{add("No visible desktop launchers found in this set.")}
            add("Uses launchers owned by pacman packages. Apps installed separately, scripts and plugins can be missed. Multiple launchers can belong to one app.",.note)
            if !info.optional.isEmpty{
                add("Optional features · packages that stay installed",.title)
                for line in info.optional{add(line,.note)}
            }
            if n>0{add("Other packages in the preview · \(n)",.title);add(info.affected.filter{$0 != item.name}.joined(separator:", "))}
        }
        lines.replaceSubrange(index...index,with:entries)
        previewIndex=nil
    }
    init(_ p:Package,_ tab:Int,_ report:Report){
        item=p;section=tab;at=report.at
        if tab==Self.advisor{
            self.title="Package Advisor"
            let summary=p.config ? [p.signature,p.files,p.directory ?? ""].filter{!$0.isEmpty}.joined(separator:"  ·  "):p.need+"  ·  "+p.runStatus
            lines=[Line(text:"Report  ·  "+p.repo+"  ·  "+summary,style:.title,target:""),
                   Line(text:p.desc,style:.note,target:""),
                   Line(text:"Ask about this "+(p.config ? "configuration":"package"),style:.title,target:"")]
            let prompts=p.repository ? ["Does this repository look suspicious?","What happens if I disable it?","How can I verify the mirrors?"] :
                p.config ? ["What does this setting do?","Which warnings should I investigate?"] :
                ["What does this package do and why is it here?",p.added ? "Why is this included in the upgrade?":"Which apps could break if I remove it?","What does the security evidence tell me?","Can I rebuild this package locally?"]
            if p.compatibility{lines.append(Line(text:"Which 32-bit components are here and who needs them?",style:.prompt,target:""))}
            for prompt in prompts{lines.append(Line(text:prompt,style:.prompt,target:""))}
            lines.append(Line(text:"A local Ollama model uses this report, related packages and recent questions in this window. It cannot run commands or change your system. Close the window to clear the conversation.",style:.note,target:""))
            return
        }
        if tab==Self.dependents{
            self.title=p.added ? "Requested by":"Required by"
            let lookup=Dictionary(report.rows.map{($0.key,$0.desc)},uniquingKeysWith:{a,_ in a})
            for name in p.users{
                let key=p.dependentKey(name)
                guard let desc=lookup[key] else{continue}
                lines.append(Line(text:name,style:.jump,target:key))
                if !desc.isEmpty{lines.append(Line(text:desc,style:.note,target:""))}
            }
            if lines.isEmpty{lines.append(Line(text:"No dependents in this report.",style:.note,target:""))}
            return
        }
        self.title=(p.config ? ["Configuration role","Policy audit","Source details","Revision comparison"]:[p.added ? "Dependency impact":"Affected apps","Security inspection","Rebuild plan","Revision comparison"])[tab]
        func add(_ value:String,_ style:Style = .body,_ target:String=""){
            if !value.isEmpty{lines.append(Line(text:value,style:style,target:target))}
        }
        func title(_ value:String){add(value,.title)}
        func list(_ a:[String]){if !a.isEmpty{add(a.joined(separator:", "))}}
        func sha(_ label:String,_ value:String?){if let value,!value.isEmpty{title(label);add(value)}}
        func evidence(){
            add(p.signature);add(p.pending ? p.archive:p.files)
            if let t=p.verifiedAt{add("Archive evidence recorded "+stamp(t),.note)}
            if let who=p.signer{add("Signed by "+who)}
            sha("Signing fingerprint",p.fingerprint)
            sha("Local repack signing fingerprint",p.localSigner)
        }
        func build(){
            title("Package target  ·  "+(p.arch ?? "Unknown"))
            add(p.binaryStatus)
            if let elf=p.elf{for path in elf.examples{add("/"+path,.note)}}
            if let deps=p.compat,!deps.isEmpty{
                title("32-bit requirements")
                let names=Set(report.rows.filter{$0.scope=="Installed"}.map{$0.name})
                for dep in deps{
                    if names.contains(dep){add(dep,.jump,"Installed/"+dep)}else{add(dep)}
                }
            }
            title("Running this package")
            add(p.runStatus)
            if let all=p.covered,!all.isEmpty{add("Included in the full upgrade",.note);list(all)}
            if let missing=p.runtimeMissing,!missing.isEmpty{add("Unresolved requirements",.note);list(missing)}
            if let all=p.runtime,!all.isEmpty{title("Declared runtime requirements · \(all.count)");list(all)}
        }
        if tab==3{
            title("Current · "+stamp(report.at))
            add(p.version+"  ·  "+p.repo);add(p.source);add(p.packager)
            sha(p.config ? "Current file SHA-256":"Current repository SHA-256",p.digest)
            let original=p.pending ? report.rows.first{$0.scope=="Installed" && $0.name==p.name}:nil
            func compare(_ label:String,_ version:String,_ repo:String,_ source:String,_ packager:String?,_ base:String?,_ digest:String?){
                title(label)
                var changes=0
                for (field,a,b) in [("Version",version,p.version),("Repository",repo,p.repo),("Preferred mirror",source,p.source),("Packager",packager ?? "",p.packager),("Source package",base ?? "",p.base)] where !a.isEmpty && a != b{
                    add(field+"   "+a+"   →   "+(b.isEmpty ? "Unknown":b));changes+=1
                }
                if let d=digest,!d.isEmpty,d != p.digest{sha("Earlier SHA-256",d);changes+=1}
                if changes==0{add("No differences in the available fields.",.note)}
            }
            if let old=original{compare("Installed → pending",old.version,old.repo,old.source,old.packager,old.base,old.digest)}
            if p.history.isEmpty{title("Saved history");add("No earlier revision in this view. A new version, hash or source creates a revision.",.note)}
            for old in p.history{compare(stamp(old.at)+"  ·  "+old.version,old.version,old.repo,old.source,old.packager,old.base,old.digest)}
            add("A preferred mirror is a configuration setting. Pacman may have used a fallback.",.note)
        }else if p.config{
            title(p.base);add(p.name);add(p.desc)
            if tab==0{
                title("What to check")
                switch p.base{
                case "Transaction hook":add("Review which package changes trigger this hook, its executable and who can modify it.")
                case "Build settings":add("Review compiler flags, source checksums, build paths and the signing identity before rebuilding.")
                case "Package tool":add("Compare the file with a trusted release and check for unexpected ownership or permission changes.")
                default:add("Review signature enforcement, source order, update exclusions and custom download commands.")
                }
            }else if tab==1{
                title("Policy findings");add(p.signature);add(p.directory ?? "")
                if p.reasons.isEmpty{add("No policy warning from completed checks. Review custom includes separately.",.note)}
                for reason in p.reasons{add(reason)}
                if !p.users.isEmpty{title("Mirror order");for (i,url) in p.users.enumerated(){add("\(i+1)    "+url)}}
            }else{
                title("Observed settings");add(p.files);add(p.source)
                sha("File SHA-256",p.digest)
                add("Raw settings are kept out of the database. Compare fingerprints in History.",.note)
            }
            add("Pacman configuration reference",.link,"https://man.archlinux.org/man/pacman.conf.5.en")
        }else if tab==0{
            title(p.need)
            add(p.added ? "Part of the proposed upgrade. Check the requesting packages before approving.":p.role=="Explicit" ? "Marked as explicitly installed. You may use it directly even if no other package requires it.":p.role=="Dependency" ? "Installed to satisfy a dependency.":"Installation reason unavailable.")
            if let bytes=p.cleanupBytes,p.level==0{
                title(String(format:"%.2f MiB installed",Double(bytes)/1048576))
                add("Pacman lists this as an orphan. No required or optional users were found. The removal preview lists only this package.")
                add(p.cleanupNote)
                add("Choose Uninstall in Cleanup to review a single-package removal.",.note)
            }
            if !p.added{previewIndex=lines.count;add("Checking affected apps with pacman…",.note)}
            if !p.users.isEmpty{
                title(p.added ? "Requested by":"Required by")
                for name in p.users{add(name,.jump,p.dependentKey(name))}
            }
            if let optional=p.optionalUsers,!optional.isEmpty{
                title("Optional features")
                for name in optional{add(name,.jump,"Installed/"+name)}
            }
            if p.users.isEmpty{add("Scripts, plugins and local software can use a package without declaring it. Check those uses before considering removal.",.note)}
            build()
            add("The dependency graph shows why software is present. It cannot decide whether you use an app or whether an update is urgent.",.note)
        }else if tab==1{
            title("Integrity")
            evidence()
            if let d=p.payload{
                title("Archive · \(d.count) files and links")
                if let a=d.added,let b=d.removed{add("\(a) paths added  ·  \(b) removed since installation")}
                for path in d.examples ?? []{add(path,.note)}
                if d.specialCount==0{add("No install script, package hooks or monitored system paths found.")}
                else{add("\(d.specialCount) install actions or system paths to inspect");for v in d.special{add(v,.note)}}
                add("A path comparison cannot detect changed code inside a file.",.note)
            }else if p.pending{add("Use Verify Archives to inspect the signed package and compare its file paths.",.note)}
            if p.pending{title("Source check");add(p.recipeResult)}
            title("Vulnerabilities · \(p.alerts.count) related")
            if !report.feeds.arch || report.feeds.kev.isEmpty{add("Incomplete sources. Check coverage before relying on this result.")}
            else{add("Arch tracker  ·  CISA KEV "+report.feeds.kev,.note)}
            for a in p.alerts{add(a.id+(a.kev ? "  ·  CISA KEV":"")+(a.possible ? "  ·  Possible match":""),.link,"https://www.cve.org/CVERecord?id="+a.id);add(a.title)}
            for note in p.news{add(note)}
            add("Check Arch advisories",.link,"https://security.archlinux.org/package/"+p.name)
            sha("Repository SHA-256",p.digest)
            add("Signatures establish who signed these bytes. They cannot prove that the code is harmless.",.note)
        }else{
            title("Rebuild "+p.base+"  ·  "+p.version)
            add(p.readiness(report.tools))
            if let recipe=p.recipeLink{add("Open versioned PKGBUILD",.link,recipe)}
            add(p.recipeResult,.note)
            title("Build and test only")
            add("Arch supplies a compiled package. You can use that package without installing its build tools.")
            if !report.tools{add("Local setup incomplete. Check git, makepkg and base-devel.")}
            if p.buildChecked && !p.missing.isEmpty{title("Missing build or test requirements · \(p.missing.count)");list(p.missing)}
            if !p.buildChecked{add("No dependency assessment for this exact build. Check its tagged recipe.",.note)}
            title("Independent check")
            add(report.reproTool==true ? "makerepropkg is available.":"makerepropkg is unavailable. Arch devtools supplies it.")
            add("Review the exact recipe, sources and patches. Use a clean build environment and the signed archive’s .BUILDINFO to reproduce it. Compare the result before trusting a local build.")
            add("Rebuild instructions",.link,"https://man.archlinux.org/man/makerepropkg.1.en")
            if let b=p.builder{add("Recorded build tool · "+b,.note)}
            title("Local repackaging")
            add("For a reviewed local recipe, increase the package release and run nautica-repack build in its packaging folder. GnuPG asks for a passphrase on first use. The signed archive and its signature stay local.")
            add("Your configured name and email will be visible in packages you share. Keep a separate backup of your key and fingerprint.",.note)
            sha("Recipe SHA-256 from signed build",p.recipe)
            sha("Tagged recipe SHA-256",p.tagDigest)
            build()
        }
    }
}
@MainActor extension Board{
    func checkImpact(){
        guard let d=detail,d.previewIndex != nil else{return}
        let name=d.item.name,v=d.item.pending ? d.item.before:d.item.version,at=d.at
        DispatchQueue.global(qos:.userInitiated).async{
            let result=Result{try helper(["--impact",name,v]) as Impact}
            DispatchQueue.main.async{[weak self] in
                guard let self,!closed,detail?.at==at,detail?.stale==false else{return}
                detail?.impact(result);hits=[];copied=false;needsDisplay=true
            }
        }
    }
    func inspect(_ tab:Int?=nil){
        let section=tab ?? self.section
        guard let p=active,let r=report,sheet==nil else{return}
        let key=p.key+"#"+p.version+"#"+String(section)
        if let win=inspectors[key]{win.makeKeyAndOrderFront(nil);return}
        let d=Details(p,section,r)
        let size=NSSize(width:636,height:max(420,min(630,(NSScreen.main?.visibleFrame.height ?? 810)-135)))
        let frame=NSRect(origin:.zero,size:size)
        let win=NSWindow(contentRect:frame,styleMask:[.titled,.closable,.resizable,.miniaturizable],backing:.buffered,defer:false)
        let view=Board(frame:frame)
        view.parentBoard=self;view.detail=d
        if section==Details.advisor{view.attachAdvisor()}
        win.contentMinSize=NSSize(width:468,height:350);win.title=d.title
        win.contentView=view;win.delegate=view;inspectors[key]=win
        win.center();win.makeKeyAndOrderFront(nil);win.makeFirstResponder(section==Details.advisor ? view.question:view);view.checkImpact()
    }
    func windowWillClose(_ n:Notification){
        if let host=parentBoard{host.inspectors=host.inspectors.filter{$0.value.contentView !== self}}
        close()
    }
    func jump(_ key:String){
        if let d=detail{
            guard !d.stale else{return}
            parentBoard?.jump(key)
            return
        }
        guard sheet==nil,!closed else{return}
        let destination=key.hasPrefix("Pending/") ? 0:key.hasPrefix("Config/") ? 5:1
        guard groups[destination].contains(where:{$0.key==key}) else{
            present("Package unavailable","This package is missing from the current report. Run Check Now to refresh the list.")
            return
        }
        if let current=active,current.key != key{
            trail.append(Visit(group:group,section:section,offset:offset,key:current.key,query:search.stringValue,scroll:scroll))
        }
        group=destination;section=0;search.stringValue="";filter(keeping:key)
        hits=[];hover="";focus=trail.isEmpty ? "":"Back"
        window?.makeKeyAndOrderFront(nil);window?.makeFirstResponder(self)
    }
    func copy(_ value:String){
        let paste=NSPasteboard.general;paste.clearContents()
        copied=paste.setString(value,forType:.string);needsDisplay=true
    }
}
