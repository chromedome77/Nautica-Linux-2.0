import PacificNativeKit

@main enum HydraImprovementTest {
    static func main() {
        for path in ["","~","~/","/","~/./","~//folder","/home","~/repo/../","/run/native-data/","relative","~/bad\npath"] {
            precondition(HydraImprovement.project(path)==nil)
        }
        precondition(HydraImprovement.project("~/App Cook/")=="~/App Cook")
        let log=HydraActivity(3)
        log.append("Codex","Finished","Check\n\n# Fake [link](target) <tag>")
        precondition(!log.markdown.contains("# Fake [") && !log.markdown.contains("<tag>") && !log.markdown.contains("\n# Fake"))
        for i in 1...64 {log.append("Claude","Step "+String(i))}
        precondition(log.revision==65 && !log.markdown.contains("Codex") && log.markdown.contains("Step 64"))
        let wires=HydraImprovement.handoff("writer","reviewer")
        for passed in [true,false] {
            var plan=WirePlan(wires,rounds:1)
            plan.begin(WirePlan.first(["reviewer","writer"],wires)){_ in true}
            precondition(plan.ready().go==["writer"])
            precondition(plan.ready().go.isEmpty)
            plan.ended("writer",passed:passed)
            precondition(plan.ready().go==["reviewer"])
            plan.ended("reviewer",passed:false)
            precondition(plan.done)
        }
        print("Project scope and one final review after success or failure passed.")
    }
}
