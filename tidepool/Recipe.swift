import Foundation

extension Float {
    func limited(_ a:Float,_ b:Float)->Float { min(b,max(a,self)) }
    func digits(_ n:Int=1)->String {String(format:"%.*f",n,self)}
    var radians:Float {self * .pi/180}
}

enum Box:Int,CaseIterable,Codable {
    case ramps, astronomy, nautical, aerospace, particles
    var title:String {["Ramps","Astronomy","Nautical","Aerospace","Particles"][rawValue]}
    var heading:String {["The launch ramp","Earth orbit","Coastal sailing","Rocket flight","The fountain"][rawValue]}
    var action:String {["Launch","Orbit","Set sail","Lift off","Start"][rawValue]}
    var tools:[Field] {
        switch self {
        case .ramps:return [.target,.angle,.speed,.gravity]
        case .astronomy:return [.altitude,.mass,.warp]
        case .nautical:return [.wind,.trim,.current,.waves]
        case .aerospace:return [.thrust,.burn,.gravity]
        case .particles:return [.speed,.gravity,.particles,.waves]
        }
    }
    var examples:[String] {
        switch self {
        case .ramps:return ["Land 12 m away", "High arc at sunset", "Moon jump", "Follow the ball and launch"]
        case .astronomy:return ["Altitude 800 km", "Mass 2 and orbit", "Top view", "Add moon at -6 4 -3"]
        case .nautical:return ["Wind 8 and set sail","Rough water","Rain at sunset","Add a sailboat"]
        case .aerospace:return ["Thrust 2.5 and lift off", "Moon gravity","Burn 4 and launch","Follow the rocket"]
        case .particles:return ["50000 particles","Speed 9 at sunset","Half gravity","Calm water"]
        }
    }
}
enum Field:String,CaseIterable {
    case target,angle,speed,gravity,particles,altitude,mass,warp,wind,trim,current,waves,thrust,burn
    var spec:(label:String,unit:String,low:Float,high:Float,step:Float,initial:Float) {
        switch self {
        case .target:return ("Target distance"," m",3,36,0.5,10)
        case .angle:return ("Ramp angle","°",12,78,1,36)
        case .speed:return ("Speed"," m/s",2,26,0.25,10)
        case .gravity:return ("Gravity"," m/s²",1.5,20,0.01,9.81)
        case .particles:return ("Particles","",0,100000,500,4096)
        case .altitude:return ("Altitude"," km",400,36000,100,4000)
        case .mass:return ("Planet mass"," Earth",0.2,4,0.1,1)
        case .warp:return ("Time scale","×",50,3000,50,600)
        case .wind:return ("Wind"," m/s",0,16,0.5,6)
        case .trim:return ("Sail trim","°",0,90,1,44)
        case .current:return ("Current"," m/s",-1,2,0.1,0.1)
        case .waves:return ("Wave strength","×",0,3,0.1,1)
        case .thrust:return ("Thrust / weight","×",1.1,4,0.1,1.7)
        case .burn:return ("Burn time"," s",0.5,6,0.1,2.5)
        }
    }
    func display(_ x:Float)->String {
        x.digits(spec.step>=1 ? 0 : self == .gravity || self == .speed ? 2:1)+spec.unit
    }
}
enum Asset:Int,Codable,CaseIterable {
    case surveyor,lighthouse,sailboat,rocket,satellite,pine,earth,moon
    var name:String {["Surveyor","Lighthouse","Sailboat","Rocket","Satellite","Pine","Earth","Moon"][rawValue]}
}
struct Instance:Codable,Equatable {
    var asset:Asset,x:Float,y:Float,z:Float,scale:Float
    var prop:Prop {Prop(type:Int32(asset.rawValue),x:x,y:y,z:z,scale:scale)}
    var valid:Bool {[x,y,z].allSatisfy{abs($0)<=250} && (0.1...8).contains(scale)}
}
struct Focus:Codable,Equatable {
    var x:Float,y:Float,z:Float
}
struct Lens:Codable,Equatable {
    var focus:Focus?
    var yaw:Float = -17, pitch:Float = 7, roll:Float=0, fov:Float=40, zoom:Float=1, x:Float=0,y:Float=0,view=0
    var camera:Camera {Camera(yaw:yaw,pitch:pitch,roll:roll,fov:fov,zoom:zoom,panX:x,panY:y,view:Int32(view),x:focus?.x ?? 0,y:focus?.y ?? 0,z:focus?.z ?? 0,focused:focus == nil ? 0:1)}
    mutating func pan(_ dx:Float,_ dy:Float){x=(x-dx).limited(-8,8);y=(y+dy).limited(-8,8)}
    mutating func orbit(_ dx:Float,_ dy:Float){
        if view==1 || view==2 {pan(dx,dy);return}
        yaw=(yaw-dx*80).truncatingRemainder(dividingBy:360)
        pitch=(pitch+dy*72).limited(-86,89)
    }
    mutating func dolly(_ scale:Float){zoom=(zoom*scale).limited(0.09,5)}
}
struct Recipe:Codable,Equatable {
    var box:Box = .ramps
    private var values:[String:Float]=[:]
    var lens=Lens(),assets:[Instance]=[],sunset=false,rain=false,path=true,slow=false
    // Use the existing sparse settings to keep 1.0 libraries readable both ways.
    var ultra:Bool {
        get {values["ultraReal"] == 1}
        set {values["ultraReal"]=newValue ? 1:nil}
    }
    var hour:Float {
        get {values["hour"] ?? (sunset ? 17.6:13)}
        set {values["hour"]=newValue;sunset=newValue<7 || newValue>17}
    }
    var clouds:Bool {
        get {values["clouds"]==1}
        set {values["clouds"]=newValue ? 1:nil}
    }
    var cycle:Bool {
        get {values["cycle"]==1}
        set {values["cycle"]=newValue ? 1:nil}
    }
    var breeze:Bool {
        get {values["stillTrees"] != 1}
        set {values["stillTrees"]=newValue ? nil:1}
    }
    var coastal:Bool {ultra && box != .astronomy && lens.view != 1}
    var animated:Bool {coastal && (clouds || cycle || breeze)}
    var hourLabel:String {
        let minutes=Int(hour*60)
        return String(format:"%02d:%02d",minutes/60,minutes%60)
    }
    mutating func advance(_ dt:Float){
        guard coastal else{return}
        if cycle {hour=(hour+dt*0.12).truncatingRemainder(dividingBy:24)}
        if clouds {values["cloudTime"]=((values["cloudTime"] ?? 0)+dt).truncatingRemainder(dividingBy:4096)}
        if breeze {values["windTime"]=((values["windTime"] ?? 0)+dt).truncatingRemainder(dividingBy:4096)}
    }
    func weather(_ f:inout Frame) {
        f.hour=hour;f.wind=self[.wind];f.windTime=values["windTime"] ?? 0;f.cloudTime=values["cloudTime"] ?? 0
    }
    func switching(to box:Box)->Recipe {
        var r=Recipe(box);r.ultra=ultra;r.clouds=clouds;r.cycle=cycle;r.breeze=breeze
        if ultra {r.hour=hour;r.values["cloudTime"]=values["cloudTime"];r.values["windTime"]=values["windTime"]}
        return r
    }
    init(_ box:Box = .ramps) {
        self.box=box
        if box == .particles {self[.speed]=7;self[.particles]=24000}
        if box == .astronomy {lens.pitch=18}
        if box == .nautical {lens.pitch=11}
    }
    subscript(_ f:Field)->Float {
        get {values[f.rawValue] ?? f.spec.initial}
        set {values[f.rawValue]=newValue}
    }
    var valid:Bool {
        Field.allCases.allSatisfy{($0.spec.low...$0.spec.high).contains(self[$0])}
        && (0..<24).contains(hour) && (0...4096).contains(values["cloudTime"] ?? 0) && (0...4096).contains(values["windTime"] ?? 0)
        && (0...3).contains(lens.view) && (18...85).contains(lens.fov) && (0.09...5).contains(lens.zoom)
        && abs(lens.pitch)<=89 && abs(lens.yaw)<=360 && abs(lens.roll)<=360 && abs(lens.x)<=8 && abs(lens.y)<=8
        && [lens.focus?.x,lens.focus?.y,lens.focus?.z].allSatisfy{abs($0 ?? 0)<=250}
        && assets.count<=32 && assets.allSatisfy(\.valid)
        && (box != .ramps || (range<=85 && height<=48))
    }
    var ramp:Ramp {Ramp(angle:self[.angle],speed:self[.speed],gravity:self[.gravity],target:self[.target])}
    var range:Float {let v=self[.speed];return v*v*sin(2*self[.angle].radians)/self[.gravity]}
    var height:Float {let u=self[.speed]*sin(self[.angle].radians);return u*u/(2*self[.gravity])}
    var orbitalSpeed:Float {sqrt(398600.44*self[.mass]/(6371+self[.altitude]))}
    var period:Float {2 * .pi * (6371+self[.altitude])/orbitalSpeed}
    var sailingSpeed:Float {0.46*self[.wind]*sin(2*self[.trim].radians)+self[.current]}
    var cutoffVelocity:Float {(self[.thrust]-1)*self[.gravity]*self[.burn]}
    var rocketPeak:Float {cutoffVelocity*(self[.burn]+cutoffVelocity/self[.gravity])/2}
    var duration:Float {
        switch box {
        case .astronomy:return period/self[.warp]
        case .nautical:return min(60,(sailingSpeed<0 ? 1.95:45)/max(abs(sailingSpeed),0.01))
        case .aerospace:
            let v=cutoffVelocity,g=self[.gravity]
            return self[.burn]+(v+sqrt(v*v+g*v*self[.burn]))/g
        case .particles:return 60
        case .ramps:return 0
        }
    }
    func position(_ t:Float)->Sample {
        var p=Sample()
        switch box {
        case .astronomy:
            let a=t*2*Float.pi/duration,r=4*(6371+self[.altitude])/6371
            p.x=r*cos(a);p.y=r*sin(a)
        case .nautical:p.x=t*sailingSpeed
        case .aerospace:
            let b=min(t,self[.burn]),q=t-b,v=b*self[.gravity]*(self[.thrust]-1)
            p.vy=v-q*self[.gravity];p.y=max(0,v*(0.5*b+q)-0.5*q*q*self[.gravity])
        default:break
        }
        return p
    }
    mutating func design(high:Bool=false) {
        let required=self[.gravity]*self[.target],speed=self[.speed]
        let angle=asin(min(1,required/(speed*speed)))*90/Float.pi
        self[.angle]=high ? 90-max(12,angle):max(12,angle)
        self[.speed]=sqrt(required/sin(2*self[.angle].radians))
    }
    mutating func place(_ a:Asset) {
        let i=Float(assets.count%5),space=box == .astronomy
        let h:Float=space ? 2 : [.satellite,.earth,.moon].contains(a) ? 3 : (a == .pine || a == .surveyor ? -1.85:-2.45)
        let x:Float=space ? -5+i*2 : (a == .pine || a == .surveyor ? -0.7-i : 2.2+i*2)
        assets.append(Instance(asset:a,x:x,y:h,z:space ? -3 : (a == .surveyor ? 1.3:-3.5),scale:a == .lighthouse ? 0.66:1))
    }
    var equation:String {
        let vx=self[.speed]*cos(self[.angle].radians)
        return "graph y=\(tan(self[.angle].radians))*x-\(self[.gravity]/(2*vx*vx))*x^2"
    }
}

final class Run {
    let recipe:Recipe, flight:OpaquePointer?
    // The drive accelerates uniformly along the guide, reaching the specified speed at the lip.
    var feed:Float {flight == nil ? 0 : 2*runway(recipe.ramp)/recipe[.speed]}
    var duration:Float {if let flight {return feed+landing(flight)+1.95};return recipe.duration}
    init(_ r:Recipe) {
        recipe=r;flight=r.box == .ramps ? simulate(r.ramp):nil
    }
    deinit {if let flight {releaseFlight(flight)}}
    func frame(_ r:Recipe,_ t:Float)->Frame {
        var f=Frame()
        r.weather(&f);f.ultra=r.ultra ? 1:0;f.scene=Int32(r.box.rawValue);f.ramp=r.ramp;f.camera=r.lens.camera
        f.airTime=t;f.clock=t;f.waves=r[.waves];f.sunset=r.sunset ? 1:0
        f.particles=Int32(r[.particles]);f.rain=r.rain ? 1:0;f.showPath=r.path ? 1:0;f.burn=r[.burn]
        if let flight {
            f.airTime=max(0,t-feed)
            f.ball=sampleAt(flight,f.airTime);f.hit=hitDeck(flight)
            if t<feed {
                let u=t/feed,a=r[.angle].radians,d=runway(r.ramp)*(u*u-1)
                f.ball=Sample(x:d*cos(a),y:d*sin(a),vx:u*r[.speed]*cos(a),vy:u*r[.speed]*sin(a),spin: -d/0.265)
            }
            f.impactTime=landing(flight);f.impactX=sampleAt(flight,f.impactTime).x
        } else {f.ball=r.position(t)}
        return f
    }
}
