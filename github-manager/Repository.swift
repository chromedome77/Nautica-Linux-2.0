import Foundation

struct Failure: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

struct Row {
    let label, detail, mark, key: String
    let cloud:CloudRepository?
    init(_ label: String, _ detail: String, _ mark: String = "", _ key: String = "",cloud:CloudRepository?=nil) {
        self.label=label; self.detail=detail; self.mark=mark; self.key=key;self.cloud=cloud
    }
}

enum Page: String, CaseIterable {
    case changes="Changes", history="History", branches="Branches", pulls="Pull requests", issues="Issues", actions="Actions", cloud="My repositories", assistant="AI helper"
    var symbol: String {
        switch self {
        case .changes:return "doc.on.doc"
        case .history:return "clock"
        case .branches:return "arrow.triangle.branch"
        case .pulls:return "arrow.triangle.pull"
        case .issues:return "exclamationmark.circle"
        case .actions:return "play.circle"
        case .cloud:return "cloud"
        case .assistant:return "sparkles"
        }
    }
}

struct Repository {
    let folder: String
    static let bridge="/usr/lib/pacific-native/ai_bridge.py"
    static let empty=Repository(folder:"/")
    func run(_ bin: String, _ args: [String], input: Data? = nil) throws -> String {
        let task=Process(), output=Pipe(), errors=Pipe(), pipe=Pipe()
        task.executableURL=URL(fileURLWithPath:"/usr/bin/"+bin)
        task.currentDirectoryURL=URL(fileURLWithPath:folder)
        task.environment=ProcessInfo.processInfo.environment.merging(["GH_PROMPT_DISABLED":"1","GIT_TERMINAL_PROMPT":"0","GH_NO_UPDATE_NOTIFIER":"1","GIT_LITERAL_PATHSPECS":"1","LC_ALL":"C","GIT_PAGER":"cat"]){_,v in v}
        task.arguments=args
        task.standardOutput=output; task.standardError=errors; task.standardInput=pipe
        try task.run()
        let group=DispatchGroup()
        let diagnostic=Diagnostic()
        group.enter()
        DispatchQueue.global().async {
            diagnostic.data=errors.fileHandleForReading.readDataToEndOfFile()
            group.leave()
        }
        if let input { try? pipe.fileHandleForWriting.write(contentsOf:input) }
        pipe.fileHandleForWriting.closeFile()
        var data=Data()
        while true {
            let chunk=output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            if data.count<4_000_000 { data.append(chunk) }
        }
        task.waitUntilExit(); group.wait()
        if task.terminationStatus != 0 {
            let message=String(decoding:diagnostic.data.prefix(600),as:UTF8.self)
            throw Failure(text:message.isEmpty ? "Could not complete the request. Check your connection and sign-in." : message)
        }
        if data.count>=4_000_000 { throw Failure(text:"This view exceeds 4 MB. Use Terminal to inspect it.") }
        return String(decoding:data,as:UTF8.self)
    }
    private final class Diagnostic: @unchecked Sendable { var data=Data() }
    func git(_ args: [String]) throws -> String {
        try run("git",["--no-pager","-c","color.ui=false","-c","core.fsmonitor=false"]+args)
    }
    func branch() throws -> String {
        let name=try git(["branch","--show-current"]).trimmingCharacters(in:.newlines)
        return name.isEmpty ? "Detached HEAD" : name
    }
    func changes() throws -> [Row] {
        let raw=try git(["status","--porcelain=v1","-z","--no-renames","--untracked-files=all"])
        return try raw.split(separator:"\0").map { item in
            let path=String(item.dropFirst(3)), state=String(item.prefix(2))
            if path.contains("\u{fffd}") { throw Failure(text:"A file name cannot be represented safely. Use Terminal.") }
            let staged=state.first != " " && state != "??"
            let why=state=="??" ? "New file" : state.contains("D") ? "Deleted" : state.contains("U") ? "Conflict" : staged && state.last != " " ? "Staged + edited" : staged ? "Staged" : "Edited"
            return Row(path,why,state,path)
        }
    }
    func load(_ page: Page) throws -> [Row] {
        switch page {
        case .cloud:return try CloudRepository.all()
        case .changes: return try changes()
        case .history:
            return try git(["log","-100","--format=%h%x09%ar%x09%an%x09%s"]).split(separator:"\n").compactMap {
                let p=$0.split(separator:"\t",maxSplits:3,omittingEmptySubsequences:false).map(String.init)
                return p.count==4 ? Row(p[3],p[2]+"  ·  "+p[1],p[0],p[0]) : nil
            }
        case .branches:
            return try git(["branch","--format=%(HEAD)%09%(refname:short)%09%(upstream:short)%09%(upstream:track)"]).split(separator:"\n").compactMap {
                let p=$0.split(separator:"\t",omittingEmptySubsequences:false).map(String.init)
                return p.count==4 ? Row(p[1],p[2].isEmpty ? "Local branch" : p[2]+" "+p[3],p[0]=="*" ? "Current" : "Switch",p[1]) : nil
            }
        case .assistant:
            guard FileManager.default.fileExists(atPath:Self.bridge) else { return [] }
            let output=try run("python3",["-I",Self.bridge,"list"])
            let ids=try JSONDecoder().decode([String].self,from:Data(output.utf8))
            return ids.map { id in
                let names=["lmstudio":"LM Studio","workflow":"Custom workflow","claude":"Claude","codex":"Codex"]
                return Row(names[id] ?? "Ollama · "+id,["claude","codex","workflow"].contains(id) ? "Online or configured server" : "On this computer","Test",id)
            }
        default:
            let args:[String], fields:[String]
            switch page {
            case .pulls:args=["pr","list"]; fields=["title","headRefName","number","url"]
            case .issues:args=["issue","list"]; fields=["title","updatedAt","number","url"]
            default:args=["run","list"]; fields=["displayTitle","headBranch","conclusion","url","status"]
            }
            let output=try run("gh",args+["--limit","100","--json",fields.joined(separator:",")])
            let values=try JSONSerialization.jsonObject(with:Data(output.utf8)) as? [[String:Any]] ?? []
            return values.map { entry in
                let values=fields.map { field -> String in
                    guard let value=entry[field], !(value is NSNull) else { return "" }
                    return String(describing:value)
                }
                return Row(values[0],values[1],values[2].isEmpty ? (entry["status"] as? String ?? "") : values[2],values[3])
            }
        }
    }
    func ask(_ model:String,_ text:String,test:Bool) throws -> String {
        let packet=try JSONEncoder().encode(["model":model,"task":test ? "test":"chat","text":test ? "Ready":text])
        let result=try run("python3",["-I",Self.bridge],input:packet)
        let reply=try JSONSerialization.jsonObject(with:Data(result.utf8)) as? [String:Any]
        if let error=reply?["error"] as? String, !error.isEmpty { throw Failure(text:error) }
        guard let text=reply?["text"] as? String,!text.isEmpty else { throw Failure(text:"No answer. Check the provider and try again.") }
        return text
    }
}
