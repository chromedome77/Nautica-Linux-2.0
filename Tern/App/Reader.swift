import SwiftUI

struct Article: Decodable, Sendable {
    struct Block: Decodable, Sendable { let text: String, heading: Bool, href: URL? }
    let title: String, url: URL, blocks: [Block]
}

@MainActor final class Reader {
    private(set) var article: Article?
    private var process: Process?
    private var history: [URL] = []
    private var position = -1
    var busy: Bool { process != nil }
    var back: Bool { position > 0 }
    var forward: Bool { position + 1 < history.count }
    var scale: CGFloat = 1

    func move(_ offset: Int) -> URL? {
        guard history.indices.contains(position + offset) else { return nil }
        position += offset
        return history[position]
    }

    func stop() {
        if let process, process.isRunning { process.terminate() }
        process = nil
    }

    func load(_ address: URL, record: Bool, done: @escaping (Article?) -> Void) {
        stop()
        article = nil
        if record {
            history.removeSubrange((position + 1)..<history.count)
            history.append(address)
            if history.count > 100 { history.removeFirst() }
            position = history.count - 1
        }
        let job = Process(), input = Pipe(), output = Pipe()
        guard let exe = try? FileManager.default.destinationOfSymbolicLink(atPath: "/proc/self/exe") else { done(nil); return }
        job.executableURL = URL(fileURLWithPath: exe).deletingLastPathComponent().appendingPathComponent("tern-reader")
        job.standardInput = input
        job.standardOutput = output
        job.standardError = FileHandle.nullDevice
        do { try job.run() } catch { done(nil); return }
        process = job
        let data = Data(address.absoluteString.utf8)
        Task.detached { [weak self] in
            try? input.fileHandleForWriting.write(contentsOf: data)
            try? input.fileHandleForWriting.close()
            let bytes = output.fileHandleForReading.readDataToEndOfFile()
            job.waitUntilExit()
            let result = job.terminationStatus == 0 ? try? JSONDecoder().decode(Article.self, from: bytes) : nil
            await MainActor.run { [weak self] in
                guard let self, self.process === job else { return }
                self.process = nil
                self.article = result
                if let result { self.history[self.position] = result.url }
                done(result)
            }
        }
    }
}

@MainActor struct Reading: View {
    unowned let browser: Browser
    let article: Article
    var body: some View {
        let scale = browser.current.reader.scale
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Label("Reader  ·  " + (article.url.host ?? ""), systemImage: "doc.text").foregroundStyle(.secondary)
                Text(verbatim: article.title).font(.system(size: 28 * scale, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                Divider()
                if article.blocks.isEmpty { Text("No readable text was found. This page may need JavaScript.") }
                ForEach(article.blocks.indices, id: \.self) { i in
                    let block = article.blocks[i]
                    if let url = block.href {
                        Button(action: { browser.visit(url) }) {
                            Text(verbatim: block.text).font(.system(size: 16 * scale)).foregroundColor(.blue)
                                .fixedSize(horizontal: false, vertical: true)
                        }.buttonStyle(.plain).help(url.absoluteString)
                    } else if !(block.heading && block.text == article.title) {
                        Text(verbatim: block.text).font(.system(size: (block.heading ? 20 : 16) * scale,
                                                       weight: block.heading ? .semibold : .regular))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }.frame(maxWidth: 690, alignment: .leading).padding(32).frame(maxWidth: .infinity)
        }.id(article.url.absoluteString)
    }
}
