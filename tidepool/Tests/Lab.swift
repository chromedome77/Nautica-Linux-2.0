import Foundation
import PacificNativeKit

@main struct Check {
    static func main() throws {
        func near(_ x:Float,_ y:Float,_ tolerance:Float=0.001){
            precondition(abs(x-y)<=tolerance,"\(x) vs \(y) ± \(tolerance)")
        }
        for b in Box.allCases {
            for example in b.examples {
                let edit=try Edit.parse(example,from:Recipe(b))
                precondition(edit.state.valid,example)
            }
        }
        for (_,preset) in Edit.presets {precondition(preset.valid)}
        let base=Recipe()
        let old=try JSONDecoder().decode(Recipe.self,from:JSONEncoder().encode(base))
        precondition(!old.ultra && !old.animated)
        let wild=try Edit.parse("ultra real and moving clouds and day cycle and wind 11 and hour 17",from:base).state
        precondition(wild.ultra && wild.animated && wild.clouds && wild.cycle)
        let sim=Run(wild)
        var stopped=try Edit.parse("freeze clouds and freeze time and still trees",from:wild).state
        precondition(!stopped.animated)
        let initial=sim.frame(stopped,0)
        stopped.advance(2)
        let still=sim.frame(stopped,0)
        near(initial.hour,still.hour);near(initial.cloudTime,still.cloudTime);near(initial.windTime,still.windTime)
        stopped.clouds=true;stopped.advance(1)
        let clouds=sim.frame(stopped,0)
        near(clouds.cloudTime,1);near(clouds.hour,17);near(clouds.windTime,0)
        stopped.clouds=false;stopped.cycle=true;stopped.breeze=true;stopped.hour=23.94;stopped.advance(1)
        let night=sim.frame(stopped,0)
        near(night.hour,0.06);near(night.cloudTime,1);near(night.windTime,1)
        let classic=try Edit.parse("classic",from:stopped).state
        precondition(!classic.animated && !classic.ultra)
        for v in Edit.viewpoints{
            let scene=try Edit.parse(v.0,from:base).state
            let saved=try JSONDecoder().decode(Recipe.self,from:JSONEncoder().encode(scene))
            precondition(scene==saved && scene.lens.focus != nil && scene.coastal)
        }
        let edit=try Edit.parse("build a ramp to land 12 m away at sunset and follow the ball and launch",from:base)
        let r=edit.state
        precondition(r.sunset && edit.play==true && r.lens.view==3)
        near(r.range,12)
        let solar=try Edit.parse("Repeat the moon jump at sunset",from:Recipe(.nautical))
        precondition(solar.state.sunset && solar.play==true)
        near(solar.state[.gravity],1.62)
        let particles=try Edit.parse("particles 16000",from:r).state
        precondition(particles.box == .ramps && particles[.particles]==16000)
        for bad in ["hour 24","hour -1","speed -2","yaw 400","speed 6 and explode","gravity 0","500000 particles","add pine at 3 2 651"] {
            do{_ = try Edit.parse(bad,from:base);fatalError("Accepted "+bad)}catch is Hint {}
        }
        let path=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer {try? FileManager.default.removeItem(at:path)}
        var lib=Library(path)
        let group=try Edit.parse("add surveyor at 1 2 3 and add pine at 3 4 2 and save as team",from:r)
        try lib.store(group.save!,group.state)
        let reopened=Library(path)
        precondition(reopened.entries["team"]==group.state)
        let merged=try Edit.parse("add kit team at 5 1 -3 scale 2",from:Recipe(.astronomy),saved:reopened.entries).state
        precondition(merged.box == .astronomy && merged.assets.count==2)
        near(merged.assets[1].x,9);near(merged.assets[1].y,5);near(merged.assets[1].z,-5)
        do{try lib.store("team",r);fatalError("Overwrote existing kit")}catch is Hint{}
        for x:Float in [3,7,10,12,21,36]{
            for high in [true,false]{
                var design=base;design[.target]=x;design.design(high:high)
                let test=Run(design),f=test.flight!
                let work=try MathLesson.flight.evaluate([String(design[.speed]),String(design[.angle]),String(design[.gravity])])
                near(Float(work.value!),x)
                near(crossing(f),x,0.07);precondition(hitDeck(f)==1)
                near(test.frame(design,0).ball.x,-runway(design.ramp)*cos(design[.angle].radians))
                near(test.frame(design,test.feed).ball.y,0)
                near(test.frame(design,test.feed).ball.vx,design[.speed]*cos(design[.angle].radians))
                guard let reply=MathTutor().studyQuestion(design.equation),case .graph=try reply.study() else {fatalError("Graph rejected")}
            }
        }
        var miss=base;miss[.target]=24
        let test=Run(miss)
        precondition(hitDeck(test.flight!)==0)
        near(crossing(test.flight!),miss.range,0.05)
        near(test.frame(miss,test.duration).ball.y,-2.45,0.05)
        let orbit=Recipe(.astronomy),rocket=Recipe(.aerospace)
        near(orbit.position(0).x,orbit.position(orbit.duration).x)
        near(orbit.position(orbit.duration/4).x,0)
        near(rocket.position(rocket.duration).y,0)
        near(rocket.position(rocket[.burn]+rocket.cutoffVelocity/rocket[.gravity]).y,rocket.rocketPeak)
        let boat=try Edit.parse("wind 8 and set sail",from:Recipe(.nautical)).state
        near(boat.position(2).x,2*boat.sailingSpeed)
        print("Passed 20 example prompts, 5 presets, rejection and persistence, object kits, 12 Calculator/PhysX hits, miss, orbit, flight and sailing.")
    }
}
