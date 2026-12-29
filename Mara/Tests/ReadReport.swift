import Foundation

@main enum ReadReport {
    static func main() throws {
        guard let data=Mailbox.read() else { fatalError("No Mara view") }
        let view=try JSONDecoder().decode(Snapshot.self,from:data)
        precondition(view.version==1 && view.job.isEmpty)
        guard let latest=view.journal.first, let sections=latest.sections else { fatalError("No system report") }
        precondition(view.journal.allSatisfy { $0.kind=="report" })
        precondition((sections.count == 4 || (sections.count == 5 && sections[1].title == "Sign-in evidence · 7 days")) && latest.at <= view.heartbeat)
        print("Decoded",view.count,"checks and",sections.count,"sections from",latest.by)
    }
}
