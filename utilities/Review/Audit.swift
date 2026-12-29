import Foundation
import Glibc

struct ResultRow: Codable, Identifiable {
    let name, version, kind, status, reason, size, source: String
    var id: String { name }
    var eligible: Bool { status == "Review" }
    var label: String { Audit.labels[name] ?? name }
}
struct Inventory: Codable {
    let date: Date
    let rows: [ResultRow]
    let localApps, localTools, launchers: Int
    var candidates: [ResultRow] { rows.filter(\.eligible) }
    var tsv: String {
        (["Package\tVersion\tKind\tDecision\tReason\tInstalled size\tSource"] + rows.map {
            [$0.name,$0.version,$0.kind,$0.status,$0.reason,$0.size,$0.source].joined(separator:"\t")
        }).joined(separator:"\n") + "\n"
    }
}
enum Audit {
    static let labels = ["gnome-system-monitor":"System Monitor", "gnome-text-editor":"GNOME Text Editor","loupe":"Loupe","mousepad":"Mousepad","file-roller":"File Roller","seahorse":"Passwords and Keys","claude-desktop":"Claude Desktop","baobab":"Disk Usage Analyzer","gnome-calculator":"GNOME Calculator"]
    // Only individually reviewed overlaps can ever enter a plan. Leaves alone are insufficient.
    static let overlaps = [
        "gnome-system-monitor":"Activity Monitor covers process and resource views. Keep for GNOME-specific graphs.",
        "loupe":"Preview and Pictures open images. Check image formats and gestures you rely on.",
        "eza":"ls covers file listings. Keep for exa aliases, trees, icons or Git columns.",
        "fastfetch":"About and System Information show machine details. Check shell greetings and reports.",
        "btop":"Activity Monitor and top cover resource use. Keep for remote dashboards.",
        "htop":"top covers terminal monitoring. Keep for interactive process management.",
        "tealdeer":"man provides local reference pages. Keep for tldr examples."
    ]
    static let hold = [
        "file-roller":"Thunar archive integration. Test the Swift archive formats and file associations first.",
        "seahorse":"Optional integration with Code and OpenSSH. Keep for key management and certificates.",
        "gnome-keyring":"Supplies the Secret Service used by account apps.",
        "libsecret":"Required for access to the existing keyring.",
        "libarchive":"Archive reader and writer used by the Swift app and package tools.",
        "claude-desktop":"Native protocol links and Code sessions are outside the web client.",
        "openai-codex":"Used by Adaptive Engine and development tools.",
        "mousepad":"MIME associations and a local script refer to Mousepad.",
        "gnome-text-editor":"A local script uses this editor as a fallback.",
        "baobab":"Hybrid Settings can launch this disk usage analyzer.",
        "gnome-calculator":"Protected by Nautica’s application policy.",
        "nvtop":"Dedicated GPU process diagnostics.",
        "pavucontrol":"Per-stream routing and troubleshooting.",
        "nemo":"Alternate desktop file manager and extensions.",
        "nwg-look":"GTK theme configuration can affect other sessions.",
        "lua54":"Dependency orphan. Review build and script use separately.",
        "python-pyelftools":"Dependency orphan. Check local build tooling first."
    ]
    static func pac(_ args: String...) throws -> String {
        String(decoding: try command("/usr/bin/pacman", args), as: UTF8.self).trimmingCharacters(in: .newlines)
    }
    static func lines(_ s: String) -> Set<String> { Set(s.split(separator:"\n").map(String.init)) }
    static func fields(_ details: String) -> [String:String] {
        var result = [String:String]()
        for row in details.split(separator:"\n") where !row.hasPrefix(" ") {
            if let i = row.firstIndex(of:":") {
                result[row[..<i].trimmingCharacters(in:.whitespaces)] = row[row.index(after:i)...].trimmingCharacters(in:.whitespaces)
            }
        }
        return result
    }
    static func references() throws -> String {
        let fm = FileManager.default
        var all = ""
        func read(_ url: URL) throws {
            guard fm.fileExists(atPath:url.path) else { return }
            let s = try fm.attributesOfItem(atPath:url.path)
            guard s[.type] as? FileAttributeType == .typeRegular, (s[.size] as? Int ?? 0) < 2<<20 else { return }
            let data = try Data(contentsOf:url)
            if !data.contains(0) { all += "\n" + String(decoding:data,as:UTF8.self).lowercased() }
        }
        for f in [".bashrc",".zshrc",".profile",".bash_profile",".bash_aliases",".config/fish/config.fish",".config/mimeapps.list",".local/share/applications/mimeapps.list",".config/pacific-session/mimeapps.list",".config/pacific-desk/mimeapps.list",".config/pacific-shell/settings.json"] {
            try read(home.appendingPathComponent(f))
        }
        for d in [".config/autostart",".config/systemd/user",".local/bin",".local/share/applications",".config/fish/conf.d","/etc/xdg/autostart","/etc/profile.d","/usr/local/bin"] {
            let root = d.hasPrefix("/") ? URL(fileURLWithPath:d) : home.appendingPathComponent(d)
            if !fm.fileExists(atPath:root.path) { continue }
            for u in try fm.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) {
                if u.pathExtension == "desktop" {
                    let entry = (try? String(contentsOf:u, encoding:.utf8)) ?? ""
                    all += "\n" + entry.split(separator:"\n").filter { $0.hasPrefix("Exec=") || $0.hasPrefix("TryExec=") }.joined(separator:"\n").lowercased()
                } else { try read(u) }
            }
        }
        return all
    }
    static func gate(_ n: String, _ v: String, _ info: [String:String], _ files: Set<String>, _ refs: String, _ running: Set<String>, _ plan: String, _ cached: Bool) -> String? {
        guard overlaps[n] != nil, info["Name"] == n, info["Version"] == v, info["Install Reason"] == "Explicitly installed",
              info["Required By"] == "None", info["Optional For"] == "None", info["Install Script"] == "No",
              ["gnome","None"].contains(info["Groups"] ?? ""), !files.isEmpty, plan == n + " " + v
        else { return "Dependencies, package identity or transaction need review." }
        guard cached else { return "No matching cached package and signature for local recovery." }
        let commands = files.filter { $0.hasPrefix("/usr/bin/") && !$0.hasSuffix("/") }
        guard !commands.isEmpty, !files.contains(where:{ $0.hasPrefix("/etc/") || $0.hasPrefix("/boot/") || $0.contains("/systemd/") || $0.contains("/sessions/") || $0.contains("/libalpm/") }) else { return "Contains system integration files." }
        if !running.isDisjoint(with: commands) { return "Currently running. Quit it before reviewing." }
        let names = commands.map { URL(fileURLWithPath:$0).lastPathComponent } + files.filter { $0.hasSuffix(".desktop") }.map { URL(fileURLWithPath:$0).lastPathComponent.lowercased() }
        for token in names {
            if refs.range(of:"(?<![a-z0-9_-])"+NSRegularExpression.escapedPattern(for:token)+"(?![a-z0-9_-])", options:.regularExpression) != nil { return "A launcher, startup file, association or local tool refers to it." }
        }
        return nil
    }
    static func scan() throws -> Inventory {
        guard home.path != "/home/app", FileManager.default.fileExists(atPath:"/var/lib/pacman/local") else { throw Failure("This session cannot inspect installed packages.") }
        _ = try pac("-Dk")
        let versions = try pac("-Q").split(separator:"\n").map { $0.split(separator:" ").map(String.init) }
        let explicit = lines(try pac("-Qqe")), foreign = lines(try pac("-Qmq")), leaves = lines(try pac("-Qetq"))
        var ui = Set<String>(), cli = Set<String>()
        let binary = Data("\nusr/bin/".utf8), desktop = Data("\nusr/share/applications/".utf8)
        for pair in versions where pair.count == 2 {
            let n = pair[0], files = try Data(contentsOf:URL(fileURLWithPath:"/var/lib/pacman/local/"+n+"-"+pair[1]+"/files"))
            if let prefix = files.range(of:binary), files.range(of:binary,in:prefix.upperBound..<files.count) != nil { cli.insert(n) }
            if files.range(of:desktop) != nil {
                let windows = String(decoding:files,as:UTF8.self).split(separator:"\n").filter { $0.hasPrefix("usr/share/applications/") && $0.hasSuffix(".desktop") }
                if windows.contains(where:{ path in
                    let entry = (try? String(contentsOfFile:"/" + path,encoding:.utf8)) ?? ""
                    return entry.contains("Type=Application") && !entry.lowercased().contains("terminal=true")
                }) { ui.insert(n) }
            }
        }
        let refs = try references(), fm = FileManager.default
        let running = Set(try fm.contentsOfDirectory(atPath:"/proc").filter { Int($0) != nil }.compactMap { try? fm.destinationOfSymbolicLink(atPath:"/proc/"+$0+"/exe") })
        var rows = [ResultRow]()
        for pair in versions where pair.count == 2 {
            let n = pair[0], v = pair[1]
            let kind = ui.contains(n) ? "UI" : cli.contains(n) ? "CLI" : "Other"
            var status = "Keep", size = "", reason = !explicit.contains(n) ? "Installed as a dependency." : !leaves.contains(n) ? "Required or optional integration." : "No verified replacement or outside this review."
            if n.hasPrefix("cosmic-") || n.hasPrefix("budgie-") || n.hasPrefix("xfce4-") {
                status = "Hold"; reason = "Part of another desktop session. Review the entire session and login fallback together."
            }
            if let text = hold[n] { status = "Hold"; reason = text }
            if let text = overlaps[n] {
                let info = fields(try pac("-Qi","--",n))
                size = info["Installed Size"] ?? ""
                let file = "/var/cache/pacman/pkg/"+n+"-"+v+"-"+(info["Architecture"] ?? "")+".pkg.tar.zst"
                let cache = fm.isReadableFile(atPath:file) && fm.isReadableFile(atPath:file+".sig") && (try? pac("-Qp","--",file)) == n+" "+v
                if !leaves.contains(n) || foreign.contains(n) {
                    status = "Hold"; reason = "Package source or dependencies changed."
                } else if let issue = try gate(n,v,info,lines(pac("-Qlq","--",n)),refs,running,pac("-R","--print-format","%n %v","--",n),cache) {
                    status = "Hold"; reason = issue
                } else { status = "Review"; reason = text }
            }
            rows.append(.init(name:n,version:v,kind:kind,status:status,reason:reason,size:size,source:foreign.contains(n) ? "Local" : "Indexed"))
        }
        func count(_ dir: String, _ suffix: String) -> Int {
            ((try? fm.contentsOfDirectory(atPath:home.appendingPathComponent(dir).path)) ?? []).filter { $0.hasSuffix(suffix) && !$0.hasPrefix(".") }.count
        }
        guard rows.count == versions.count, !rows.isEmpty else { throw Failure("The package database could not be read.") }
        return Inventory(date:Date(),rows:rows,localApps:count("Applications",".app"),localTools:count(".local/bin",""),launchers:count(".local/share/applications",".desktop"))
    }
}
