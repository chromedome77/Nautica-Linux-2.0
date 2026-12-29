import Foundation

struct Hint:Error {let text:String;init(_ message:String){text=message}}

// The prompt surface edits the same value as the inspector. No shell or executable recipes.
struct Edit {
    var state:Recipe,play:Bool?=nil,reset=false,note="",save:String?=nil
    static let presets:[(String,Recipe)] = {
        var jump=Recipe();jump[.gravity]=1.62;jump[.speed]=4.4;jump.design(high:true)
        var harbor=Recipe(.nautical);harbor.sunset=true;harbor[.wind]=8;harbor.place(.lighthouse)
        var orbit=Recipe(.astronomy);orbit[.altitude]=12000;orbit[.warp]=1600;orbit.place(.moon)
        var rocket=Recipe(.aerospace);rocket[.thrust]=2.3;rocket.lens.view=3
        var spray=Recipe(.particles);spray.sunset=true;spray[.particles]=50000
        return [("Moon jump",jump),("Golden harbor",harbor),("High orbit",orbit),("Rocket chase",rocket),("Prism fountain",spray)]
    }()
    static let viewpoints:[(String,Focus,Float,Float,Float,Float,Float)]=[
        ("Forest trail",Focus(x:-10,y:-0.48,z:-1.2),93,-16,0.29,66,10.3),
        ("Lighthouse cove",Focus(x:-2,y:1.8,z:-32),27,-1,2.29,57,10.2),
        ("Sunset bay",Focus(x:-5,y:1.9,z:-15),66,-4,2.3,59,17.35)
    ]
    static func parse(_ text:String,from base:Recipe,saved:[String:Recipe]=[:])throws->Edit {
        guard text.utf8.count<=520 else {throw Hint("Try a shorter prompt.")}
        var result=Edit(state:base)
        let clean=text.lowercased().trimmingCharacters(in:.whitespacesAndNewlines)
        let clauses=clean.replacingOccurrences(of:#"\s+(?:and then|then|and)\s+|[,;]"#,with:";",options:.regularExpression).split(separator:";")
        guard !clauses.isEmpty else {throw Hint("Choose an example or type a command.")}
        for clause in clauses {
            try result.apply(String(clause).trimmingCharacters(in:.whitespaces),saved)
        }
        guard result.state.valid else {throw Hint("Keep the arc below 48 m, range within 85 m and up to 32 objects.")}
        return result
    }
    mutating func apply(_ s:String,_ saved:[String:Recipe])throws{
        let number=#"(-?(?:\d+\.?\d*|\.\d+))"#
        func capture(_ pattern:String)->[String]? {
            guard let re=try? NSRegularExpression(pattern:pattern),let hit=re.firstMatch(in:s,range:NSRange(s.startIndex...,in:s)) else{return nil}
            return (1..<hit.numberOfRanges).map{ i in Range(hit.range(at:i),in:s).map{String(s[$0])} ?? "" }
        }
        func has(_ word:String)->Bool{capture(#"\b(?:"# + word + #")\b"#) != nil}
        func value(_ key:String)->Float? {capture(#"\b(?:"# + key + #")\b\s*(?:is |to |at |of |=\s*)?"# + number)?.first.flatMap(Float.init)}
        if let scene=Self.viewpoints.first(where:{$0.0.lowercased()==s}){
            state.ultra=true
            if state.box == .astronomy {state=state.switching(to:.ramps);reset=true}
            state.lens=Lens(focus:scene.1,yaw:scene.2,pitch:scene.3,fov:scene.5,zoom:scene.4)
            state.hour=scene.6;state.path=false
            return
        }
        if s.hasPrefix("save as "){
            let name=String(s.dropFirst(8)).trimmingCharacters(in:.whitespaces)
            guard !name.isEmpty,name.count<=36,!Self.viewpoints.contains(where:{$0.0.lowercased()==name}),!Self.presets.contains(where:{$0.0.lowercased()==name}) else {throw Hint("Choose a new name up to 36 letters.")}
            guard saved[name]==nil else {throw Hint("That name already exists. Choose another name.")}
            save=name;return
        }
        if s.hasPrefix("add kit ") || s.hasPrefix("insert kit ") {
            let request=s.components(separatedBy:"kit ").dropFirst().joined(separator:"kit ")
            let name=request.components(separatedBy:" at ")[0].components(separatedBy:" scale ")[0]
            guard let group=saved[name]?.assets,let first=group.first else {throw Hint("Choose a saved scene with added objects.")}
            let coordinates=capture(#"\bat\s+"#+number+#"\s+"#+number+#"\s+"#+number)?.compactMap(Float.init)
            guard !request.contains(" at ") || coordinates?.count==3 else {throw Hint("Place the kit at x y z.")}
            let q=value("scale") ?? 1
            for var obj in group{
                obj.x=(obj.x-first.x)*q+(coordinates?[0] ?? first.x)
                obj.y=(obj.y-first.y)*q+(coordinates?[1] ?? first.y)
                obj.z=(obj.z-first.z)*q+(coordinates?[2] ?? first.z)
                obj.scale*=q
                state.assets.append(obj)
            }
            note="Added \(group.count) objects from \(name)."
            return
        }
        var did=false
        if let named=(Self.presets+saved.sorted{$0.key<$1.key}.map{($0.key,$0.value)}).sorted(by:{$0.0.count>$1.0.count}).first(where:{pair in
            let name=pair.0.lowercased()
            return ["","open ","load ","repeat ","repeat the ","run "].contains{ s==$0+name || s.hasPrefix($0+name+" at ") }
        }){
            state=named.1;note=named.0;reset=true;did=true
            if has("repeat|run"){play=true}
            if s.hasSuffix(" at sunset"){state.sunset=true}
            if s.hasSuffix(" at noon"){state.sunset=false}
            return
        } else if s=="reset" || s=="start over" {
            state=state.switching(to:state.box);reset=true;return
        } else if has("add|place|spawn|insert|create"), let a=Asset.allCases.first(where:{has($0.name.lowercased())}) {
            state.place(a);did=true;note="Added "+a.name
        } else if s=="remove last" || s=="clear objects" {
            if s=="remove last"{_=state.assets.popLast()}else{state.assets=[]}
            return
        } else if let b=Box.allCases.first(where:{s==$0.title.lowercased() || ($0 != .particles && s.hasPrefix($0.title.lowercased()+" ")) || s=="open "+$0.title.lowercased()}) {
            state=state.switching(to:b);reset=true;did=true
        }
        if let xyz=capture(#"\b(?:to|at)\s+"#+number+#"\s+"#+number+#"\s+"#+number),!state.assets.isEmpty {
            let j=state.assets.count-1
            guard let x=Float(xyz[0]),let y=Float(xyz[1]),let z=Float(xyz[2]) else {throw Hint("Use x y z coordinates.")}
            state.assets[j].x=x;state.assets[j].y=y;state.assets[j].z=z;did=true
        }
        if let n=value("scale|size"),!state.assets.isEmpty {state.assets[state.assets.count-1].scale=n;did=true}
        if has("ultra[ -]?real|classic"){state.ultra = !has("classic");did=true}
        if has("sunset|dusk|golden hour|daylight|noon|sunrise"){
            state.hour=has("daylight|noon") ? 12:has("sunrise") ? 6.4:17.6
            did=true
        }
        if let t=value("hour|time of day") {
            guard t>=0 && t<24 else{throw Hint("Use an hour from 0 to just before 24.")}
            state.hour=t;state.ultra=true;did=true
        }
        if has("moving clouds|clouds on|clouds off|freeze clouds|still clouds"){
            state.ultra=true;state.clouds=has("moving clouds|clouds on");did=true
        }
        if has("day cycle|time lapse|freeze time"){
            state.ultra=true;state.cycle = !has("off|freeze time");did=true
        }
        if has("moving trees|still trees|tree motion on|tree motion off"){
            state.ultra=true;state.breeze=has("moving trees|tree motion on");did=true
        }
        if has("rain|raining|clear skies|sunny"){state.rain = !has("no rain|stop rain|rain off|clear skies|sunny");did=true}
        if has("rough|calm|storm|still water"){state[.waves]=has("rough|storm") ? 2.6:0.12;did=true}
        if has("hide path|show path|hide trajectory|show trajectory"){state.path=has("show");did=true}
        if has("slow motion|normal speed"){state.slow=has("slow");did=true}
        if has("reset camera|home view"){state.lens=Lens();did=true}
        for (i,p) in ["3d|perspective|orbit view","2d|side view","top view|overhead","follow|track"].enumerated() where has(p) {
            state.lens=Lens();state.lens.view=i;did=true
        }
        if has("zoom in|zoom out"){state.lens.dolly(has("in") ? 0.75:1.33);did=true}
        for (key,path) in [("yaw",\Lens.yaw),("pitch",\.pitch),("roll",\.roll),("fov",\.fov),("zoom",\.zoom)] {
            if let v=value(key){state.lens[keyPath:path]=v;did=true}
        }
        if has("moon gravity|lunar gravity|earth gravity|mars gravity|half gravity|halve gravity|double gravity") && !state.box.tools.contains(.gravity) {
            throw Hint("This play box has no gravity slider.")
        }
        if has("moon gravity|lunar gravity|mars gravity|earth gravity|halve gravity|half gravity|double gravity") {
            if has("moon|lunar"){state[.gravity]=1.62}
            else if has("mars"){state[.gravity]=3.71}
            else if has("earth"){state[.gravity]=9.81}
            else{state[.gravity]*=has("double") ? 2:0.5}
            did=true
        }
        for field in Field.allCases {
            var v=value(field.rawValue)
            if field == .target && v==nil {v=value("distance|range|land|hit")}
            if field == .angle && v==nil {v=value("slope")}
            if field == .speed && v==nil {v=value("velocity")}
            let units:[Field:String]=[.angle:#"\s*(?:°|degrees?)"#,.speed:#"\s*m/s(?!²)"#,.particles:#"\s*particles"#,.target:#"\s*(?:m|meters?|metres?)\b(?!/)"#]
            if let unit=units[field],let match=capture(number+unit)?.first,v==nil {v=Float(match)}
            guard let n=v else{continue}
            let spec=field.spec
            guard (spec.low...spec.high).contains(n) else{throw Hint("\(spec.label) accepts \(field.display(spec.low)) to \(field.display(spec.high)).")}
            guard state.box.tools.contains(field) || [.particles,.waves].contains(field) || (field == .wind && state.ultra) else{throw Hint("Use \(spec.label.lowercased()) in a different play box.")}
            state[field]=n;did=true
        }
        if has("design|solve|land|hit|aim|high arc|low arc|build a ramp|build ramp"){
            guard state.box == .ramps else{throw Hint("Open Ramps to design a jump.")}
            if has("angle|degree|degrees") || s.contains("°") {
                state[.speed]=sqrt(state[.target]*state[.gravity]/sin(2*state[.angle].radians))
            }else {state.design(high:has("high|steep"))}
            note="Surveyor chose \(state[.angle].digits())° at \(state[.speed].digits(2)) m/s.";did=true
        }
        if has("launch|play|start|go|set sail|lift off|replay|resume|fire") || s=="orbit" {play=true;did=true;if !has("resume"){reset=true}}
        if has("pause|stop") && !has("stop rain"){play=false;did=true}
        guard state[.speed]<=Field.speed.spec.high else{throw Hint("This target needs over 26 m/s. Bring it closer or lower gravity.")}
        guard did else{throw Hint("Try an example below, or open the guide for more commands.")}
    }
}

struct Library {
    var entries=[String:Recipe]()
    let url:URL
    init(_ url:URL){
        self.url=url
        if let data=try? Data(contentsOf:url),let items=try? JSONDecoder().decode([String:Recipe].self,from:data){
            entries=items.filter{$0.value.valid && $0.key.count<=36}
        }
    }
    mutating func store(_ name:String,_ recipe:Recipe)throws {
        guard recipe.valid,entries[name]==nil else{throw Hint("Use another name to save a copy.")}
        if FileManager.default.fileExists(atPath:url.path){
            let existing=try JSONDecoder().decode([String:Recipe].self,from:Data(contentsOf:url))
            guard existing==entries else {throw Hint("Library changed on disk. Reopen before saving.")}
        }
        var next=entries;next[name]=recipe
        try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true)
        let encoder=JSONEncoder();encoder.outputFormatting=[.prettyPrinted,.sortedKeys]
        try encoder.encode(next).write(to:url,options:.atomic);entries=next
    }
}
