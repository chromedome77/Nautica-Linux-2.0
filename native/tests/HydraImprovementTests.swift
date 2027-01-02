import PacificNativeKit

@main enum HydraImprovementTest {
    static func main() {
        for path in ["","~","~/","/","~/./","~//folder","/home","~/repo/../","/run/native-data/","relative","~/bad\npath"] {
            precondition(HydraImprovement.project(path)==nil)
        }
        precondition(HydraImprovement.project("~/App Cook/")=="~/App Cook")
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
