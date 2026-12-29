import Foundation
import Glibc

let fm = FileManager.default, env = ProcessInfo.processInfo.environment
let home = URL(fileURLWithPath:env["HOME"] ?? NSHomeDirectory())
let folder = URL(fileURLWithPath:env["PACIFIC_ADAPTIVE_HOME"] ?? home.path+"/.local/state/pacific-adaptive").appendingPathComponent("leaks")
let kit = home.appendingPathComponent("Projects/NauticaOS/Desktop")
let work = fm.temporaryDirectory.appendingPathComponent("adaptive-"+UUID().uuidString)
struct Problem: Error {}
struct Answer: Decodable {
    struct Finding: Decodable {
        let file, what, keeps, certainty, diff: String
        let explains_the_growth: Bool
        let line: Int
    }
    let verdict, next_step: String
    let findings: [Finding]
}
func execute(_ command: [String], in dir: URL = work, input: Data? = nil) throws -> String {
    let p = Process(), pipe = Pipe()
    p.executableURL = URL(fileURLWithPath:"/usr/bin/timeout")
    p.arguments = ["-k","4",input == nil ? "20" : "900"] + command
    p.environment = ["PATH":home.path+"/.local/bin:/usr/local/bin:/usr/bin","LANG":"C.UTF-8","TERM":"dumb","HOME":home.path]
    p.currentDirectoryURL = dir
    p.standardError = FileHandle.nullDevice
    p.standardOutput = input == nil ? pipe : FileHandle.nullDevice
    let into = Pipe()
    p.standardInput = into
    try p.run()
    if let input { try? into.fileHandleForWriting.write(contentsOf:input) }
    try? into.fileHandleForWriting.close()
    let data = input == nil ? pipe.fileHandleForReading.readDataToEndOfFile() : Data()
    p.waitUntilExit()
    guard p.terminationStatus == 0 else { throw Problem() }
    return String(decoding:data,as:UTF8.self)
}
func ask(_ text: String) throws -> Answer {
    let reply = work.appendingPathComponent(UUID().uuidString)
    _ = try execute(["codex","exec","--ignore-user-config","--ephemeral","--no-subagents","--model","gpt-6.2-sol","-c","model_reasoning_effort=\"high\"","--skip-git-repo-check","--sandbox","read-only","--disable","shell_tool","--disable","apps","--disable","hooks","-c","web_search=\"disabled\"","--output-schema",work.path+"/form.json","--output-last-message",reply.path,"-"],input:Data(text.utf8))
    return try JSONDecoder().decode(Answer.self,from:Data(contentsOf:reply))
}
func report(_ name: String,_ answers: [(String,Answer)],_ known: String) -> (String,String) {
    let ranks = ["proven by the source","likely","only possible"]
    let found = answers.flatMap { $0.1.findings }.sorted {
        if $0.explains_the_growth != $1.explains_the_growth { return $0.explains_the_growth }
        return (ranks.firstIndex(of:$0.certainty) ?? 3) < (ranks.firstIndex(of:$1.certainty) ?? 3)
    }
    let fits = found.filter(\.explains_the_growth).prefix(6)
    var lines = known.isEmpty ? [] : [known,""]
    for (title,a) in answers { lines.append((answers.count>1 ? title+" · " : "")+a.verdict) }
    lines += ["","Codex reviewed \(name) on \(Date().formatted()). These suggestions are untested. Nothing was changed.",""]
    for (i,f) in fits.enumerated() { lines += ["\(i+1). \(f.what)","   \(f.file), line \(f.line)","   Keeps \(f.keeps)","   \(f.certainty)",""] }
    if found.count>fits.count { lines += ["\(found.count-fits.count) other findings are outside the summary.",""] }
    lines += answers.map { $0.1.next_step }
    return (lines.joined(separator:"\n")+"\n",found.map(\.diff).filter { !$0.isEmpty }.joined(separator:"\n"))
}
func files(_ root: URL) -> [URL] {
    guard let items = fm.enumerator(at:root,includingPropertiesForKeys:nil,options:.skipsHiddenFiles) else { return [] }
    return items.compactMap { $0 as? URL }.filter {
        ["swift","py","c","nai","napp","nsys","ncore","ndesk","nmedia","nfiles","nnet"].contains($0.pathExtension) &&
        !$0.pathComponents.contains("tests") && $0.resolvingSymlinksInPath().path.hasPrefix(root.resolvingSymlinksInPath().path+"/")
    }.sorted { $0.path < $1.path }
}
typealias Source = (String,[URL])
func compositor() throws -> [Source] {
    let root = kit.appendingPathComponent("compositor")
    let recipe = try String(contentsOf:root.appendingPathComponent("PKGBUILD"),encoding:.utf8)
    var dirs = [String:URL]()
    for part in ["labwc","scenefx"] {
        guard let row = recipe.split(separator:"\n").first(where:{$0.hasPrefix("_"+part+"=")}),
              let v = row.split(separator:"=").last, v.allSatisfy({ $0.isNumber || $0 == "." }) else { throw Problem() }
        let name = part+"-"+v
        _ = try execute(["/usr/bin/bsdtar","-xf",root.path+"/"+name+".tar.gz","--no-same-owner","--no-same-permissions"])
        dirs[part] = work.appendingPathComponent(name)
    }
    for line in recipe.components(separatedBy:"\n") where line.contains("patch -d ") {
        guard let name = line.components(separatedBy:"/").last?.dropLast(), name.hasSuffix(".patch"),
              name.allSatisfy({ $0.isLetter || $0.isNumber || ".-_".contains($0) }),
              let dir = dirs[line.contains("\"labwc-") ? "labwc" : "scenefx"] else { throw Problem() }
        _ = try execute(["/usr/bin/patch","--batch","-s","-p1","-i",root.path+"/"+name],in:dir)
    }
    let a = dirs["labwc"]!.appendingPathComponent("src"), b = dirs["scenefx"]!
    let drawing = [a.appendingPathComponent("glass.c"),b.appendingPathComponent("types/scene/wlr_scene.c")] + files(b.appendingPathComponent("render")).filter { $0.lastPathComponent.hasPrefix("fx_") || $0.lastPathComponent=="egl.c" }
    return [("Drawing",drawing),("Window manager",files(a).filter { !drawing.contains($0) && !$0.pathComponents.contains("img") && !["rcxml.c","theme.c","action.c"].contains($0.lastPathComponent) })]
}
func source(_ name: String, _ program: String) -> [Source] {
    if name == "labwc", program.contains("pacific-compositor") { return (try? compositor()) ?? [] }
    if name == "PacificNative" {
        let root = home.appendingPathComponent("Projects/NauticaOS/Native/native")
        return [("Desktop",["Swift","Kit"].flatMap { files(root.appendingPathComponent($0)) })]
    }
    let part = name.lowercased()
    if ["pacific-shell","shell","notices","supervise"].contains(part) { return [("Shell",files(URL(fileURLWithPath:"/usr/lib/pacific-shell/pacificshell")))] }
    if part.range(of:"^[a-z0-9_-]+$",options:.regularExpression) != nil {
        for root in ["/usr/lib/pacific-shell/pacificapps","/usr/lib/pacific-native"] {
            let u = URL(fileURLWithPath:root+"/"+part+".py")
            if fm.fileExists(atPath:u.path),u.resolvingSymlinksInPath().path.hasPrefix(root+"/") { return [("Source",[u])] }
        }
    }
    return []
}
func driver(_ pid: String,_ facts: [String:Any]) -> String {
    guard Int32(pid) != nil,let size = facts["memory"] as? Double,let kinds = facts["kinds"] as? [String:Double],
          let largest = kinds["largest piece without a name"], largest > 0, largest >= size*0.4,
          let maps = try? String(contentsOfFile:"/proc/"+pid+"/maps",encoding:.utf8),maps.contains("libnvidia-eglcore") || maps.contains("libnvidia-glcore"),
          let vars = try? Data(contentsOf:URL(fileURLWithPath:"/proc/"+pid+"/environ")),vars.range(of:Data("__GL_4718a5=0".utf8)) == nil,
          let version = try? String(contentsOfFile:"/proc/driver/nvidia/version",encoding:.utf8),
          let range = version.range(of:#"\d{3}\.\d+(?:\.\d+)?"#,options:.regularExpression) else { return "" }
    return "Check for the known NVIDIA OpenGL leak. Driver \(version[range]) has a \(Int(largest/1e6)) MB unnamed block. Compare with __GL_4718a5=0."
}
func review(_ key: String) throws {
    guard key.range(of:"^[A-Za-z0-9_-][A-Za-z0-9._-]{0,79}$",options:.regularExpression) != nil else { throw Problem() }
    let path = folder.appendingPathComponent(key+".json")
    guard let leak = try JSONSerialization.jsonObject(with:Data(contentsOf:path)) as? [String:Any],let name = leak["name"] as? String else { throw Problem() }
    let program = leak["program"] as? String ?? ""
    var facts = leak.filter { ["name","memory","per_hour","hours","kinds","readings","threads","files"].contains($0.key) }
    if program.hasPrefix("/usr/"),let owner = try? execute(["/usr/bin/pacman","-Qo","--",program]) {
        facts["package"] = owner.split(whereSeparator:{$0.isWhitespace}).suffix(2).joined(separator:" ")
    }
    if name == "labwc",let log = try? FileHandle(forReadingFrom:home.appendingPathComponent(".local/state/pacific-shell/session.log")) {
        defer { try? log.close() }
        // Count components only. Free-form log text may contain private window titles.
        if let length = try? log.seekToEnd(), length > 4<<20 { try? log.seek(toOffset:length-(4<<20)) }
        let lines = String(decoding:log.readDataToEndOfFile(),as:UTF8.self).components(separatedBy:"\n").filter { $0.contains("[ERROR]") }
        facts["recent_error_counts"] = Dictionary(uniqueKeysWithValues:["labwc","scenefx","xwayland","render","backend","types","util"].map { part in (part,lines.filter{$0.contains("/"+part+"/") || $0.contains("["+part+"/")}.count) })
    }
    let known = driver(String(key.split(separator:"-").last ?? ""),facts)
    if !known.isEmpty { facts["known_on_this_computer"] = known }
    let json = String(decoding:try JSONSerialization.data(withJSONObject:facts),as:UTF8.self)
    let groups = source(name,program)
    let questions = (groups.isEmpty ? [("",[URL]())] : groups).map { title,list -> (String,String) in
        var text = task+"\n\nMEASURED (bytes and elapsed seconds)\n"+json+"\n"
        for file in list {
            guard let body = try? String(contentsOf:file,encoding:.utf8) else { continue }
            let relative = file.path.replacingOccurrences(of:work.path+"/",with:"").replacingOccurrences(of:home.path+"/Projects/NauticaOS/",with:"")
            let part = "\n===== "+relative+" =====\n"+body.split(separator:"\n",omittingEmptySubsequences:false).enumerated().map { "\($0.offset+1)\t\($0.element)" }.joined(separator:"\n")
            if text.utf8.count + part.utf8.count < 900_000 { text += part }
        }
        return (title,text)
    }
    if env["PACIFIC_REVIEW"]?.contains("--show") == true { print(questions.map{$0.1.utf8.count},json); return }
    try form.write(to:work.appendingPathComponent("form.json"),atomically:true,encoding:.utf8)
    let result: (String,String)
    do { result = try report(name,questions.map { ($0.0,try ask($0.1)) },known) }
    catch { result = (known+"\nCodex couldn’t complete this review. Check the connection and sign-in.\n","") }
    let stem = String(name.replacingOccurrences(of:"[^a-zA-Z0-9_]",with:"_",options:.regularExpression).prefix(40))
    guard !stem.isEmpty else { throw Problem() }
    let diff = folder.appendingPathComponent(stem+".diff")
    if result.1.isEmpty { try? fm.removeItem(at:diff) } else { try result.1.write(to:diff,atomically:true,encoding:.utf8) }
    try result.0.write(to:folder.appendingPathComponent(stem+".txt"),atomically:true,encoding:.utf8)
    let tell = Process()
    tell.executableURL = URL(fileURLWithPath:CommandLine.arguments[0]).deletingLastPathComponent().appendingPathComponent("pacific-adaptive-tell")
    tell.arguments = ["review",stem,"0","0","0","0",folder.path]
    try tell.run()
}
umask(0o077)
do {
    try fm.createDirectory(at:work,withIntermediateDirectories:false)
    defer { try? fm.removeItem(at:work) }
    guard CommandLine.arguments.count == 2 else { throw Problem() }
    try review(CommandLine.arguments[1])
} catch { fputs("The leak record could not be reviewed.\n",stderr); exit(1) }
