import Foundation

@_silgen_name("renameat2") private func renameNew(_ from: Int32, _ a: UnsafePointer<CChar>, _ to: Int32, _ b: UnsafePointer<CChar>, _ flags: UInt32) -> Int32
struct Entry: Decodable { let at: Int, text: String }
struct ReportSection: Decodable { let title, text: String }
struct Report: Decodable {
    let at: Int, text, title, by: String
    let kind: String?, sections: [ReportSection]?
}
struct Finding: Decodable { let title, status, priority, detail: String }
struct News: Decodable { let title, url, date, excerpt: String, checked, attempted: Int, error: Bool }

struct Compute: Decodable { let model, reason:String, free, total:Int, low:Bool }
struct Card: Decodable { let title, detail, step, level:String; let since, last:Int? }
struct Letter: Decodable { let uid, sender, subject, date, body:String }
struct SystemAnswer: Decodable { let name,title,body,token:String }
struct Answer: Decodable { let id:String, mail:[Letter], advice:[Card] }
struct Snapshot: Decodable {
    let replies,connected:Bool, senderAddress,threadStatus:String
    let answers:[SystemAnswer]
    let email, recordsKnown:Bool, mailStatus:String, cards:[Card]
    let version, heartbeat, count, accepted: Int
    let online, local, paused, alerts, consistent: Bool
    let streak: Int, advice, lastModel: String, compute: Compute
    let reference, receipt, message, job: String
    let checks: [Finding], themes: [String], journal: [Report], stories: [Report]?, notes, events: [Entry], news: News
}

enum Mailbox {
    static let root: URL = {
        let home = ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
        let path = home == "/home/app" ? ".mara" : ".local/state/pacific-native/app-homes/4e11aff6bfa19dbfd50afca9b8c15c726b6d318609940ebabc08c197dd3b97c4/.mara"
        return URL(fileURLWithPath: home).appendingPathComponent(path)
    }()
    static func read() -> Data? {
        try? Data(contentsOf: root.appendingPathComponent("view.json"))
    }
    static func take(_ id:String) -> Answer? {
        let path=root.appendingPathComponent("response.json")
        guard let data=try? Data(contentsOf:path),
              let answer=try? JSONDecoder().decode(Answer.self,from:data), answer.id==id else { return nil }
        try? FileManager.default.removeItem(at:path)
        return answer
    }
    static func send(_ id: String, _ action: String, _ value: String) throws {
        let blob = try JSONEncoder().encode(["id":id, "action":action, "value":value])
        let file = root.appendingPathComponent("request.json")
        let tmp = root.appendingPathComponent(".request-" + id)
        try blob.write(to:tmp,options:.withoutOverwriting)
        defer { try? FileManager.default.removeItem(at:tmp) }
        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:tmp.path)
        guard renameNew(-100,tmp.path,-100,file.path,1)==0 else { throw CocoaError(.fileWriteFileExists) }
    }
}
