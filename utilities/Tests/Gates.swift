import Foundation
@main struct Gates {
    static func main() throws {
        var info = ["Install Script":"No","Name":"htop","Version":"1","Install Reason":"Explicitly installed","Required By":"None","Optional For":"None","Groups":"None"]
        func gate(_ name:String="htop", version:String="1",plan:String="htop 1",refs:String="",running:Set<String>=[],cached:Bool=true,files:Set<String>=["/usr/bin/htop"]) -> String? {
            Audit.gate(name,version,info,files,refs,running,plan,cached)
        }
        precondition(gate()==nil)
        precondition(gate(version:"2") != nil)
        precondition(gate(plan:"htop 1\nother 2") != nil)
        precondition(gate(running:["/usr/bin/htop"]) != nil)
        precondition(gate(refs:"alias top='htop'") != nil)
        precondition(gate(refs:"nothtop") == nil)
        precondition(gate(files:["/usr/bin/htop","/usr/lib/systemd/user/agent.service"]) != nil)
        precondition(gate(cached:false) != nil)
        info["Install Script"]="Yes"; precondition(gate() != nil); info["Install Script"]="No"
        info["Optional For"]="plugin"; precondition(gate() != nil)
        info["Required By"]="app"; info["Optional For"]="None"; precondition(gate() != nil)
        info["Required By"]="None"; info["Name"]="pacman"; precondition(gate("pacman",plan:"pacman 1") != nil)
        let data = try Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1]))
        let audit = try JSONDecoder().decode(Inventory.self,from:data)
        precondition((try? audit.script([])) == nil && (try? audit.script(["pacman"])) == nil)
        let script = try audit.script([audit.candidates[0].name])
        precondition(script.contains("--check") && script.contains("--remove") && !script.contains("--noconfirm") && !script.contains("-Rs"))
        print("Eligibility, stale plan, exclusions and confirmations passed")
    }
}
