import Foundation
import Glibc

@main struct Check {
    static func main() {
        do {
            let args = CommandLine.arguments
            guard args.count > 2 else { throw Failure("Choose --check or --report.") }
            let audit = try Audit.scan()
            if args[1] == "--report", args.count == 3 {
                let dir = URL(fileURLWithPath:args[2])
                try JSONEncoder().encode(audit).write(to:dir.appendingPathComponent("Inventory.json"),options:.atomic)
                try audit.tsv.write(to:dir.appendingPathComponent("Inventory.tsv"),atomically:true,encoding:.utf8)
                let script = try audit.script(Set(audit.candidates.map(\.name)))
                try script.write(to:dir.appendingPathComponent("Review.sh"),atomically:true,encoding:.utf8)
                for k in ["UI","CLI","Other"] { print(k,audit.rows.filter{$0.kind==k}.count) }
                print("Local apps, tools, launchers",audit.localApps,audit.localTools,audit.launchers)
                for r in audit.rows where Audit.overlaps[r.name] != nil { print(r.status,r.kind,r.name,r.version,r.size,r.reason) }
            } else if args[1] == "--check" {
                for name in args.dropFirst(2) {
                    guard let r = audit.candidates.first(where:{ $0.name+"="+$0.version == name }) else { throw Failure("Stale or excluded package. Rebuild this review in the app.") }
                    print(r.kind,r.name,r.version,r.size,"—",r.reason)
                    print("Recovery archive in /var/cache/pacman/pkg/ for",name)
                }
            } else { throw Failure("Unsupported action.") }
        } catch { print(error.localizedDescription); exit(1) }
    }
}
